/// 一个请求中由 Provider 报告的累计用量。缺省字段可由同一请求的后续事件补齐。
class OxProviderUsage {
  const OxProviderUsage({
    this.prompt,
    this.completion,
    this.cacheRead,
    this.cacheWrite,
    this.toolPrompt,
    this.thinking,
  });

  final int? prompt;
  final int? completion;
  final int? cacheRead;
  final int? cacheWrite;
  final int? toolPrompt;
  final int? thinking;

  int? get inputTokens => prompt == null
      ? null
      : prompt! + (cacheRead ?? 0) + (cacheWrite ?? 0) + (toolPrompt ?? 0);
  int? get outputTokens =>
      completion == null ? null : completion! + (thinking ?? 0);

  OxProviderUsage updated(OxProviderUsage next) => OxProviderUsage(
    prompt: next.prompt ?? prompt,
    completion: next.completion ?? completion,
    cacheRead: next.cacheRead ?? cacheRead,
    cacheWrite: next.cacheWrite ?? cacheWrite,
    toolPrompt: next.toolPrompt ?? toolPrompt,
    thinking: next.thinking ?? thinking,
  );

  static OxProviderUsage? read(
    Object? raw, {
    required String input,
    required String output,
    String? cacheRead,
    String? cacheWrite,
    String? toolPrompt,
    String? thinking,
  }) {
    if (raw is! Map) return null;
    int? count(String? key) {
      final value = key == null ? null : raw[key];
      return value is int && value >= 0 ? value : null;
    }

    final usage = OxProviderUsage(
      prompt: count(input),
      completion: count(output),
      cacheRead: count(cacheRead),
      cacheWrite: count(cacheWrite),
      toolPrompt: count(toolPrompt),
      thinking: count(thinking),
    );
    return usage.prompt == null &&
            usage.completion == null &&
            usage.cacheRead == null &&
            usage.cacheWrite == null &&
            usage.toolPrompt == null &&
            usage.thinking == null
        ? null
        : usage;
  }
}
