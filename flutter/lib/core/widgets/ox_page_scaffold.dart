import 'dart:async' show unawaited;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_icons.dart';
import 'package:orionekox/core/widgets/ox_keyboard_geometry.dart';
import 'package:orionekox/core/widgets/ox_unsaved_guard.dart';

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

/// 统一二级页面顶栏返回控件，自动兼容 [Navigator]、[OxShellPopScope] 与 [OxPopGuardScope]。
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

  static Future<void> popContext(BuildContext context) async {
    final nav = Navigator.maybeOf(context);
    if (nav != null && nav.canPop()) {
      await nav.maybePop();
      return;
    }
    final guard = OxPopGuardScope.maybeOf(context);
    if (guard != null && guard.hasGuards) {
      final allowed = await guard.confirmCanPop();
      if (!allowed || !context.mounted) return;
    }
    final shellPop = OxShellPopScope.maybeOf(context);
    if (shellPop != null && shellPop.canPop) {
      shellPop.onPop();
    }
  }

  /// 供 [SliverAppBar.leading] 使用的可空返回按钮。
  static Widget? maybeLeading(
    BuildContext context, {
    Color? color,
    VoidCallback? onBack,
  }) {
    if (onBack == null && !canPopContext(context)) return null;
    final c = color ?? OxThemeScope.of(context).colors.contentPrimary;
    return Semantics(
      button: true,
      label: '返回',
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onBack ?? () => unawaited(popContext(context)),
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
    final c = color ?? OxThemeScope.of(context).colors.contentPrimary;

    return Padding(
      padding: EdgeInsets.only(right: rightSpacing),
      child: Semantics(
        button: true,
        label: '返回',
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onBack ?? () => unawaited(popContext(context)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 32, minHeight: 44),
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1.0,
              child: OxIcon(OxIconGlyph.back, size: 20, color: c),
            ),
          ),
        ),
      ),
    );
  }
}

/// 统一二级页面脚手架：语义令牌顶栏、返回守卫衔接与标准下拉刷新支持。
class OxPageScaffold extends StatelessWidget {
  const OxPageScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.showBack = true,
    this.onBack,
    this.onRefresh,
    required this.children,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool showBack;
  final VoidCallback? onBack;
  final Future<void> Function()? onRefresh;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final isTerminal = t.id == 'terminal_mono';

    final listView = ListView(
      physics: onRefresh != null ? const AlwaysScrollableScrollPhysics() : null,
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        sp.pageHorizontal,
        sp.pageHorizontal,
        sp.pageHorizontal,
      ),
      children: <Widget>[
        ...children,
        SizedBox(
          height: OxKeyboardGeometry.of(context).scrollBottomPadding(sp.xl),
        ),
      ],
    );

    final Widget scrollBody = onRefresh == null
        ? listView
        : RefreshIndicator(
            color: t.colors.brandPrimary,
            backgroundColor: t.colors.surfaceElevated,
            onRefresh: onRefresh!,
            child: listView,
          );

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
              children: <Widget>[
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
                  children: <Widget>[
                    _buildTopBar(context, t),
                    Expanded(
                      child: Stack(
                        children: <Widget>[
                          RepaintBoundary(child: scrollBody),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: MediaQuery.paddingOf(context).bottom + 6,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: <Color>[
                                      t.colors.canvas.withValues(alpha: 0.0),
                                      t.colors.canvas,
                                    ],
                                  ),
                                ),
                              ),
                            ),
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

    final inner = Container(
      constraints: BoxConstraints(minHeight: 56 + topPad),
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        topPad + 8,
        sp.pageHorizontal,
        8,
      ),
      decoration: BoxDecoration(
        color: c.actionSurface,
        border: Border(
          bottom: BorderSide(
            color: c.borderDefault.withValues(alpha: 0.78),
            width: t.components.borderThin,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (canPop || onBack != null)
            OxTopBarBackAction(
              onBack: onBack,
              color: c.contentPrimary,
              rightSpacing: 4.0,
            ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: t.typography.topBarTitle.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: t.typography.topBarSubtitle.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: c.contentSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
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
