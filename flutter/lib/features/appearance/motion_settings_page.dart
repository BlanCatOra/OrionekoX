import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

enum _PhysicsDemoMode { magnetic, velocity, parallax, collision }

class MotionSettingsPage extends StatefulWidget {
  const MotionSettingsPage({super.key, this.providers});

  /// 全局状态容器；传入后动效配置写回真实状态。
  final OxAppProviders? providers;

  @override
  State<MotionSettingsPage> createState() => _MotionSettingsPageState();
}

class _MotionSettingsPageState extends State<MotionSettingsPage> {
  /// 本地演示配置：仅在没有 providers 时使用。
  OxMotionConfig _demo = const OxMotionConfig();
  _PhysicsDemoMode _demoMode = _PhysicsDemoMode.magnetic;
  int? _snappedAnchor = 1;
  int _collisionKeySeed = 0;

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 当前动效配置：有 providers 时读真实状态。
  OxMotionConfig get _config => widget.providers?.motion ?? _demo;

  bool get _enabled => _config.enabled;
  bool get _reduceMotion => _config.reduceMotion;
  double get _durationScale => _config.durationScale;

  static const List<double> _speedDetents = <double>[0.5, 0.8, 1.0, 1.5, 2.0];
  static const List<String> _speedDetentLabels = <String>[
    '0.5x',
    '0.8x',
    '1.0x',
    '1.5x',
    '2.0x',
  ];

  int _nearestDetentIndex(double scale) {
    var bestIdx = 2;
    var bestDiff = double.infinity;
    for (var i = 0; i < _speedDetents.length; i++) {
      final d = (_speedDetents[i] - scale).abs();
      if (d < bestDiff) {
        bestDiff = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  /// 写入新配置：有 providers 时写回全局状态。
  void _apply(OxMotionConfig next) {
    final providers = widget.providers;
    if (providers != null) {
      if (!providers.updateMotion(next)) OxToast.show(context, '动效设置保存失败');
      return;
    }
    setState(() => _demo = next);
  }

  String _modeLabel(_PhysicsDemoMode mode) {
    return switch (mode) {
      _PhysicsDemoMode.magnetic => '磁吸',
      _PhysicsDemoMode.velocity => '形变',
      _PhysicsDemoMode.parallax => '视差',
      _PhysicsDemoMode.collision => '碰撞',
    };
  }

  String _modeHint(_PhysicsDemoMode mode) {
    return switch (mode) {
      _PhysicsDemoMode.magnetic => '拖动圆点，靠近锚点时自动吸附',
      _PhysicsDemoMode.velocity => '快速拖动卡片，松手后回弹',
      _PhysicsDemoMode.parallax => '拖动卡片，观察三层景深',
      _PhysicsDemoMode.collision => '拖动气泡，碰一碰其他标签',
    };
  }

  @override
  Widget build(BuildContext context) {
    return OxMotionScope(
      config: _config,
      child: Builder(builder: _buildPage),
    );
  }

  Widget _buildPage(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final motion = OxMotionScope.of(context);
    final fromSystem = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = motion.pageTransitionDuration.inMilliseconds;
    final status = !motion.enabled
        ? '已关闭'
        : fromSystem
        ? '系统已减弱动态'
        : motion.reduceMotion
        ? '已减弱动态'
        : '标准';

    return OxPageScaffold(
      title: '动效设置',
      children: [
        _buildSectionHeader(t, '界面动效', trailingText: status),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.layers_outlined,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '界面过渡动画',
                toggled: _enabled,
                onTap: () => _apply(_config.copyWith(enabled: !_enabled)),
                trailing: OxSwitch(
                  value: _enabled,
                  onChanged: (v) => _apply(_config.copyWith(enabled: v)),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.accessibility_new_rounded,
                  size: 20,
                  color: c.contentSecondary,
                ),
                title: '减弱动态效果',
                toggled: _reduceMotion,
                onTap: () =>
                    _apply(_config.copyWith(reduceMotion: !_reduceMotion)),
                showDivider: false,
                trailing: OxSwitch(
                  value: _reduceMotion,
                  onChanged: (v) => _apply(_config.copyWith(reduceMotion: v)),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        _buildSectionHeader(
          t,
          '页面转场',
          trailingText: duration == 0
              ? '直接切换'
              : fromSystem
              ? '跟随系统'
              : motion.reduceMotion
              ? '淡入 $duration ms'
              : '标准 $duration ms',
        ),
        SizedBox(height: sp.xs),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxParameterSlider(
                label: '标准时长倍率',
                value: _durationScale,
                min: 0.5,
                max: 2.0,
                divisions: 6,
                defaultValue: 1.0,
                formatValue: (v) => '${v.toStringAsFixed(1)}x',
                lowHint: '0.5x 干脆',
                highHint: '2.0x 舒缓',
                onChanged: (v) => _apply(_config.copyWith(durationScale: v)),
              ),
              SizedBox(height: sp.xs),
              Divider(height: 1, color: c.borderSubtle),
              SizedBox(height: sp.sm),
              Text(
                '常用倍率',
                style: t.typography.label.copyWith(
                  fontSize: t.typography.sp(12.0, max: 16.6),
                  fontWeight: FontWeight.w600,
                  color: c.contentSecondary,
                ),
              ),
              const SizedBox(height: 4),
              OxTactileDetentBar(
                steps: _speedDetentLabels,
                selectedIndex: _nearestDetentIndex(_durationScale),
                activeColor: c.brandPrimary,
                trackColor: c.surfaceMuted,
                tickColor: c.contentSecondary.withValues(alpha: 0.65),
                thumbColor: c.brandPrimary,
                semanticLabel: '常用动效倍率棘轮',
                onChanged: (idx) =>
                    _apply(_config.copyWith(durationScale: _speedDetents[idx])),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        _buildSectionHeader(
          t,
          '物理触感实验室',
          trailingText: motion.physicsEnabled ? '弹簧模拟已启用' : '弹簧已关闭',
        ),
        SizedBox(height: sp.xs),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxSegmentedControl<_PhysicsDemoMode>(
                items: _PhysicsDemoMode.values
                    .map(
                      (m) => OxSegmentItem<_PhysicsDemoMode>(
                        value: m,
                        label: _modeLabel(m),
                      ),
                    )
                    .toList(),
                selectedValue: _demoMode,
                onChanged: (m) => setState(() => _demoMode = m),
              ),
              SizedBox(height: sp.sm),
              _buildDemoStage(t, motion.physicsEnabled),
              SizedBox(height: sp.sm),
              if (motion.physicsEnabled ||
                  _demoMode == _PhysicsDemoMode.collision)
                Row(
                  children: [
                    if (motion.physicsEnabled)
                      Icon(
                        Icons.touch_app_outlined,
                        size: 14,
                        color: c.contentSecondary,
                      ),
                    const SizedBox(width: 6),
                    if (motion.physicsEnabled)
                      Expanded(
                        child: Text(
                          _modeHint(_demoMode),
                          style: t.typography.bodyMuted.copyWith(
                            fontSize: t.typography.sp(12.0, max: 16.6),
                          ),
                        ),
                      ),
                    if (_demoMode == _PhysicsDemoMode.collision) ...[
                      const SizedBox(width: 8),
                      OxButton(
                        label: '复位',
                        tone: OxButtonTone.ghost,
                        size: OxButtonSize.compact,
                        onPressed: () => setState(() => _collisionKeySeed += 1),
                      ),
                    ],
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSectionHeader(
    OxThemeTokens t,
    String title, {
    String? trailingText,
  }) {
    final c = t.colors;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: t.spacing.sm,
      runSpacing: t.spacing.xs,
      children: [
        Text(
          title,
          style: t.typography.label.copyWith(
            fontSize: t.typography.sp(13.0, max: 17.9),
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
            color: c.contentPrimary.withValues(
              alpha: t.brightness == Brightness.dark ? 0.86 : 0.82,
            ),
          ),
        ),
        if (trailingText != null)
          Text(
            trailingText,
            style: t.typography.mono.copyWith(
              fontSize: t.typography.sp(11.5, max: 15.9),
              fontWeight: FontWeight.w600,
              color: c.contentSecondary,
            ),
          ),
      ],
    );
  }

  Widget _buildDemoStage(OxThemeTokens t, bool live) {
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final stageBg = isDark
        ? c.surfaceMuted.withValues(alpha: 0.72)
        : Color.lerp(c.canvas, c.surfaceMuted, 0.55)!;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: stageBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: c.borderDefault.withValues(alpha: isDark ? 0.45 : 0.75),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: switch (_demoMode) {
          _PhysicsDemoMode.magnetic => _buildMagneticStage(t),
          _PhysicsDemoMode.velocity => _buildVelocityStage(t, live),
          _PhysicsDemoMode.parallax => _buildParallaxStage(t, live),
          _PhysicsDemoMode.collision => _buildCollisionStage(t),
        },
      ),
    );
  }

  Widget _buildMagneticStage(OxThemeTokens t) {
    final c = t.colors;
    const labels = <String>['左锚点', '中心', '右锚点'];
    final snappedText = _snappedAnchor == null
        ? '自由拖曳'
        : '已吸附 · ${labels[_snappedAnchor!]}';

    return SizedBox(
      height: 148,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final halfSpan = math.max(56.0, (constraints.maxWidth - 116) / 2);
          final anchors = <Offset>[
            Offset(-halfSpan, 0),
            Offset.zero,
            Offset(halfSpan, 0),
          ];
          final bounds = Rect.fromLTRB(-halfSpan - 12, -34, halfSpan + 12, 34);

          return Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                top: 10,
                left: 12,
                right: 12,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      flex: 3,
                      child: Text(
                        'MAGNETIC SNAP · R=48dp',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.mono.copyWith(
                          fontSize: t.typography.sp(10.5, max: 14.5),
                          color: c.inkMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 2,
                      child: Text(
                        snappedText,
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.mono.copyWith(
                          fontSize: t.typography.sp(11.0, max: 15.2),
                          fontWeight: FontWeight.w600,
                          color: _snappedAnchor != null
                              ? c.accent
                              : c.contentSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              for (var i = 0; i < anchors.length; i++)
                Transform.translate(
                  offset: anchors[i],
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 96,
                        height: 96,
                        child: CustomPaint(
                          painter: _DashedSnapRadiusPainter(
                            color: _snappedAnchor == i
                                ? c.accent.withValues(alpha: 0.42)
                                : c.borderStrong.withValues(alpha: 0.24),
                            strokeWidth: _snappedAnchor == i ? 1.2 : 0.9,
                          ),
                        ),
                      ),
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _snappedAnchor == i
                              ? c.accent.withValues(alpha: 0.10)
                              : null,
                          border: Border.all(
                            color: _snappedAnchor == i
                                ? c.accent.withValues(alpha: 0.72)
                                : c.borderStrong.withValues(alpha: 0.56),
                            width: _snappedAnchor == i ? 1.7 : 1.0,
                          ),
                        ),
                        child: Center(
                          child: Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _snappedAnchor == i
                                  ? c.accent
                                  : c.contentSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              OxMagneticSnap(
                anchors: anchors,
                snapRadius: 48,
                bounds: bounds,
                onSnapped: (idx) {
                  if (mounted && _snappedAnchor != idx) {
                    setState(() => _snappedAnchor = idx);
                  }
                },
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.accent,
                    border: Border.all(
                      color: c.accentOn.withValues(alpha: 0.42),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: c.accent.withValues(alpha: 0.28),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.drag_handle_rounded,
                    size: 20,
                    color: c.accentOn,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildVelocityStage(OxThemeTokens t, bool live) {
    final c = t.colors;
    return SizedBox(
      height: 148,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 10,
            left: 12,
            right: 12,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'VELOCITY DEFORM · MAX 20%',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.mono.copyWith(
                      fontSize: t.typography.sp(10.5, max: 14.5),
                      color: c.inkMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  live ? '弹性回正' : '静态预览',
                  style: t.typography.mono.copyWith(
                    fontSize: t.typography.sp(11.0, max: 15.2),
                    color: c.contentSecondary,
                  ),
                ),
              ],
            ),
          ),
          OxVelocityDeform(
            maxDeform: 0.18,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.accent.withValues(alpha: 0.35)),
                boxShadow: [
                  BoxShadow(
                    color: c.contentPrimary.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.open_with_rounded, size: 18, color: c.accent),
                  const SizedBox(width: 8),
                  Text(
                    live ? '按住快速划动' : '形变',
                    style: t.typography.cardTitle.copyWith(
                      fontSize: t.typography.sp(14.0, max: 19.3),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildParallaxStage(OxThemeTokens t, bool live) {
    final c = t.colors;
    return SizedBox(
      height: 156,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: OxLayeredParallax(
          maxShift: 14,
          backLayer: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: t.brightness == Brightness.dark
                    ? <Color>[
                        c.accent.withValues(alpha: 0.18),
                        c.surfaceElevated,
                      ]
                    : <Color>[
                        c.accent.withValues(alpha: 0.10),
                        c.surfaceElevated,
                      ],
              ),
            ),
          ),
          midLayer: Center(
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: c.accent.withValues(alpha: 0.26),
                  width: 1.2,
                ),
              ),
              child: Center(
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: c.accent.withValues(alpha: 0.40)),
                  ),
                ),
              ),
            ),
          ),
          frontLayer: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: c.surfaceElevated.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.borderDefault),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '分层深度 · 0.3x / 0.6x / 1.0x',
                    style: t.typography.cardTitle.copyWith(
                      fontSize: t.typography.sp(13.0, max: 17.9),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    live ? '拖动查看景深' : '静态预览',
                    style: t.typography.bodyMuted.copyWith(
                      fontSize: t.typography.sp(11.5, max: 15.9),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCollisionStage(OxThemeTokens t) {
    final c = t.colors;
    return OxCollisionCanvas(
      key: ValueKey<int>(_collisionKeySeed),
      height: 164,
      initialNodes: <OxCollisionNode>[
        OxCollisionNode(
          id: 'heavy',
          label: '核心记忆',
          radius: 34,
          position: const Offset(92, 82),
          color: c.accent,
        ),
        OxCollisionNode(
          id: 'mid',
          label: '终端',
          radius: 26,
          position: const Offset(174, 62),
          color: c.statusInfo,
        ),
        OxCollisionNode(
          id: 'light1',
          label: '工具',
          radius: 25,
          position: const Offset(234, 102),
          color: c.statusSuccess,
        ),
        OxCollisionNode(
          id: 'light2',
          label: '日程',
          radius: 23,
          position: const Offset(152, 124),
          color: c.statusWarning,
        ),
      ],
      nodeBuilder: (context, node, dragging) {
        final tone = node.color ?? c.accent;
        final isDark = t.brightness == Brightness.dark;
        final textTone = dragging
            ? c.accentOn
            : (isDark
                  ? Color.lerp(tone, const Color(0xFFFFFFFF), 0.30)!
                  : Color.lerp(tone, const Color(0xFF000000), 0.34)!);
        return Container(
          width: node.radius * 2,
          height: node.radius * 2,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: dragging
                ? tone
                : tone.withValues(alpha: isDark ? 0.24 : 0.14),
            border: Border.all(
              color: dragging ? tone : tone.withValues(alpha: 0.65),
              width: dragging ? 1.8 : 1.15,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            node.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.typography.label.copyWith(
              fontSize: node.radius >= 28 ? 11.5 : 10.8,
              fontWeight: FontWeight.w700,
              color: textTone,
            ),
          ),
        );
      },
    );
  }
}

class _DashedSnapRadiusPainter extends CustomPainter {
  const _DashedSnapRadiusPainter({required this.color, this.strokeWidth = 1.0});

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - strokeWidth;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    const segments = 24;
    const step = (math.pi * 2) / segments;
    for (var i = 0; i < segments; i++) {
      canvas.drawArc(rect, i * step, step * 0.48, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedSnapRadiusPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
}
