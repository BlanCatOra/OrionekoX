part of 'chat_runtime_state.dart';

enum OxChatAttachmentIssueKind { textLimit, vision }

typedef OxChatAttachmentIssue = ({
  OxChatAttachment attachment,
  OxChatAttachmentIssueKind kind,
  String message,
});

({OxProviderConfig provider, String model})? _resolveConfiguredApiChatModel(
  OxAppProviders providers,
  OxAgentSummary agent,
  OxChatSessionMeta session,
) {
  final provider = _resolveApiProvider(providers, agent, session);
  if (provider == null || !provider.isConfigured) return null;
  final model = _resolveApiModel(providers, agent, session);
  if (model.isEmpty ||
      (session.providerOverride.isNotEmpty &&
          !_apiModelChoices(providers, agent, provider).contains(model))) {
    return null;
  }
  return (provider: provider, model: model);
}

OxProviderConfig? _resolveApiProvider(
  OxAppProviders providers,
  OxAgentSummary agent,
  OxChatSessionMeta session,
) => session.providerOverride.isEmpty
    ? providers.resolveProviderForAgent(agent)
    : providers.providers.where((row) => row.id == session.providerOverride).firstOrNull;

String _resolveApiModel(
  OxAppProviders providers,
  OxAgentSummary agent,
  OxChatSessionMeta session,
) => session.providerOverride.isEmpty
    ? providers.resolveEffectiveModel(
      agentId: agent.id,
      modelOverride: session.modelOverride,
    )
    : session.modelOverride.trim();

Set<String> _apiModelChoices(
  OxAppProviders providers,
  OxAgentSummary agent,
  OxProviderConfig provider,
) => {
  for (final model in provider.models) model.trim(),
  provider.selectedModel.trim(),
  if (providers.resolveProviderForAgent(agent)?.id == provider.id)
    agent.model.trim(),
}..remove('');

extension OxChatSessionApiModels on OxChatRuntimeController {
  /// 会话的 API 服务商。显式来源失效后保留原选择供用户重选。
  OxProviderConfig? apiProviderOf(OxChatSessionMeta session) {
    final providers = _appProviders;
    final agent = providers?.activeAgentById(session.agentId);
    if (providers == null ||
        agent == null ||
        session.usesDesktopSettings ||
        !sessions.contains(session) ||
        harnessConfigForSession(session) != null) {
      return null;
    }
    return _resolveApiProvider(providers, agent, session);
  }

  List<String> sessionModelsOf(OxChatSessionMeta session, OxProviderConfig provider) {
    final providers = _appProviders;
    final agent = providers?.activeAgentById(session.agentId);
    if (providers == null || agent == null) return const [];
    return _apiModelChoices(providers, agent, provider).toList(growable: false);
  }

  bool sessionApiModelNeedsSelection(OxChatSessionMeta session) {
    if (session.providerOverride.isEmpty) return false;
    final providers = _appProviders;
    final agent = providers?.activeAgentById(session.agentId);
    return providers != null &&
        agent != null &&
        _resolveConfiguredApiChatModel(providers, agent, session) == null;
  }

  String? setSessionApiModel(
    OxChatSessionMeta session, {
    required String providerId,
    required String model,
  }) {
    final providers = _appProviders;
    final agent = providers?.activeAgentById(session.agentId);
    if (_disposed ||
        providers == null ||
        agent == null ||
        !sessions.contains(session) ||
        session.usesDesktopSettings ||
        harnessConfigForSession(session) != null) {
      return '目标会话已更改，请重新选择会话模型。';
    }
    final providerKey = providerId.trim();
    final modelId = model.trim();
    if (providerKey.isNotEmpty || modelId.isNotEmpty) {
      final provider = providers.providers.where((row) => row.id == providerKey).firstOrNull;
      if (provider == null ||
          !provider.isConfigured ||
          !_apiModelChoices(providers, agent, provider).contains(modelId)) {
        return '所选服务商或模型当前不可用，请重新选择。';
      }
    }
    final previous = (session.providerOverride, session.modelOverride);
    session.providerOverride = providerKey;
    session.modelOverride = modelId;
    try {
      _persistNow();
      if (_persistence case final store?) {
        final rows = store.loadSync()['chatSessions'];
        final stored = rows is List
            ? rows.whereType<Map>().where((row) => row['id'] == session.id).firstOrNull
            : null;
        if (stored == null ||
            (stored['providerOverride'] ?? '') != providerKey ||
            (stored['modelOverride'] ?? '') != modelId) {
          throw const FileSystemException('会话模型等待写入');
        }
      }
    } catch (_) {
      session.providerOverride = previous.$1;
      session.modelOverride = previous.$2;
      _persistSafely();
      return '会话模型未保存，请重试。';
    }
    notifyListeners();
    return null;
  }

  OxProviderConfig? _apiProviderForOwner(
    OxAppProviders providers,
    OxAgentSummary agent,
    String sessionId,
  ) {
    final session = sessions.where((row) => row.id == sessionId && row.agentId == agent.id).firstOrNull;
    if (session == null) return null;
    return session.providerOverride.isEmpty
        ? _resolveApiProvider(providers, agent, session)
        : _resolveConfiguredApiChatModel(providers, agent, session)?.provider;
  }
}

extension OxChatApiAttachmentDraft on OxChatRuntimeController {
  /// 已知的发送限制。实际发送仍读取原件并校验大小、格式和摘要。
  List<OxChatAttachmentIssue> get pendingApiAttachmentIssues {
    final pending = _pendingAttachments[activeSessionId];
    final providers = _appProviders;
    if (pending == null || pending.isEmpty || providers == null) {
      return const [];
    }
    final session = activeSession;
    final agent = providers.activeAgentById(session.agentId);
    if (agent == null ||
        session.usesDesktopSettings ||
        harnessConfigForSession(session) != null) {
      return const [];
    }
    final destination = _resolveConfiguredApiChatModel(providers, agent, session);
    if (destination == null) return const [];
    final (:provider, :model) = destination;
    final supportsImages = provider.capabilitiesForModel(model).supportsVision;
    final issues = <OxChatAttachmentIssueKind, OxChatAttachmentIssue>{};
    for (final attachment in pending) {
      final issue = _ApiAttachments._draftIssue(attachment, supportsImages);
      if (issue != null) issues.putIfAbsent(issue.kind, () => issue);
    }
    return issues.values.toList(growable: false);
  }
}

class _ApiAttachments {
  _ApiAttachments(this.vision, this.protocol);
  final bool vision;
  final String protocol;
  int remaining = OxFilePickerService.maxAttachmentBytes;
  static const _textLimitKiB = 64;
  static const textLimit = _textLimitKiB * 1024;
  static const imageLimit = 12 * 1024 * 1024;
  static const _textLimitMessage = '每份 UTF-8 文本最多 $_textLimitKiB KiB。';
  static const _visionMessage = '当前模型未启用视觉输入，请更换模型或移除图片。';
  static final _binaryName = RegExp(
    r'\.(?:pdf|zip|gz|7z|rar|bin|exe|docx?|xlsx?|pptx?|mp[34]|wav|ogg)$',
    caseSensitive: false,
  );
  static final _binaryMime = RegExp(
    r'^(?:audio/|video/|application/(?:pdf|zip|gzip|x-7z-compressed|x-rar-compressed|vnd\.openxmlformats))',
    caseSensitive: false,
  );

  static bool _isImage(OxChatAttachment file) =>
      file.kind == OxAttachmentKind.image || file.mime.startsWith('image/');

  static bool _isNonTextFile(OxChatAttachment file) =>
      file.kind == OxAttachmentKind.audio ||
      _binaryMime.hasMatch(file.mime) ||
      _binaryName.hasMatch(file.name);

  static OxChatAttachmentIssue? _draftIssue(
    OxChatAttachment attachment,
    bool supportsImages,
  ) {
    if (_isImage(attachment)) {
      return supportsImages
          ? null
          : (
              attachment: attachment,
              kind: OxChatAttachmentIssueKind.vision,
              message: _visionMessage,
            );
    }
    if (attachment.bytes <= textLimit || _isNonTextFile(attachment)) return null;
    return (
      attachment: attachment,
      kind: OxChatAttachmentIssueKind.textLimit,
      message: _textLimitMessage,
    );
  }

  Future<
    ({
      List<OxChatAttachment> verified,
      List<Map<String, dynamic>> messages,
      String currentAttachmentText,
    })
  >
  prepareMessages(
    List<Map<String, Object?>> rows,
    List<OxChatAttachment> selected, {
    required bool retry,
    required bool Function() active,
  }) async {
    final messages = [for (final row in rows) _apiMessage(row, '', const [])];
    final current = await prepare(
      selected,
      historical: false,
      requireFingerprint: retry,
      active: active,
    );
    if (selected.isNotEmpty) {
      messages.last = _apiMessage(rows.last, current.text, current.images);
    }
    var currentAttachmentText = current.text;

    // 本轮使用的字节优先计入请求预算，然后从最近的历史附件开始补入原件。
    for (var i = rows.length - 1; i >= 0 && active() && remaining > 0; i--) {
      final old = rows[i]['_attachments'];
      if (old is! List<OxChatAttachment> ||
          old.isEmpty ||
          (i == rows.length - 1 && selected.isNotEmpty)) {
        continue;
      }
      final encoded = await prepare(
        old,
        historical: true,
        requireFingerprint: true,
        active: active,
      );
      messages[i] = _apiMessage(rows[i], encoded.text, encoded.images);
      if (i == rows.length - 1) currentAttachmentText = encoded.text;
    }
    return (
      verified: current.files,
      messages: messages,
      currentAttachmentText: currentAttachmentText,
    );
  }

  Future<
    ({
      List<OxChatAttachment> files,
      List<Map<String, String>> images,
      String text,
    })
  >
  prepare(
    List<OxChatAttachment> files, {
    required bool historical,
    required bool requireFingerprint,
    required bool Function() active,
  }) async {
    final verified = <OxChatAttachment>[];
    final images = <Map<String, String>>[];
    final snippets = <String>[];
    for (final file in files) {
      if (!active()) break;
      try {
        if (requireFingerprint && file.sha256.isEmpty) {
          throw const FormatException('旧记录缺少原件校验信息，请重新选择。');
        }
        final image = _isImage(file);
        if (image && !vision) {
          throw const FormatException(_visionMessage);
        }
        if (!image && _isNonTextFile(file)) {
          throw const FormatException('此类文件无法直接发送，请选择 UTF-8 文本或图片。');
        }
        final content = BytesBuilder(copy: false);
        final digest = await readAttachmentDigest(
          path: file.path,
          expectedBytes: file.bytes,
          active: active,
          onChunk: content.add,
          checkSize: (size) {
            if (size == 0) throw const FormatException('文件为空，请移除或重新选择。');
            if (image && size > imageLimit) {
              throw const FormatException('每张图片最多 12 MiB。');
            }
            if (!image && size > textLimit) {
              throw const FormatException('${_textLimitMessage}打开附件预览可将选区加入草稿。');
            }
            if (size > remaining) {
              throw const FormatException('本轮附件合计最多 16 MiB，请分次发送。');
            }
          },
        );
        if (!active()) break;
        if (file.sha256.isNotEmpty && digest != file.sha256) {
          throw const FormatException('本机文件内容已更改，请重新选择。');
        }
        final bytes = content.takeBytes();
        var mime = file.mime;
        if (image) {
          final type = oxImageMime(bytes);
          if (!const {
            'image/png',
            'image/jpeg',
            'image/webp',
            'image/gif',
          }.contains(type)) {
            throw const FormatException('无法识别图片格式，请使用 PNG、JPEG、GIF 或 WebP。');
          }
          if (protocol == 'gemini' && type == 'image/gif') {
            throw const FormatException('此接口的图片输入支持 PNG、JPEG 或 WebP。');
          }
          mime = type!;
          images.add({'mime': mime, 'data': base64Encode(bytes)});
        } else {
          String text;
          try {
            text = utf8.decode(bytes);
          } on FormatException {
            throw const FormatException('请选择 UTF-8 编码的文本。');
          }
          if (text.isEmpty || !OxWorkspaceDocuments.isTextContent(text)) {
            throw const FormatException('文件没有可发送的 UTF-8 正文。');
          }
          snippets.add('[附件: ${file.name}]\n$text');
        }
        remaining -= bytes.length;
        verified.add(
          file.copyWith(bytes: bytes.length, sha256: digest, mime: mime),
        );
      } on Exception catch (error) {
        if (!historical) {
          final detail = error is FormatException
              ? error.message
              : '无法读取文件，请重新选择。';
          throw FormatException('${file.name}：$detail');
        }
      }
    }
    return (files: verified, images: images, text: snippets.join('\n\n'));
  }
}

Map<String, dynamic> _apiMessage(
  Map<String, Object?> message,
  String appendix,
  List<Map<String, String>> images,
) {
  final body = message['content']?.toString() ?? '';
  return {
    'role': message['role']?.toString() ?? 'user',
    'content': _apiTextWithAttachments(body, appendix),
    if (message['content_blocks'] is List)
      'content_blocks': message['content_blocks'],
    if (images.isNotEmpty)
      'images': images
    else if (message['images'] is List)
      'images': message['images'],
  };
}

String _apiTextWithAttachments(String text, String appendix) {
  if (appendix.isEmpty) return text;
  return text.isEmpty ? appendix : '$text\n\n$appendix';
}
