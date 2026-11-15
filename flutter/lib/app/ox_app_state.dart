import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

class OxAppState extends ChangeNotifier {
  OxAppState({
    OxThemeVariant initialTheme = OxThemeVariant.paperInk,
    String initialAgentId = 'researcher',
    String initialSessionId = 'session_09',
  })  : themeController = OxThemeController(initialTheme),
        _currentAgentId = initialAgentId,
        _currentSessionId = initialSessionId;

  final OxThemeController themeController;
  String _currentAgentId;
  String _currentSessionId;
  OxMotionConfig _motion = const OxMotionConfig();
  double _fontScale = 1.0;

  String get currentAgentId => _currentAgentId;
  String get currentSessionId => _currentSessionId;
  OxMotionConfig get motion => _motion;
  double get fontScale => _fontScale;

  void selectAgent(String id) {
    if (_currentAgentId == id) return;
    _currentAgentId = id;
    notifyListeners();
  }

  void selectSession(String id) {
    if (_currentSessionId == id) return;
    _currentSessionId = id;
    notifyListeners();
  }

  void updateMotion(OxMotionConfig next) {
    _motion = next;
    notifyListeners();
  }

  void updateFontScale(double scale) {
    _fontScale = scale.clamp(0.85, 1.35);
    notifyListeners();
  }

  @override
  void dispose() {
    themeController.dispose();
    super.dispose();
  }
}
