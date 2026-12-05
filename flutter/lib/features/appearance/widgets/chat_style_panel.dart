import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_chat_style_settings.dart';
import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/ox_chat_optical_metrics.dart';

/// 外观中心「对话样式与布局」面板：实时预览气泡风格、消息密度、头像昵称与统计显示。
class ChatStylePanel extends StatefulWidget {
  const ChatStylePanel({
    super.key,
    required this.providers,
    this.draft,
    this.document,
    this.styleDraft,
    this.onStyleChanged,
  });

  final OxAppProviders providers;
  final OxAppearanceConfig? draft;
  final OxSkinDocument? document;
  final OxChatStyleSettings? styleDraft;
  final ValueChanged<OxChatStyleSettings>? onStyleChanged;

  @override
  State<ChatStylePanel> createState() => _ChatStylePanelState();
}

class _ChatStylePanelState extends State<ChatStylePanel> {
  double? _avatarSize, _roundness;

  @override
  Widget build(BuildContext context) {
    final providers = widget.providers;
    return AnimatedBuilder(
      animation: providers,
      builder: (context, _) {
        final t = OxThemeScope.of(context);
        final c = t.colors;
        final sp = t.spacing;
        final settings = widget.styleDraft ?? providers.chatStyleSettings;
        final changeStyle = widget.onStyleChanged ?? providers.updateChatStyleSettings;
        final editsDraft = widget.onStyleChanged != null;
        final style = settings.bubbleStyle;
        final density = settings.density;

        final double gap = switch (density) {
          'compact' => 6.0,
          'relaxed' => 14.0,
          _ => 10.0,
        };

        final avatarSize = _avatarSize ?? settings.avatarSize.toDouble();
        final roundness = _roundness ?? settings.avatarRoundness;
        final appearance =
            widget.draft ??
            providers.themeController.appearanceFor(t.brightness);
        final skin =
            widget.document ?? providers.themeController.committedDocument;
        Widget previewTime(String value) => Text(
          value,
          style: t.typography.mono.copyWith(
            fontSize: t.typography.sp(10.0, max: 13.5),
            color: c.inkMuted,
          ),
        );
        Widget bubble(String text, {required bool outgoing}) {
          final imported = OxSkinProjection.chatBubble(
            config: appearance,
            document: skin,
            tokens: t,
            outgoing: outgoing,
          );
          final decoration = OxSkinProjection.defaultChatBubble(
            tokens: t,
            style: style,
            outgoing: outgoing,
            skin: imported,
          );
          final ink = OxSkinProjection.legacyBubbleInk(
            config: appearance,
            document: skin,
            tokens: t,
            fill: decoration.color,
          );
          final hasVisibleBubble = style != 'minimal' ||
              decoration.color != null ||
              decoration.border != null;
          return Container(
            padding: hasVisibleBubble
                ? EdgeInsets.symmetric(
                    horizontal: sp.md,
                    vertical: sp.sm + 2,
                  )
                : EdgeInsets.zero,
            decoration: decoration,
            child: Text(
              text,
              style: t.typography.resolvedBodyReading.copyWith(
                color: ink ?? c.contentPrimary,
              ),
            ),
          );
        }

        final previewHasVisibleBubble = style != 'minimal';
        final previewBottomRadius = style == 'bubble' ? 6.0 : (style == 'paper' ? t.radius.lg : 0.0);
        final previewTopRadius = style == 'bubble' ? 22.0 : (style == 'paper' ? t.radius.lg : 0.0);
        final previewOptical = OxChatOpticalMetrics.resolve(
          hasVisibleBubble: previewHasVisibleBubble,
          topStartRadius: previewTopRadius,
          bottomStartRadius: previewBottomRadius,
          contentHorizontalPadding: sp.md,
          avatarSize: avatarSize,
          avatarRoundness: roundness,
          bodyFontSize: t.typography.resolvedBodyReading.fontSize ?? 15.5,
          bodyLineHeight: t.typography.resolvedBodyReading.height ?? 1.55,
          baseSpacing: 4.0,
          actionBarOpticalTopInset: 0.0,
          trimReplyTopHalfLeading: !previewHasVisibleBubble && settings.showAvatars,
          trimReplyBottomHalfLeading: false,
        );

        return OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('消息样式', style: t.typography.sectionTitle),
              SizedBox(height: sp.md),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.canvas,
                  borderRadius: t.radius.controlBorderRadius,
                  border: Border.all(color: c.borderSubtle, width: 0.9),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        if (settings.showAvatars)
                          Transform.translate(
                            offset: Offset(-previewOptical.avatarStartOffset, 0),
                            child: Padding(
                              padding: EdgeInsets.only(
                                bottom: previewOptical.gapAboveReply,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  if (settings.showTimestamps) ...<Widget>[
                                    previewTime('18:30'),
                                    const SizedBox(width: 5),
                                  ],
                                  Flexible(
                                    child: Text(
                                      providers.userNickname,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: t.typography.label.copyWith(
                                        fontSize: t.typography.sp(
                                          11.0,
                                          max: 15.0,
                                        ),
                                        color: c.contentSecondary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  OxAvatar(
                                    name: providers.userNickname,
                                    avatarSpec: providers.userAvatar,
                                    size: avatarSize,
                                    roundness: roundness,
                                  ),
                                ],
                              ),
                            ),
                          )
                        else if (settings.showTimestamps)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: previewTime('18:30'),
                          ),
                        bubble('帮我整理一下今天的安排。', outgoing: true),
                      ],
                    ),
                    SizedBox(height: gap),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (settings.showAvatars)
                          Transform.translate(
                            offset: Offset(previewOptical.avatarStartOffset, 0),
                            child: Padding(
                              padding: EdgeInsets.only(
                                bottom: previewOptical.gapAboveReply,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  OxAvatar(
                                    name: providers.currentAgent.name,
                                    avatarSpec: providers.currentAgent.avatar,
                                    size: avatarSize,
                                    roundness: roundness,
                                    isAssistant: true,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      providers.currentAgent.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: t.typography.label.copyWith(
                                        fontSize: t.typography.sp(
                                          11.0,
                                          max: 15.0,
                                        ),
                                        fontWeight: FontWeight.w600,
                                        color: c.contentPrimary,
                                      ),
                                    ),
                                  ),
                                  if (settings.showTimestamps) ...<Widget>[
                                    const SizedBox(width: 5),
                                    previewTime('18:31'),
                                  ],
                                ],
                              ),
                            ),
                          )
                        else if (settings.showTimestamps)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: previewTime('18:31'),
                          ),
                        bubble('下午三点开会，出门前记得带上电脑。', outgoing: false),
                        if (settings.showTokenStats) ...<Widget>[
                          const SizedBox(height: 3),
                          Padding(
                            padding: EdgeInsets.only(
                              left: previewOptical.actionBarOpticalStartInset,
                            ),
                            child: Text(
                              '0.9s · 128 字',
                              style: t.typography.mono.copyWith(
                                fontSize: t.typography.sp(10.0, max: 13.5),
                                color: c.inkMuted,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(height: sp.md),
              Text('气泡风格', style: t.typography.label),
              SizedBox(height: sp.xs + 2),
              OxSegmentedControl<String>(
                items: const <OxSegmentItem<String>>[
                  OxSegmentItem(value: 'paper', label: '卡片'),
                  OxSegmentItem(value: 'minimal', label: '极简通栏'),
                  OxSegmentItem(value: 'bubble', label: '圆角气泡'),
                ],
                selectedValue: style,
                onChanged: (value) => changeStyle(settings.copyWith(bubbleStyle: value)),
              ),
              SizedBox(height: sp.md),
              Text('消息排版密度', style: t.typography.label),
              SizedBox(height: sp.xs + 2),
              OxSegmentedControl<String>(
                items: const <OxSegmentItem<String>>[
                  OxSegmentItem(value: 'compact', label: '紧凑'),
                  OxSegmentItem(value: 'standard', label: '标准'),
                  OxSegmentItem(value: 'relaxed', label: '舒展'),
                ],
                selectedValue: density,
                onChanged: (value) => changeStyle(settings.copyWith(density: value)),
              ),
              SizedBox(height: sp.md),
              OxListTile(
                title: '显示头像与昵称',
                horizontalPadding: 0,
                trailing: OxSwitch(
                  value: settings.showAvatars,
                  semanticLabel: '显示头像与昵称',
                  onChanged: (value) => changeStyle(settings.copyWith(showAvatars: value)),
                ),
              ),
              if (settings.showAvatars) ...[
                SizedBox(height: sp.sm),
                OxParameterSlider(
                  label: '头像大小',
                  value: avatarSize,
                  min: 18,
                  max: 48,
                  divisions: 30,
                  formatValue: (value) => '${value.round()} dp',
                  onChanged: editsDraft
                      ? (value) => changeStyle(settings.copyWith(avatarSize: value.round()))
                      : (value) => setState(() => _avatarSize = value),
                  onChangeEnd: editsDraft ? null : (value) {
                    changeStyle(settings.copyWith(avatarSize: value.round()));
                    setState(() => _avatarSize = null);
                  },
                ),
                SizedBox(height: sp.md),
                OxParameterSlider(
                  label: '头像圆角',
                  value: roundness,
                  min: 0,
                  max: 1,
                  divisions: 20,
                  lowHint: '方形',
                  highHint: '圆形',
                  formatValue: (value) => '${(value * 100).round()}%',
                  onChanged: editsDraft
                      ? (value) => changeStyle(settings.copyWith(avatarRoundness: value))
                      : (value) => setState(() => _roundness = value),
                  onChangeEnd: editsDraft ? null : (value) {
                    changeStyle(settings.copyWith(avatarRoundness: value));
                    setState(() => _roundness = null);
                  },
                ),
                SizedBox(height: sp.md),
              ],
              OxListTile(
                title: '会话标题下显示模型',
                horizontalPadding: 0,
                trailing: OxSwitch(
                  value: settings.showHeaderModel,
                  semanticLabel: '会话标题下显示模型',
                  onChanged: (value) => changeStyle(settings.copyWith(showHeaderModel: value)),
                ),
              ),
              OxListTile(
                title: 'Agent 名字旁显示模型',
                horizontalPadding: 0,
                trailing: OxSwitch(
                  value: settings.showAgentModel,
                  semanticLabel: 'Agent 名字旁显示模型',
                  onChanged: (value) => changeStyle(settings.copyWith(showAgentModel: value)),
                ),
              ),
              OxListTile(
                title: '显示消息时间戳',
                horizontalPadding: 0,
                trailing: OxSwitch(
                  value: settings.showTimestamps,
                  semanticLabel: '显示消息时间戳',
                  onChanged: (value) => changeStyle(settings.copyWith(showTimestamps: value)),
                ),
              ),
              OxListTile(
                title: '显示耗时与 Token 用量',
                horizontalPadding: 0,
                showDivider: false,
                trailing: OxSwitch(
                  value: settings.showTokenStats,
                  semanticLabel: '显示耗时与 Token 用量',
                  onChanged: (value) => changeStyle(settings.copyWith(showTokenStats: value)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
