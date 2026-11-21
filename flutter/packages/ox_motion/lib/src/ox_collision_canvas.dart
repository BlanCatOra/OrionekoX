import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 8. 物理碰撞气泡节点模型（以面积近似质量：大节点重、小节点轻）。
class OxCollisionNode {
  OxCollisionNode({
    required this.id,
    required this.label,
    required this.radius,
    required this.position,
    this.velocity = Offset.zero,
    this.color,
  });

  final String id;
  final String label;
  final double radius;
  Offset position;
  Offset velocity;
  final Color? color;

  /// 以面积近似质量，保证大节点更重、被撞小节点获得更大推挤速度。
  double get mass => math.pi * radius * radius;
}

/// 8. 纯 Dart 2D 弹性碰撞与防穿透求解器，便于单元测试与实时帧步进。
class OxCollisionPhysicsEngine {
  OxCollisionPhysicsEngine({
    required this.nodes,
    this.restitution = 0.72,
    this.dampingPerSecond = 5.2,
    this.wallRestitution = 0.48,
    this.padding = 4.0,
  });

  final List<OxCollisionNode> nodes;
  final double restitution;
  final double dampingPerSecond;
  final double wallRestitution;
  final double padding;

  /// 将拖拽节点移动到目标位置，并立即执行防穿透分离与动量传递。
  void dragNode({
    required int index,
    required Offset targetPosition,
    required Offset dragVelocity,
    required Size bounds,
    required bool physicsEnabled,
  }) {
    if (index < 0 || index >= nodes.length) return;
    final dragged = nodes[index];
    dragged.position = _clampPosition(targetPosition, dragged.radius, bounds);
    dragged.velocity = physicsEnabled ? dragVelocity : Offset.zero;

    for (var i = 0; i < nodes.length; i++) {
      if (i == index) continue;
      _resolvePair(
        a: dragged,
        b: nodes[i],
        aPinned: true,
        physicsEnabled: physicsEnabled,
      );
      nodes[i].position = _clampPosition(
        nodes[i].position,
        nodes[i].radius,
        bounds,
      );
    }
  }

  /// 推进一步物理仿真（[dtSeconds] 通常为 1/60s），返回是否仍有显著运动。
  bool step({
    required double dtSeconds,
    required Size bounds,
    int? draggedIndex,
    bool physicsEnabled = true,
  }) {
    final dt = dtSeconds.clamp(0.001, 0.033);
    var moving = false;
    final decay = math.exp(-dampingPerSecond * dt);

    for (var i = 0; i < nodes.length; i++) {
      if (i == draggedIndex) continue;
      final n = nodes[i];
      if (!physicsEnabled) {
        n.velocity = Offset.zero;
        continue;
      }
      if (n.velocity.distanceSquared > 4.0) {
        n.position += n.velocity * dt;
        n.velocity = n.velocity * decay;
        moving = true;
      } else {
        n.velocity = Offset.zero;
      }

      // 边界碰撞回弹，不自动复位回初始点。
      final minX = n.radius + padding;
      final maxX = math.max(minX, bounds.width - n.radius - padding);
      final minY = n.radius + padding;
      final maxY = math.max(minY, bounds.height - n.radius - padding);

      if (n.position.dx < minX) {
        n.position = Offset(minX, n.position.dy);
        n.velocity = Offset(n.velocity.dx.abs() * wallRestitution, n.velocity.dy);
      } else if (n.position.dx > maxX) {
        n.position = Offset(maxX, n.position.dy);
        n.velocity = Offset(-n.velocity.dx.abs() * wallRestitution, n.velocity.dy);
      }
      if (n.position.dy < minY) {
        n.position = Offset(n.position.dx, minY);
        n.velocity = Offset(n.velocity.dx, n.velocity.dy.abs() * wallRestitution);
      } else if (n.position.dy > maxY) {
        n.position = Offset(n.position.dx, maxY);
        n.velocity = Offset(n.velocity.dx, -n.velocity.dy.abs() * wallRestitution);
      }
    }

    // 两两防穿透与弹性动量交换。
    for (var i = 0; i < nodes.length; i++) {
      for (var j = i + 1; j < nodes.length; j++) {
        final collided = _resolvePair(
          a: nodes[i],
          b: nodes[j],
          aPinned: i == draggedIndex,
          bPinned: j == draggedIndex,
          physicsEnabled: physicsEnabled,
        );
        if (collided) moving = true;
      }
    }

    for (final n in nodes) {
      n.position = _clampPosition(n.position, n.radius, bounds);
    }

    return moving;
  }

  bool _resolvePair({
    required OxCollisionNode a,
    required OxCollisionNode b,
    bool aPinned = false,
    bool bPinned = false,
    required bool physicsEnabled,
  }) {
    final delta = b.position - a.position;
    final dist = delta.distance;
    final minDist = a.radius + b.radius + 4.0;
    if (dist >= minDist) return false;

    final normal = dist > 0.001
        ? Offset(delta.dx / dist, delta.dy / dist)
        : const Offset(1.0, 0.0);
    final overlap = minDist - dist;

    final invMassA = aPinned ? 0.0 : 1.0 / a.mass;
    final invMassB = bPinned ? 0.0 : 1.0 / b.mass;
    final invSum = invMassA + invMassB;
    if (invSum <= 0.0) return false;

    // 位置分离（彻底杜绝穿透，轻物体让位更多）。
    if (!aPinned) {
      a.position -= normal * (overlap * (invMassA / invSum));
    }
    if (!bPinned) {
      b.position += normal * (overlap * (invMassB / invSum));
    }

    if (!physicsEnabled) return true;

    // 弹性冲量传递：质量比决定被撞物体的推挤速度。
    final relVel = b.velocity - a.velocity;
    final velAlongNormal = relVel.dx * normal.dx + relVel.dy * normal.dy;
    if (velAlongNormal > 0) return true;

    final jImpulse = -(1.0 + restitution) * velAlongNormal / invSum;
    final impulse = normal * jImpulse;
    if (!aPinned) {
      a.velocity -= impulse * invMassA;
    }
    if (!bPinned) {
      // 放大拖撞时的触感反馈，同时受质量比约束。
      final dragMassRatio = aPinned ? (a.mass / b.mass).clamp(0.45, 2.4) : 1.0;
      b.velocity += impulse * invMassB * (aPinned ? dragMassRatio : 1.0);
    }
    return true;
  }

  Offset _clampPosition(Offset pos, double radius, Size bounds) {
    final minX = radius + padding;
    final maxX = math.max(minX, bounds.width - radius - padding);
    final minY = radius + padding;
    final maxY = math.max(minY, bounds.height - radius - padding);
    return Offset(pos.dx.clamp(minX, maxX), pos.dy.clamp(minY, maxY));
  }
}

/// 8. 物理碰撞多气泡画布组件。
///
/// 拖动任意气泡标签时不可穿透其他气泡，碰撞按尺寸/质量比推挤回弹，
/// 结算后各元素维持新位置而不自动复位。
class OxCollisionCanvas extends StatefulWidget {
  const OxCollisionCanvas({
    super.key,
    required this.initialNodes,
    required this.nodeBuilder,
    this.height = 200.0,
    this.onSettled,
  });

  final List<OxCollisionNode> initialNodes;
  final Widget Function(BuildContext context, OxCollisionNode node, bool dragging)
      nodeBuilder;
  final double height;
  final ValueChanged<List<OxCollisionNode>>? onSettled;

  @override
  State<OxCollisionCanvas> createState() => _OxCollisionCanvasState();
}

class _OxCollisionCanvasState extends State<OxCollisionCanvas>
    with SingleTickerProviderStateMixin {
  late OxCollisionPhysicsEngine _engine;
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  Size _bounds = const Size(320, 200);
  int? _draggingIndex;
  DateTime? _lastDragTime;

  @override
  void initState() {
    super.initState();
    _engine = OxCollisionPhysicsEngine(
      nodes: widget.initialNodes
          .map(
            (n) => OxCollisionNode(
              id: n.id,
              label: n.label,
              radius: n.radius,
              position: n.position,
              velocity: n.velocity,
              color: n.color,
            ),
          )
          .toList(),
    );
    _ticker = createTicker(_onTick);
  }

  void _ensureTickerRunning() {
    if (!_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final dt = _lastTick == Duration.zero
        ? 0.016
        : (elapsed - _lastTick).inMicroseconds / 1000000.0;
    _lastTick = elapsed;

    final motion = OxMotionScope.of(context);
    final moving = _engine.step(
      dtSeconds: dt,
      bounds: _bounds,
      draggedIndex: _draggingIndex,
      physicsEnabled: motion.physicsEnabled,
    );
    setState(() {});
    if (!moving && _draggingIndex == null) {
      _ticker.stop();
      widget.onSettled?.call(_engine.nodes);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0;
          _bounds = Size(w, widget.height);
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: List<Widget>.generate(_engine.nodes.length, (i) {
              final node = _engine.nodes[i];
              final isDragging = _draggingIndex == i;
              return Positioned(
                left: node.position.dx - node.radius,
                top: node.position.dy - node.radius,
                width: node.radius * 2,
                height: node.radius * 2,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) {
                    _draggingIndex = i;
                    _lastDragTime = DateTime.now();
                    node.velocity = Offset.zero;
                    OxHaptics.trigger(
                      OxHapticKind.tap,
                      enabled: motion.hapticsEnabled,
                    );
                    _ensureTickerRunning();
                    setState(() {});
                  },
                  onPanUpdate: (d) {
                    final now = DateTime.now();
                    final dtSec = _lastDragTime == null
                        ? 0.016
                        : math.max(
                            0.004,
                            now.difference(_lastDragTime!).inMicroseconds /
                                1000000.0,
                          );
                    _lastDragTime = now;
                    _engine.dragNode(
                      index: i,
                      targetPosition: node.position + d.delta,
                      dragVelocity: d.delta / dtSec,
                      bounds: _bounds,
                      physicsEnabled: motion.physicsEnabled,
                    );
                    _ensureTickerRunning();
                    setState(() {});
                  },
                  onPanEnd: (d) {
                    _draggingIndex = null;
                    _lastDragTime = null;
                    if (motion.physicsEnabled) {
                      node.velocity = Offset(
                        d.velocity.pixelsPerSecond.dx.clamp(-900.0, 900.0),
                        d.velocity.pixelsPerSecond.dy.clamp(-900.0, 900.0),
                      );
                      _ensureTickerRunning();
                    } else {
                      node.velocity = Offset.zero;
                      widget.onSettled?.call(_engine.nodes);
                    }
                    setState(() {});
                  },
                  onPanCancel: () {
                    _draggingIndex = null;
                    _lastDragTime = null;
                    node.velocity = Offset.zero;
                    setState(() {});
                  },
                  child: widget.nodeBuilder(context, node, isDragging),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
