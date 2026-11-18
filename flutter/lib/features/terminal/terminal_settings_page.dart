import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';

/// 终端设置。
///
/// 字号、光标样式与滚动缓冲区写入全局状态并持久化，同时同步到当前
/// 终端控制器，使改动立即作用于会话。未传 providers 时保留本地演示行为。
///
/// 光标样式只有 block / bar 两种：`OxTerminalCursorStyle` 枚举即此二者，
/// 不提供界面上的第三种。
class TerminalSettingsPage extends StatefulWidget {
  const TerminalSettingsPage({super.key, this.providers, this.controller});

  /// 共享状态；传入后读写真实设置。
  final OxAppProviders? providers;

  /// 终端控制器；传入后设置立即同步到会话。
  final OxTerminalController? controller;

  @override
  State<TerminalSettingsPage> createState() => _TerminalSettingsPageState();
}

class _TerminalSettingsPageState extends State<TerminalSettingsPage> {
  /// 本地演示值；有 providers 时以全局状态为准。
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

  /// 把当前设置同步到控制器。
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
    final fontSize = _fontSizeValue;
    final cursor = _cursorValue;
    final scrollback = _scrollbackValue;

    return OxPageScaffold(
      title: '终端设置',
      subtitle: 'JetBrains Mono · ${fontSize.round()}sp',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('字号：${fontSize.round()}sp', style: t.typography.label),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: t.colors.accent,
                  thumbColor: t.colors.accent,
                  inactiveTrackColor: t.colors.border,
                ),
                child: Slider(
                  value: fontSize.clamp(10.0, 22.0),
                  min: 10,
                  max: 22,
                  divisions: 24,
                  onChanged: _setFontSize,
                ),
              ),
              Wrap(
                spacing: t.spacing.sm,
                children: <String>['block', 'bar'].map((c) {
                  return OxButton(
                    label: '光标: ${c == 'block' ? '方块' : '竖线'}',
                    tone: cursor == c
                        ? OxButtonTone.primary
                        : OxButtonTone.secondary,
                    onPressed: () => _setCursor(c),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        SizedBox(height: t.spacing.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: OxListTile(
            title: '滚动缓冲区',
            subtitle: '$scrollback 行',
            trailing: OxButton(
              label: scrollback == 5000 ? '扩至 10000' : '恢复 5000',
              tone: OxButtonTone.ghost,
              onPressed: () =>
                  _setScrollback(scrollback == 5000 ? 10000 : 5000),
            ),
          ),
        ),
      ],
    );
  }
}
