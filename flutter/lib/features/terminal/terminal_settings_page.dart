import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_palette.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';
import 'package:orionekox/features/terminal/file_transfer_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_background_page.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:ox_motion/ox_motion.dart';

class TerminalSettingsPage extends StatefulWidget {
  const TerminalSettingsPage({super.key, this.providers, this.controller, this.onOpenHistory});

  final VoidCallback? onOpenHistory;

  final OxAppProviders? providers;
  final OxTerminalController? controller;

  @override
  State<TerminalSettingsPage> createState() => _TerminalSettingsPageState();
}

class _TerminalSettingsPageState extends State<TerminalSettingsPage> {
  double _fontSize = 13.0;
  String _cursor = 'block';
  int _scrollback = 5000;

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
    _syncController();
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    _syncController();
    setState(() {});
  }

  void _syncController() {
    final controller = widget.controller;
    final providers = widget.providers;
    if (controller == null || providers == null) return;
    controller.setFontSize(providers.terminalFontSize);
    controller.setCursorStyle(
      providers.terminalCursor == 'bar'
          ? OxTerminalCursorStyle.bar
          : OxTerminalCursorStyle.block,
    );
  }

  double get _fontSizeValue => widget.providers?.terminalFontSize ?? _fontSize;
  String get _cursorValue => widget.providers?.terminalCursor ?? _cursor;
  int get _scrollbackValue =>
      widget.providers?.terminalScrollback ?? _scrollback;

  void _setFontSize(double v) {
    final p = widget.providers;
    if (p != null) {
      p.updateTerminalFontSize(v);
      return;
    }
    setState(() => _fontSize = v);
  }

  void _setCursor(String v) {
    final p = widget.providers;
    if (p != null) {
      p.updateTerminalCursor(v);
      return;
    }
    setState(() => _cursor = v);
  }

  void _setScrollback(int v) {
    final p = widget.providers;
    if (p != null) {
      p.updateTerminalScrollback(v);
      return;
    }
    setState(() => _scrollback = v);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final fontSize = _fontSizeValue;
    final cursor = _cursorValue;
    final scrollback = _scrollbackValue;

    return OxPageScaffold(
      title: '终端设置',
      children: [
        OxCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxMaterialBevelFrame(
                backgroundColor: OxPalette.ptyBarSurface,
                borderRadius: t.radius.controlBorderRadius.topLeft.x,
                isDark: true,
                topRimColor: const Color(0x30FFFFFF),
                bottomRimColor: OxPalette.ptyBorder,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFF4ADE80),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'LOCAL PTY',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.mono.copyWith(
                                fontSize: t.typography.sp(11.0, max: 15.2),
                                letterSpacing: 1.0,
                                color: const Color(0xFFB5B0A6),
                              ),
                            ),
                          ),
                          Text(
                            '${fontSize.round()}sp · ${cursor == 'bar' ? 'BAR' : 'BLOCK'}',
                            style: t.typography.mono.copyWith(
                              fontSize: t.typography.sp(11.0, max: 15.2),
                              color: const Color(0xFFB5B0A6),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              r'$ pwd && ls -la',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.mono.copyWith(
                                fontSize: fontSize.clamp(11.0, 18.0),
                                height: 1.35,
                                color: OxPalette.ptyInkPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Container(
                            width: cursor == 'bar' ? 2.2 : 8.5,
                            height: (fontSize * 1.15).clamp(12.0, 20.0),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B),
                              borderRadius: BorderRadius.circular(
                                cursor == 'bar' ? 1.0 : 2.0,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              OxParameterSlider(
                label: '终端字号',
                value: fontSize.clamp(10.0, 22.0),
                min: 10,
                max: 22,
                divisions: 24,
                defaultValue: 13.0,
                formatValue: (v) => '${v.round()}sp',
                lowHint: '10sp',
                highHint: '22sp',
                onChanged: _setFontSize,
              ),
              const SizedBox(height: 8),
              Divider(height: 1, color: c.borderSubtle),
              const SizedBox(height: 12),
              Text('光标样式', style: t.typography.label),
              const SizedBox(height: 8),
              OxSegmentedControl<String>(
                items: const <OxSegmentItem<String>>[
                  OxSegmentItem(value: 'block', label: '方块'),
                  OxSegmentItem(value: 'bar', label: '竖线'),
                ],
                selectedValue: cursor,
                onChanged: _setCursor,
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: c.borderSubtle),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text('滚动缓冲区', style: t.typography.body),
                  ),
                  OxSpringStepper(
                    value: scrollback.clamp(1000, 50000),
                    min: 1000,
                    max: 50000,
                    step: 1000,
                    formatValue: (v) =>
                        v % 1000 == 0 ? '${v ~/ 1000}K 行' : '$v 行',
                    surfaceColor: c.surfaceSubtle,
                    buttonColor: c.surface,
                    borderColor: c.borderDefault,
                    foregroundColor: c.contentPrimary,
                    accentColor: c.brandPrimary,
                    disabledColor: c.contentSecondary.withValues(alpha: 0.35),
                    valueStyle: t.typography.mono.copyWith(
                      fontSize: t.typography.sp(12.2, max: 16.8),
                      fontWeight: FontWeight.w600,
                    ),
                    minValueWidth: 74,
                    semanticLabel: '终端滚动缓冲区行数',
                    onChanged: _setScrollback,
                    onValueTap: () async {
                      final entered = await OxDialog.promptInt(
                        context,
                        title: '自定义滚动缓冲区行数',
                        initialValue: scrollback.clamp(1000, 50000),
                        min: 1000,
                        max: 50000,
                        unit: '行',
                      );
                      if (mounted && entered != null) {
                        _setScrollback(entered);
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android &&
                  widget.providers != null)
                OxListTile(
                  leading: Icon(Icons.inventory_2_outlined, size: 20, color: c.contentSecondary),
                  title: 'Ubuntu 容器',
                  showChevron: true,
                  onTap: () => Navigator.of(context).push(
                    OxPageRoute<void>(
                      builder: (_) => ContainerManagePage(providers: widget.providers),
                    ),
                  ),
                ),
              if (TerminalBackgroundPage.supported)
                OxListTile(
                  leading: Icon(Icons.terminal_rounded, size: 20, color: c.contentSecondary),
                  title: '后台运行',
                  showChevron: true,
                  onTap: () => TerminalBackgroundPage.show(context),
                ),
              OxListTile(
                leading: Icon(
                  Icons.history_rounded,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '终端历史',
                showChevron: true,
                onTap: widget.onOpenHistory ?? () => Navigator.of(context).push(
                  OxPageRoute<void>(
                    builder: (_) =>
                        TerminalHistoryPage(providers: widget.providers),
                  ),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.swap_horiz_rounded,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '文件传输',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  OxPageRoute<void>(
                    builder: (_) =>
                        FileTransferPage(providers: widget.providers),
                  ),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.keyboard_outlined,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '终端快捷键',
                subtitle: '排序、主栏/展开栏切换与自定义键位',
                showChevron: true,
                showDivider: false,
                onTap: () => Navigator.of(context).push(
                  OxPageRoute<void>(
                    builder: (_) => TerminalShortcutsEditorPage(
                      providers: widget.providers,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 终端快捷键自定义编辑器：支持排序、主栏/展开分组、启用开关、编辑与新增自定义键位。
class TerminalShortcutsEditorPage extends StatefulWidget {
  const TerminalShortcutsEditorPage({super.key, this.providers});

  final OxAppProviders? providers;

  @override
  State<TerminalShortcutsEditorPage> createState() =>
      _TerminalShortcutsEditorPageState();
}

class _TerminalShortcutsEditorPageState
    extends State<TerminalShortcutsEditorPage> {
  late List<OxTerminalShortcutItem> _items;

  @override
  void initState() {
    super.initState();
    _items = List<OxTerminalShortcutItem>.of(
      widget.providers?.terminalShortcuts ?? OxTerminalShortcutItem.defaults(),
    );
  }

  void _commit() {
    widget.providers?.updateTerminalShortcuts(_items);
    setState(() {});
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _items.length) return;
    final item = _items.removeAt(index);
    _items.insert(target, item);
    _commit();
  }

  void _togglePrimary(int index) {
    final cur = _items[index];
    _items[index] = cur.copyWith(primary: !cur.primary);
    _commit();
  }

  void _toggleEnabled(int index, bool enabled) {
    final cur = _items[index];
    _items[index] = cur.copyWith(enabled: enabled);
    _commit();
  }

  void _remove(int index) {
    if (_items.length <= 1) return;
    _items.removeAt(index);
    _commit();
  }

  Future<void> _openEditorSheet({int? editIndex}) async {
    final editing = editIndex != null ? _items[editIndex] : null;
    final result = await OxSheet.show<OxTerminalShortcutItem>(
      context,
      title: editing == null ? '添加终端快捷键' : '编辑快捷键',
      child: Builder(
        builder: (ctx) {
          var primary = editing?.primary ?? false;
          return OxModalControllers(
          create: () => [
            TextEditingController(text: editing?.label ?? ''),
            TextEditingController(
              text: _formatSequenceForEdit(editing?.sequence ?? ''),
            ),
          ],
          builder: (ctx, ctrls) {
            final labelCtrl = ctrls[0];
            final seqCtrl = ctrls[1];
            return StatefulBuilder(
              builder: (ctx, setSheetState) {
                final t = OxThemeScope.of(ctx);
                final sp = t.spacing;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OxTextField(
                      label: '按键名称',
                      hint: '例如：Ctrl+D 或 ls',
                      controller: labelCtrl,
                    ),
                    SizedBox(height: sp.sm),
                    OxTextField(
                      label: '发送内容 / 序列',
                      hint: r'支持文本、\n（回车）、\t、\e 或 Ctrl+D',
                      controller: seqCtrl,
                      mono: true,
                    ),
                    SizedBox(height: sp.sm),
                    OxSegmentedControl<bool>(
                      items: const [
                        OxSegmentItem(value: true, label: '常驻主栏'),
                        OxSegmentItem(value: false, label: '展开栏'),
                      ],
                      selectedValue: primary,
                      onChanged: (v) => setSheetState(() => primary = v),
                    ),
                    SizedBox(height: sp.md),
                    OxButton(
                      label: editing == null ? '添加快捷键' : '保存修改',
                      tone: OxButtonTone.primary,
                      expanded: true,
                      onPressed: () {
                        final label = labelCtrl.text.trim();
                        final rawSeq = seqCtrl.text;
                        if (label.isEmpty || rawSeq.isEmpty) return;
                        final parsedSeq = _parseSequenceFromEdit(rawSeq);
                        Navigator.of(ctx).pop(
                          OxTerminalShortcutItem(
                            id: editing?.id ??
                                'custom_key_${DateTime.now().millisecondsSinceEpoch}',
                            label: label,
                            sequence: parsedSeq,
                            primary: primary,
                            enabled: editing?.enabled ?? true,
                          ),
                        );
                      },
                    ),
                  ],
                );
              },
            );
          },
        );
        },
      ),
    );
    if (!mounted || result == null) return;
    if (editIndex != null) {
      _items[editIndex] = result;
    } else {
      _items.add(result);
    }
    _commit();
  }

  static String _formatSequenceForEdit(String seq) {
    switch (seq) {
      case '\x1b':
        return 'ESC';
      case '\t':
        return 'TAB';
      case '\x03':
        return 'CTRL+C';
      case '\x0c':
        return 'CTRL+L';
      case '\x04':
        return 'CTRL+D';
      case '\x1a':
        return 'CTRL+Z';
      case '\x1b[A':
        return 'UP';
      case '\x1b[B':
        return 'DOWN';
      case '\x1b[C':
        return 'RIGHT';
      case '\x1b[D':
        return 'LEFT';
      default:
        return seq;
    }
  }

  static String _parseSequenceFromEdit(String raw) {
    switch (raw.trim().toUpperCase()) {
      case 'ESC':
        return '\x1b';
      case 'TAB':
        return '\t';
      case 'CTRL+C':
        return '\x03';
      case 'CTRL+L':
        return '\x0c';
      case 'CTRL+D':
        return '\x04';
      case 'CTRL+Z':
        return '\x1a';
      case 'UP':
        return '\x1b[A';
      case 'DOWN':
        return '\x1b[B';
      case 'RIGHT':
        return '\x1b[C';
      case 'LEFT':
        return '\x1b[D';
      default:
        return raw;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    return OxPageScaffold(
      title: '终端快捷键',
      trailing: OxButton(
        label: '重置默认',
        tone: OxButtonTone.ghost,
        size: OxButtonSize.compact,
        onPressed: () {
          _items = List<OxTerminalShortcutItem>.of(
            OxTerminalShortcutItem.defaults(),
          );
          _commit();
        },
      ),
      children: [
        OxCard(
          padding: EdgeInsets.all(sp.md),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '主栏默认显示 5 个高频键，点击展开后显示扩展键。点击箭头可调整顺序，点击分组标签可切换主栏/展开栏。',
                  style: t.typography.bodyMuted,
                ),
              ),
              SizedBox(width: sp.sm),
              OxButton(
                label: '+ 添加',
                tone: OxButtonTone.primary,
                size: OxButtonSize.compact,
                onPressed: () => _openEditorSheet(),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < _items.length; i++) ...[
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: sp.md,
                    vertical: sp.sm,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _openEditorSheet(editIndex: i),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    _items[i].label,
                                    style: t.typography.body.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  SizedBox(width: sp.xs),
                                  GestureDetector(
                                    onTap: () => _togglePrimary(i),
                                    child: OxBadge(
                                      label: _items[i].primary ? '主栏' : '展开栏',
                                      tone: _items[i].primary
                                          ? OxBadgeTone.accent
                                          : OxBadgeTone.neutral,
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 2),
                              Text(
                                _formatSequenceForEdit(_items[i].sequence),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.typography.mono.copyWith(
                                  fontSize: t.typography.sp(11, max: 14),
                                  color: c.contentSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      OxIconButton(
                        icon: Icons.keyboard_arrow_up_rounded,
                        semanticLabel: '上移 ${_items[i].label}',
                        onPressed: i > 0 ? () => _move(i, -1) : null,
                      ),
                      OxIconButton(
                        icon: Icons.keyboard_arrow_down_rounded,
                        semanticLabel: '下移 ${_items[i].label}',
                        onPressed:
                            i < _items.length - 1 ? () => _move(i, 1) : null,
                      ),
                      OxSwitch(
                        value: _items[i].enabled,
                        semanticLabel: '启用 ${_items[i].label}',
                        onChanged: (v) => _toggleEnabled(i, v),
                      ),
                      if (_items[i].id.startsWith('custom_'))
                        OxIconButton(
                          icon: Icons.delete_outline_rounded,
                          semanticLabel: '删除 ${_items[i].label}',
                          onPressed: () => _remove(i),
                        ),
                    ],
                  ),
                ),
                if (i < _items.length - 1)
                  Divider(height: 1, color: c.borderSubtle),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
