import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

typedef OxSystemAssistantStatus = ({
  bool available,
  bool isDefault,
  bool canRequestRole,
  OxAssistantSettingsEntry? settingsEntry,
  bool? roleRequestAvailable,
});

enum OxAssistantSettingsEntry { assistant, defaultApps }

enum OxAssistantActivationMode { text, voice }

enum OxAssistantVolumeKey { off, up, down }

enum OxAssistantPresentation { floating, fullscreen }

typedef OxAssistantActivation = ({
  String id,
  OxAssistantActivationMode mode,
  String source,
  bool canReturnToCaller,
  String? sessionId,
});

enum OxAssistantTileResult {
  added,
  alreadyAdded,
  notAdded,
  manual,
  unavailable,
}

enum OxWakeState {
  stopped,
  requestingPermission,
  starting,
  listening,
  paused,
  detected,
  error,
}

enum OxWakeNotificationTarget { app, listening, detected }

typedef OxWakeNotificationAccess = ({bool app, bool listening, bool detected});

typedef OxWakeStatus = ({
  OxWakeState state,
  String? wakePhrase,
  String? wakePronunciation,
  String? reason,
  OxWakeNotificationAccess? notificationAccess,
});

typedef OxWakePhrase = ({String phrase, String pronunciation});
typedef OxWakePhraseResult = ({OxWakePhrase? value, String? message});

abstract final class OxSystemAssistant {
  static const channel = MethodChannel('orionekox/system-assistant');
  static const replyChannel = MethodChannel('orionekox/assistant-reply');
  static final _wakeChanges = ValueNotifier<int>(0);

  static ValueListenable<int> get wakeStatusChanges => _wakeChanges;
  static void notifyWakeStatusChanged() => _wakeChanges.value++;

  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<OxSystemAssistantStatus?> getStatus() async {
    final data = await _invoke<Map<Object?, Object?>>('getStatus');
    if (data == null) return null;
    return (
      available: data['available'] == true,
      isDefault: data['isDefault'] == true,
      canRequestRole: data['canRequestRole'] == true,
      settingsEntry: switch (data['settingsEntry']) {
        'assistant' => OxAssistantSettingsEntry.assistant,
        'defaultApps' => OxAssistantSettingsEntry.defaultApps,
        _ => null,
      },
      roleRequestAvailable: switch (data['roleRequestAvailable']) {
        final bool available => available,
        _ => null,
      },
    );
  }

  static Future<bool> requestDefault() async =>
      await _invoke<bool>('requestDefault') == true;

  static Future<bool> openSettings() async =>
      await _invoke<bool>('openSettings') == true;

  static Future<OxAssistantPresentation?> getPresentation() async {
    final value = await _invoke<String>('getPresentation');
    return OxAssistantPresentation.values
        .where((style) => style.name == value)
        .firstOrNull;
  }

  static Future<bool> setPresentation(OxAssistantPresentation value) async =>
      await _invoke<bool>('setPresentation', value.name) == true;

  static Future<bool?> getListenOnOpen() => _invoke<bool>('getListenOnOpen');

  static Future<bool> setListenOnOpen(bool value) async =>
      await _invoke<bool>('setListenOnOpen', value) == true;

  static Future<bool> previewPresentation() async =>
      await _invoke<bool>('previewPresentation') == true;

  static Future<Map<String, Object?>> phoneSystem(
    String action, {
    int? value,
    bool? enabled,
    String? query,
    String? packageName,
    String? assistantRequestId,
  }) async {
    final arguments = {
      'action': action,
      'value': ?value,
      'enabled': ?enabled,
      'query': ?query,
      'package_name': ?packageName,
    };
    if (assistantRequestId != null) {
      try {
        final response = await replyChannel.invokeMapMethod<String, Object?>(
          'phoneSystem',
          {'id': assistantRequestId, ...arguments},
        );
        if (response == null) return const {'status': 'unavailable'};
        if (response['status'] != 'continue_in_chat') return response;
      } on MissingPluginException {
        return const {'status': 'unavailable'};
      } on PlatformException {
        return const {'status': 'unavailable'};
      }
    }
    final result = await _invoke<Map<Object?, Object?>>('phoneSystem', arguments);
    return result == null
        ? const {'status': 'unavailable'}
        : Map<String, Object?>.from(result);
  }

  static Future<({OxAssistantVolumeKey key, bool enabled})?>
  getVolumeShortcut() async {
    final value = await _invoke<Map<Object?, Object?>>('getVolumeShortcut');
    if (value == null) return null;
    return (
      key:
          OxAssistantVolumeKey.values
              .where((key) => key.name == value['key'])
              .firstOrNull ??
          OxAssistantVolumeKey.off,
      enabled: value['enabled'] == true,
    );
  }

  static Future<bool> setVolumeShortcut(OxAssistantVolumeKey key) async =>
      await _invoke<bool>('setVolumeShortcut', key.name) == true;

  static Future<bool> openVolumeShortcutSettings() async =>
      await _invoke<bool>('openVolumeShortcutSettings') == true;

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

  static Future<OxWakeStatus?> getWakeStatus() async {
    final data = await _invoke<Map<Object?, Object?>>('getWakeStatus');
    if (data == null || data['available'] != true) return null;
    final state = OxWakeState.values
        .where((value) => value.name == data['state'])
        .firstOrNull;
    if (state == null) return null;
    return (
      state: state,
      wakePhrase: data['wakePhrase'] is String
          ? data['wakePhrase'] as String
          : null,
      wakePronunciation: data['wakePronunciation'] is String
          ? data['wakePronunciation'] as String
          : null,
      reason: data['reason'] is String ? data['reason'] as String : null,
      notificationAccess: switch ((
        data['appNotificationsAllowed'],
        data['listeningNotificationsAllowed'],
        data['detectionNotificationsAllowed'],
      )) {
        (bool app, bool listening, bool detected) => (
          app: app,
          listening: listening,
          detected: detected,
        ),
        _ => null,
      },
    );
  }

  static Future<bool> openWakeNotificationSettings(
    OxWakeNotificationTarget target,
  ) async => await _invoke<bool>('openWakeNotificationSettings', target.name) == true;

  static Future<bool> startWakeListening() async =>
      await _invoke<bool>('startWakeListening') == true;

  static Future<bool> pauseWakeListening() async =>
      await _invoke<bool>('pauseWakeListening') == true;

  static Future<bool> stopWakeListening() async =>
      await _invoke<bool>('stopWakeListening') == true;

  static Future<OxWakePhraseResult> previewWakePhrase(
    String phrase, {
    String? pinyin,
  }) => _wakePhraseAction('previewWakePhrase', {
    'phrase': phrase,
    'pinyin': ?pinyin,
  });

  static Future<OxWakePhraseResult> setWakePhrase(
    String phrase, {
    String? pinyin,
  }) =>
      _wakePhraseAction('setWakePhrase', {'phrase': phrase, 'pinyin': ?pinyin});

  static Future<OxWakePhraseResult> resetWakePhrase() =>
      _wakePhraseAction('resetWakePhrase');

  static Future<OxWakePhraseResult> _wakePhraseAction(
    String method, [
    Object? arguments,
  ]) async {
    final data = await _invoke<Map<Object?, Object?>>(method, arguments);
    if (data
        case {
          'ok': true,
          'phrase': final String phrase,
          'pronunciation': final String pronunciation,
        }
        when phrase.isNotEmpty && pronunciation.isNotEmpty) {
      return (
        value: (phrase: phrase, pronunciation: pronunciation),
        message: null,
      );
    }
    final message = data?['message'];
    return (
      value: null,
      message: message is String && message.isNotEmpty
          ? message
          : '暂时无法处理唤醒词，请重试。',
    );
  }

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
      sessionId: data['sessionId'] as String?,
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
