import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';

/// 等待外壳构建和 Android 获焦后，从原生队列串行领取调用。
class OxAssistantActivationInbox with WidgetsBindingObserver {
  OxAssistantActivationInbox({required this.onActivate});

  final ValueChanged<OxAssistantActivation> onActivate;
  bool _attached = false;
  bool _requested = false;
  bool _draining = false;

  static bool get inForeground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void attach() {
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
    OxSystemAssistant.channel.setMethodCallHandler((call) async {
      if (call.method == 'activationAvailable') _wake();
      if (call.method == 'wakeStatusChanged') {
        OxSystemAssistant.notifyWakeStatusChanged();
      }
    });
    _wake();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _wake();
  }

  void _wake() {
    _requested = true;
    if (!_attached || _draining || !inForeground) return;
    _draining = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) => unawaited(_drain()));
    binding.ensureVisualUpdate();
  }

  Future<void> _drain() async {
    try {
      while (_attached && _requested && inForeground) {
        _requested = false;
        final activation = await OxSystemAssistant.takePendingActivation();
        if (!_attached || !inForeground) return;
        if (activation != null) {
          onActivate(activation);
          _requested = true;
        }
      }
    } finally {
      _draining = false;
      if (_requested) _wake();
    }
  }

  void dispose() {
    _attached = false;
    WidgetsBinding.instance.removeObserver(this);
    OxSystemAssistant.channel.setMethodCallHandler(null);
  }
}
