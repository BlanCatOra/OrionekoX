import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 外观中心「对话样式与布局」面板：实时预览气泡风格、消息密度、头像昵称与统计显示。
class ChatStylePanel extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: providers,
      builder: (context, _) {
        final t = OxThemeScope.of(context);
        final c = t.colors;
        final sp = t.spacing;
        final isDark = t.brightness == Brightness.dark;
        final style = providers.chatBubbleStyle;
        final density = providers.chatDensity;

        final double gap = switch (density) {
          'compact' => 6.0,
          'relaxed' => 14.0,
          _ => 10.0,
        };

        final Color userBg = switch (style) {
          'minimal' => c.surfaceSubtle.withValues(alpha: isDark ? 0.60 : 0.72),
          'bubble' => c.brandPrimary.withValues(alpha: isDark ? 0.24 : 0.12),
          _ => c.readingSurface,
        };
        final Border userBorder = switch (style) {
          'minimal' => Border(
            right: BorderSide(color: c.brandPrimary.withValues(alpha: 0.6), width: 2.2),
          ),
          'bubble' => Border.all(
            color: c.brandPrimary.withValues(alpha: isDark ? 0.44 : 0.28),
            width: 0.9,
          ),
          _ => Border.all(color: c.borderSubtle, width: 0.8),
        };
        final BorderRadius userRadius = switch (style) {
          'minimal' => const BorderRadius.only(
            topLeft: Radius.circular(10),
            bottomLeft: Radius.circular(10),
            topRight: Radius.circular(4),
            bottomRight: Radius.circular(4),
          ),
          'bubble' => const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomLeft: Radius.circular(18),
            bottomRight: Radius.circular(5),
          ),
          _ => const BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(4),
          ),
        };
        final outgoingBubble = OxSkinProjection.chatBubble(
          config: draft,
          document: document,
          tokens: t,
          outgoing: true,
        );
        final outgoingInk = OxSkinProjection.legacyBubbleInk(
          config: draft,
          document: document,
          tokens: t,
          fill: outgoingBubble?.color,
        );

        return OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('对话样式与布局', style: t.typography.sectionTitle),
              const SizedBox(height: 4),
              Text(
                '即时生效，自定义消息气泡形态、间距密度与信息展示',
                style: t.typography.topBarSubtitle,
              ),
              SizedBox(height: sp.md),
              // 迷你实时预览窗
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
                                      fontSize: t.typography.sp(10.0, max: 13.5),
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
                                      fontSize: t.typography.sp(11.0, max: 15.0),
                                      color: c.contentSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                OxAvatar(
                                  name: providers.userNickname,
                                  avatarSpec: providers.userAvatar,
                                  size: 18,
                                  circular: true,
                                ),
                              ],
                            ),
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 7,
                          ),
                          decoration: outgoingBubble ?? BoxDecoration(
                            color: userBg,
                            borderRadius: userRadius,
                            border: userBorder,
                          ),
                          child: Text(
                            '帮我对比一下这套排版密度。',
                            style: t.typography.body.copyWith(
                              fontSize: t.typography.sp(12.5, max: 17.5),
                              color: outgoingInk,
                            ),
                          ),
                        ),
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
                                  size: 18,
                                  isAssistant: true,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    providers.currentAgent.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.typography.label.copyWith(
                                      fontSize: t.typography.sp(11.0, max: 15.0),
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
                                      fontSize: t.typography.sp(10.0, max: 13.5),
                                      color: c.inkMuted,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        Text(
                          '留白克制，层级清晰，阅读长文更轻松。',
                          style: t.typography.body.copyWith(
                            fontSize: t.typography.sp(12.5, max: 17.5),
                          ),
                        ),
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
              Text('用户气泡风格', style: t.typography.label),
              SizedBox(height: sp.xs + 2),
              OxSegmentedControl<String>(
                items: const <OxSegmentItem<String>>[
                  OxSegmentItem(value: 'paper', label: '纸墨卡片'),
                  OxSegmentItem(value: 'minimal', label: '极简通栏'),
                  OxSegmentItem(value: 'bubble', label: '圆角气泡'),
                ],
                selectedValue: style,
                onChanged: providers.updateChatBubbleStyle,
              ),
              SizedBox(height: sp.md),
              Text('切句模式', style: t.typography.label),
              SizedBox(height: sp.xs + 2),
              OxSegmentedControl<OxReplyMode>(
                items: [
                  for (final mode in [
                    OxReplyMode.off,
                    OxReplyMode.short,
                    OxReplyMode.longform,
                    if (providers.replyMode == OxReplyMode.auto)
                      OxReplyMode.auto,
                  ])
                    OxSegmentItem(value: mode, label: mode.label),
                ],
                selectedValue: providers.replyMode,
                onChanged: providers.updateReplyMode,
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
                subtitle: '在对话流中呈现我的形象与智能体头像',
                horizontalPadding: 0,
                trailing: OxSwitch(
                  value: providers.showChatAvatars,
                  semanticLabel: '显示头像与昵称',
                  onChanged: providers.updateShowChatAvatars,
                ),
              ),
              OxListTile(
                title: '显示消息时间戳',
                subtitle: '标注每轮消息的发送与回复时刻',
                horizontalPadding: 0,
                trailing: OxSwitch(
                  value: providers.showChatTimestamps,
                  semanticLabel: '显示消息时间戳',
                  onChanged: providers.updateShowChatTimestamps,
                ),
              ),
              OxListTile(
                title: '显示耗时与 Token 用量',
                subtitle: '在助手回复底栏展示响应耗时与输出规模',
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
