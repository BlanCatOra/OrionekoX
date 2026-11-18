import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_chamfer.dart';
import 'package:orionekox/core/widgets/ox_icons.dart';
import 'package:orionekox/core/widgets/ox_keyboard_geometry.dart';
import 'package:ox_glass/ox_glass.dart';

/// 供 OxShell 向下传递二级路由返回回调，使 OxPageScaffold 在壳内也能显示返回箭头。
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

    // 将渐变置于最外层并铺满整屏，Scaffold 与内部首层容器保持透明，消除顶部 60px 纯黑空白带。
    return SizedBox.expand(
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: t.resolvedCanvasGradient),
        child: Scaffold(
          backgroundColor: const Color(0x00000000),
          extendBody: true,
          extendBodyBehindAppBar: true,
          body: Container(
            color: const Color(0x00000000),
            child: Stack(
              children: [
                if (isTerminal)
                  const Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(painter: _ScanlinePainter()),
                    ),
                  ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTopBar(context, t),
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(
                          sp.pageHorizontal,
                          sp.sm,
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
    final shellPop = OxShellPopScope.maybeOf(context);
    final navCanPop = Navigator.of(context).canPop();
    final canPop = showBack &&
        (navCanPop || (shellPop != null && shellPop.canPop));
    final topPad = MediaQuery.paddingOf(context).top;

    final inner = Padding(
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        topPad + sp.sm,
        sp.pageHorizontal,
        sp.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (canPop || onBack != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onBack ??
                  () {
                    if (navCanPop) {
                      Navigator.of(context).maybePop();
                    } else if (shellPop != null && shellPop.canPop) {
                      shellPop.onPop();
                    }
                  },
              child: Padding(
                padding: EdgeInsets.only(right: sp.sm, top: sp.xs, bottom: sp.xs),
                child: OxIcon(
                  OxIconGlyph.back,
                  size: 20,
                  color: c.inkPrimary,
                ),
              ),
            ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    OxDiamondAccent(size: 8, color: c.accent),
                    SizedBox(width: sp.xs + 2),
                    Expanded(
                      child: Text(
                        title,
                        style: t.typography.resolvedPageTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (subtitle != null) ...[
                  SizedBox(height: sp.xxs),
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

    if (t.glass.blurSigma > 0) {
      return OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: BorderRadius.zero,
        tintColor: c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: c.border,
        borderWidth: 0.5,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.staticBlur,
        padding: EdgeInsets.zero,
        child: inner,
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: c.surfaceSubtle,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: inner,
    );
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
