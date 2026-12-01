import 'package:material_ui/material_ui.dart';

import '../../../core/design_tokens/ox_theme_scope.dart';
import '../../../core/design_tokens/ox_tokens.dart';
import '../../../core/services/home_apps/ox_home_apps_store.dart';
import '../../../core/widgets/ox_widgets.dart';

/// 首页微应用卡片流。
///
/// 桌面微应用卡片流：非等高双列布局，编辑态下支持拖拽碰撞换位。
/// 所有数据来自 [OxHomeAppsStore]，本组件不产生任何演示内容。
class OxHomeAppsStream extends StatefulWidget {
  const OxHomeAppsStream({
    super.key,
    required this.store,
    required this.onChanged,
    this.onOpenApp,
  });

  final OxHomeAppsStore store;

  /// 数据变化后通知外部重建。
  final VoidCallback onChanged;

  /// 点击卡片（非编辑态）的回调。
  final ValueChanged<OxHomeApp>? onOpenApp;

  @override
  State<OxHomeAppsStream> createState() => _OxHomeAppsStreamState();
}

class _OxHomeAppsStreamState extends State<OxHomeAppsStream> {
  /// 正在被拖拽的卡片索引；null 表示没有拖拽进行中。
  int? _draggingIndex;

  /// 拖拽经过的卡片索引，用于高亮。
  int? _hoverIndex;

  void _notify() {
    if (mounted) setState(() {});
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final store = widget.store;
    final apps = store.apps;

    if (apps.isEmpty) {
      return _buildEmptyState(t);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < apps.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: t.spacing.sm),
            child: _buildCard(t, apps[i], i),
          ),
      ],
    );
  }

  Widget _buildEmptyState(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: sp.lg,
        vertical: sp.xxl,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(t.radius.lg),
        border: Border.all(color: c.border),
      ),
      child: Column(
        children: [
          Text(
            '首页暂无微应用',
            style: ty.body.copyWith(color: c.inkSecondary),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: sp.md),
          _buildAddButton(t),
        ],
      ),
    );
  }

  Widget _buildAddButton(OxThemeTokens t) {
    return OxButton(
      label: '添加应用',
      onPressed: () => _showAddSheet(t),
    );
  }

  Widget _buildCard(OxThemeTokens t, OxHomeApp app, int index) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;
    final editing = widget.store.isEditing;
    final isDragging = _draggingIndex == index;
    final isHovered = _hoverIndex == index && _draggingIndex != null;

    final card = Container(
      decoration: BoxDecoration(
        color: isHovered ? c.surfaceElevated : c.surface,
        borderRadius: BorderRadius.circular(t.radius.lg),
        border: Border.all(
          color: isHovered ? c.accent : c.border,
          width: isHovered ? 2 : 1,
        ),
      ),
      padding: EdgeInsets.all(sp.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  app.displayTitle,
                  style: ty.label.copyWith(
                    color: c.inkSecondary,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              if (editing)
                GestureDetector(
                  onTap: () {
                    widget.store.remove(app.id);
                    _notify();
                  },
                  child: Text(
                    '删除',
                    style: ty.label.copyWith(
                      color: c.danger,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: sp.xs),
          _buildCardBody(t, app),
        ],
      ),
    );

    final content = editing
        ? _wrapDraggable(card, index)
        : GestureDetector(
            onTap: () => widget.onOpenApp?.call(app),
            child: card,
          );

    return Opacity(
      opacity: isDragging ? 0.5 : 1,
      child: content,
    );
  }

  /// 编辑态包装：可拖拽 + 可接收其他卡片。
  Widget _wrapDraggable(Widget card, int index) {
    return DragTarget<int>(
      onWillAcceptWithDetails: (details) {
        if (details.data == index) return false;
        setState(() => _hoverIndex = index);
        return true;
      },
      onLeave: (_) {
        if (_hoverIndex == index) setState(() => _hoverIndex = null);
      },
      onAcceptWithDetails: (details) {
        final from = details.data;
        widget.store.moveTo(from: from, to: index);
        setState(() {
          _draggingIndex = null;
          _hoverIndex = null;
        });
        widget.onChanged();
      },
      builder: (context, candidate, rejected) {
        return Draggable<int>(
          data: index,
          onDragStarted: () => setState(() => _draggingIndex = index),
          onDraggableCanceled: (_, _) => setState(() {
            _draggingIndex = null;
            _hoverIndex = null;
          }),
          onDragEnd: (_) => setState(() {
            _draggingIndex = null;
            _hoverIndex = null;
          }),
          feedback: Material(
            color: Colors.transparent,
            child: SizedBox(
              width: MediaQuery.of(context).size.width - 48,
              child: Opacity(opacity: 0.9, child: card),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.3, child: card),
          child: card,
        );
      },
    );
  }

  Widget _buildCardBody(OxThemeTokens t, OxHomeApp app) {
    final c = t.colors;
    final ty = t.typography;

    switch (app.type) {
      case OxHomeAppType.desktopPet:
        return _buildPetStage(t, app);
      case OxHomeAppType.note:
        return Text(
          app.content.isEmpty ? '点击编辑便签' : app.content,
          style: ty.body.copyWith(color: c.inkPrimary, height: 1.5),
        );
      case OxHomeAppType.weather:
        return Text(
          app.content.isEmpty ? '未获取天气' : app.content,
          style: ty.body.copyWith(color: c.inkSecondary),
        );
      case OxHomeAppType.countdown:
        return Text(
          app.targetDays > 0 ? '还有 ${app.targetDays} 天' : '未设置目标日',
          style: ty.body.copyWith(color: c.inkSecondary),
        );
      case OxHomeAppType.calendar:
        return Text(
          '打开日历',
          style: ty.body.copyWith(color: c.inkSecondary),
        );
      case OxHomeAppType.todo:
        return Text(
          '打开待办',
          style: ty.body.copyWith(color: c.inkSecondary),
        );
      case OxHomeAppType.terminalPortal:
        return Text(
          '进入工作空间',
          style: ty.body.copyWith(color: c.inkSecondary),
        );
      case OxHomeAppType.sessionPortal:
        return Text(
          '进入会话',
          style: ty.body.copyWith(color: c.inkSecondary),
        );
      case OxHomeAppType.memoryPortal:
        return Text(
          '进入记忆',
          style: ty.body.copyWith(color: c.inkSecondary),
        );
    }
  }

  /// 桌宠交互区：点击头部/左手/右手，或拖动记录起止坐标。
  Widget _buildPetStage(OxThemeTokens t, OxHomeApp app) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTapUp: (details) {
            widget.store.recordPetEvent(
              appId: app.id,
              type: OxPetEventType.tap,
              part: _partFromLocal(t, details.localPosition, app.id),
            );
            _notify();
          },
          onPanStart: (details) {
            _petStart = details.globalPosition;
          },
          onPanEnd: (details) {
            final start = _petStart;
            _petStart = null;
            if (start == null) return;
            final end = details.globalPosition;
            if ((end - start).distance <= 8) return;
            widget.store.recordPetEvent(
              appId: app.id,
              type: OxPetEventType.dragEnd,
              part: OxPetPart.body,
              fromX: start.dx.round(),
              fromY: start.dy.round(),
              toX: end.dx.round(),
              toY: end.dy.round(),
            );
            _notify();
          },
          child: Container(
            height: 72,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.surfaceSubtle,
              borderRadius: BorderRadius.circular(t.radius.md),
            ),
            child: Text('🦊', style: TextStyle(fontSize: 32)),
          ),
        ),
        SizedBox(height: sp.xs),
        Text(
          app.mood.isEmpty ? '在岗待命' : app.mood,
          style: ty.label.copyWith(color: c.inkSecondary),
        ),
      ],
    );
  }

  Offset? _petStart;

  /// 按点击位置换算部位：上三分之一算头部，左右下角算手，其余为身体。
  OxPetPart _partFromLocal(OxThemeTokens t, Offset local, String appId) {
    const height = 72.0;
    const width = 320.0;
    if (local.dy < height / 3) return OxPetPart.head;
    if (local.dy > height * 2 / 3) {
      if (local.dx < width / 3) return OxPetPart.leftHand;
      if (local.dx > width * 2 / 3) return OxPetPart.rightHand;
    }
    return OxPetPart.body;
  }

  /// 添加应用面板：九类目录项，与原型 catalog 一致。
  Future<void> _showAddSheet(OxThemeTokens t) async {
    final picked = await showModalBottomSheet<OxHomeAppType>(
      context: context,
      backgroundColor: t.colors.surface,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.all(t.spacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('添加首页微应用', style: t.typography.sectionTitle),
                SizedBox(height: t.spacing.md),
                Wrap(
                  spacing: t.spacing.sm,
                  runSpacing: t.spacing.sm,
                  children: [
                    for (final type in OxHomeAppType.values)
                      OxButton(
                        label: '+ ${type.label}',
                        tone: OxButtonTone.secondary,
                        onPressed: () => Navigator.of(ctx).pop(type),
                      ),
                  ],
                ),
                SizedBox(height: t.spacing.md),
                OxButton(
                  label: '关闭',
                  tone: OxButtonTone.secondary,
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (picked == null) return;
    widget.store.add(
      OxHomeApp.create(type: picked, title: picked.label),
    );
    _notify();
  }
}
