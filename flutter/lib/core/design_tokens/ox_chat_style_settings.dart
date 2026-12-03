/// 聊天正文与外观预览使用的同一组显示选项。
final class OxChatStyleSettings {
  const OxChatStyleSettings({
    this.bubbleStyle = 'paper',
    this.density = 'standard',
    this.showAvatars = true,
    this.avatarSize = 26,
    this.avatarRoundness = 0.6,
    this.showHeaderModel = true,
    this.showAgentModel = true,
    this.showTimestamps = true,
    this.showTokenStats = true,
  });

  static const bubbleStyles = {'paper', 'minimal', 'bubble'};
  static const densities = {'compact', 'standard', 'relaxed'};

  final String bubbleStyle;
  final String density;
  final bool showAvatars;
  final int avatarSize;
  final double avatarRoundness;
  final bool showHeaderModel;
  final bool showAgentModel;
  final bool showTimestamps;
  final bool showTokenStats;

  OxChatStyleSettings copyWith({
    String? bubbleStyle,
    String? density,
    bool? showAvatars,
    int? avatarSize,
    double? avatarRoundness,
    bool? showHeaderModel,
    bool? showAgentModel,
    bool? showTimestamps,
    bool? showTokenStats,
  }) => OxChatStyleSettings(
    bubbleStyle: bubbleStyle ?? this.bubbleStyle,
    density: density ?? this.density,
    showAvatars: showAvatars ?? this.showAvatars,
    avatarSize: avatarSize ?? this.avatarSize,
    avatarRoundness: avatarRoundness ?? this.avatarRoundness,
    showHeaderModel: showHeaderModel ?? this.showHeaderModel,
    showAgentModel: showAgentModel ?? this.showAgentModel,
    showTimestamps: showTimestamps ?? this.showTimestamps,
    showTokenStats: showTokenStats ?? this.showTokenStats,
  );

  OxChatStyleSettings readPreferences(Map<Object?, Object?> preferences) {
    bool readFlag(String key, bool fallback) => switch (preferences[key]) {
      final bool value => value,
      _ => fallback,
    };
    String? readChoice(String key, Set<String> options) {
      final value = preferences[key];
      if (value is! String) return null;
      final choice = value.trim();
      return options.contains(choice) ? choice : null;
    }

    return copyWith(
      bubbleStyle: readChoice('chatBubbleStyle', bubbleStyles),
      density: readChoice('chatDensity', densities),
      showAvatars: readFlag('showChatAvatars', showAvatars),
      avatarSize: switch (preferences['chatAvatarSize']) {
        final int size when size >= 18 && size <= 48 => size,
        _ => null,
      },
      avatarRoundness: switch (preferences['chatAvatarRoundness']) {
        final num amount when amount.isFinite => amount.toDouble().clamp(
          0.0,
          1.0,
        ),
        _ => switch (preferences['chatAvatarsCircular']) {
          final bool circular => circular ? 1.0 : 0.6,
          _ => null,
        },
      },
      showHeaderModel: readFlag('showChatHeaderModel', showHeaderModel),
      showAgentModel: readFlag('showChatAgentModel', showAgentModel),
      showTimestamps: readFlag('showChatTimestamps', showTimestamps),
      showTokenStats: readFlag('showChatTokenStats', showTokenStats),
    );
  }

  Map<String, Object> toPreferences() => {
    'chatBubbleStyle': bubbleStyle,
    'chatDensity': density,
    'showChatAvatars': showAvatars,
    'chatAvatarSize': avatarSize,
    'chatAvatarRoundness': avatarRoundness,
    'chatAvatarsCircular': avatarRoundness == 1.0,
    'showChatHeaderModel': showHeaderModel,
    'showChatAgentModel': showAgentModel,
    'showChatTimestamps': showTimestamps,
    'showChatTokenStats': showTokenStats,
  };

  Object get _values => (
    bubbleStyle,
    density,
    showAvatars,
    avatarSize,
    avatarRoundness,
    showHeaderModel,
    showAgentModel,
    showTimestamps,
    showTokenStats,
  );

  @override
  bool operator ==(Object other) =>
      other is OxChatStyleSettings && other._values == _values;

  @override
  int get hashCode => _values.hashCode;
}
