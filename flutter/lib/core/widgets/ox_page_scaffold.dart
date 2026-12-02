import 'dart:async' show unawaited;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_icons.dart';
import 'package:orionekox/core/widgets/ox_keyboard_geometry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_toolbar_surface.dart';
import 'package:orionekox/core/widgets/ox_unsaved_guard.dart';
import 'package:orionekox/core/widgets/ox_v4_effects.dart';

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
///
/// 始终保证 ≥44×44dp 触控热区，并在按压时提供物理弹簧反馈与轻触震动。
class OxTopBarBackAction extends StatefulWidget {
  const OxTopBarBackAction({
    super.key,
    this.onBack,
    this.color,
    this.rightSpacing = 4.0,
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
    return OxTopBarBackAction(onBack: onBack, color: color, rightSpacing: 0.0);
  }

  @override
  State<OxTopBarBackAction> createState() => _OxTopBarBackActionState();
}

class _OxTopBarBackActionState extends State<OxTopBarBackAction>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _pressDown(OxMotionConfig motion) {
    setState(() => _pressed = true);
    if (!motion.physicsEnabled) {
      _scaleCtrl.value = 1.0;
      return;
    }
    _scaleCtrl.animateTo(
      0.90,
      duration: motion.microDuration,
      curve: OxMotionSpec.microCurve,
    );
  }

  void _release(OxMotionConfig motion) {
    if (_pressed) {
      setState(() => _pressed = false);
    }
    if (!motion.physicsEnabled) {
      _scaleCtrl.value = 1.0;
      return;
    }
    _scaleCtrl.animateWith(
      SpringSimulation(OxMotionSpec.tactileSpring, _scaleCtrl.value, 1.0, 0.45),
    );
  }

  void _handleTap(BuildContext context, OxMotionConfig motion) {
    OxHaptics.trigger(OxHapticKind.tap, enabled: motion.hapticsEnabled);
    if (widget.onBack != null) {
      widget.onBack!();
    } else {
      unawaited(OxTopBarBackAction.popContext(context));
    }
  }

  @override
  Widget build(BuildContext context) {
    final canPop =
        widget.onBack != null || OxTopBarBackAction.canPopContext(context);
    if (!canPop) return const SizedBox.shrink();
    final t = OxThemeScope.of(context);
    final c = widget.color ?? t.colors.contentPrimary;
    final motion = OxMotionScope.of(context);
    final isDark = t.brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.only(right: widget.rightSpacing),
      child: Semantics(
        button: true,
        label: '返回',
        onTap: () => _handleTap(context, motion),
        child: ExcludeSemantics(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: t.radius.controlBorderRadius,
              splashColor: c.withValues(alpha: isDark ? 0.10 : 0.06),
              highlightColor: c.withValues(alpha: isDark ? 0.08 : 0.04),
              onTapDown: (_) => _pressDown(motion),
              onTapUp: (_) => _release(motion),
              onTapCancel: () => _release(motion),
              onTap: () => _handleTap(context, motion),
              child: SizedBox(
                width: 44.0,
                height: 44.0,
                child: Center(
                  child: AnimatedBuilder(
                    animation: _scaleCtrl,
                    builder: (context, child) {
                      final s = motion.physicsEnabled
                          ? _scaleCtrl.value.clamp(0.84, 1.08)
                          : 1.0;
                      if ((s - 1.0).abs() < 0.0005) return child!;
                      return Transform.scale(scale: s, child: child);
                    },
                    child: AnimatedContainer(
                      duration: motion.microDuration,
                      curve: OxMotionSpec.microCurve,
                      width: 36.0,
                      height: 36.0,
                      decoration: BoxDecoration(
                        color: _pressed
                            ? c.withValues(alpha: isDark ? 0.12 : 0.07)
                            : const Color(0x00000000),
                        borderRadius: t.radius.controlBorderRadius,
                      ),
                      child: Center(
                        child: OxIcon(OxIconGlyph.back, size: 20, color: c),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 统一二级页面脚手架：语义令牌顶栏、滚动感知分割线、返回守卫衔接与标准下拉刷新支持。
class OxPageScaffold extends StatefulWidget {
  const OxPageScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.showSubtitle = false,
    this.toolbarContent,
    this.trailing,
    this.bottom,
    this.showBack = true,
    this.onBack,
    this.onRefresh,
    this.scrollController,
    this.contentTransition,
    this.children = const [],
    this.listDelegate,
    this.slivers,
  });

  final String title;
  final String? subtitle;
  final bool showSubtitle;
  final Widget? toolbarContent;
  final Widget? trailing;
  final Widget? bottom;
  final bool showBack;
  final VoidCallback? onBack;
  final Future<void> Function()? onRefresh;
  final ScrollController? scrollController;
  final List<Widget> children;
  final Animation<double>? contentTransition;

  /// 旧页让出正文后，新页内容开始显现。搜索顶栏单独过渡。
  static const contentFadeHandoff = 0.4;

  /// 长列表按可见范围构建行，沿用同一顶栏、内边距与下拉刷新。
  final SliverChildDelegate? listDelegate;
  final List<Widget>? slivers;

  @override
  State<OxPageScaffold> createState() => _OxPageScaffoldState();
}

class _OxPageScaffoldState extends State<OxPageScaffold> {
  final ValueNotifier<bool> _scrolled = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _scrolled.dispose();
    super.dispose();
  }

  bool _handleScroll(Notification notification) {
    final metrics = switch (notification) {
      ScrollNotification(depth: 0, :final metrics) => metrics,
      ScrollMetricsNotification(depth: 0, :final metrics) => metrics,
      _ => null,
    };
    if (metrics?.axis == Axis.vertical) {
      _scrolled.value = metrics!.extentBefore > 2;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final isTerminal = t.id == 'terminal_mono';

    final padding = EdgeInsets.all(sp.pageHorizontal);
    final keyboard = OxKeyboardGeometry.of(context);
    final safeBottom = keyboard.isKeyboardVisible ? 0.0 : keyboard.safeBottom;
    final bottom = widget.bottom == null ? sp.xl + safeBottom : sp.sm;
    final physics = widget.onRefresh == null
        ? null
        : const AlwaysScrollableScrollPhysics();
    final delegate = widget.listDelegate;
    final slivers = widget.slivers;
    assert((delegate == null && slivers == null) || widget.children.isEmpty);
    assert(delegate == null || slivers == null);
    final contents = slivers == null
        ? SliverList(
            delegate: delegate ?? SliverChildListDelegate(widget.children),
          )
        : SliverMainAxisGroup(slivers: slivers);
    final transition = widget.contentTransition;
    final toolbar = _buildTopBar(context, t);
    final scrollView = CustomScrollView(
      controller: widget.scrollController,
      physics: physics,
      slivers: [
        PinnedHeaderSliver(
          child: transition == null
              ? toolbar
              : FadeTransition(opacity: transition, child: toolbar),
        ),
        SliverPadding(
          padding: padding.copyWith(bottom: padding.bottom + bottom),
          sliver: transition == null
              ? contents
              : SliverFadeTransition(
                  opacity: transition.drive(
                    CurveTween(
                      curve: const Interval(OxPageScaffold.contentFadeHandoff, 1),
                    ),
                  ),
                  sliver: contents,
                ),
        ),
      ],
    );

    final Widget scrollBody = NotificationListener<Notification>(
      onNotification: _handleScroll,
      child: widget.onRefresh == null
          ? scrollView
          : RefreshIndicator(
              edgeOffset: 54 + MediaQuery.paddingOf(context).top,
              color: t.colors.brandPrimary,
              backgroundColor: t.colors.surfaceElevated,
              onRefresh: widget.onRefresh!,
              child: scrollView,
            ),
    );

    final hasGlobalWallpaper = OxGlobalWallpaperScope.isActive(context);

    return SizedBox.expand(
      child: DecoratedBox(
        decoration: hasGlobalWallpaper
            ? const BoxDecoration(color: Color(0x00000000))
            : BoxDecoration(color: t.colors.canvas, gradient: t.canvasGradient),
        child: Scaffold(
          backgroundColor: const Color(0x00000000),
          resizeToAvoidBottomInset: true,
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
                    Expanded(
                      child: Stack(
                        children: <Widget>[
                          RepaintBoundary(child: scrollBody),
                          if (widget.bottom == null)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: safeBottom + 6,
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
                    if (widget.bottom case final bar?)
                      Padding(
                        padding: EdgeInsets.only(bottom: safeBottom),
                        child: bar,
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
    final canPop =
        widget.showBack && (navCanPop || (shellPop != null && shellPop.canPop));
    final hasBack = canPop || widget.onBack != null;
    final topPad = MediaQuery.paddingOf(context).top;
    final titleSize = t.typography.topBarTitle.fontSize ?? 18.0;
    final largeText =
        MediaQuery.textScalerOf(context).scale(titleSize) > titleSize * 1.2;

    // 存在返回按钮时左侧收紧 8dp，使 44dp 触控热区内的图标左边缘与正文 20dp 基准线光学对齐。
    final double leftPad = hasBack
        ? (sp.pageHorizontal - 8.0).clamp(8.0, sp.pageHorizontal)
        : sp.pageHorizontal;

    final Widget row = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        if (hasBack)
          OxTopBarBackAction(
            onBack: widget.onBack,
            color: c.contentOnCanvas,
            rightSpacing: 2.0,
          ),
        Expanded(
          child: widget.toolbarContent != null
              ? Semantics(label: widget.title, child: widget.toolbarContent)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.title,
                      style: t.typography.topBarTitle.copyWith(
                        color: c.contentOnCanvas,
                      ),
                      maxLines: largeText ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (widget.showSubtitle &&
                        widget.subtitle != null &&
                        widget.subtitle!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle!,
                        style: t.typography.topBarSubtitle.copyWith(
                          color: c.canvasInk ?? c.contentSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
        ),
        if (widget.trailing != null) ...<Widget>[
          SizedBox(width: sp.sm),
          widget.trailing!,
        ],
      ],
    );

    return RepaintBoundary(
      child: ValueListenableBuilder<bool>(
        valueListenable: _scrolled,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: 54 + topPad),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              leftPad,
              topPad + 5,
              sp.pageHorizontal,
              5,
            ),
            child: row,
          ),
        ),
        builder: (context, isScrolled, child) {
          return OxToolbarSurface(scrolledUnder: isScrolled, child: child!);
        },
      ),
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
