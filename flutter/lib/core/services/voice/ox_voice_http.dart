import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../../app/ox_providers.dart';
import '../providers/ox_deepseek_app_api.dart';
import '../providers/ox_provider_model_info.dart';
import '../providers/ox_provider_protocol.dart';
import '../providers/ox_provider_registry.dart';
import 'ox_voice_pcm.dart';

class OxSpeechSettings {
  const OxSpeechSettings(
    this.provider, {
    this.sttModel = OxAgentVoiceProfile.defaultSttModel,
    this.ttsModel = OxAgentVoiceProfile.defaultTtsModel,
    this.voice = OxAgentVoiceProfile.defaultVoice,
    this.protocol = OxSpeechProtocol.automatic,
  });
  final OxProviderConfig provider;
  final String sttModel, ttsModel, voice;
  final OxSpeechProtocol protocol;

  static const deepSeekAsr = 'tools/asr';
  static const deepSeekTts = 'tools/tts';
  static const deepSeekVoices = {'stella': 'Stella', 'tide': 'Tide'};

  static bool isDeepSeek(OxProviderConfig provider) =>
      OxDeepSeekAppApi.isOfficial(provider);

  static bool matchesModel(
    String id,
    OxProviderModelInfo? info, {
    required bool transcription,
    OxSpeechProtocol protocol = OxSpeechProtocol.openai,
  }) {
    final name = id.toLowerCase();
    if (name.contains('realtime') || name.contains('diarize')) return false;
    final inputs = info?.inputModalities;
    final outputs = info?.outputModalities;
    if (inputs != null && outputs != null) {
      return transcription
          ? inputs.contains('audio') &&
                outputs.length == 1 &&
                outputs.contains('text')
          : inputs.contains('text') &&
                !inputs.contains('audio') &&
                outputs.contains('audio');
    }
    if (transcription &&
        protocol == OxSpeechProtocol.gemini &&
        name.startsWith('gemini-') &&
        const [
          'tts',
          'image',
          'embedding',
          'live',
        ].every((tag) => !name.contains(tag))) {
      return true;
    }
    return (transcription
            ? const [
                'whisper',
                'transcri',
                'speech-to-text',
                'speech_to_text',
                'asr',
              ]
            : const ['tts', 'text-to-speech', 'text_to_speech'])
        .any(name.contains);
  }

  static OxSpeechProtocol? defaultProtocol(OxProviderConfig provider) =>
      isDeepSeek(provider)
      ? OxSpeechProtocol.deepSeek
      : switch (provider.protocol) {
          'gemini' => OxSpeechProtocol.gemini,
          'openai' || 'openai-responses' => OxSpeechProtocol.openai,
          _ => null,
        };

  static OxSpeechProtocol? resolveProtocol(
    OxProviderConfig provider,
    OxSpeechProtocol choice,
  ) =>
      choice == OxSpeechProtocol.automatic ? defaultProtocol(provider) : choice;

  OxSpeechProtocol get effectiveProtocol =>
      resolveProtocol(provider, protocol) ??
      (throw const FormatException('请选择语音服务协议。'));

  static bool supports(
    OxProviderConfig provider, {
    OxSpeechProtocol protocol = OxSpeechProtocol.automatic,
  }) =>
      provider.hasConfiguredEndpoint &&
      resolveProtocol(provider, protocol) != null;

  static OxAgentVoiceProfile profileForAgent(
    OxAppProviders providers,
    OxAgentSummary agent,
  ) {
    if (agent.voiceProfile case final profile?) return profile;
    final sharedStt = providers.sharedToolProviderFor('stt');
    final sharedTts = providers.sharedToolProviderFor('tts');
    if (sharedStt != null || sharedTts != null) {
      return OxAgentVoiceProfile(
        providerId: (sharedStt ?? sharedTts)!.id,
        sttModel: sharedStt != null ? deepSeekAsr : '',
        ttsModel: sharedTts != null ? deepSeekTts : '',
        voice: sharedTts != null ? deepSeekVoices.keys.first : '',
        speechProtocol: OxSpeechProtocol.deepSeek,
      );
    }
    final chatProvider = providers.resolveProviderForAgent(agent);
    final provider =
        chatProvider != null && defaultProtocol(chatProvider) != null
        ? chatProvider
        : providers.providers.where(supports).firstOrNull ??
              providers.providers
                  .where((p) => defaultProtocol(p) != null)
                  .firstOrNull;
    return OxAgentVoiceProfile(
      providerId: provider?.id ?? '',
      sttModel: '',
      ttsModel: '',
      voice: '',
    );
  }

  static OxSpeechSettings? forAgent(OxAppProviders providers, String agentId) {
    final agent = providers.activeAgentById(agentId);
    if (agent == null) return null;
    final profile = profileForAgent(providers, agent);
    if (!profile.isComplete || !profile.hasSynthesis) return null;
    final provider = providers.providers
        .where((provider) => provider.id == profile.providerId)
        .firstOrNull;
    if (provider == null ||
        !supports(provider, protocol: profile.speechProtocol))
      return null;
    return OxSpeechSettings(
      provider,
      sttModel: profile.sttModel,
      ttsModel: profile.ttsModel,
      voice: profile.voice,
      protocol: profile.speechProtocol,
    );
  }

  Uri endpoint(String action) {
    if (effectiveProtocol == OxSpeechProtocol.deepSeek) {
      return OxDeepSeekAppApi.endpoint(
        provider,
        action == 'transcriptions' ? 'asr' : 'tts',
      );
    }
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
    switch (effectiveProtocol) {
      case OxSpeechProtocol.gemini:
        final models = parts.indexOf('models');
        if (models >= 0) parts.removeRange(models, parts.length);
        if (parts.isEmpty) parts.add('v1beta');
        if (parts.last != 'interactions') parts.add('interactions');
      case OxSpeechProtocol.automatic:
      case OxSpeechProtocol.openai:
      case OxSpeechProtocol.deepSeek:
        parts.addAll(['audio', action]);
    }
    return appendQueryKeyIfNeeded(
      base.replace(pathSegments: parts),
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
  ) => _request(
    config,
    config.endpoint(path),
    path == 'speech' ? '语音合成' : '语音转写',
    limit,
    body: body,
    contentType: type,
  );

  Future<Uint8List> _request(
    OxSpeechSettings config,
    Uri uri,
    String operation,
    int limit, {
    Uint8List? body,
    String? contentType,
  }) async {
    if (_closed) throw const FormatException('语音请求已取消。');
    final request = await _client
        .openUrl(body == null ? 'GET' : 'POST', uri)
        .timeout(const Duration(seconds: 20));
    if (_closed) {
      request.abort();
      throw const FormatException('语音请求已取消。');
    }
    request.followRedirects = false;
    final p = config.provider;
    final auth = config.effectiveProtocol == OxSpeechProtocol.deepSeek
        ? OxDeepSeekAppApi.headers(p)
        : OxProviderRegistry.resolve(p.protocol).buildAuthHeaders(
            apiKey: p.apiKey,
            authTypeOverride: p.authType,
            headerName: p.authHeaderName,
            customHeaders: p.customHeaders,
          );
    auth.forEach(request.headers.set);
    if (config.effectiveProtocol == OxSpeechProtocol.gemini) {
      request.headers.set('Api-Revision', '2026-05-20');
    }
    if (body != null) {
      request.headers.set(HttpHeaders.contentTypeHeader, contentType!);
      request.contentLength = body.length;
      request.add(body);
    }
    final timeout = Duration(seconds: p.timeoutSec.clamp(10, 180));
    final response = await request.close().timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw FormatException('${operation}失败（HTTP ${response.statusCode}）。');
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

  Future<Map<String, String>> listGeminiVoices(OxSpeechSettings config) async {
    if (config.effectiveProtocol != OxSpeechProtocol.gemini) {
      throw const FormatException('请选择 Gemini 语音协议。');
    }
    final interactions = config.endpoint('speech');
    final base = interactions.replace(
      pathSegments: [
        ...interactions.pathSegments.take(interactions.pathSegments.length - 1),
        'voices',
      ],
    );
    final voices = <String, String>{};
    final cursors = <String>{};
    String? cursor;
    for (var page = 0; page < 8; page++) {
      final uri = base.replace(
        queryParameters: {
          ...base.queryParametersAll,
          'page_size': '50',
          if (cursor != null) 'page_token': cursor,
        },
      );
      final bytes = await _request(config, uri, '读取音色', 512 * 1024);
      final payload = jsonDecode(utf8.decode(bytes));
      if (payload is! Map || payload['voices'] is! List) {
        throw const FormatException('Gemini 未返回可读取的音色目录。');
      }
      for (final voice in (payload['voices'] as List).whereType<Map>()) {
        final name = voice['voice_id'] ?? voice['id'] ?? voice['name'];
        final label = voice['display_name'] ?? voice['displayName'];
        if (name is String && name.trim().isNotEmpty && name.length <= 256) {
          voices[name.split('/').last] =
              label is String && label.trim().isNotEmpty ? label : name;
        }
      }
      final next = payload['next_page_token'] ?? payload['nextPageToken'];
      if (next is! String || next.isEmpty || !cursors.add(next)) break;
      cursor = next;
    }
    return Map.unmodifiable(voices);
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
    if (config.effectiveProtocol == OxSpeechProtocol.gemini) {
      final response = await _postJson(config, 'transcriptions', {
        'model': config.sttModel,
        'input': [
          {
            'type': 'text',
            'text':
                'Transcribe the audio verbatim in its original language. '
                'Return only the transcript, or an empty string for silence.',
          },
          {
            'type': 'audio',
            'mime_type': 'audio/wav',
            'data': base64Encode(audio.toWav()),
          },
        ],
        'store': false,
      }, 256 * 1024);
      return _geminiOutput(
        response,
        'text',
      ).map((part) => part['text']).whereType<String>().join().trim();
    }
    final boundary =
        'ox-${Random.secure().nextInt(1 << 32).toRadixString(16)}-${DateTime.now().microsecondsSinceEpoch}';
    final out = BytesBuilder(copy: false);
    void line(String value) => out.add(utf8.encode('$value\r\n'));
    for (final item in {
      if (config.effectiveProtocol != OxSpeechProtocol.deepSeek) ...{
        'model': config.sttModel,
        'response_format': 'json',
      },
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
    final protocol = config.effectiveProtocol;
    if (protocol == OxSpeechProtocol.gemini) {
      final response = await _postJson(config, 'speech', {
        'model': config.ttsModel,
        'input': [
          {'type': 'text', 'text': text},
        ],
        'response_format': {'type': 'audio', 'mime_type': 'audio/wav'},
        'generation_config': {
          'speech_config': [
            {'voice': config.voice},
          ],
        },
        'store': false,
      }, OxPcmAudio.maxWavBytes * 4 ~/ 3 + 65536);
      final audio = _geminiOutput(
        response,
        'audio',
      ).map((part) => part['data']).whereType<String>().lastOrNull;
      if (audio == null || audio.isEmpty) {
        throw const FormatException('Gemini 未返回可播放的音频。');
      }
      return OxPcmAudio.readWav(base64Decode(audio));
    }
    final response = await _postJson(
      config,
      'speech',
      protocol == OxSpeechProtocol.deepSeek
          ? {'text': text, 'voice_id': config.voice, 'format': 'wav'}
          : {
              'model': config.ttsModel,
              'voice': config.voice,
              'input': text,
              'response_format': 'wav',
            },
      OxPcmAudio.maxWavBytes,
    );
    return OxPcmAudio.readWav(response);
  }

  Future<Uint8List> _postJson(
    OxSpeechSettings config,
    String action,
    Map<String, Object> values,
    int limit,
  ) => _post(
    config,
    action,
    'application/json',
    utf8.encode(jsonEncode(values)),
    limit,
  );

  static Iterable<Map> _geminiOutput(Uint8List response, String type) sync* {
    final value = jsonDecode(utf8.decode(response));
    if (value is! Map || value['steps'] is! List) {
      throw const FormatException('Gemini 未返回可读取的语音结果。');
    }
    for (final step in (value['steps'] as List).whereType<Map>()) {
      final parts = step['content'];
      if (step['type'] != 'model_output' || parts is! List) continue;
      yield* parts.whereType<Map>().where((part) => part['type'] == type);
    }
  }
}
