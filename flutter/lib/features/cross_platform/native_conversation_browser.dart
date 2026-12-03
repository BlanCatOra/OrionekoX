import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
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
    this.backLabel = '返回接入方式',
    this.sourceAvailable,
  });
  final String agentId, cliName;
  final OxChatRuntimeController chat;
  final VoidCallback onBack;
  final String backLabel;
  final ValueListenable<bool>? sourceAvailable;
  @override
  State<OxNativeConversationBrowser> createState() => _NativeBrowserState();
}

class _NativeBrowserState extends State<OxNativeConversationBrowser> {
  OxHarnessCall? _call, _pageCall;
  final _search = TextEditingController();
  final _entries = <OxNativeSessionEntry>[];
  final _ids = <String>{}, _cursors = <String>{};
  String _query = '';
  RegExp? _pattern;
  int _visible = 25;
  bool _stalled = false;
  double? _listOffset;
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
              : error is FormatException
              ? error.message
              : failureMessage,
        );
      }
    } finally {
      if (mounted && identical(_call, call) && !call.isCancelled) {
        setState(() {
          _call = null;
          _pageCall = null;
        });
      }
    }
  }

  bool _matches(OxNativeSessionEntry entry) =>
      _pattern == null ||
      _pattern!.hasMatch(entry.title) ||
      _pattern!.hasMatch(entry.id);

  void _cancelPage() {
    final call = _pageCall;
    if (call == null || !identical(_call, call)) return;
    call.cancel();
    _call = _pageCall = null;
  }

  void _changeQuery(String value) {
    final query = value.trim();
    if (_query == query) return;
    setState(() {
      _cancelPage();
      _query = query;
      _pattern = query.isEmpty ? null : OxSearchText.literal(query);
      _visible = 25;
      if (!_stalled) _notice = '';
    });
  }

  Future<void> _load({bool more = false}) => _request((call) async {
    final searching = more && _pattern != null;
    if (more) {
      _pageCall = call;
      FocusScope.of(context).unfocus();
    }
    do {
      final page = await widget.chat.listNativeConversations(
        widget.agentId,
        cursor: more ? _next : '',
        cwd: more ? _cwd : null,
        call: call,
      );
      if (!mounted || call.isCancelled || !identical(call, _call)) return;
      if (more &&
          (page.cwd != _cwd ||
              (page.nextCursor.isNotEmpty &&
                  _cursors.contains(page.nextCursor)))) {
        setState(() {
          _next = '';
          _stalled = true;
        });
        throw OxHarnessException('主机的会话列表已变更，请刷新。');
      }
      var addedMatch = false;
      setState(() {
        if (!more) {
          if (_loaded && page.cwd != _cwd) {
            _search.clear();
            _query = '';
            _pattern = null;
            _scrollAfterFrame(0, null);
          }
          _entries.clear();
          _ids.clear();
          _cursors.clear();
          _stalled = false;
          _visible = 25;
        } else if (!searching) {
          _visible += 25;
        }
        for (final entry in page.entries) {
          if (_ids.add(entry.id)) {
            _entries.add(entry);
            if (_matches(entry)) addedMatch = true;
          }
        }
        if (searching && addedMatch) _visible += 25;
        _cwd = page.cwd;
        _next = page.nextCursor;
        if (_next.isNotEmpty) _cursors.add(_next);
        _loaded = true;
      });
      if (!searching || addedMatch) return;
    } while (_next.isNotEmpty);
  });

  void _scrollAfterFrame(double offset, OxNativeSessionPreview? preview) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(_preview, preview)) return;
      final position = Scrollable.maybeOf(context)?.position;
      if (position != null && position.hasContentDimensions) {
        position.jumpTo(
          offset.clamp(position.minScrollExtent, position.maxScrollExtent),
        );
      }
    });
  }

  Future<void> _select(OxNativeSessionEntry entry) => _request((call) async {
    final offset = Scrollable.maybeOf(context)?.position.pixels;
    FocusScope.of(context).unfocus();
    final preview = await widget.chat.previewNativeConversation(
      widget.agentId,
      entry,
      cwd: _cwd,
      call: call,
    );
    if (mounted && !call.isCancelled) {
      setState(() {
        _listOffset = offset;
        _preview = preview;
      });
      _scrollAfterFrame(0, preview);
    }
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
      sourceAvailable: widget.sourceAvailable,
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
      _scrollAfterFrame(_listOffset ?? 0, null);
    }
  }

  @override
  void dispose() {
    _call?.cancel();
    _search.dispose();
    super.dispose();
  }

  String _emptyLabel() {
    final incomplete = _stalled || _next.isNotEmpty;
    if (_pattern != null) {
      return incomplete ? '已载入的会话中没有匹配项。' : '这个工作目录中没有匹配的会话。';
    }
    return incomplete ? '已载入的页面中没有会话。' : '这个工作目录还没有 ${widget.cliName} 会话。';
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
    final hits = p != null
        ? const <OxNativeSessionEntry>[]
        : (_pattern == null ? _entries : _entries.where(_matches).toList());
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
              label: p == null ? widget.backLabel : '返回会话列表',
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
                      : (p.title.isEmpty ? p.entry.id : p.title),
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
            OxTextField(
              controller: _search,
              hint: '查找标题或会话 ID',
              semanticLabel: '查找标题或会话 ID',
              prefixIcon: Icons.search,
              showClearButton: true,
              onChanged: _changeQuery,
            ),
            if (_loaded && hits.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: t.spacing.md),
                child: Text(
                  _emptyLabel(),
                  style: t.typography.body,
                ),
              ),
            for (final e in hits.take(_visible))
              OxListTile(
                title: e.title.isEmpty ? e.id : e.title,
                subtitle:
                    _pattern != null &&
                        e.title.isNotEmpty &&
                        !_pattern!.hasMatch(e.title)
                    ? e.id
                    : _updatedAtLabel(e.updatedAt),
                onTap: busy ? null : () => _select(e),
              ),
            if (hits.length > _visible)
              OxButton(
                label: '显示更多',
                tone: OxButtonTone.secondary,
                onPressed: busy ? null : () => setState(() => _visible += 25),
              )
            else if (_pageCall != null && _pattern != null)
              OxButton(
                label: '停止查找',
                tone: OxButtonTone.secondary,
                onPressed: () => setState(_cancelPage),
              )
            else if (_next.isNotEmpty)
              OxButton(
                label: _pattern == null ? '显示更多' : '继续查找后续页面',
                tone: OxButtonTone.secondary,
                onPressed: busy ? null : () => _load(more: true),
              ),
          ] else ...[
            SizedBox(height: t.spacing.sm),
            Text(
              '${p.messages.length} 条消息${p.model.isEmpty ? '' : ' · ${p.model}'}'
              '${p.browseOnly ? ' · 超过 512 条，仅供阅读' : ''}',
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
              OxButton(
                label: '接入并打开',
                onPressed: busy ? null : () => _adopt(p),
              ),
            ],
            if (p.canCopy) ...[
              SizedBox(height: t.spacing.md),
              OxButton(
                label: '导入聊天副本',
                tone: p.canAdopt ? OxButtonTone.secondary : OxButtonTone.primary,
                onPressed: busy ? null : () => _copy(p),
              ),
            ],
          ],
          if (_notice.isNotEmpty || (p == null && _stalled))
            Semantics(
              liveRegion: true,
              child: Text(
                _notice.isNotEmpty ? _notice : '主机的会话列表已变更，请刷新。',
                style: t.typography.body,
              ),
            ),
          if (busy && ModalRoute.isCurrentOf(context) != false)
            const OxLoadingTrack(label: '正在读取会话'),
        ],
      ),
    );
  }
}
