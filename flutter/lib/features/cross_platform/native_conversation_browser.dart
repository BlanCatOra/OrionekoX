import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/transcript_import_sheet.dart';
import 'package:orionekox/features/cross_platform/native_conversation_reader.dart';

class OxNativeConversationBrowser extends StatefulWidget {
  const OxNativeConversationBrowser({
    super.key,
    required this.agentId,
    required this.cliName,
    required this.chat,
    required this.onBack,
  });
  final String agentId, cliName;
  final OxChatRuntimeController chat;
  final VoidCallback onBack;
  @override
  State<OxNativeConversationBrowser> createState() => _NativeBrowserState();
}

class _NativeBrowserState extends State<OxNativeConversationBrowser> {
  OxHarnessCall? _call;
  final _entries = <OxNativeSessionEntry>[], _cursors = <String>{};
  String _cwd = '', _next = '', _notice = '';
  OxNativeSessionPreview? _preview;
  bool _loaded = false;
  bool _reading = false;
  int? _initialMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _request(
    Future<void> Function(OxHarnessCall) action, {
    String failureMessage = '读取 CLI 会话失败，请重试。',
  }) async {
    if (_call != null) return;
    final call = OxHarnessCall();
    setState(() {
      _call = call;
      _notice = '';
    });
    try {
      await action(call);
    } catch (error) {
      if (mounted && !call.isCancelled) {
        setState(
          () => _notice = error is OxHarnessException
              ? error.message
              : error is FormatException ? error.message : failureMessage,
        );
      }
    } finally {
      if (mounted && identical(_call, call) && !call.isCancelled) {
        setState(() => _call = null);
      }
    }
  }

  Future<void> _load({bool more = false}) => _request((call) async {
    final page = await widget.chat.listNativeConversations(
      widget.agentId,
      cursor: more ? _next : '',
      call: call,
    );
    if (!mounted || call.isCancelled) return;
    if (more &&
        (page.cwd != _cwd ||
            (page.nextCursor.isNotEmpty &&
                _cursors.contains(page.nextCursor)))) {
      throw OxHarnessException('主机的会话列表已变更，请刷新。');
    }
    setState(() {
      if (!more) {
        _entries.clear();
        _cursors.clear();
      }
      final seen = _entries.map((e) => e.id).toSet();
      _entries.addAll(page.entries.where((e) => seen.add(e.id)));
      _cwd = page.cwd;
      _next = page.nextCursor;
      if (_next.isNotEmpty) _cursors.add(_next);
      _loaded = true;
    });
  });

  Future<void> _select(OxNativeSessionEntry entry) => _request((call) async {
    final preview = await widget.chat.previewNativeConversation(
      widget.agentId,
      entry,
      cwd: _cwd,
      call: call,
    );
    if (mounted && !call.isCancelled) setState(() => _preview = preview);
  });

  void _read(int? index) {
    setState(() {
      _initialMessage = index;
      _reading = true;
    });
  }

  Future<void> _copy(OxNativeSessionPreview preview) => _request((call) async {
    final chat = widget.chat;
    final prepared = chat.prepareNativeTranscriptCopy(widget.agentId, preview);
    final session = await showTranscriptImport(
      context,
      runtime: chat,
      providers: chat.appProviders,
      initialAgentId: chat.activeSession.agentId,
      documents: [prepared.document],
      verifyCopy: () => prepared.verify(call),
    );
    if (mounted &&
        !call.isCancelled &&
        session != null &&
        ModalRoute.isCurrentOf(context) != false) {
      Navigator.of(context).pop(session.id);
    }
  }, failureMessage: '聊天副本未保存，请检查本机存储后重试。');

  Future<void> _adopt(OxNativeSessionPreview preview) => _request((call) async {
    final owner = await widget.chat.acceptNativeConversation(
      widget.agentId,
      preview,
      call: call,
    );
    if (mounted &&
        !call.isCancelled &&
        ModalRoute.isCurrentOf(context) != false) {
      Navigator.of(context).pop(owner);
    }
  });

  void _back() {
    _call?.cancel();
    if (_preview == null) {
      widget.onBack();
    } else {
      setState(() {
        _call = null;
        _preview = null;
        _notice = '';
      });
    }
  }

  @override
  void dispose() {
    _call?.cancel();
    super.dispose();
  }

  String? _updatedAtLabel(String timestamp) {
    final local = DateTime.tryParse(timestamp)?.toLocal();
    if (local == null) return null;
    final labels = MaterialLocalizations.of(context);
    final time = labels.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${labels.formatMediumDate(local)} · $time';
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context), p = _preview, busy = _call != null;
    if (p != null && _reading) {
      return OxNativeConversationReader(
        messages: p.messages,
        cliName: widget.cliName,
        initialMessage: _initialMessage,
        onBack: () => setState(() => _reading = false),
      );
    }
    return OxSheetBackStep(
      onBack: _back,
      onClosed: () => _call?.cancel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: OxButton(
              label: p == null ? '返回接入方式' : '返回会话列表',
              icon: Icons.arrow_back,
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: _back,
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  p == null
                      ? '${widget.cliName} 会话'
                      : (p.title.isEmpty ? '会话预览' : p.title),
                  style: t.typography.sectionTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (p == null)
                IconButton(
                  tooltip: '刷新会话',
                  icon: const Icon(Icons.refresh),
                  onPressed: busy ? null : _load,
                ),
            ],
          ),
          if (_cwd.isNotEmpty)
            SelectableText(_cwd, style: t.typography.bodyMuted),
          if (p == null) ...[
            if (_loaded && _entries.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: t.spacing.md),
                child: Text(
                  '这个工作目录还没有 ${widget.cliName} 会话。',
                  style: t.typography.body,
                ),
              ),
            for (final e in _entries)
              OxListTile(
                title: e.title.isEmpty ? e.id : e.title,
                subtitle: _updatedAtLabel(e.updatedAt),
                onTap: busy ? null : () => _select(e),
              ),
            if (_next.isNotEmpty)
              OxButton(
                label: '显示更多',
                tone: OxButtonTone.secondary,
                onPressed: busy ? null : () => _load(more: true),
              ),
          ] else ...[
            SizedBox(height: t.spacing.sm),
            Text(
              '${p.messages.length} 条消息${p.model.isEmpty ? '' : ' · ${p.model}'}',
              style: t.typography.bodyMuted,
            ),
            for (final index in [
              0,
              if (p.messages.length > 1) p.messages.length - 1,
            ])
              OxListTile(
                title: p.messages[index].isUser ? '用户' : widget.cliName,
                subtitle: p.messages[index].text.characters.take(160).join(),
                showChevron: true,
                onTap: busy ? null : () => _read(index),
              ),
            OxButton(
              label: '浏览完整对话',
              tone: OxButtonTone.secondary,
              onPressed: busy ? null : () => _read(null),
            ),
            if (p.canAdopt) ...[
              SizedBox(height: t.spacing.md),
              OxButton(label: '接入并打开', onPressed: busy ? null : () => _adopt(p)),
            ] else ...[
              SizedBox(height: t.spacing.md),
              OxButton(label: '导入聊天副本', onPressed: busy ? null : () => _copy(p)),
            ],
          ],
          if (_notice.isNotEmpty)
            Semantics(
              liveRegion: true,
              child: Text(_notice, style: t.typography.body),
            ),
          if (busy && ModalRoute.isCurrentOf(context) != false) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}
