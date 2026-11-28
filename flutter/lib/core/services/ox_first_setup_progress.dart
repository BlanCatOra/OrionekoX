enum OnboardingStep {
  openSourceNotice,
  legalDisclaimer,
  connectionMode,
  credentials,
  firstAgent,
  ready,
  permissions,
}

enum ConnectionMode { apiKeyDirect, localContainer, lanService }

/// 记录引导位置。连接凭据、模型和 Agent 配置由各自的设置页保存。
class OxFirstSetupProgress {
  const OxFirstSetupProgress({
    this.step = OnboardingStep.openSourceNotice,
    this.mode = ConnectionMode.apiKeyDirect,
    this.acceptedOpenSource = false,
    this.acceptedLegal = false,
    this.lanModelApi = false,
  });

  final OnboardingStep step;
  final ConnectionMode mode;
  final bool acceptedOpenSource;
  final bool acceptedLegal;
  final bool lanModelApi;

  static OxFirstSetupProgress? fromJson(Object? value) {
    if (value is! Map) return null;
    final step = OnboardingStep.values
        .where((item) => item.name == value['currentStep'])
        .firstOrNull;
    final mode = ConnectionMode.values
        .where((item) => item.name == value['connectionMode'])
        .firstOrNull;
    if (step == null || mode == null) return null;
    return OxFirstSetupProgress(
      step: step,
      mode: mode,
      acceptedOpenSource: value['acceptedOpenSource'] == true,
      acceptedLegal: value['acceptedLegal'] == true,
      lanModelApi: value['lanModelApi'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'currentStep': step.name,
    'connectionMode': mode.name,
    'acceptedOpenSource': acceptedOpenSource,
    'acceptedLegal': acceptedLegal,
    'lanModelApi': lanModelApi,
  };
}
