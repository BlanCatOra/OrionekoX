import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ox_voice_pcm.dart';

class OxLocalSpeechStatus {
  const OxLocalSpeechStatus({
    this.supported = false,
    this.installed = false,
    this.error,
  });

  final bool supported, installed;
  final String? error;

  String? get issue {
    if (error != null) return error;
    if (!supported) return OxLocalSpeech.unsupportedMessage;
    if (!installed) return '请在「语音档案」中导入 SenseVoiceSmall 模型。';
    return null;
  }
}

abstract final class OxLocalSpeech {
  static const _channel = MethodChannel('orionekox/local-speech');
  static const unsupportedMessage = '当前版本不支持本机转写。';
  static final _modelChanges = ValueNotifier(0);
  static Listenable get modelChanges => _modelChanges;

  static Future<OxLocalSpeechStatus> status() async {
    try {
      final result = await _channel.invokeMapMethod<String, Object?>('status');
      final supported = result?['supported'] == true;
      return OxLocalSpeechStatus(
        supported: supported,
        installed: supported && result?['installed'] == true,
      );
    } on MissingPluginException {
      return const OxLocalSpeechStatus();
    } on PlatformException catch (error) {
      return OxLocalSpeechStatus(error: describeError(error));
    }
  }

  static Future<void> importModel() async {
    if (await _channel.invokeMethod<bool>('importModel') == true) {
      _modelChanges.value++;
    }
  }

  static Future<void> removeModel() async {
    await _channel.invokeMethod<void>('removeModel');
    _modelChanges.value++;
  }

  static Future<String> recognize(String ticket, OxPcmAudio audio) async {
    try {
      final text = await _channel.invokeMethod<String>('recognize', {
        'ticket': ticket,
        'pcm': audio.samples,
      });
      if (text == null || text.trim().isEmpty) {
        throw const FormatException('没有识别出可发送的文字，请再说一次。');
      }
      return text.trim();
    } on MissingPluginException {
      throw const FormatException(unsupportedMessage);
    }
  }

  static Future<void> cancel(String ticket) =>
      _channel.invokeMethod<void>('cancel', {'ticket': ticket});

  static String describeError(Object error) => switch (error) {
    PlatformException(:final message) =>
      message ?? '本机转写操作失败，请重试。',
    MissingPluginException() => unsupportedMessage,
    _ => '本机转写操作失败，请重试。',
  };
}
