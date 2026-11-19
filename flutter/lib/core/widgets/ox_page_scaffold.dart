import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_icons.dart';
import 'package:orionekox/core/widgets/ox_keyboard_geometry.dart';

/// 供 OxShell 向下传递二级路由返回回调，使 OxPageScaffold 及自建顶栏页在壳内也能显示返回箭头。
class OxShellPopScope extends InheritedWidget {
  const OxShellPopScope({
    super.key,
    required this.canPop,
    required this.onPop,
    required super.child,
  });

  final bool canPop;
  final VoidCallback onPop;

  static OxShellPopScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<OxShellPopScope>();
  }

  @override
  bool updateShouldNotify(OxShellPopScope oldWidget) {
    return canPop != oldWidget.canPop;
  }
}

/// 统一二级页面顶栏返回控件，自动兼容 [Navigator] 与 [OxShellPopScope]。
class OxTopBarBackAction extends StatelessWidget {
  const OxTopBarBackAction({
    super.key,
    this.onBack,
    this.color,
    this.rightSpacing = 6.0,
  });

  final VoidCallback? onBack;
  final Color? color;
  final double rightSpacing;

  static bool canPopContext(BuildContext context) {
    final navCanPop = Navigator.maybeOf(context)?.canPop() ?? false;
    final shellPop = OxShellPopScope.maybeOf(context);
    return navCanPop || (shellPop != null && shellPop.canPop);
  }

  static void popContext(BuildContext context) {
    final nav = Navigator.maybeOf(context);
    if (nav != null && nav.canPop()) {
      nav.maybePop();
      return;
    }
    final shellPop = OxShellPopScope.maybeOf(context);
    if (shellPop != null && shellPop.canPop) {
      shellPop.onPop();
    }
  }

  /// 供 [SliverAppBar.leading] 使用的可空返回按钮。
  static Widget? maybeLeading(BuildContext context, {Color? color}) {
    if (!canPopContext(context)) return null;
    final c = color ?? OxThemeScope.of(context).colors.inkPrimary;
    return Semantics(
      button: true,
      label: '返回',
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => popContext(context),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: OxIcon(OxIconGlyph.back, size: 20, color: c),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canPop = onBack != null || canPopContext(context);
    if (!canPop) return const SizedBox.shrink();
    final c = color ?? OxThemeScope.of(context).colors.inkPrimary;

    return Padding(
      padding: EdgeInsets.only(right: rightSpacing),
      child: Semantics(
        button: true,
        label: '返回',
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onBack ?? () => popContext(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 38, minHeight: 44),
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1.0,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: OxIcon(OxIconGlyph.back, size: 20, color: c),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class OxPageScaffold extends StatelessWidget {
  const OxPageScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.showBack = true,
    this.onBack,
    required this.children,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool showBack;
  final VoidCallback? onBack;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final isTerminal = t.id == 'terminal_mono';

    return SizedBox.expand(
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: t.resolvedCanvasGradient),
        child: Scaffold(
          backgroundColor: const Color(0x00000000),
          resizeToAvoidBottomInset: false,
          extendBody: true,
          extendBodyBehindAppBar: true,
          body: Container(
            color: const Color(0x00000000),
            child: Stack(
              children: [
                if (isTerminal)
                  const Positioned.fill(
                    child: IgnorePointer(
                      child: RepaintBoundary(
                        child: CustomPaint(painter: _ScanlinePainter()),
                      ),
                    ),
                  ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTopBar(context, t),
                    Expanded(
                      child: RepaintBoundary(
                        child: ListView(
                          padding: EdgeInsets.fromLTRB(
                            sp.pageHorizontal,
                            sp.md,
                            sp.pageHorizontal,
                            sp.pageHorizontal,
                          ),
                          children: [
                            ...children,
                            SizedBox(
                              height: OxKeyboardGeometry.of(context)
                                  .scrollBottomPadding(sp.xl),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final isPaper = t.id == 'paper_ink';
    final shellPop = OxShellPopScope.maybeOf(context);
    final navCanPop = Navigator.of(context).canPop();
    final canPop = showBack &&
        (navCanPop || (shellPop != null && shellPop.canPop));
    final topPad = MediaQuery.paddingOf(context).top;

    final inner = Container(
      constraints: BoxConstraints(minHeight: 54 + topPad),
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        topPad + 6,
        sp.pageHorizontal,
        6,
      ),
      decoration: BoxDecoration(
        color: isPaper ? const Color(0xEBFAF8F2) : c.surface,
        border: Border(
          bottom: BorderSide(color: c.border.withValues(alpha: 0.78)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (canPop || onBack != null)
            OxTopBarBackAction(
              onBack: onBack,
              color: c.inkPrimary,
              rightSpacing: sp.xs,
            ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: t.typography.topBarTitle.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    subtitle!,
                    style: t.typography.topBarSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            SizedBox(width: sp.sm),
            trailing!,
          ],
        ],
      ),
    );

    return RepaintBoundary(child: inner);
  }
}

class _ScanlinePainter extends CustomPainter {
  const _ScanlinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x0AFFFFFF)
      ..strokeWidth = 1.0;
    for (double y = 0; y < size.height; y += 4.0) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(_ScanlinePainter oldDelegate) => false;
}
