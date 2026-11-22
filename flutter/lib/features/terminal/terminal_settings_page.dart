import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_palette.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';
import 'package:orionekox/features/terminal/file_transfer_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:ox_motion/ox_motion.dart';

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

    final c = t.colors;
    return OxPageScaffold(
      title: '终端设置',
      subtitle: 'JetBrains Mono · ${fontSize.round()}sp',
      children: [
        OxCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 实时等宽终端与光标预览窗（双色 1px 倒角光学外框）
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
                              'LOCAL PTY · PREVIEW',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.mono.copyWith(
                                fontSize: 11.0,
                                letterSpacing: 1.0,
                                color: const Color(0xFFB5B0A6),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${fontSize.round()}sp · ${cursor == 'bar' ? 'BAR' : 'BLOCK'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.mono.copyWith(
                              fontSize: 11.0,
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
                              r'$ ox status --local',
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
                      const SizedBox(height: 3),
                      Text(
                        'workspace: ~/orionekox · ready (0 warnings)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.mono.copyWith(
                          fontSize: (fontSize - 1.5).clamp(10.0, 16.0),
                          height: 1.35,
                          color: OxPalette.ptyInkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              OxParameterSlider(
                label: '终端字号',
                description: '调整等宽终端文本尺寸，调小可显示更多列数',
                value: fontSize.clamp(10.0, 22.0),
                min: 10,
                max: 22,
                divisions: 24,
                defaultValue: 13.0,
                valueLabel: '${fontSize.round()}sp',
                lowHint: '10sp 紧凑',
                highHint: '22sp 宽松',
                onChanged: _setFontSize,
              ),
              const SizedBox(height: 8),
              Divider(height: 1, color: c.borderSubtle),
              const SizedBox(height: 12),
              Text(
                '光标样式',
                style: t.typography.label.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: c.contentPrimary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '切换终端画布的插入符外观形态',
                style: t.typography.bodyMuted.copyWith(fontSize: 12.5),
              ),
              const SizedBox(height: 8),
              OxSegmentedControl<String>(
                items: const <OxSegmentItem<String>>[
                  OxSegmentItem(value: 'block', label: '光标: 方块'),
                  OxSegmentItem(value: 'bar', label: '光标: 竖线'),
                ],
                selectedValue: cursor,
                onChanged: _setCursor,
              ),
            ],
          ),
        ),
        SizedBox(height: t.spacing.md),
        Text(
          '缓冲区设置',
          style: t.typography.label.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: c.contentSecondary,
            letterSpacing: 0.35,
          ),
        ),
        const SizedBox(height: 8),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              OxListTile(
                leading: Icon(
                  Icons.format_list_numbered_rounded,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '滚动缓冲区',
                subtitle: '$scrollback 行历史输出保留',
                showDivider: true,
                trailing: OxButton(
                  label: scrollback == 5000 ? '扩至 10000' : '恢复 5000',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () =>
                      _setScrollback(scrollback == 5000 ? 10000 : 5000),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '精细步进（每次 ±1000 行）',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.bodyMuted.copyWith(fontSize: 12.2),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OxSpringStepper(
                      value: scrollback.clamp(1000, 20000),
                      min: 1000,
                      max: 20000,
                      step: 1000,
                      formatValue: (v) => v % 1000 == 0
                          ? '${v ~/ 1000}K'
                          : '${(v / 1000).toStringAsFixed(1)}K',
                      surfaceColor: c.surfaceSubtle,
                      buttonColor: c.surface,
                      borderColor: c.borderDefault,
                      foregroundColor: c.contentPrimary,
                      accentColor: c.brandPrimary,
                      disabledColor: c.contentSecondary.withValues(alpha: 0.35),
                      valueStyle: t.typography.mono.copyWith(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w600,
                      ),
                      minValueWidth: 58,
                      semanticLabel: '终端滚动缓冲区行数',
                      onChanged: _setScrollback,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: t.spacing.md),
        Text(
          '会话与运行环境',
          style: t.typography.label.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: c.contentSecondary,
            letterSpacing: 0.35,
          ),
        ),
        const SizedBox(height: 8),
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
                title: '终端会话历史',
                subtitle: '查看最近命令记录与退出码',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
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
                subtitle: '在工作区与终端沙箱间拷贝文件',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        FileTransferPage(providers: widget.providers),
                  ),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.inventory_2_outlined,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '本地容器管理',
                subtitle: '管理隔离 Shell 运行时与环境变量',
                showChevron: true,
                showDivider: false,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ContainerManagePage(providers: widget.providers),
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
