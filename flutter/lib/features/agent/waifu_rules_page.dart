import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_protected_reply.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

part 'waifu_rules_preview.dart';

class WaifuRulesPage extends StatefulWidget {
  const WaifuRulesPage({
    super.key,
    required this.providers,
    required this.agent,
  });
  final OxAppProviders providers;
  final OxAgentSummary agent;
  @override
  State<WaifuRulesPage> createState() => _WaifuRulesPageState();
}

class _WaifuRulesPageState extends State<WaifuRulesPage> {
  final _editor = TextEditingController();
  final _editorFocus = FocusNode();
  String _sample = '';
  String? _previous, _error;
  var _unreadable = false;
  var _closing = false;
  String get _initial => _previous ?? OxReplyRules.template;
  bool get _dirty => !_unreadable && _editor.text != _initial;

  @override
  void initState() {
    super.initState();
    _read();
  }

  void _read() {
    try {
      _previous = widget.providers.waifuStore.read(widget.agent.id);
      _editor.text = _initial;
      _unreadable = false;
      _error = null;
      if (_previous != null) OxReplyRules.parse(_previous!);
    } on Exception catch (error) {
      _unreadable = _previous == null && _editor.text.isEmpty;
      _error = _message(error);
    }
  }

  String _message(Exception e) =>
      e is FormatException ? e.message : '无法访问这个 Agent 的 waifu.md。';
  @override
  void dispose() {
    _editorFocus.dispose();
    _editor.dispose();
    super.dispose();
  }

  Future<void> _back() async {
    if (_closing) return;
    if (_dirty &&
        !await OxDialog.confirm(
          context,
          title: '放弃修改？',
          message: '当前编辑尚未保存。',
          confirmLabel: '放弃',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => _closing = true);
    Navigator.of(context).pop();
  }

  void _ruleError(Exception error) {
    setState(() => _error = _message(error));
    if (error case FormatException(offset: final int offset)
        when offset >= 0 && offset <= _editor.text.length) {
      _editorFocus.requestFocus();
      _editor.selection = TextSelection.collapsed(offset: offset);
    }
  }

  void _preview() {
    try {
      final rules = OxReplyRules.parse(
        _editor.text,
      ).resolve(widget.providers.replyMode);
      _showWaifuPreview(context, rules, _sample, (text) => _sample = text);
    } on FormatException catch (error) {
      _ruleError(error);
    }
  }

  void _save() {
    try {
      widget.providers.waifuStore.save(
        widget.agent.id,
        _editor.text,
        previous: _previous,
      );
      setState(() {
        _previous = _editor.text;
        _error = null;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已保存，从下一轮回复生效')));
    } on Exception catch (error) {
      _ruleError(error);
    }
  }

  Future<void> _inherit() async {
    if (!await OxDialog.confirm(
      context,
      title: '恢复全局规则？',
      message: '这个 Agent 将沿用全局设置，未保存的编辑会放弃。',
      confirmLabel: '恢复',
    )) {
      return;
    }
    if (!mounted) return;
    try {
      final store = widget.providers.waifuStore;
      if (_unreadable) {
        store.preserveInvalid(widget.agent.id);
      } else {
        store.inherit(widget.agent.id, previous: _previous);
      }
      setState(() {
        _previous = null;
        _error = null;
        _unreadable = false;
        _editor.text = _initial;
      });
    } on Exception catch (error) {
      setState(() => _error = _message(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return PopScope<void>(
      canPop: !_dirty || _closing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: OxPageScaffold(
        title: '切句规则',
        onBack: _back,
        trailing: OxButton(
          label: '保存',
          size: OxButtonSize.compact,
          onPressed: !_unreadable && (_previous == null || _dirty)
              ? _save
              : null,
        ),
        children: [
          Text(widget.agent.name, style: t.typography.cardTitle),
          SizedBox(height: t.spacing.xs),
          Text(
            _unreadable
                ? '无法读取 waifu.md'
                : _previous == null
                ? '当前沿用全局设置 · ${widget.providers.replyMode.label}'
                : 'waifu.md · 保存后从下一轮回复生效',
            style: t.typography.bodyMuted,
          ),
          SizedBox(height: t.spacing.md),
          if (!_unreadable) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OxButton(
                label: '预览当前草稿',
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                onPressed: _preview,
              ),
            ),
            SizedBox(height: t.spacing.sm),
          ],
          if (_error != null)
            Padding(
              padding: EdgeInsets.symmetric(vertical: t.spacing.sm),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: t.typography.body.copyWith(
                    color: t.colors.statusError,
                  ),
                ),
              ),
            ),
          if (!_unreadable)
            OxTextField(
              label: 'waifu.md',
              controller: _editor,
              focusNode: _editorFocus,
              minLines: 10,
              maxLines: 28,
              mono: true,
              onChanged: (_) => setState(() => _error = null),
            ),
          if (!_unreadable &&
              _previous != null &&
              !_editor.text.contains('ox-waifu'))
            OxButton(
              label: '添加规则围栏',
              tone: OxButtonTone.secondary,
              onPressed: () {
                final block = OxReplyRules.template.substring(
                  OxReplyRules.template.indexOf('```ox-waifu'),
                );
                setState(() {
                  _editor.text = '${_editor.text}\n\n$block';
                  _error = null;
                });
              },
            ),
          if (_previous != null || _unreadable)
            Padding(
              padding: EdgeInsets.only(top: t.spacing.md),
              child: OxButton(
                label: '恢复全局规则',
                tone: OxButtonTone.secondary,
                onPressed: _inherit,
              ),
            ),
        ],
      ),
    );
  }
}
