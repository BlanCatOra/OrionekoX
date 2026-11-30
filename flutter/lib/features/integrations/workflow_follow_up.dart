part of 'workflow_runtime.dart';

extension OxWorkflowFollowUps on OxWorkflowRuntime {
  OxWorkflowRule scheduleFollowUp(
    OxFollowUpRequest request, {
    required String agent,
    required String session,
    required String sourceKey,
  }) {
    if (_closed || _headless) {
      throw StateError('请打开应用后安排跟进。');
    }
    _applyTargetChanges();
    if (!_hasFollowUpTarget(agent, session)) {
      throw StateError('所属 Agent 或会话已不可用。');
    }
    if (request.source.workspacePath case final path?) {
      if (_followUpWorkspace(agent, path) == null) {
        throw StateError('未找到共享工作区中可读取的文本文件。');
      }
    }
    final rule = store.scheduleFollowUp(
      name: request.title,
      agent: agent,
      session: session,
      source: request.source,
      trigger: request.trigger,
      minutes: request.minutes,
      sourceKey: sourceKey,
    );
    unawaited(automation.rearm());
    _scheduleChanged();
    return rule;
  }

  bool _hasFollowUpTarget(String agent, String session) =>
      chat.appProviders?.activeAgentById(agent) != null &&
      chat.sessions.any(
        (value) => value.id == session && value.agentId == agent,
      );

  OxWorkspaceFile? _followUpWorkspace(String agent, String path) {
    final app = chat.appProviders;
    if (app?.activeAgentById(agent) == null) return null;
    // 计划始终按确认时的共享路径读取，避免同名的 Agent 文件改变来源。
    final file = app!.workspaceStore.byPath(path);
    if (file == null ||
        !file.status.usable ||
        !file.kind.isText ||
        file.original != null) {
      return null;
    }
    return file;
  }

  Future<void> _sendFollowUp(OxWorkflowRun run) async {
    _observingFollowUp = run.id;
    var waitingToWrite = false;
    bool ownsRun() => !_closed && _current?.id == run.id;
    try {
      if (run.followUpDigest == null) {
        final observation = await _followUpReader.read(run.followUp!, agent: run.agent);
        if (!ownsRun()) return;
        _applyTargetChanges();
        if (store.stageFollowUp(run.id, observation) != OxFollowUpStage.ready) {
          return;
        }
      }
      final staged = store.run(run.id)!;
      if (_completeSavedFollowUp(staged)) return;
      if (chat.followUpWriteBusy) {
        _current = staged;
        waitingToWrite = true;
        return;
      }
      final body = _followUpMessage(staged);
      final delivered = store.deliverFollowUp(staged.id, () {
        if (!_hasFollowUpTarget(staged.agent, staged.session!)) return false;
        return chat.saveFollowUpUpdate(_task(staged), body.text, body.markdown);
      });
      if (!delivered && !_completeSavedFollowUp(staged)) {
        store.finish(staged.id, OxWorkflowStatus.failed, detail: '更新未能保存到原会话。');
      }
    } on FormatException catch (error) {
      if (ownsRun()) {
        store.finish(run.id, OxWorkflowStatus.failed, detail: error.message);
      }
    } catch (_) {
      if (ownsRun()) {
        try {
          final staged = store.run(run.id);
          if (staged != null && !_completeSavedFollowUp(staged)) {
            store.finish(run.id, OxWorkflowStatus.failed, detail: '无法完成本次检查。');
          }
        } catch (_) {
          _storageError = '无法保存跟进记录。';
        }
      }
    } finally {
      if (_observingFollowUp == run.id) _observingFollowUp = null;
      if (ownsRun() && !waitingToWrite) {
        _release();
        _scheduleChanged();
        _wake();
      }
    }
  }

  bool _completeSavedFollowUp(OxWorkflowRun run) =>
      run.status.active &&
      _hasSavedFollowUp(run) &&
      store.completeFollowUpDelivery(run.id);

  bool _hasSavedFollowUp(OxWorkflowRun run) {
    if (run.followUp == null ||
        run.followUpDigest == null ||
        run.session == null) {
      return false;
    }
    final body = _followUpMessage(run);
    if (chat.appProviders?.persistence == null) {
      final message = chat.notificationMessage(_task(run));
      return message?.inputSource == OxChatInputSource.followUp &&
          message?.deliveryState == 'sent' &&
          message?.text == body.text &&
          message?.rawMarkdown == body.markdown;
    }
    final rows = _publications._savedChat(
      _publications.readState(),
      run.agent,
      run.session!,
    );
    final row = _publications._savedReply(rows, run.replyId, run.questionId);
    return row?['inputSource'] == OxChatInputSource.followUp.name &&
        row?['text'] == body.text &&
        row?['rawMarkdown'] == body.markdown;
  }
}

({String text, String markdown}) _followUpMessage(OxWorkflowRun run) {
  final source = run.followUp!;
  final headline = '「${run.name}」有更新';
  final excerpt = run.result?.trim() ?? '';
  final detail = excerpt.isNotEmpty
      ? excerpt
      : (source.contains == null ? '来源正文已清空。' : '本次检查未找到指定内容。');
  final sourceLabel = source.url != null
      ? '[查看来源](<${source.url}>)'
      : '共享工作区 · ${_followUpLiteral(source.display)}';
  return (
    text: '$headline\n\n$detail\n\n${source.display}',
    markdown:
        '**${_followUpLiteral(headline)}**\n\n'
        '${detail.split('\n').map((line) => '> ${_followUpLiteral(line)}').join('\n')}\n\n'
        '$sourceLabel',
  );
}

final _markdownPunctuation = RegExp(
  r'''[!"#$%&'()*+,\-./:;<=>?@\[\]\\^_`{|}~]''',
);

String _followUpLiteral(String text) =>
    text.replaceAllMapped(_markdownPunctuation, (match) => '\\${match[0]}');
