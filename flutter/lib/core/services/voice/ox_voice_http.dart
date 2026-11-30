import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../../app/ox_providers.dart';
import '../providers/ox_provider_protocol.dart';
import '../providers/ox_provider_registry.dart';
import 'ox_voice_pcm.dart';

class OxSpeechSettings {
  const OxSpeechSettings(
    this.provider, {
    this.sttModel = OxAgentVoiceProfile.defaultSttModel,
    this.ttsModel = OxAgentVoiceProfile.defaultTtsModel,
    this.voice = OxAgentVoiceProfile.defaultVoice,
  });
  final OxProviderConfig provider;
  final String sttModel, ttsModel, voice;

  static bool acceptsProvider(OxProviderConfig p) =>
      p.protocol == 'openai' || p.protocol == 'openai-responses';

  static bool supports(OxProviderConfig p) =>
      p.isConfigured && acceptsProvider(p);

  static OxAgentVoiceProfile profileForAgent(
    OxAppProviders providers,
    OxAgentSummary agent,
  ) {
    if (agent.voiceProfile case final profile?) return profile;
    final chatProvider = providers.resolveProviderForAgent(agent);
    final provider = chatProvider != null && supports(chatProvider)
        ? chatProvider
        : providers.providers.where(supports).firstOrNull;
    return OxAgentVoiceProfile(providerId: provider?.id ?? '');
  }

  static OxSpeechSettings? forAgent(OxAppProviders providers, String agentId) {
    final agent = providers.activeAgentById(agentId);
    if (agent == null) return null;
    final profile = profileForAgent(providers, agent);
    if (!profile.isComplete || !profile.hasSynthesis) return null;
    final provider = providers.providers
        .where((provider) => provider.id == profile.providerId)
        .firstOrNull;
    if (provider == null || !supports(provider)) return null;
    return OxSpeechSettings(
      provider,
      sttModel: profile.sttModel,
      ttsModel: profile.ttsModel,
      voice: profile.voice,
    );
  }

  Uri endpoint(String action) {
    final base = Uri.tryParse(provider.endpoint.trim());
    if (base == null ||
        !{'https', 'http'}.contains(base.scheme) ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasFragment) {
      throw const FormatException('语音服务地址无效。');
    }
    final parts = base.pathSegments.where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2 &&
        parts[parts.length - 2] == 'chat' &&
        parts.last == 'completions') {
      parts.removeRange(parts.length - 2, parts.length);
    } else if (parts.isNotEmpty && parts.last == 'responses') {
      parts.removeLast();
    }
    return appendQueryKeyIfNeeded(
      base.replace(pathSegments: [...parts, 'audio', action]),
      apiKey: provider.apiKey,
      authTypeOverride: provider.authType,
    );
  }

  String get destination {
    final uri = endpoint('transcriptions');
    return uri.authority;
  }
}

abstract interface class OxSpeechTransport {
  Future<String> transcribe(OxSpeechSettings config, OxPcmAudio microphone);
  Future<OxPcmAudio> synthesize(OxSpeechSettings config, String text);
  void close();
}

/// 每次录音单独拥有 HTTP client，结束后关闭连接即可丢弃迟到的转写或合成。
class OxVoiceHttp implements OxSpeechTransport {
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  bool _closed = false;
  @override
  void close() {
    _closed = true;
    _client.close(force: true);
  }

  Future<Uint8List> _post(
    OxSpeechSettings config,
    String path,
    String type,
    Uint8List body,
    int limit,
  ) async {
    if (_closed) throw const FormatException('语音请求已取消。');
    final request = await _client
        .postUrl(config.endpoint(path))
        .timeout(const Duration(seconds: 20));
    if (_closed) {
      request.abort();
      throw const FormatException('语音请求已取消。');
    }
    request.followRedirects = false;
    final p = config.provider;
    final auth = OxProviderRegistry.resolve(p.protocol).buildAuthHeaders(
      apiKey: p.apiKey,
      authTypeOverride: p.authType,
      headerName: p.authHeaderName,
      customHeaders: p.customHeaders,
    );
    auth.forEach(request.headers.set);
    request.headers.set(HttpHeaders.contentTypeHeader, type);
    request.contentLength = body.length;
    request.add(body);
    final timeout = Duration(seconds: p.timeoutSec.clamp(10, 180));
    final response = await request.close().timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw FormatException(
        '${path == 'speech' ? '语音合成' : '语音转写'}失败（HTTP ${response.statusCode}）。',
      );
    }
    if (response.contentLength > limit) {
      throw const FormatException('语音服务返回的数据超过读取上限。');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(timeout)) {
      if (_closed) throw const FormatException('语音请求已取消。');
      if (bytes.length + chunk.length > limit) {
        throw const FormatException('语音服务返回的数据超过读取上限。');
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  @override
  Future<String> transcribe(
    OxSpeechSettings config,
    OxPcmAudio microphone,
  ) async {
    final text = await _transcriptionText(config, microphone);
    if (text == null || text.isEmpty) {
      throw const FormatException('转写服务没有返回可发送的文字。');
    }
    return text;
  }

  /// 空白正文表示没有识别结果，供逐段音频转写跳过。
  Future<String> transcribeSegment(
    OxSpeechSettings config,
    OxPcmAudio audio,
  ) async {
    final text = await _transcriptionText(config, audio);
    if (text == null) {
      throw const FormatException('转写服务没有返回有效的文字。');
    }
    return text;
  }

  Future<String?> _transcriptionText(
    OxSpeechSettings config,
    OxPcmAudio audio,
  ) async {
    final boundary =
        'ox-${Random.secure().nextInt(1 << 32).toRadixString(16)}-${DateTime.now().microsecondsSinceEpoch}';
    final out = BytesBuilder(copy: false);
    void line(String value) => out.add(utf8.encode('$value\r\n'));
    for (final item in {
      'model': config.sttModel,
      'response_format': 'json',
    }.entries) {
      line('--$boundary');
      line('Content-Disposition: form-data; name="${item.key}"');
      line('');
      line(item.value);
    }
    line('--$boundary');
    line('Content-Disposition: form-data; name="file"; filename="speech.wav"');
    line('Content-Type: audio/wav');
    line('');
    out.add(audio.toWav());
    line('');
    line('--$boundary--');
    final response = await _post(
      config,
      'transcriptions',
      'multipart/form-data; boundary=$boundary',
      out.takeBytes(),
      256 * 1024,
    );
    final value = jsonDecode(utf8.decode(response));
    final text = value is Map ? value['text'] : null;
    return text is String ? text.trim() : null;
  }

  @override
  Future<OxPcmAudio> synthesize(OxSpeechSettings config, String text) async {
    final response = await _post(
      config,
      'speech',
      'application/json',
      Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'model': config.ttsModel,
            'voice': config.voice,
            'input': text,
            'response_format': 'wav',
          }),
        ),
      ),
      OxPcmAudio.maxWavBytes,
    );
    return OxPcmAudio.readWav(response);
  }
}
