import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/home_apps/ox_companion_art.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'ox_companion_portrait.dart';

export 'ox_companion_portrait.dart' show OxCompanionPortrait;

class OxCompanionPage extends StatefulWidget {
  const OxCompanionPage({
    super.key,
    required this.appId,
    required this.providers,
    required this.configure,
    this.chat,
    this.openReply,
  });

  final String appId;
  final OxAppProviders providers;
  final OxChatRuntimeController? chat;
  final Future<bool> Function(BuildContext, OxHomeApp) configure;
  final void Function(String)? openReply;

  @override
  State<OxCompanionPage> createState() => _OxCompanionPageState();
}

class _OxCompanionPageState extends State<OxCompanionPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  String? _availableArt;
  int _fileRevision = 0;
  bool _touchDown = false;

  OxHomeApp? get _app => widget.providers.homeAppsStore.apps
      .where((a) => a.id == widget.appId)
      .firstOrNull;

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _interact(
    BuildContext context,
    OxPetEventType type,
    Offset from,
    Offset to,
  ) {
    final app = _app;
    if (app == null) return;
    final configuredRegion = app.regions
        .where((r) => r.contains(from.dx, from.dy))
        .firstOrNull;
    final region =
        configuredRegion?.name ??
        (app.regions.isEmpty
            ? OxCompanionArt.templateRegionAt(app.content, from.dx, from.dy)
            : '');
    final part = switch (region) {
      '鼻尖' || '脸颊' || '脸' || '额头' || '耳朵' || '头' => OxPetPart.head,
      '爪子' => from.dx < .5 ? OxPetPart.leftHand : OxPetPart.rightHand,
      '左手' => OxPetPart.leftHand,
      '右手' => OxPetPart.rightHand,
      _ => OxPetPart.body,
    };
    final event = widget.providers.homeAppsStore.recordPetEvent(
      appId: app.id,
      type: type,
      part: part,
      region: region,
      relative: true,
      fromX: (from.dx * 1000).round(),
      fromY: (from.dy * 1000).round(),
      toX: (to.dx * 1000).round(),
      toY: (to.dy * 1000).round(),
    );
    final motion = OxMotionScope.of(context);
    if (motion.physicsEnabled && !MediaQuery.disableAnimationsOf(context)) {
      _pulse.duration = motion.scale(const Duration(milliseconds: 360));
      _pulse.forward(from: 0);
    }
    OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    final sending = widget.chat?.sendDesktopPetEvent(event);
    widget.providers.persistNow();
    setState(() {});
    if (sending != null) {
      unawaited(
        sending.whenComplete(() {
          if (mounted) setState(() {});
        }),
      );
    }
  }

  Future<void> _configure(BuildContext context, OxHomeApp app) async {
    final repairedFile = await widget.configure(context, app);
    if (mounted) {
      setState(() {
        if (repairedFile) {
          _availableArt = null;
          _fileRevision++;
        }
      });
    }
  }

  Future<void> _showConversations(
    BuildContext context,
    OxChatSessionMeta? current,
    List<OxChatSessionMeta> history,
  ) async {
    final openReply = widget.openReply;
    if (openReply == null) return;
    final id = history.isEmpty
        ? current?.id
        : await OxSheet.show<String>(
            context,
            title: '陪伴对话',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final session in [?current, ...history])
                  OxListTile(
                    title: session.title,
                    subtitle: [
                      session == current ? '当前绑定' : '此前绑定',
                      widget.providers.agentById(session.agentId)?.name ??
                          '已移除的 Agent',
                      if (widget.chat?.hasPendingApproval(session.id) == true)
                        '待审批',
                    ].join(' · '),
                    showChevron: true,
                    onTap: () => Navigator.of(context).pop(session.id),
                  ),
              ],
            ),
          );
    if (id == null || !context.mounted) return;
    Navigator.of(context).pop();
    openReply(id);
  }

  Widget _stage(
    BuildContext context,
    OxHomeApp app, {
    required bool showHint,
    required String? reply,
  }) {
    final t = OxThemeScope.of(context);
    final motion = OxMotionScope.of(context);
    final reading = t.typography.resolvedBodyReading;
    final measure = TextPainter(
      text: TextSpan(text: '我\n我', style: reading),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final twoLines = measure.height;
    measure.dispose();
    return LayoutBuilder(
      builder: (context, limits) {
        final captionHeight = math.min(
          limits.maxHeight * .30,
          twoLines + t.spacing.sm * 3,
        );
        final replyFits = captionHeight >= twoLines / 2 + t.spacing.xs;
        final caption = showHint
            ? Text(
                '轻触、长按或轻抚',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.typography.bodyMuted,
              )
            : reply == null || !replyFits
            ? null
            : Container(
                padding: EdgeInsets.symmetric(
                  horizontal: t.spacing.md,
                  vertical: captionHeight >= twoLines + t.spacing.sm * 3
                      ? t.spacing.sm
                      : 0,
                ),
                decoration: BoxDecoration(
                  color: t.colors.surfaceElevated,
                  border: Border.all(color: t.colors.borderDefault),
                  borderRadius: t.radius.controlBorderRadius,
                ),
                child: Text(
                  reply,
                  maxLines: captionHeight >= twoLines + t.spacing.sm ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: reading,
                ),
              );
        final art = AnimatedBuilder(
          animation: _pulse,
          builder: (_, child) => Transform.scale(
            scale:
                1 +
                .021 * math.sin(math.pi * _pulse.value) * (1 - _pulse.value),
            child: child,
          ),
          child: AnimatedScale(
            scale: _touchDown && motion.physicsEnabled ? .985 : 1,
            duration: motion.microDuration,
            curve: OxMotionSpec.microCurve,
            child: OxCompanionPortrait(
              key: const ValueKey('companion-portrait'),
              content: app.content,
              fileRevision: _fileRevision,
              missingLabel: app.content.trim().isEmpty ? '选择形象' : '修复形象',
              onAvailabilityChanged: (available) {
                if (!mounted || _app?.content != app.content) return;
                final next = available ? app.content : null;
                if (next != _availableArt) setState(() => _availableArt = next);
              },
              onContactChanged:
                  motion.physicsEnabled &&
                      !MediaQuery.disableAnimationsOf(context)
                  ? (down) => setState(() => _touchDown = down)
                  : null,
              onMissing: () => _configure(context, app),
              onTap: (at) => _interact(context, OxPetEventType.tap, at, at),
              onHold: (at) => _interact(context, OxPetEventType.hold, at, at),
              onDragEnd: (from, to) =>
                  _interact(context, OxPetEventType.dragEnd, from, to),
            ),
          ),
        );
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(480.0, limits.maxWidth * .86),
              maxHeight: limits.maxHeight * .92,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 500),
                    child: art,
                  ),
                ),
                SizedBox(
                  height: captionHeight,
                  child: AnimatedSwitcher(
                    duration: motion.scale(OxMotionSpec.inPageMoveDuration),
                    switchInCurve: OxMotionSpec.enterCurve,
                    switchOutCurve: OxMotionSpec.exitCurve,
                    child: Align(
                      key: ValueKey(
                        reply != null
                            ? 'reply'
                            : showHint
                            ? 'hint'
                            : '',
                      ),
                      alignment: Alignment.topCenter,
                      child: caption == null
                          ? null
                          : Padding(
                              padding: EdgeInsets.only(top: t.spacing.xs),
                              child: caption,
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _footer(
    BuildContext context, {
    required OxHomeApp app,
    required OxPetEvent? event,
    required bool hasEventMood,
    required OxChatSessionMeta? current,
    required List<OxChatSessionMeta> history,
  }) {
    final t = OxThemeScope.of(context);
    final status = switch (event) {
      final value? => [
        value.action,
        value.deliveryStatus == OxPetDeliveryStatus.pendingNoAgent
            ? '仅本地记录'
            : value.deliveryStatus.label,
        if (value.deliveryNote.isNotEmpty) value.deliveryNote,
      ].join(' · '),
      null when !hasEventMood => app.mood,
      _ => '',
    };

    final hasConversations =
        widget.openReply != null && (current != null || history.isNotEmpty);
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: math.max(48, t.components.rowMinHeight),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: status.isEmpty
                          ? null
                          : Text(
                              status,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.bodyMuted,
                            ),
                    ),
                  ),
                  if (hasConversations) ...[
                    SizedBox(width: t.spacing.sm),
                    OxButton(
                      label: '查看对话',
                      icon: Icons.chat_bubble_outline_rounded,
                      tone: OxButtonTone.secondary,
                      size: OxButtonSize.compact,
                      onPressed: () =>
                          _showConversations(context, current, history),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(height: t.spacing.sm),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final providers = widget.providers;
    return ListenableBuilder(
      listenable: Listenable.merge([
        providers,
        providers.themeController,
        if (widget.chat != null) widget.chat!,
      ]),
      builder: (_, _) => OxMotionScope(
        config: providers.motion,
        child: OxThemeHost(
          controller: providers.themeController,
          fontScale: providers.fontScale,
          highContrast: providers.highContrast,
          child: Builder(
            builder: (context) {
              final t = OxThemeScope.of(context), app = _app;
              final chat = widget.chat;
              final session = app == null
                  ? null
                  : chat?.desktopPetSession(app.id, app.linkedAgentId);
              final history =
                  chat?.sessions
                      .where(
                        (s) => s.desktopPetId == widget.appId && s != session,
                      )
                      .toList() ??
                  const <OxChatSessionMeta>[];
              final events = providers.homeAppsStore.eventsFor(widget.appId);
              final current = events
                  .where(
                    (e) =>
                        e.agentId == app?.linkedAgentId &&
                        e.portraitVersion == app?.portraitVersion,
                  )
                  .firstOrNull;

              final reply = session == null || current == null
                  ? null
                  : chat!.hasPendingApproval(session.id)
                  ? '有一项操作等待审批'
                  : chat
                        .messagesOf(session.id)
                        .where(
                          (m) =>
                              m.id == 'pet_reply_${current.eventId}' &&
                              m.text.trim().isNotEmpty,
                        )
                        .firstOrNull
                        ?.text;

              return Scaffold(
                backgroundColor: t.colors.canvas,
                body: SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 920),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: t.spacing.pageHorizontal,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                OxTopBarBackAction(
                                  onBack: () => Navigator.of(context).pop(),
                                ),
                                Expanded(
                                  child: Text(
                                    app?.displayTitle ?? '陪伴',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.typography.cardTitle,
                                  ),
                                ),
                                if (app != null)
                                  OxIconButton(
                                    icon: Icons.tune_rounded,
                                    semanticLabel: '陪伴设置',
                                    tooltip: '陪伴设置',
                                    onPressed: () => _configure(context, app),
                                  ),
                              ],
                            ),
                            if (app == null)
                              Expanded(
                                child: Center(
                                  child: Text(
                                    '形象已移除',
                                    style: t.typography.body,
                                  ),
                                ),
                              )
                            else ...[
                              Expanded(
                                child: _stage(
                                  context,
                                  app,
                                  showHint:
                                      _availableArt == app.content &&
                                      (app.petInteractionCount ?? 0) == 0 &&
                                      events.isEmpty,
                                  reply: reply,
                                ),
                              ),
                              _footer(
                                context,
                                app: app,
                                event: current,
                                hasEventMood: events.any(
                                  (e) => e.action == app.mood,
                                ),
                                current: session,
                                history: history,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
