/// 模型目录公开的能力。空值表示目录未提供该字段。
class OxProviderModelInfo {
  const OxProviderModelInfo({
    this.name,
    this.contextTokens,
    this.outputTokens,
    this.tools,
    this.vision,
    this.thinking,
    this.thinkingLevels,
    this.inputModalities,
    this.outputModalities,
  });

  final String? name;
  final int? contextTokens;
  final int? outputTokens;
  final bool? tools;
  final bool? vision;
  final bool? thinking;
  final List<String>? thinkingLevels;
  final List<String>? inputModalities;
  final List<String>? outputModalities;

  Map<String, Object> toJson() => {
    'name': ?name,
    'contextTokens': ?contextTokens,
    'outputTokens': ?outputTokens,
    'tools': ?tools,
    'vision': ?vision,
    'thinking': ?thinking,
    'thinkingLevels': ?thinkingLevels,
    'inputModalities': ?inputModalities,
    'outputModalities': ?outputModalities,
  };

  factory OxProviderModelInfo.fromJson(Map json) => OxProviderModelInfo(
    name: json['name'] is String ? json['name'] as String : null,
    contextTokens: positiveInteger(json['contextTokens']),
    outputTokens: positiveInteger(json['outputTokens']),
    tools: json['tools'] is bool ? json['tools'] as bool : null,
    vision: json['vision'] is bool ? json['vision'] as bool : null,
    thinking: json['thinking'] is bool ? json['thinking'] as bool : null,
    thinkingLevels: stringList(json['thinkingLevels']),
    inputModalities: stringList(json['inputModalities']),
    outputModalities: stringList(json['outputModalities']),
  );

  static int? positiveInteger(Object? raw) =>
      raw is num && raw.isFinite && raw > 0 && raw.toInt() == raw
      ? raw.toInt()
      : null;

  static List<String>? stringList(Object? raw) => raw is List
      ? List.unmodifiable({
          for (final value in raw.whereType<String>())
            if (value.trim().isNotEmpty) value.trim().toLowerCase(),
        })
      : null;
}
