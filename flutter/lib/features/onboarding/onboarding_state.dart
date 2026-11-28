import 'package:material_ui/material_ui.dart';

import 'package:orionekox/core/services/ox_first_setup_progress.dart';

export 'package:orionekox/core/services/ox_first_setup_progress.dart';

@immutable
class OnboardingDraft {
  const OnboardingDraft({
    this.currentStep = OnboardingStep.openSourceNotice,
    this.acceptedOpenSource = false,
    this.acceptedLegal = false,
    this.connectionMode = ConnectionMode.apiKeyDirect,
    this.lanModelApi = false,
    this.apiProvider = 'Gemini',
    this.apiKey = '',
    this.apiBaseUrl = '',
    this.containerEndpoint = 'unix:///var/run/docker.sock',
    this.containerImage = 'ghcr.io/orionekox/runtime:latest',
    this.lanHost = 'http://10.0.2.2:8080',
    this.lanToken = '',
    this.agentName = '默认助手',
    this.agentPrompt = '保持简洁、诚实，优先核验本地与已授权上下文。',
    this.resumedFromDisk = false,
  });

  final OnboardingStep currentStep;
  final bool acceptedOpenSource;
  final bool acceptedLegal;
  final ConnectionMode connectionMode;
  final bool lanModelApi;
  bool get usesModelApi =>
      connectionMode == ConnectionMode.apiKeyDirect ||
      (connectionMode == ConnectionMode.lanService && lanModelApi);
  final String apiProvider;
  final String apiKey;
  final String apiBaseUrl;
  final String containerEndpoint;
  final String containerImage;
  final String lanHost;
  final String lanToken;
  final String agentName;
  final String agentPrompt;
  final bool resumedFromDisk;

  OnboardingDraft copyWith({
    OnboardingStep? currentStep,
    bool? acceptedOpenSource,
    bool? acceptedLegal,
    ConnectionMode? connectionMode,
    bool? lanModelApi,
    String? apiProvider,
    String? apiKey,
    String? apiBaseUrl,
    String? containerEndpoint,
    String? containerImage,
    String? lanHost,
    String? lanToken,
    String? agentName,
    String? agentPrompt,
    bool? resumedFromDisk,
  }) {
    return OnboardingDraft(
      currentStep: currentStep ?? this.currentStep,
      acceptedOpenSource: acceptedOpenSource ?? this.acceptedOpenSource,
      acceptedLegal: acceptedLegal ?? this.acceptedLegal,
      connectionMode: connectionMode ?? this.connectionMode,
      lanModelApi: lanModelApi ?? this.lanModelApi,
      apiProvider: apiProvider ?? this.apiProvider,
      apiKey: apiKey ?? this.apiKey,
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      containerEndpoint: containerEndpoint ?? this.containerEndpoint,
      containerImage: containerImage ?? this.containerImage,
      lanHost: lanHost ?? this.lanHost,
      lanToken: lanToken ?? this.lanToken,
      agentName: agentName ?? this.agentName,
      agentPrompt: agentPrompt ?? this.agentPrompt,
      resumedFromDisk: resumedFromDisk ?? this.resumedFromDisk,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'currentStep': currentStep.name,
      'acceptedOpenSource': acceptedOpenSource,
      'acceptedLegal': acceptedLegal,
      'connectionMode': connectionMode.name,
      'lanModelApi': lanModelApi,
      'apiProvider': apiProvider,
      'apiKey': apiKey,
      'apiBaseUrl': apiBaseUrl,
      'containerEndpoint': containerEndpoint,
      'containerImage': containerImage,
      'lanHost': lanHost,
      'lanToken': lanToken,
      'agentName': agentName,
      'agentPrompt': agentPrompt,
    };
  }

  factory OnboardingDraft.fromJson(Map<String, dynamic> json) {
    final stepName = json['currentStep'] as String?;
    final modeName = json['connectionMode'] as String?;
    return OnboardingDraft(
      currentStep: OnboardingStep.values.firstWhere(
        (e) => e.name == stepName,
        orElse: () => OnboardingStep.openSourceNotice,
      ),
      acceptedOpenSource: (json['acceptedOpenSource'] as bool?) ?? false,
      acceptedLegal: (json['acceptedLegal'] as bool?) ?? false,
      connectionMode: ConnectionMode.values.firstWhere(
        (e) => e.name == modeName,
        orElse: () => ConnectionMode.apiKeyDirect,
      ),
      lanModelApi: json['lanModelApi'] == true,
      apiProvider: (json['apiProvider'] as String?) ?? 'Gemini',
      apiKey: (json['apiKey'] as String?) ?? '',
      apiBaseUrl: (json['apiBaseUrl'] as String?) ?? '',
      containerEndpoint:
          (json['containerEndpoint'] as String?) ??
          'unix:///var/run/docker.sock',
      containerImage:
          (json['containerImage'] as String?) ??
          'ghcr.io/orionekox/runtime:latest',
      lanHost: (json['lanHost'] as String?) ?? 'http://10.0.2.2:8080',
      lanToken: (json['lanToken'] as String?) ?? '',
      agentName: (json['agentName'] as String?) ?? '默认助手',
      agentPrompt: (json['agentPrompt'] as String?) ?? '保持简洁、诚实，优先核验本地与已授权上下文。',
      resumedFromDisk: true,
    );
  }
}

class OnboardingController extends ChangeNotifier {
  OnboardingController({
    Map<String, dynamic>? initialSnapshot,
    this.onPersist,
    this.guided = false,
  }) : _draft = initialSnapshot != null
           ? OnboardingDraft.fromJson(initialSnapshot)
           : const OnboardingDraft() {
    if (!steps.contains(_draft.currentStep)) {
      _draft = _draft.copyWith(currentStep: OnboardingStep.openSourceNotice);
    }
  }

  OnboardingDraft _draft;
  final void Function(Map<String, dynamic> snapshot)? onPersist;
  final bool guided;

  List<OnboardingStep> get steps => guided
      ? const [
          OnboardingStep.openSourceNotice,
          OnboardingStep.permissions,
          OnboardingStep.connectionMode,
          OnboardingStep.credentials,
          OnboardingStep.firstAgent,
          OnboardingStep.ready,
        ]
      : const [
          OnboardingStep.openSourceNotice,
          OnboardingStep.legalDisclaimer,
          OnboardingStep.connectionMode,
          OnboardingStep.credentials,
          OnboardingStep.firstAgent,
          OnboardingStep.ready,
        ];

  OnboardingDraft get draft => _draft;

  int get stepIndex => steps.indexOf(_draft.currentStep);
  bool get canGoBack => stepIndex > 0;

  bool get canProceed {
    switch (_draft.currentStep) {
      case OnboardingStep.openSourceNotice:
        return _draft.acceptedOpenSource && (!guided || _draft.acceptedLegal);
      case OnboardingStep.legalDisclaimer:
        return _draft.acceptedLegal;
      case OnboardingStep.connectionMode:
      case OnboardingStep.permissions:
        return true;
      case OnboardingStep.credentials:
        switch (_draft.connectionMode) {
          case ConnectionMode.apiKeyDirect:
            return _draft.apiKey.trim().isNotEmpty;
          case ConnectionMode.localContainer:
            return _draft.containerEndpoint.trim().isNotEmpty;
          case ConnectionMode.lanService:
            return _draft.lanHost.trim().isNotEmpty;
        }
      case OnboardingStep.firstAgent:
        return _draft.agentName.trim().isNotEmpty;
      case OnboardingStep.ready:
        return true;
    }
  }

  void update(OnboardingDraft Function(OnboardingDraft current) transform) {
    _draft = transform(_draft.copyWith(resumedFromDisk: false));
    onPersist?.call(_draft.toJson());
    notifyListeners();
  }

  void next() {
    if (!canProceed) return;
    final nextIndex = stepIndex + 1;
    if (nextIndex < steps.length) {
      update((d) => d.copyWith(currentStep: steps[nextIndex]));
    }
  }

  void back() {
    final prevIndex = stepIndex - 1;
    if (prevIndex >= 0) {
      update((d) => d.copyWith(currentStep: steps[prevIndex]));
    }
  }

  void jumpTo(OnboardingStep step) {
    if (!steps.contains(step)) return;
    update((d) => d.copyWith(currentStep: step));
  }
}
