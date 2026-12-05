import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';

enum OxBootPhase { coldStart, restoringState, ready }

class OxLifecycleCoordinator with WidgetsBindingObserver {
  OxLifecycleCoordinator({
    required this.router,
    required this.providers,
    this.onSaveSnapshot,
    this.onRestoreSnapshot,
    this.onBackground,
    this.onForegroundChanged,
  });

  final OxRouter router;
  final OxAppProviders providers;
  final void Function(Map<String, String> snapshot)? onSaveSnapshot;
  final Map<String, String>? Function()? onRestoreSnapshot;
  final VoidCallback? onBackground;
  final ValueChanged<bool>? onForegroundChanged;

  OxBootPhase phase = OxBootPhase.coldStart;
  bool inForeground = true;

  static Future<void> moveAndroidTaskToBack() async {
    try {
      await const MethodChannel('orionekox/lifecycle')
          .invokeMethod<bool>('moveTaskToBack');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  static Future<void> hideAndroidKeyboard() async {
    try {
      await const MethodChannel('orionekox/lifecycle')
          .invokeMethod<bool>('hideKeyboard');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  void attach() {
    WidgetsBinding.instance.addObserver(this);
    _restoreLastPosition();
    if (WidgetsBinding.instance.lifecycleState case final state?) {
      _updateForeground(state);
    }
  }

  void detach() {
    WidgetsBinding.instance.removeObserver(this);
  }

  void _restoreLastPosition() {
    phase = OxBootPhase.restoringState;
    final snap = onRestoreSnapshot?.call();
    if (snap != null) {
      final agent = snap['agentId'];
      final session = snap['sessionId'];
      final tabName = snap['tab'];
      if (agent != null) providers.setAgent(agent);
      if (session != null) providers.setSession(session);
      if (tabName != null) {
        final tab = OxMainTab.values.firstWhere(
          (t) => t.name == tabName,
          orElse: () => OxMainTab.chat,
        );
        router.switchTab(tab);
      }
    }
    phase = OxBootPhase.ready;
  }

  void persistNow() {
    onSaveSnapshot?.call(<String, String>{
      'agentId': providers.currentAgentId,
      'sessionId': providers.currentSessionId,
      'tab': router.tab.name,
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _updateForeground(state);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      persistNow();
      if (state == AppLifecycleState.paused) onBackground?.call();
    }
  }

  void _updateForeground(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (inForeground == foreground) return;
    inForeground = foreground;
    onForegroundChanged?.call(foreground);
  }
}
