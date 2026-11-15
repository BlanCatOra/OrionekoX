import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

enum OxLinkHealth { connected, degraded, offline }

@immutable
class OxConnectionSummary {
  const OxConnectionSummary({
    this.modelService = OxLinkHealth.connected,
    this.containerRuntime = OxLinkHealth.connected,
    this.lanHost = OxLinkHealth.degraded,
  });

  final OxLinkHealth modelService;
  final OxLinkHealth containerRuntime;
  final OxLinkHealth lanHost;

  OxConnectionSummary copyWith({
    OxLinkHealth? modelService,
    OxLinkHealth? containerRuntime,
    OxLinkHealth? lanHost,
  }) {
    return OxConnectionSummary(
      modelService: modelService ?? this.modelService,
      containerRuntime: containerRuntime ?? this.containerRuntime,
      lanHost: lanHost ?? this.lanHost,
    );
  }
}

class OxAppProviders extends ChangeNotifier {
  OxAppProviders({
    OxThemeVariant initialTheme = OxThemeVariant.obsidianGlass,
    this.persistence,
  }) : themeController = OxThemeController(initialTheme) {
    themeController.addListener(_handleThemeChanged);
  }

  final OxThemeController themeController;
  final OxPersistenceService? persistence;

  String _currentAgentId = 'researcher';
  String _currentSessionId = 'session_main';
  OxConnectionSummary _connections = const OxConnectionSummary();
  OxMotionConfig _motion = const OxMotionConfig();
  double _fontScale = 1.0;
  bool _highContrast = false;
  double _backgroundIntensity = 1.0;
  String _terminalDraft = '';

  String get currentAgentId => _currentAgentId;
  String get currentSessionId => _currentSessionId;
  OxConnectionSummary get connections => _connections;
  OxMotionConfig get motion => _motion;
  double get fontScale => _fontScale;
  bool get highContrast => _highContrast;
  double get backgroundIntensity => _backgroundIntensity;
  String get terminalDraft => _terminalDraft;

  void _handleThemeChanged() {
    persistNow();
    notifyListeners();
  }

  void restoreFromDisk() {
    final data = persistence?.loadSync();
    if (data == null || data.isEmpty) return;

    final themeName = data['theme'] as String?;
    if (themeName != null) {
      final matched = OxThemeVariant.values.firstWhere(
        (v) => v.name == themeName,
        orElse: () => themeController.value,
      );
      themeController.select(matched);
    }
    if (data['agentId'] is String) {
      _currentAgentId = data['agentId'] as String;
    }
    if (data['sessionId'] is String) {
      _currentSessionId = data['sessionId'] as String;
    }
    if (data['fontScale'] is num) {
      _fontScale = (data['fontScale'] as num).toDouble().clamp(0.85, 1.35);
    }
    if (data['highContrast'] is bool) {
      _highContrast = data['highContrast'] as bool;
    }
    if (data['backgroundIntensity'] is num) {
      _backgroundIntensity =
          (data['backgroundIntensity'] as num).toDouble().clamp(0.0, 1.0);
    }
    if (data['terminalDraft'] is String) {
      _terminalDraft = data['terminalDraft'] as String;
    }
    notifyListeners();
  }

  void persistNow() {
    persistence?.saveSync(<String, dynamic>{
      'theme': themeController.value.name,
      'agentId': _currentAgentId,
      'sessionId': _currentSessionId,
      'fontScale': _fontScale,
      'highContrast': _highContrast,
      'backgroundIntensity': _backgroundIntensity,
      'terminalDraft': _terminalDraft,
    });
  }

  void setAgent(String id) {
    if (_currentAgentId == id) return;
    _currentAgentId = id;
    persistNow();
    notifyListeners();
  }

  void setSession(String id) {
    if (_currentSessionId == id) return;
    _currentSessionId = id;
    persistNow();
    notifyListeners();
  }

  void updateConnections(OxConnectionSummary next) {
    _connections = next;
    notifyListeners();
  }

  void updateMotion(OxMotionConfig next) {
    _motion = next;
    notifyListeners();
  }

  void updateFontScale(double scale) {
    final clamped = scale.clamp(0.85, 1.35);
    if ((_fontScale - clamped).abs() < 0.005) return;
    _fontScale = clamped;
    persistNow();
    notifyListeners();
  }

  void updateHighContrast(bool enabled) {
    if (_highContrast == enabled) return;
    _highContrast = enabled;
    persistNow();
    notifyListeners();
  }

  void updateBackgroundIntensity(double intensity) {
    final clamped = intensity.clamp(0.0, 1.0);
    if ((_backgroundIntensity - clamped).abs() < 0.01) return;
    _backgroundIntensity = clamped;
    persistNow();
    notifyListeners();
  }

  void updateTerminalDraft(String draft) {
    _terminalDraft = draft;
    persistNow();
  }

  @override
  void dispose() {
    themeController.removeListener(_handleThemeChanged);
    themeController.dispose();
    super.dispose();
  }
}
