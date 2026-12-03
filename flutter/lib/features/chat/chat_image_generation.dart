part of 'chat_runtime_state.dart';

extension on OxChatRuntimeController {
  List<OxProviderConfig> _imageGenerationProvidersFor(String sessionId) {
    final providers = _appProviders;
    final session = sessions.where((row) => row.id == sessionId).singleOrNull;
    if (_disposed ||
        providers == null ||
        session == null ||
        session.usesDesktopSettings) {
      return const [];
    }
    final agent = providers.activeAgentById(session.agentId);
    if (agent == null) return const [];
    final preferred = providers.resolveProviderForAgent(agent);
    final configured = providers.providers.where(
      (p) => _imageEndpoint(p) != null,
    );
    return List.unmodifiable([
      if (preferred != null && configured.contains(preferred)) preferred,
      ...configured.where((p) => p.id != preferred?.id),
    ]);
  }

  Uri? _imageEndpoint(OxProviderConfig provider) {
    if (!provider.isConfigured ||
        (provider.protocol != 'openai' &&
            provider.protocol != 'openai-responses')) {
      return null;
    }
    final endpoint = OxImageGenerationCall.endpointFor(provider.endpoint);
    if (endpoint == null) return null;
    if (endpoint.host == 'api.openai.com' ||
        provider.userAdded ||
        (provider.isCustom && provider.id != 'ollama_local')) {
      return endpoint;
    }
    return null;
  }

  bool _retryImageGeneration(String messageId, String sessionId) {
    final reply = _sessionMessages[sessionId]
        ?.where((row) => row.id == messageId && row.isImageGenerationReply)
        .singleOrNull;
    if (reply == null ||
        (reply.deliveryState != 'failed' &&
            reply.deliveryState != 'interrupted')) {
      return false;
    }
    return _startImageGeneration(
      reply.imageGenerationRequest!,
      sessionId,
      retry: reply,
    );
  }

  bool _startImageGeneration(
    OxImageGenerationRequest input,
    String sessionId, {
    OxChatMessage? retry,
  }) {
    if (_disposed || activeSessionId != sessionId) return false;
    final session = sessions.where((row) => row.id == sessionId).singleOrNull;
    if (session == null) return false;
    bool reject(String message) {
      _setSessionError(sessionId, message);
      _notifySafely();
      return false;
    }

    final providers = _appProviders;
    final owner = session.agentId;
    if (providers == null || providers.activeAgentById(owner) == null) {
      return reject('此会话的 Agent 已不可用，请重新选择 Agent。');
    }
    if (providers.isArchivingAgent(owner)) return reject('此 Agent 正在归档，请稍后再试。');
    if (session.usesDesktopSettings) return reject('请在本机会话中生成图片。');
    if (_desktopSaving) return reject('正在保存电脑消息，请稍后生成图片。');
    if (_activeOperationToken != null ||
        streamingSessionId != null ||
        hasSavedHarnessTurn) {
      return reject('上一轮仍在进行，请等待结束或先停止。');
    }
    if (isCompacting) return reject('正在压缩上下文，请等待完成。');
    final statePath = _persistence?.filePath;
    if (statePath == null || statePath.isEmpty) {
      return reject('无法打开聊天附件目录。');
    }
    final request = OxImageGenerationRequest(
      providerId: input.providerId.trim(),
      prompt: input.prompt.trim(),
      model: input.model.trim(),
      size: input.size,
      contextScope: input.contextScope,
    );
    if (request.prompt.isEmpty || request.model.isEmpty) {
      return reject('请输入图片描述并指定图片生成模型。');
    }
    if (request.prompt.runes.length > 32000) {
      return reject('图片描述最多可输入 32000 个字符。');
    }
    final provider = providers.providers
        .where((p) => p.id == request.providerId)
        .singleOrNull;
    final endpoint = provider == null ? null : _imageEndpoint(provider);
    if (provider == null || endpoint == null) {
      return reject('请选择已在「模型与服务商」配置的 OpenAI 兼容图片服务商。');
    }
    final uri = appendQueryKeyIfNeeded(
      endpoint,
      apiKey: provider.apiKey,
      authTypeOverride: provider.authType,
    );
    final headers = OxProviderRegistry.resolve(provider.protocol)
        .buildAuthHeaders(
          apiKey: provider.apiKey,
          headerName: provider.authHeaderName,
          authTypeOverride: provider.authType,
          customHeaders: provider.customHeaders,
        );
    final rows = _sessionMessages.putIfAbsent(
      sessionId,
      () => <OxChatMessage>[],
    );
    final stem = DateTime.now().microsecondsSinceEpoch;
    final OxChatMessage user;
    if (retry != null) {
      final original = rows.where((row) {
        final stored = row.imageGenerationRequest;
        return row.id == retry.turnId &&
            row.isUser &&
            stored?.providerId == request.providerId &&
            stored?.model == request.model &&
            stored?.size == request.size &&
            stored?.contextScope == request.contextScope &&
            stored?.prompt == request.prompt &&
            row.text == request.prompt;
      }).singleOrNull;
      if (original == null || retry.attachments.isNotEmpty) {
        return reject('找不到可重试的图片生成记录。');
      }
      user = original;
    } else {
      user = OxChatMessage(
        id: 'image_user_$stem',
        isUser: true,
        text: request.prompt,
        rawMarkdown: request.prompt,
        model: request.model,
        imageGenerationRequest: request,
      );
    }
    final reply =
        retry ??
        OxChatMessage(
          id: 'image_reply_$stem',
          isUser: false,
          text: '',
          model: request.model,
          turnId: user.id,
          imageGenerationRequest: request,
        );
    final previousState = reply.deliveryState;
    final previousError = reply.imageGenerationError;
    final previousTitle = session.title;
    final previousUpdate = session.updatedAt;
    final first = rows.firstOrNull;
    final greetingLocked = first?._greetingLocked;
    if (retry == null) {
      _appendUserMessage(rows, user);
      rows.add(reply);
      _maybeAutoTitleSession(session, request.prompt);
    }
    session.updatedAt = DateTime.now().toUtc().toIso8601String();
    reply.deliveryState = 'streaming';
    reply._imageGenerationError = '';
    final reqToken = ++_streamTokenCounter;
    final call = OxImageGenerationCall(timeoutSec: provider.timeoutSec);
    _activeImageGeneration = call;
    _activeOperationToken = call;
    _activeStreamToken = reqToken;
    _streamingTarget = reply;
    streamingSessionId = sessionId;
    phase = OxStreamPhase.streaming;
    if (!_persistSafely()) {
      reply.deliveryState = previousState;
      reply._imageGenerationError = previousError;
      if (retry == null) {
        rows.remove(reply);
        rows.remove(user);
        if (first != null && greetingLocked != null) {
          first._greetingLocked = greetingLocked;
        }
      }
      session.title = previousTitle;
      session.updatedAt = previousUpdate;
      _activeImageGeneration = null;
      _clearSseTokens(operation: call, reqToken: reqToken);
      return reject('本地聊天记录保存失败，图片生成未提交。');
    }
    _sessionErrors.remove(sessionId);
    if (retry == null) {
      onHumanTurnAccepted?.call((agent: owner, session: sessionId));
    }
    _notifySafely();
    unawaited(
      _runImageGeneration(
        call: call,
        reqToken: reqToken,
        request: request,
        uri: uri,
        headers: headers,
        providers: providers,
        provider: provider,
        session: session,
        owner: owner,
        rows: rows,
        user: user,
        reply: reply,
        statePath: statePath,
      ),
    );
    return true;
  }

  Future<void> _runImageGeneration({
    required OxImageGenerationCall call,
    required int reqToken,
    required OxImageGenerationRequest request,
    required Uri uri,
    required Map<String, String> headers,
    required OxAppProviders providers,
    required OxProviderConfig provider,
    required OxChatSessionMeta session,
    required String owner,
    required List<OxChatMessage> rows,
    required OxChatMessage user,
    required OxChatMessage reply,
    required String statePath,
  }) async {
    bool hasReply() =>
        sessions.contains(session) &&
        session.agentId == owner &&
        identical(_sessionMessages[session.id], rows) &&
        rows.contains(reply);
    bool current() =>
        hasReply() &&
        rows.contains(user) &&
        providers.activeAgentById(owner) != null &&
        provider.hasSameChatDestination(
          providers.providers.where((p) => p.id == provider.id).singleOrNull,
        ) &&
        identical(_activeImageGeneration, call) &&
        _ownsSseOperation(
          operation: call,
          reqToken: reqToken,
          sessionId: session.id,
          reply: reply,
        );
    void fail(String message) {
      reply.deliveryState = 'failed';
      reply._imageGenerationError = message;
      _persistSafely();
    }

    void checkOwner() {
      if (identical(_activeImageGeneration, call) &&
          reply.deliveryState == 'streaming' &&
          !current()) {
        stopStream();
      }
    }

    Directory? staging;
    var saved = false;
    providers.addListener(checkOwner);
    try {
      if (!current()) return;
      final scope = switch (request.contextScope) {
        OxImageContextScope.description => OxHarnessMemoryScope.off,
        OxImageContextScope.session => OxHarnessMemoryScope.session,
        OxImageContextScope.agent => OxHarnessMemoryScope.agent,
      };
      var wireRequest = request;
      if (scope != OxHarnessMemoryScope.off) {
        final records = providers.memoryStore.readCurrentRecords(owner);
        final selection = OxHarnessMemory.select(
          agentId: owner,
          sessionId: session.id,
          scope: scope,
          query: request.prompt,
          records: records,
          allowedTurns: _harnessMemoryAllowedTurns(session, scope),
          conversationText: {request.prompt},
          provenanceAvailable: memorySourceCheck(owner, records),
        );
        const heading = '\n\n构图参考\n';
        final budget = math.min(2000, 32000 - request.prompt.runes.length - heading.runes.length);
        final references = selection.excerpts.map((entry) => entry.content).join('\n');
        if (budget > 0 && references.isNotEmpty) {
          wireRequest = OxImageGenerationRequest(
            providerId: request.providerId,
            prompt: '${request.prompt}$heading${String.fromCharCodes(references.runes.take(budget))}',
            model: request.model,
            size: request.size,
            contextScope: request.contextScope,
          );
        }
      }
      final image = await call.generate(
        input: wireRequest,
        endpoint: uri,
        headers: headers,
      );
      if (!current()) return;
      final root = Directory('$statePath.generated-images');
      await root.create(recursive: true);
      if (!current()) return;
      final rootType = await FileSystemEntity.type(
        root.path,
        followLinks: false,
      );
      if (!current()) return;
      if (rootType != FileSystemEntityType.directory) {
        throw const FileSystemException('聊天附件目录不可用。');
      }
      staging = await root.createTemp('image-');
      if (!current()) return;
      final name = '生成图片.${image.extension}';
      final file = File('${staging.path}${Platform.pathSeparator}$name');
      await file.writeAsBytes(image.bytes, flush: true);
      if (!current()) return;
      final attachment = OxChatAttachment.local(
        id: '${reply.id}_image',
        name: name,
        path: file.path,
        bytes: image.bytes.length,
        mime: image.mime,
        sha256: image.digest,
      );
      reply.attachments.add(attachment);
      reply.deliveryState = 'sent';
      saved = _persistSafely();
      if (!saved) {
        reply.attachments.remove(attachment);
        fail('已收到图片，但本地聊天记录保存失败。请检查存储后重试。');
      }
    } catch (error) {
      if (!current()) return;
      fail(switch (error) {
        OxImageGenerationException(:final message) => message,
        OxMemoryStorageException() => '暂时无法读取选择的记忆，请重试。',
        FileSystemException() => '图片保存失败，请检查本机存储后重试。',
        TimeoutException() => '图片生成等待超时，请重试。',
        SocketException() ||
        HttpException() ||
        TlsException() => '图片生成连接未完成，请检查网络后重试。',
        _ => '图片生成未完成，请检查服务商和模型配置后重试。',
      });
    } finally {
      providers.removeListener(checkOwner);
      if (identical(_activeImageGeneration, call)) {
        if (!_disposed && hasReply() && reply.deliveryState == 'streaming') {
          reply.deliveryState = 'interrupted';
          reply._imageGenerationError = '图片生成已中断。';
          _persistSafely();
        }
        _activeImageGeneration = null;
        _clearSseTokens(operation: call, reqToken: reqToken);
        _notifySafely();
      }
      _cancelledOperations.remove(call);
      if (!saved && staging != null) {
        try {
          await staging.delete(recursive: true);
        } on FileSystemException {
          // 此目录未被聊天记录引用。
        }
      }
    }
  }
}
