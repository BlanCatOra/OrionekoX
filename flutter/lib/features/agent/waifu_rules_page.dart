import 'dart:math' show Random;

import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_waifu_store.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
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
  var _showDocument = false;
  String _lineSource = '';
  bool _bom = false;
  Object? _transfer;
  String get _initial => _previous ?? OxReplyRules.template;
  String get _document =>
      '${_bom ? '\uFEFF' : ''}${OxWorkspaceDocuments.fromEditor(_lineSource, _editor.text)}';
  bool get _dirty => !_unreadable && _document != _initial;

  void _loadDraft(String raw) {
    _bom = raw.startsWith('\uFEFF');
    _lineSource = OxWaifuStore.withoutBom(raw);
    _editor.text = _lineSource;
  }

  @override
  void didUpdateWidget(WaifuRulesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.providers != widget.providers ||
        oldWidget.agent.id != widget.agent.id) {
      _transfer = null;
      _sample = '';
      _read();
    }
  }

  @override
  void initState() {
    super.initState();
    _read();
  }

  void _read() {
    _previous = null;
    _showDocument = false;
    _editor.clear();
    try {
      _previous = widget.providers.waifuStore.readDocument(widget.agent.id);
      _loadDraft(_initial);
      _unreadable = false;
      _error = null;
      if (_previous != null) OxReplyRules.parse(_editor.text);
    } on Exception catch (error) {
      _unreadable = _previous == null && _editor.text.isEmpty;
      _showDocument = !_unreadable;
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
      setState(() => _showDocument = true);
      _editor.selection = TextSelection.collapsed(offset: offset);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _showDocument) _editorFocus.requestFocus();
      });
    }
  }

  void _preview() {
    try {
      final rules = OxReplyRules.parse(_editor.text)
          .resolve(widget.providers.replyMode);
      _editorFocus.unfocus();
      _showWaifuPreview(context, rules, _sample, (text) => _sample = text);
    } on FormatException catch (error) {
      _ruleError(error);
    }
  }

  String _ruleSummary() {
    try {
      final rules = OxReplyRules.parse(_editor.text)
          .resolve(widget.providers.replyMode);
      if (rules.mode == 'off') return '关闭 · 连续显示原文';
      final mode = OxReplyMode.fromName(rules.mode).label;
      return '$mode · ${rules.live ? '边生成边显示' : '生成后显示'}';
    } on FormatException {
      return '请检查规则文件';
    }
  }

  Future<void> _configure() async {
    final source = _editor.text;
    final owner = widget.agent.id;
    final providers = widget.providers;
    try {
      final initial = OxReplyRules.parse(source).toJson();
      final fields = Map<String, Object>.of(initial);
      var advanced = false;
      String? rangeError;
      final applied = await OxSheet.show<bool>(
        context,
        title: '切句设置',
        child: OxModalControllers(
          create: () => [
            TextEditingController(text: '${fields['min_delay_ms']}'),
            TextEditingController(text: '${fields['max_delay_ms']}'),
          ],
          builder: (_, delays) => StatefulBuilder(
            builder: (sheet, setDraft) {
              final t = OxThemeScope.of(sheet);
              final sp = t.spacing;
              final rules = OxReplyRules.fromFields(fields)
                  .resolve(providers.replyMode);
              void updateRange() => setDraft(() {
                final low = int.tryParse(delays[0].text.trim());
                final high = int.tryParse(delays[1].text.trim());
                if (low == null ||
                    high == null ||
                    low < 0 ||
                    high > 30000 ||
                    low > high) {
                  rangeError = '请输入 0–30000 ms 的有效间隔范围。';
                  return;
                }
                rangeError = null;
                fields['min_delay_ms'] = low;
                fields['max_delay_ms'] = high;
              });
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  OxSelectField(
                    label: '切句方式',
                    value: fields['mode'] as String,
                    options: {
                      'inherit': '跟随默认 · ${providers.replyMode.label}',
                      for (final mode in OxReplyMode.values)
                        mode.name: mode.label,
                    },
                    onChanged: (mode) => setDraft(() => fields['mode'] = mode),
                  ),
                  SizedBox(height: sp.md),
                  if (rules.mode != 'off') ...[
                    Text('回复节奏', style: t.typography.label),
                    SizedBox(height: sp.xs),
                    OxChoiceChipGroup<(int, int)>(
                      compact: true,
                      items: const [
                        OxSegmentItem(value: (0, 0), label: '无停顿'),
                        OxSegmentItem(value: (120, 1100), label: '紧凑'),
                        OxSegmentItem(value: (250, 3000), label: '自然'),
                        OxSegmentItem(value: (700, 5500), label: '从容'),
                      ],
                      selectedValue: rangeError == null
                          ? (rules.minMs, rules.maxMs)
                          : (-1, -1),
                      onChanged: (value) {
                        delays[0].text = '${value.$1}';
                        delays[1].text = '${value.$2}';
                        updateRange();
                      },
                    ),
                    SizedBox(height: sp.sm),
                    _WaifuLivePreview(rules: rules),
                    SizedBox(height: sp.sm),
                    OxCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          OxListTile(
                            title: '边生成边显示',
                            subtitle: rules.live ? null : '生成完成后显示',
                            trailing: OxSwitch(
                              value: fields['delivery'] == 'stream',
                              semanticLabel: '边生成边显示',
                              onChanged: (on) => setDraft(() {
                                fields['delivery'] = on ? 'stream' : 'complete';
                              }),
                            ),
                          ),
                          OxListTile(
                            title: '保留标点',
                            trailing: OxSwitch(
                              value: fields['punctuation'] == 'preserve',
                              semanticLabel: '保留标点',
                              onChanged: (on) => setDraft(() {
                                fields['punctuation'] = on
                                    ? 'preserve'
                                    : 'legacy';
                              }),
                            ),
                          ),
                          OxListTile(
                            title: '间隔与段数',
                            showDivider: false,
                            subtitle:
                                '${rules.minMs}–${rules.maxMs} ms · 最多 ${rules.limit} 段',
                            trailing: Icon(
                              advanced
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                            ),
                            onTap: () => setDraft(() => advanced = !advanced),
                          ),
                        ],
                      ),
                    ),
                    if (advanced || rangeError != null) ...[
                      SizedBox(height: sp.sm),
                      OxListTile(
                        title: '按字数调整间隔',
                        subtitle: fields['timing'] == 'typing'
                            ? null
                            : '随语气和句长自然停顿',
                        showDivider: false,
                        trailing: OxSwitch(
                          value: fields['timing'] == 'typing',
                          semanticLabel: '按字数调整间隔',
                          onChanged: (on) => setDraft(() {
                            fields['timing'] = on ? 'typing' : 'calibrated';
                          }),
                        ),
                      ),
                      if (fields['timing'] == 'typing') ...[
                        OxParameterSlider(
                          label: '每字间隔',
                          min: 0,
                          max: 200,
                          divisions: 40,
                          value: (fields['typing_ms_per_char']! as int)
                              .toDouble(),
                          formatValue: (value) => '${value.round()} ms',
                          onChanged: (value) => setDraft(() {
                            fields['typing_ms_per_char'] = value.round();
                          }),
                        ),
                        SizedBox(height: sp.sm),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: OxTextField(
                              label: '最短间隔（ms）',
                              controller: delays[0],
                              keyboardType: TextInputType.number,
                              onChanged: (_) => updateRange(),
                            ),
                          ),
                          SizedBox(width: sp.sm),
                          Expanded(
                            child: OxTextField(
                              label: '最长间隔（ms）',
                              controller: delays[1],
                              keyboardType: TextInputType.number,
                              onChanged: (_) => updateRange(),
                            ),
                          ),
                        ],
                      ),
                      if (rangeError != null) ...[
                        SizedBox(height: sp.xs),
                        Text(
                          rangeError!,
                          style: t.typography.label.copyWith(
                            color: t.colors.statusError,
                          ),
                        ),
                      ],
                      SizedBox(height: sp.sm),
                      OxParameterSlider(
                        label: '最大段数',
                        min: 1,
                        max: 128,
                        divisions: 127,
                        value: (fields['max_segments']! as int).toDouble(),
                        formatValue: (value) => '${value.round()} 段',
                        onChanged: (value) => setDraft(() {
                          fields['max_segments'] = value.round();
                        }),
                      ),
                    ],
                  ] else
                    _WaifuLivePreview(rules: rules),
                  SizedBox(height: sp.md),
                  OxButton(
                    label: '应用',
                    expanded: true,
                    onPressed: () {
                      updateRange();
                      if (rangeError != null && rules.mode != 'off') return;
                      Navigator.of(sheet).pop(true);
                    },
                  ),
                ],
              );
            },
          ),
        ),
      );
      if (applied != true ||
          !mounted ||
          widget.agent.id != owner ||
          widget.providers != providers ||
          _editor.text != source) {
        return;
      }
      final changes = {
        for (final entry in fields.entries)
          if (initial[entry.key] != entry.value) entry.key: entry.value,
      };
      final next = changes.isEmpty
          ? source
          : OxReplyRules.updateDocument(source, changes);
      setState(() {
        _editor.text = next;
        _error = null;
      });
    } on FormatException catch (error) {
      if (mounted) _ruleError(error);
    }
  }

  void _save() {
    try {
      final raw = _document;
      widget.providers.waifuStore.save(
        widget.agent.id,
        raw,
        previous: _previous,
        compareDocument: true,
      );
      setState(() {
        _previous = raw;
        _error = null;
      });
      OxToast.show(context, '已保存，从下一轮回复生效', tone: OxToastTone.success);
    } on Exception catch (error) {
      _ruleError(error);
    }
  }

  Future<void> _transferRules({required bool importing}) async {
    if (_transfer != null) return;
    final operation = Object(), providers = widget.providers;
    final owner = widget.agent.id, selected = providers.currentAgentId;
    final profile = providers.activeAgentById(owner);
    final route = ModalRoute.of(context);
    bool stale = false;
    void checkOwner() {
      if (providers.currentAgentId != selected ||
          providers.activeAgentById(owner) != profile) {
        stale = true;
      }
    }

    bool current() =>
        !stale && _transfer == operation && route?.isCurrent != false;
    setState(() => _transfer = operation);
    providers.addListener(checkOwner);
    try {
      if (importing) {
        final file = await OxWorkspaceDocuments.open(
          extensions: ['md', 'markdown'],
        );
        if (file == null || !mounted || !current()) return;
        if (!RegExp(
          r'\.(?:md|markdown)$',
          caseSensitive: false,
        ).hasMatch(file.path)) {
          throw const FormatException('请选择 Markdown 规则文件。');
        }
        final raw = '${file.utf8Bom ? '\uFEFF' : ''}${file.content}';
        OxWaifuStore.checkSize(raw);
        OxReplyRules.parse(file.content);
        if (raw == _document) return;
        if (_dirty) {
          final draft = _document;
          final accepted = await OxDialog.confirm(
            context,
            title: '替换当前草稿？',
            message: '导入后可继续编辑，保存时更新此 Agent 的规则。',
            confirmLabel: '替换草稿',
          );
          if (!accepted || !mounted || !current()) return;
          if (draft != _document) throw const FormatException('草稿已更改，请重新导入。');
        }
        setState(() {
          _loadDraft(raw);
          _error = null;
        });
        OxToast.show(context, '规则已载入草稿');
      } else {
        final draft = _document;
        var savedVersion = !_dirty && _previous != null;
        if (_dirty && _previous != null) {
          final chosen = await OxSheet.show<bool>(
            context,
            title: '导出规则',
            child: Builder(
              builder: (sheet) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OxListTile(
                    title: '当前草稿',
                    showChevron: true,
                    onTap: () => Navigator.pop(sheet, false),
                  ),
                  OxListTile(
                    title: '已保存版本',
                    showDivider: false,
                    showChevron: true,
                    onTap: () => Navigator.pop(sheet, true),
                  ),
                ],
              ),
            ),
          );
          if (chosen == null || !mounted || !current()) return;
          savedVersion = chosen;
        }
        final raw = savedVersion
            ? providers.waifuStore.readDocument(owner)
            : draft;
        if (raw == null) throw const FormatException('已保存的 waifu.md 已移除。');
        OxWaifuStore.checkSize(raw);
        final text = OxWaifuStore.withoutBom(raw), bom = text != raw;
        OxWorkspaceDocuments.validateVersion('waifu.md', text, bom: bom);
        final exported = await OxWorkspaceDocuments.save(
          'waifu.md',
          text,
          bom: bom,
        );
        if (mounted && exported && current()) {
          OxToast.show(context, '已导出规则');
        }
      }
    } on Exception catch (error) {
      if (mounted && current()) {
        setState(
          () => _error = error is FormatException
              ? error.message
              : '文件操作失败，请检查文件权限后重试。',
        );
      }
    } finally {
      providers.removeListener(checkOwner);
      if (mounted && _transfer == operation) setState(() => _transfer = null);
    }
  }

  Future<void> _inherit() async {
    final owner = widget.agent.id, providers = widget.providers;
    if (!await OxDialog.confirm(
      context,
      title: '恢复全局规则？',
      message: '这个 Agent 将沿用全局设置，未保存的编辑会放弃。',
      confirmLabel: '恢复',
    )) {
      return;
    }
    if (!mounted || widget.agent.id != owner || widget.providers != providers) {
      return;
    }
    try {
      final store = providers.waifuStore;
      if (_unreadable) {
        store.preserveInvalid(widget.agent.id);
      } else {
        store.inherit(owner, previous: _previous, compareDocument: true);
      }
      setState(() {
        _previous = null;
        _error = null;
        _unreadable = false;
        _loadDraft(_initial);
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
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OxIconButton(
              icon: Icons.play_arrow_rounded,
              tooltip: '预览当前草稿',
              semanticLabel: '预览当前草稿',
              onPressed: _transfer == null && !_unreadable ? _preview : null,
            ),
            SizedBox(width: t.spacing.xs),
            OxButton(
              label: '保存',
              size: OxButtonSize.compact,
              onPressed:
                  _transfer == null &&
                      !_unreadable &&
                      (_previous == null || _dirty)
                  ? _save
                  : null,
            ),
          ],
        ),
        children: [
          Text(widget.agent.name, style: t.typography.cardTitle),
          SizedBox(height: t.spacing.xs),
          Text(
            _unreadable
                ? '无法读取 waifu.md'
                : _dirty
                ? '修改尚未保存'
                : _previous == null
                ? '当前沿用全局设置 · ${widget.providers.replyMode.label}'
                : '此 Agent 的回复节奏',
            style: t.typography.bodyMuted,
          ),
          SizedBox(height: t.spacing.md),
          if (!_unreadable) ...[
            OxCard(
              padding: EdgeInsets.zero,
              child: OxListTile(
                title: '切句设置',
                subtitle: _ruleSummary(),
                subtitleMaxLines: null,
                leading: const Icon(Icons.tune_rounded, size: 19),
                showChevron: true,
                showDivider: false,
                onTap: _transfer == null ? _configure : null,
              ),
            ),
            SizedBox(height: t.spacing.md),
            const OxSectionHeader(title: '规则文件'),
            Wrap(
              spacing: t.spacing.xs,
              runSpacing: t.spacing.xs,
              children: [
                OxButton(
                  label: _showDocument ? '收起正文' : '编辑规则',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () => setState(() {
                    if (_showDocument) _editorFocus.unfocus();
                    _showDocument = !_showDocument;
                  }),
                ),
                if (OxWorkspaceDocuments.supported) ...[
                  OxButton(
                    label: '导入',
                    tone: OxButtonTone.ghost,
                    size: OxButtonSize.compact,
                    onPressed: _transfer == null
                        ? () => _transferRules(importing: true)
                        : null,
                  ),
                  OxButton(
                    label: '导出',
                    tone: OxButtonTone.ghost,
                    size: OxButtonSize.compact,
                    onPressed: _transfer == null
                        ? () => _transferRules(importing: false)
                        : null,
                  ),
                ],
              ],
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
          if (!_unreadable && _showDocument)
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
              _showDocument &&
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
                onPressed: _transfer == null ? _inherit : null,
              ),
            ),
        ],
      ),
    );
  }
}
