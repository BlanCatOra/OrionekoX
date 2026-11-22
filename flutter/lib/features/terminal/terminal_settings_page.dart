import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_palette.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/shortcuts_page.dart';
import 'package:orionekox/features/terminal/file_transfer_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:ox_motion/ox_motion.dart';

class TerminalSettingsPage extends StatefulWidget {
  const TerminalSettingsPage({super.key, this.providers, this.controller});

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
                valueLabel: '${fontSize.round()}sp',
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
                    value: scrollback.clamp(1000, 20000),
                    min: 1000,
                    max: 20000,
                    step: 1000,
                    formatValue: (v) => '${v ~/ 1000}K 行',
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
                    minValueWidth: 64,
                    semanticLabel: '终端滚动缓冲区行数',
                    onChanged: _setScrollback,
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
              OxListTile(
                leading: Icon(
                  Icons.history_rounded,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '终端历史',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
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
                title: '键盘快捷键',
                showChevron: true,
                showDivider: false,
                onTap: () => Navigator.of(context).push(
                  OxPageRoute<void>(
                    builder: (_) => const ShortcutsPage(),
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
