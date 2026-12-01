import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 外观中心「对话样式与布局」面板：实时预览气泡风格、消息密度、头像昵称与统计显示。
class ChatStylePanel extends StatefulWidget {
  const ChatStylePanel({
    super.key,
    required this.providers,
    this.draft,
    this.document,
  });

  final OxAppProviders providers;
  final OxAppearanceConfig? draft;
  final OxSkinDocument? document;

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
        final style = providers.chatBubbleStyle;
        final density = providers.chatDensity;

        final double gap = switch (density) {
          'compact' => 6.0,
          'relaxed' => 14.0,
          _ => 10.0,
        };

        final avatarSize = _avatarSize ?? providers.chatAvatarSize.toDouble();
        final roundness = _roundness ?? providers.chatAvatarRoundness;
        final appearance =
            widget.draft ??
            providers.themeController.appearanceFor(t.brightness);
        final skin =
            widget.document ?? providers.themeController.committedDocument;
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
          return Container(
            padding: EdgeInsets.symmetric(
              horizontal: sp.md,
              vertical: sp.sm + 2,
            ),
            decoration: decoration,
            child: Text(
              text,
              style: t.typography.resolvedBodyReading.copyWith(
                color: ink ?? c.contentPrimary,
              ),
            ),
          );
        }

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
                        if (providers.showChatAvatars)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (providers.showChatTimestamps) ...<Widget>[
                                  Text(
                                    '18:30',
                                    style: t.typography.mono.copyWith(
                                      fontSize: t.typography.sp(
                                        10.0,
                                        max: 13.5,
                                      ),
                                      color: c.inkMuted,
                                    ),
                                  ),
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
                        bubble('帮我整理一下今天的安排。', outgoing: true),
                      ],
                    ),
                    SizedBox(height: gap),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (providers.showChatAvatars)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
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
                                if (providers.showChatTimestamps) ...<Widget>[
                                  const SizedBox(width: 5),
                                  Text(
                                    '18:31',
                                    style: t.typography.mono.copyWith(
                                      fontSize: t.typography.sp(
                                        10.0,
                                        max: 13.5,
                                      ),
                                      color: c.inkMuted,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        bubble('下午三点开会，出门前记得带上电脑。', outgoing: false),
                        if (providers.showChatTokenStats) ...<Widget>[
                          const SizedBox(height: 3),
                          Text(
                            '0.9s · 128 字',
                            style: t.typography.mono.copyWith(
                              fontSize: t.typography.sp(10.0, max: 13.5),
                              color: c.inkMuted,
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
                onChanged: providers.updateChatBubbleStyle,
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
                onChanged: providers.updateChatDensity,
              ),
              SizedBox(height: sp.md),
              OxListTile(
                title: '显示头像与昵称',
                horizontalPadding: 0,
                trailing: OxSwitch(
                  value: providers.showChatAvatars,
                  semanticLabel: '显示头像与昵称',
                  onChanged: providers.updateShowChatAvatars,
                ),
              ),
              if (providers.showChatAvatars) ...[
                SizedBox(height: sp.sm),
                OxParameterSlider(
                  label: '头像大小',
                  value: avatarSize,
                  min: 18,
                  max: 48,
                  divisions: 30,
                  formatValue: (value) => '${value.round()} dp',
                  onChanged: (value) => setState(() => _avatarSize = value),
                  onChangeEnd: (value) {
                    providers.updateChatAvatarSize(value.round());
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
                  onChanged: (value) => setState(() => _roundness = value),
                  onChangeEnd: (value) {
                    providers.updateChatAvatarRoundness(value);
                    setState(() => _roundness = null);
                  },
                ),
                SizedBox(height: sp.md),
              ],
              OxListTile(
                title: '会话标题下显示模型',
                horizontalPadding: 0,
                trailing: OxSwitch(
                  value: providers.showChatHeaderModel,
                  semanticLabel: '会话标题下显示模型',
                  onChanged: providers.updateShowChatHeaderModel,
                ),
              ),
              OxListTile(
                title: 'Agent 名字旁显示模型',
                horizontalPadding: 0,
                trailing: OxSwitch(
                  value: providers.showChatAgentModel,
                  semanticLabel: 'Agent 名字旁显示模型',
                  onChanged: providers.updateShowChatAgentModel,
                ),
              ),
              OxListTile(
                title: '显示消息时间戳',
                horizontalPadding: 0,
                trailing: OxSwitch(
                  value: providers.showChatTimestamps,
                  semanticLabel: '显示消息时间戳',
                  onChanged: providers.updateShowChatTimestamps,
                ),
              ),
              OxListTile(
                title: '显示耗时与 Token 用量',
                horizontalPadding: 0,
                showDivider: false,
                trailing: OxSwitch(
                  value: providers.showChatTokenStats,
                  semanticLabel: '显示耗时与 Token 用量',
                  onChanged: providers.updateShowChatTokenStats,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
