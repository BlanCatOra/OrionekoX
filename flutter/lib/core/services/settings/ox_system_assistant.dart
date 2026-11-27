import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

typedef OxSystemAssistantStatus = ({
  bool available,
  bool isDefault,
  bool canRequestRole,
});

enum OxAssistantActivationMode { text, voice }

typedef OxAssistantActivation = ({
  String id,
  OxAssistantActivationMode mode,
  String source,
  bool canReturnToCaller,
});

enum OxAssistantTileResult {
  added,
  alreadyAdded,
  notAdded,
  manual,
  unavailable,
}

abstract final class OxSystemAssistant {
  static const channel = MethodChannel('orionekox/system-assistant');

  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<OxSystemAssistantStatus?> getStatus() async {
    final data = await _invoke<Map<Object?, Object?>>('getStatus');
    if (data == null) return null;
    return (
      available: data['available'] == true,
      isDefault: data['isDefault'] == true,
      canRequestRole: data['canRequestRole'] == true,
    );
  }

  static Future<bool> requestDefault() async =>
      await _invoke<bool>('requestDefault') == true;

  static Future<bool> openSettings() async =>
      await _invoke<bool>('openSettings') == true;

  static Future<OxAssistantTileResult> requestAddTile() async {
    final result = await _invoke<String>('requestAddTile');
    return OxAssistantTileResult.values
            .where((value) => value.name == result)
            .firstOrNull ??
        OxAssistantTileResult.unavailable;
  }

  static Future<void> setDisplayName(String name) =>
      _invoke<void>('setDisplayName', name);

  static Future<bool> returnToCaller(String activationId) async =>
      await _invoke<bool>('returnToCaller', activationId) == true;

  static Future<OxAssistantActivation?> takePendingActivation() async {
    final data = await _invoke<Map<Object?, Object?>>('takePendingActivation');
    if (data == null || data['id'] is! String || data['source'] is! String) {
      return null;
    }
    final id = data['id'] as String;
    final mode = switch (data['mode']) {
      'text' => OxAssistantActivationMode.text,
      'voice' => OxAssistantActivationMode.voice,
      _ => null,
    };
    if (id.isEmpty || mode == null) return null;
    return (
      id: id,
      mode: mode,
      source: data['source'] as String,
      canReturnToCaller: data['canReturnToCaller'] == true,
    );
  }

  static Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    if (!isAndroid) return null;
    try {
      return await channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
