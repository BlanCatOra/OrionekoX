import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_voice_chain_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/voice/ox_voice_audio.dart';
import 'package:orionekox/core/services/voice/ox_voice_http.dart';
import 'package:orionekox/core/services/voice/ox_voice_pcm.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/ox_voice_conversation.dart';
import 'package:orionekox/features/chat/voice_call_page.dart';
import 'package:orionekox/main.dart';

Uint8List _samples(int count, {int amplitude = 5000, int offset = 0}) {
  final bytes = Uint8List(count * 2);
  final data = ByteData.sublistView(bytes);
  for (var i = 0; i < count; i++) {
    data.setInt16(i * 2, offset + (i.isEven ? amplitude : -amplitude), Endian.little);
  }
  return bytes;
}

void _mockLocalSpeech(Future<Object?> Function(MethodCall) handler) {
  const channel = MethodChannel('orionekox/local-speech');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

class _LoopbackHttp extends HttpOverrides {}

class _Audio implements OxVoiceAudio {
  bool denied = false;
  final frames = <void Function(Uint8List)>[];
  final losses = <void Function(String)>[];
  final stopped = <String>[];
  final plays = <OxPcmAudio>[];
  Completer<void>? playback;
  Completer<void>? opening;
  Completer<void>? release;
  @override
  String get inputDescription => '测试输入';

  @override
  Future<void> capture(
    String ticket,
    void Function(Uint8List) frame,
    void Function(String) lost,
  ) async {
    if (denied) {
      throw PlatformException(code: 'VOICE_PERMISSION', message: '没有麦克风权限');
    }
    frames.add(frame);
    losses.add(lost);
    await opening?.future;
  }

  @override
  Future<void> endCapture(String ticket) async {}
  @override
  Future<void> play(
    String ticket,
    OxPcmAudio audio,
    void Function(String) lost,
  ) async {
    plays.add(audio);
    losses.add(lost);
    await playback?.future;
  }

  @override
  Future<void> cancel(String ticket) async {
    stopped.add(ticket);
    await release?.future;
  }

  @override
  void dispose() {}
}

class _Speech implements OxSpeechTransport {
  final words = <String>[];
  final recordings = <OxPcmAudio>[];
  final requested = Completer<void>(), synthesizing = Completer<void>();
  Completer<String>? recognition;
  Completer<OxPcmAudio>? synthesis;
  final clip = OxPcmAudio(_samples(320), rate: 24000);
  String transcript = 'voice question';
  bool closed = false;
  @override
  Future<String> transcribe(
    OxSpeechSettings config,
    OxPcmAudio microphone,
  ) async {
    expect(microphone.frames, greaterThanOrEqualTo(960));
    recordings.add(microphone);
    requested.complete();
    return await recognition?.future ?? transcript;
  }

  @override
  Future<OxPcmAudio> synthesize(OxSpeechSettings config, String text) async {
    words.add(text);
    if (!synthesizing.isCompleted) synthesizing.complete();
    return await synthesis?.future ?? clip;
  }

  @override
  void close() {
    closed = true;
  }
}

class _Room {
  _Room(
    String endpoint, {
    OxChatStreamService? streamService,
    OxVoiceAudio? channelAudio,
    OxAgentVoiceProfile? profile,
    bool configureVoice = true,
  }) {
    directory = Directory.systemTemp.createTempSync('ox_voice_test_');
    final persistence = OxPersistenceService(
      filePath: '${directory.path}/state.json',
    );
    persistence.saveSync({
      'activeProviderId': 'voice-source',
      'agentId': 'voice-agent',
      'sessionId': 'voice-room',
      'builtinToolsEnabled': false,
      'providers': [
        {
          'id': 'voice-source',
          'name': 'Speech service',
          'endpoint': endpoint,
          'protocol': 'openai',
          'authType': 'none',
          'models': ['chat-model'],
          'selectedModel': 'chat-model',
        },
      ],
      'agents': [
        {
          'id': 'voice-agent',
          'name': 'Agent A',
          'providerId': 'voice-source',
          'modelId': 'chat-model',
          if (configureVoice || profile != null)
            'voiceProfile': (profile ?? const OxAgentVoiceProfile(providerId: 'voice-source')).toJson(),
        },
      ],
      'chatSessions': [
        {
          'id': 'voice-room',
          'title': 'Voice room',
          'agentId': 'voice-agent',
          'updatedAt': '',
        },
      ],
      'chatMessages': {'voice-room': []},
    });
    providers = OxAppProviders(persistence: persistence)..restoreFromDisk();
    chat = OxChatRuntimeController(
      appProviders: providers,
      persistence: persistence,
      seedInitialDemo: false,
      streamService: streamService,
    );
    settings = OxSpeechSettings(
      providers.providers.singleWhere((p) => p.id == 'voice-source'),
    );
    conversation = OxVoiceConversation(
      chat,
      providers,
      audio: channelAudio ?? audio,
      transport: () => speech.removeAt(0),
    );
  }
  late final Directory directory;
  late final OxAppProviders providers;
  late final OxChatRuntimeController chat;
  late final OxSpeechSettings settings;
  late final OxVoiceConversation conversation;
  final audio = _Audio();
  final speech = <_Speech>[];

  Future<void> listen() async {
    await conversation.start(OxSpeechSettings.forAgent(providers, 'voice-agent'));
    expect(conversation.phase, OxVoicePhase.recording);
    audio.frames.last(_samples(1600));
  }

  void dispose({bool callDisposed = false}) {
    if (!callDisposed) conversation.dispose();
    chat.dispose();
    providers.dispose();
    directory.deleteSync(recursive: true);
  }
}

class _ReplyStream extends OxChatStreamService {
  @override
  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String, String) onDelta,
    required FutureOr<void> Function(String) onDone,
    required void Function(String, String) onError,
    void Function(String, String)? onThinking,
    void Function(String, OxStreamToolCallDelta)? onToolCall,
  }) async {
    onDelta(sessionId, 'First sentence. Second sentence.');
    await onDone(sessionId);
  }
}

class _ToolReplyStream extends OxChatStreamService {
  static const toolName = 'catalog_lookup';
  final continuation = Completer<void>();
  final executed = <String>[];
  int requests = 0;

  void registerTool(OxAppProviders providers) {
    providers.toolRegistry.upsert(
      const OxToolSpec(
        name: toolName,
        description: '查询目录条目',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.ask,
      ),
    );
    providers.toolExecutor.registerHandler(toolName, (args) async {
      executed.add(args['entry'] as String);
      return '找到目录条目';
    });
  }

  @override
  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String, String) onDelta,
    required FutureOr<void> Function(String) onDone,
    required void Function(String, String) onError,
    void Function(String, String)? onThinking,
    void Function(String, OxStreamToolCallDelta)? onToolCall,
  }) async {
    if (++requests == 1) {
      onDelta(sessionId, '正在查询。');
      for (final (index, entry) in ['first', 'second'].indexed) {
        onToolCall!(
          sessionId,
          OxStreamToolCallDelta(
            index: index,
            id: entry,
            name: toolName,
            arguments: jsonEncode({'entry': entry}),
          ),
        );
      }
    } else {
      await continuation.future;
      onDelta(sessionId, '目录查询完成。');
    }
    await onDone(sessionId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('一个 Provider 的语音协议可独立配置，沿用端点和凭据', () async {
    final previousNetwork = HttpOverrides.current;
    HttpOverrides.global = _LoopbackHttp();
    addTearDown(() => HttpOverrides.global = previousNetwork);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final audio = OxPcmAudio(_samples(20), rate: 24000);
    final requests = <({String path, String method, String body, String? auth})>[];
    server.listen((request) async {
      final path = request.uri.path;
      final body = await const Utf8Decoder(allowMalformed: true)
          .bind(request)
          .join();
      requests.add((
        path: path,
        method: request.method,
        body: body,
        auth: request.headers.value('authorization'),
      ));
      if (path.endsWith('/tts')) {
        request.response.add(audio.toWav());
      } else if (path.endsWith('/asr')) {
        request.response.write('{"text":"转写结果"}');
      } else if (path.endsWith('/voices')) {
        request.response.write(jsonEncode({
          'voices': [{'name': 'voices/voice_fixture', 'displayName': '示例音色'}],
        }));
      } else {
        final input = (jsonDecode(body) as Map)['input'] as List;
        request.response.write(jsonEncode({
          'steps': [
            {
              'type': 'model_output',
              'content': [
                if (input.any((item) => item['type'] == 'audio'))
                  {'type': 'text', 'text': 'Gemini 转写'}
                else
                  {'type': 'audio', 'data': base64Encode(audio.toWav())},
              ],
            },
          ],
        }));
      }
      await request.response.close();
    });
    final provider = OxProviderConfig(
      id: 'relay',
      name: '测试服务',
      endpoint: 'http://127.0.0.1:${server.port}/relay/v1/responses',
      models: const [],
      selectedModel: '',
      protocol: 'openai-responses',
      apiKey: 'test-credential',
    );
    final transport = OxVoiceHttp();
    addTearDown(transport.close);
    const profile = OxAgentVoiceProfile(
      providerId: 'relay',
      speechProtocol: OxSpeechProtocol.deepSeek,
    );
    expect(OxAgentVoiceProfile.restore(profile.toJson()), profile);
    final deepSeek = OxSpeechSettings(provider, protocol: profile.speechProtocol, voice: 'stella');
    expect(OxSpeechSettings.supports(provider, protocol: profile.speechProtocol), isTrue);
    expect((await transport.synthesize(deepSeek, '请朗读')).samples, audio.samples);
    expect(await transport.transcribe(deepSeek, audio), '转写结果');
    expect(requests[0].path, '/relay/v1/tools/tts');
    expect(jsonDecode(requests[0].body), {'text': '请朗读', 'voice_id': 'stella', 'format': 'wav'});
    expect(requests[1].path, '/relay/v1/tools/asr');
    expect(requests[1].body, contains('name="file"'));
    expect(requests[1].body, isNot(contains('name="model"')));
    final gemini = OxSpeechSettings(
      provider.copyWith(endpoint: 'http://127.0.0.1:${server.port}/relay/v1beta'),
      protocol: OxSpeechProtocol.gemini,
      sttModel: 'gemini-audio-fixture',
      ttsModel: 'gemini-tts-fixture',
      voice: 'voice_fixture',
    );
    expect(await transport.listGeminiVoices(gemini), {'voice_fixture': '示例音色'});
    expect((await transport.synthesize(gemini, '早上好')).rate, 24000);
    expect(await transport.transcribe(gemini, audio), 'Gemini 转写');
    expect(requests[2].method, 'GET');
    expect(requests[2].path, '/relay/v1beta/voices');
    expect(requests[3].path, '/relay/v1beta/interactions');
    expect(jsonDecode(requests[3].body)['store'], isFalse);
    expect(requests.every((item) => item.auth == 'Bearer test-credential'), isTrue);
  });

  test('已保存档案使用指定的语音 Provider 和模型，移除后等待重新配置', () async {
    final room = _Room('http://127.0.0.1:8020/v1', configureVoice: false);
    addTearDown(room.dispose);
    room.providers.upsertAgent(
      const OxAgentSummary(id: 'other', name: 'Other'),
    );
    room.providers.upsertProvider(
      const OxProviderConfig(
        id: 'speech-only',
        name: 'Speech only',
        endpoint: 'http://127.0.0.1:8021/v1',
        models: ['trial'],
        selectedModel: 'trial',
        protocol: 'openai',
        authType: 'none',
      ),
    );
    const profile = OxAgentVoiceProfile(
      providerId: 'speech-only',
      sttModel: 'speech-recognizer',
      ttsModel: 'voice-synthesizer',
      voice: 'host-voice',
    );
    expect(
      await room.providers.saveAgentVoiceProfile(
        'voice-agent',
        profile,
        previous: null,
      ),
      isTrue,
    );
    final speech = OxSpeechSettings.forAgent(room.providers, 'voice-agent')!;
    expect(speech.provider.id, 'speech-only');
    expect(speech.sttModel, 'speech-recognizer');
    expect(speech.ttsModel, 'voice-synthesizer');
    expect(speech.voice, 'host-voice');
    expect(room.providers.activeAgentById('other')!.voiceProfile, isNull);
    expect(OxSpeechSettings.forAgent(room.providers, 'other'), isNull);
    final saved = room.providers.persistence!.loadSync()['agents'] as List;
    final agent = saved.whereType<Map>().singleWhere(
      (item) => item['id'] == 'voice-agent',
    );
    expect(agent['voiceProfile'], {
      'providerId': 'speech-only',
      'sttModel': 'speech-recognizer',
      'ttsModel': 'voice-synthesizer',
      'voice': 'host-voice',
    });
    room.providers.removeProvider('speech-only');
    expect(OxSpeechSettings.forAgent(room.providers, 'voice-agent'), isNull);
    expect(
      room.providers.activeAgentById('voice-agent')!.voiceProfile,
      profile,
    );
  });

  test('本机模型缺失时等待导入，已有远端档案不会接收录音', () async {
    final room = _Room(
      'http://127.0.0.1:8020/v1',
      profile: const OxAgentVoiceProfile(
        providerId: 'voice-source',
        sttModel: 'speech-recognizer',
        ttsModel: 'voice-synthesizer',
        voice: 'host-voice',
        localTranscription: true,
      ),
    );
    addTearDown(room.dispose);
    _mockLocalSpeech((call) async {
      expect(call.method, 'status');
      return {'supported': true, 'installed': false};
    });
    final speech = OxSpeechSettings.forAgent(room.providers, 'voice-agent');
    expect(speech?.sttModel, 'speech-recognizer');
    expect(speech?.ttsModel, 'voice-synthesizer');
    expect(speech?.voice, 'host-voice');
    await room.conversation.start(speech);
    expect(room.conversation.active, isFalse);
    expect(room.conversation.notice, contains('导入 SenseVoiceSmall'));
    expect(room.audio.frames, isEmpty);
    expect(room.chat.messages, isEmpty);
  });

  test('手动提交 40 毫秒轻声到本机识别，固定偏置不提交', () async {
    final room = _Room(
      'http://${InternetAddress.loopbackIPv4.address}/v1',
      streamService: _ReplyStream(),
      profile: const OxAgentVoiceProfile(
        providerId: 'voice-source',
        localTranscription: true,
      ),
    );
    addTearDown(room.dispose);
    final clips = <Uint8List>[];
    _mockLocalSpeech((call) async {
      if (call.method == 'status') return {'supported': true, 'installed': true};
      if (call.method != 'recognize') return null;
      clips.add((call.arguments as Map)['pcm'] as Uint8List);
      return '嗯';
    });
    room.speech.add(_Speech());
    await room.conversation.start(room.settings);
    room.audio.frames.last(_samples(1600, amplitude: 0, offset: 500));
    await room.conversation.finish();
    expect(clips, isEmpty);
    expect(room.chat.messages, isEmpty);

    final soft = _samples(640, amplitude: 32);
    await room.conversation.start(room.settings);
    room.audio.frames.last(Uint8List.sublistView(soft, 0, 201));
    room.audio.frames.last(Uint8List.sublistView(soft, 201));
    await room.conversation.finish();
    expect(clips.single, soft);
    expect(room.chat.messages.first.text, '嗯');
  });

  test('音频中断取消原本机转写，下一轮保留已配置的朗读', () async {
    final room = _Room(
      'http://127.0.0.1:8020/v1',
      streamService: _ReplyStream(),
      profile: const OxAgentVoiceProfile(
        providerId: 'voice-source',
        localTranscription: true,
      ),
    );
    addTearDown(room.dispose);
    final oldRecognition = Completer<String>(), received = Completer<void>();
    final recognized = <String>[], cancelled = <String>[];
    _mockLocalSpeech((call) async {
      switch (call.method) {
        case 'status':
          return {'supported': true, 'installed': true};
        case 'recognize':
          final args = call.arguments as Map;
          recognized.add(args['ticket'] as String);
          expect(args['pcm'], _samples(1600));
          if (recognized.length == 1) {
            received.complete();
            return oldRecognition.future;
          }
          return '请继续回答。';
        case 'cancel':
          cancelled.add((call.arguments as Map)['ticket'] as String);
          return null;
        default:
          fail('Unexpected local speech method ${call.method}');
      }
    });
    final speech = _Speech();
    room.speech.add(speech);
    await room.listen();
    final abandoned = room.conversation.finish();
    await received.future;
    room.audio.losses.last('音频设备已断开。');
    expect(room.conversation.active, isFalse);
    await room.listen();
    expect(cancelled, [recognized.first]);
    oldRecognition.complete('已取消的语音。');
    await abandoned;
    expect(room.conversation.phase, OxVoicePhase.recording);
    expect(room.chat.messages, isEmpty);
    await room.conversation.finish();
    expect(recognized.toSet(), hasLength(2));
    expect(room.chat.messagesOf('voice-room').map((row) => row.text), [
      '请继续回答。',
      'First sentence. Second sentence.',
    ]);
    expect(speech.requested.isCompleted, isFalse);
    expect(speech.words, ['First sentence.', 'Second sentence.']);
    expect(room.audio.plays, [same(speech.clip), same(speech.clip)]);
  });

  testWidgets('本机转写与仅本机选项保留首次填写的语音服务', (tester) async {
    final room = _Room('http://127.0.0.1:8020/v1', configureVoice: false);
    _mockLocalSpeech((_) async => {'supported': true, 'installed': true});
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: VoiceCallPage(
            chat: room.chat,
            providers: room.providers,
            conversation: room.conversation,
          ),
        ),
      ),
    );
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('语音档案'));
    final fields = find.byType(EditableText);
    const values = ['whisper-local', 'speech-fast', 'warm'];
    for (var i = 0; i < values.length; i++) {
      await tester.ensureVisible(fields.at(i));
      await tester.enterText(fields.at(i), values[i]);
      await tester.pumpAndSettle();
    }
    final local = find.bySemanticsLabel('本机转写');
    await tap(local);
    expect(find.text('转写模型'), findsNothing);
    expect(find.text('speech-fast'), findsOneWidget);
    expect(find.text('warm'), findsOneWidget);
    await tap(find.text('Speech service').last);
    await tap(find.text('仅本机转写').last);
    expect(find.text('音色'), findsNothing);
    await tap(local);
    for (final value in values) {
      expect(find.text(value), findsOneWidget);
    }
    await tap(local);
    await tap(find.text('保存语音档案'));
    final saved = room.providers.activeAgentById('voice-agent')!.voiceProfile!;
    expect(saved.localTranscription, isTrue);
    expect(saved.providerId, 'voice-source');
    expect([saved.sttModel, saved.ttsModel, saved.voice], values);
    await tester.pumpWidget(const SizedBox.shrink());
    room.dispose(callDisposed: true);
  });

  testWidgets('在语音档案导入本机模型并完成无朗读的一轮对话', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final room = _Room(
      'http://127.0.0.1:8020/v1',
      streamService: _ReplyStream(),
      configureVoice: false,
    );
    var supported = false, installed = false, chooseDirectory = false;
    final recognized = <Uint8List>[];
    _mockLocalSpeech((call) async {
      switch (call.method) {
        case 'status':
          return {'supported': supported, 'installed': installed};
        case 'importModel':
          return installed = chooseDirectory;
        case 'removeModel':
          installed = false;
          return null;
        case 'recognize':
          recognized.add((call.arguments as Map)['pcm'] as Uint8List);
          return '今天适合散步吗？';
        default:
          fail('Unexpected local speech method ${call.method}');
      }
    });
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.4),
            ),
            child: child!,
          ),
          home: VoiceCallPage(
            chat: room.chat,
            providers: room.providers,
            conversation: room.conversation,
          ),
        ),
      ),
    );
    Future<void> tapLabel(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tapLabel('语音档案');
    expect(find.bySemanticsLabel('本机转写'), findsNothing);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();

    supported = true;
    await tapLabel('语音档案');
    await tester.tap(find.bySemanticsLabel('本机转写'));
    await tester.pumpAndSettle();
    expect(find.text('仅本机转写'), findsWidgets);
    expect(find.text('转写模型'), findsNothing);
    expect(find.text('SenseVoiceSmall 待导入'), findsOneWidget);
    await tapLabel('导入模型文件夹');
    expect(find.text('SenseVoiceSmall 待导入'), findsOneWidget);
    chooseDirectory = true;
    await tapLabel('导入模型文件夹');
    expect(find.text('SenseVoiceSmall 已安装'), findsOneWidget);
    await tapLabel('保存语音档案');
    expect(find.text('保存语音档案'), findsNothing);
    final saved = room.providers.activeAgentById('voice-agent')!.voiceProfile;
    expect(saved?.localTranscription, isTrue);
    expect(saved?.providerId, isEmpty);
    final reloaded = OxAppProviders(persistence: room.providers.persistence)
      ..restoreFromDisk();
    expect(reloaded.activeAgentById('voice-agent')?.voiceProfile, saved);
    reloaded.dispose();

    room.chat.saveDraft('草稿保留');
    await tapLabel('开始录音');
    room.audio.frames.single(_samples(1600));
    await tapLabel('结束录音并发送');
    expect(recognized, [_samples(1600)]);
    expect(room.conversation.phase, OxVoicePhase.idle);
    expect(room.conversation.lastTurnEnd?.replyRevision, room.chat.requestRevision);
    expect(room.audio.plays, isEmpty);
    expect(room.chat.currentDraft, '草稿保留');
    expect(room.chat.messagesOf('voice-room').map((row) => row.text), [
      '今天适合散步吗？',
      'First sentence. Second sentence.',
    ]);
    expect(find.text('First sentence. Second sentence.'), findsOneWidget);

    await tapLabel('语音档案');
    await tapLabel('移除模型');
    expect(find.text('SenseVoiceSmall 待导入'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    expect(find.textContaining('导入 SenseVoiceSmall'), findsOneWidget);
    expect(
      tester.widget<OxButton>(find.widgetWithText(OxButton, '开始录音')).onPressed,
      isNull,
    );
    supported = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('当前版本不支持本机转写。'), findsOneWidget);
    await tapLabel('语音档案');
    expect(find.bySemanticsLabel('本机转写'), findsOneWidget);
    expect(find.text('导入模型文件夹'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    room.dispose(callDisposed: true);
  });

  test('speech keeps sentence boundaries and limits long unpunctuated Unicode input', () {
    expect(splitForSpeech('Hello, listener. 第二句。'), [
      'Hello, listener.',
      '第二句。',
    ]);
    for (final text in ['🌻' * 3000, 'a${'\u0301' * 4000}', '山野' * 2300]) {
      final parts = splitForSpeech(text).toList();
      expect(parts.join(), text);
      expect(
        parts.every((part) => part.isNotEmpty && part.length <= 2000),
        isTrue,
      );
      expect(
        parts.every((part) => utf8.decode(utf8.encode(part)) == part),
        isTrue,
      );
    }
  });

  test(
    'cancelling before the first PCM frame leaves a later recording intact',
    () async {
      final room = _Room('http://127.0.0.1:8020/v1');
      addTearDown(room.dispose);
      final wait = Completer<void>();
      room.audio.opening = wait;
      final old = room.conversation.start(room.settings);
      await Future<void>.delayed(Duration.zero);
      expect(room.conversation.opening, isTrue);
      final oldFrame = room.audio.frames.single;
      await room.conversation.cancel();
      room.audio.opening = null;
      await room.listen();
      oldFrame(_samples(22000, amplitude: 0));
      wait.complete();
      await old;
      expect(room.conversation.phase, OxVoicePhase.recording);
      expect(room.conversation.recordedMs, 100);
      expect(room.chat.messages, isEmpty);
    },
  );

  test('取消等待释放的录音后，下一轮仍等前次音频释放', () async {
    final room = _Room('http://127.0.0.1:8020/v1');
    addTearDown(room.dispose);
    await room.listen();
    final release = room.audio.release = Completer<void>();
    final stopped = room.conversation.cancel();
    await Future<void>.delayed(Duration.zero);
    expect(room.audio.stopped, hasLength(1));
    room.audio.release = null;

    final abandoned = room.conversation.start(room.settings);
    final cancelled = room.conversation.cancel();
    final next = room.conversation.start(room.settings);
    await Future<void>.delayed(Duration.zero);
    expect(room.audio.frames, hasLength(1));
    expect(room.conversation.opening, isTrue);

    release.complete();
    await Future.wait([stopped, abandoned, cancelled, next]);
    expect(room.audio.frames, hasLength(2));
    expect(room.conversation.phase, OxVoicePhase.recording);
  });

  testWidgets(
    'chat menu opens voice for the current session and returns without using the microphone',
    (tester) async {
      final room = _Room('http://127.0.0.1:8020/v1');
      final router = OxRouter();
      addTearDown(router.dispose);
      await tester.pumpWidget(
        OxApp(providers: room.providers, persistence: room.providers.persistence!, router: router),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('语音对话'));
      await tester.pumpAndSettle();
      expect(find.text('开始录音'), findsOneWidget);
      expect(find.text('Voice room'), findsOneWidget);
      expect(find.textContaining('127.0.0.1:8020'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('返回'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('添加附件'), findsOneWidget);
      expect(tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!.messages, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      room.dispose();
    },
  );

  test('旧档案和未知录音选项回到默认值，手动模式与等待时长可恢复', () {
    const legacy = OxAgentVoiceProfile(providerId: 'voice-source');
    const manual = OxAgentVoiceProfile(providerId: 'voice-source', pauseMs: 0, waitSeconds: 10);
    expect(OxAgentVoiceProfile.restore(legacy.toJson()), legacy);
    expect(OxAgentVoiceProfile.restore({
      ...legacy.toJson(), 'pauseMs': -1, 'waitSeconds': 'invalid',
    }), legacy);
    expect(OxAgentVoiceProfile.restore(manual.toJson()), manual);
    expect(manual, isNot(legacy));
  });

  test('长停顿和手动模式保留同一批采样中续说的内容', () {
    final recording = Uint8List.fromList([
      ..._samples(1600), ...Uint8List(32000), ..._samples(1600),
    ]);
    for (final pause in [2000, 0]) {
      final capture = OxVoiceCapture(pauseMs: pause)..add(recording);
      expect(capture.finished, isFalse);
      expect(capture.milliseconds, 1200);
      expect(capture.take().samples, recording);
    }
    final quick = OxVoiceCapture(pauseMs: 600)..add(recording);
    expect(quick.finished, isTrue);
    expect(quick.milliseconds, 700);
  });

  test('开口等待只限制无声录音，轻声长句保留手动发送机会', () {
    final quiet = OxVoiceCapture(waitSeconds: 10)..add(Uint8List(360000));
    expect(quiet.finished, isTrue);
    expect(quiet.milliseconds, 10000);
    final soft = OxVoiceCapture(waitSeconds: 10)
      ..add(_samples(640, amplitude: 64))
      ..add(Uint8List(360000));
    expect(soft.finished, isFalse);
    expect(soft.hasSound, isTrue);
    expect(soft.hasSpeech, isFalse);
  });

  test('自动收音只测交流分量，保持连续 60 毫秒和 1 秒静音阈值', () {
    final capture = OxVoiceCapture();
    capture.add(_samples(1600, amplitude: 0, offset: 500));
    expect(capture.level, 0);
    expect(capture.hasSpeech, isFalse);
    capture.add(_samples(1600, amplitude: 393, offset: 500));
    expect(capture.hasSpeech, isFalse);
    capture.add(_samples(640, amplitude: 394, offset: 500));
    expect(capture.hasSpeech, isFalse);
    capture.add(_samples(320, amplitude: 394, offset: 500));
    expect(capture.hasSpeech, isTrue);
    capture.add(_samples(16000, amplitude: 0, offset: 500));
    expect(capture.finished, isTrue);
  });

  test('VAD uses audio frames across arbitrary callbacks, caps silence and preserves odd PCM boundaries', () {
    final data = Uint8List.fromList([
      ..._samples(960),
      ..._samples(20100, amplitude: 0),
    ]);
    final whole = OxVoiceCapture()..add(data);
    final chunks = OxVoiceCapture();
    for (var i = 0; i < data.length; i += 237) {
      chunks.add(
        Uint8List.sublistView(data, i, (i + 237).clamp(0, data.length)),
      );
    }
    for (final recording in [whole, chunks]) {
      expect(recording.hasSpeech, isTrue);
      expect(recording.finished, isTrue);
      expect(recording.milliseconds, 1060);
      final audio = OxPcmAudio.readWav(recording.take().toWav());
      expect(audio.rate, 16000);
      expect(audio.channels, 1);
      expect(audio.samples, data.sublist(0, 16960 * 2));
    }
    final quiet = OxVoiceCapture()
      ..add(Uint8List(OxVoiceCapture.maxFrames * 2 + 101));
    expect(quiet.finished, isTrue);
    expect(quiet.hasSpeech, isFalse);
    expect(quiet.take().frames, OxVoiceCapture.maxFrames);
    final click = OxVoiceCapture()
      ..add(_samples(320))
      ..add(_samples(16000, amplitude: 0));
    expect(click.hasSpeech, isFalse);
    expect(click.finished, isFalse);
  });

  test(
    'WAV rejects wrong bit depth, partial stereo frames and truncated length',
    () {
      final buffer = OxPcmAudio(
        _samples(320),
        channels: 2,
        rate: 24000,
      ).toWav();
      expect(OxPcmAudio.readWav(buffer).frames, 160);
      expect(
        () => OxPcmAudio.readWav(
          Uint8List.sublistView(buffer, 0, buffer.length - 1),
        ),
        throwsFormatException,
      );
      final wrong = Uint8List.fromList(buffer)..[34] = 8;
      expect(() => OxPcmAudio.readWav(wrong), throwsFormatException);
      final partial = OxPcmAudio(_samples(3), channels: 2, rate: 24000).toWav();
      expect(() => OxPcmAudio.readWav(partial), throwsFormatException);
    },
  );

  group('normal chat and per-turn ownership', () {
    HttpOverrides? original;
    setUpAll(() {
      original = HttpOverrides.current;
      HttpOverrides.global = _LoopbackHttp();
    });
    tearDownAll(() => HttpOverrides.global = original);
    late HttpServer server;
    late _Room room;
    late List<Map<String, dynamic>> requests;
    late Completer<void> received;
    Completer<void>? gate;
    setUp(() async {
      requests = [];
      received = Completer();
      gate = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        final captured = jsonDecode(
          await utf8.decoder.bind(r).join(),
        ) as Map<String, dynamic>;
        requests.add(captured);
        if (!received.isCompleted) received.complete();
        final hold = gate;
        await hold?.future;
        r.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        r.response.write(
          'data: {"choices":[{"delta":{"content":"Hello, listener. 次の文。"}}]}\n\n'
          'data: {"choices":[{"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
        );
        try {
          await r.response.close();
        } on IOException {
          /* The original turn may be cancelled. */
        }
      });
      room = _Room('http://127.0.0.1:${server.port}/v1');
    });
    tearDown(() async {
      if (gate != null && !gate!.isCompleted) gate!.complete();
      room.dispose();
      await server.close(force: true);
    });

    test('uses original agent and model, preserves draft and pending attachments, synthesizes actual sentences in order', () async {
      final speech = _Speech();
      room.speech.add(speech);
      room.chat.saveDraft('draft for another message');
      room.chat.addPendingAttachment(
        const OxChatAttachment(
          id: 'pending',
          name: 'example.txt',
          kind: OxAttachmentKind.file,
          sizeLabel: '1 B',
        ),
      );
      await room.listen();
      await room.conversation.finish();
      expect(room.conversation.phase, OxVoicePhase.idle);
      expect(room.chat.messagesOf('voice-room').map((m) => m.text), [
        'voice question',
        'Hello, listener. 次の文。',
      ]);
      expect(room.chat.messages.first.attachments, isEmpty);
      expect(room.chat.messages.last.turnId, room.chat.messages.first.id);
      expect(room.chat.currentDraft, 'draft for another message');
      expect(room.chat.pendingAttachments.single.id, 'pending');
      expect(requests.single['model'], 'chat-model');
      expect(
        (requests.single['messages'] as List).last['content'],
        'voice question',
      );
      expect(speech.words, ['Hello, listener.', '次の文。']);
      expect(room.audio.plays, [same(speech.clip), same(speech.clip)]);
      expect(speech.closed, isTrue);
    });

    test('固定偏置和短脉冲不转写，手动发送轻声保留原音', () async {
      final speech = _Speech();
      room.speech.add(speech);
      for (final quiet in [
        _samples(1600, amplitude: 0, offset: 500),
        _samples(1600, amplitude: 1, offset: -1200),
        _samples(320),
      ]) {
        await room.conversation.start(room.settings);
        room.audio.frames.last(quiet);
        await room.conversation.finish();
        expect(room.conversation.notice, contains('没有检测到'));
        expect(speech.recordings, isEmpty);
        expect(requests, isEmpty);
      }
      final soft = Uint8List.fromList([
        ..._samples(1600, amplitude: 100, offset: 500),
        ..._samples(16000, amplitude: 0, offset: 500),
      ]);
      await room.conversation.start(room.settings);
      room.audio.frames.last(soft);
      expect(room.conversation.phase, OxVoicePhase.recording);
      await room.conversation.finish();
      expect(speech.recordings.single.samples, soft);
      expect(requests, hasLength(1));
    });

    test('录满时保留轻声，只有手动确认才转写', () async {
      final speech = _Speech();
      room.speech.add(speech);
      await room.conversation.start(room.settings);
      room.audio.frames.last(_samples(1600, amplitude: 32));
      room.audio.frames.last(Uint8List(OxVoiceCapture.maxFrames * 2));
      await Future<void>.delayed(Duration.zero);
      expect(room.conversation.awaitingSend, isTrue);
      expect(speech.recordings, isEmpty);
      expect(requests, isEmpty);
      await room.conversation.finish();
      expect(speech.recordings.single.frames, OxVoiceCapture.maxFrames);
      expect(requests, hasLength(1));
    });

    test('denied input never enters recording; silence and retry keep chat untouched', () async {
      final phases = <OxVoicePhase>[];
      room.conversation.addListener(() => phases.add(room.conversation.phase));
      room.audio.denied = true;
      await room.conversation.start(room.settings);
      expect(room.conversation.phase, OxVoicePhase.failed);
      expect(phases, isNot(contains(OxVoicePhase.recording)));
      expect(room.conversation.notice, contains('权限'));
      final denied = room.conversation.deniedMicrophone!;
      room.conversation.microphoneRestored('other');
      expect(room.conversation.phase, OxVoicePhase.failed);
      room.conversation.microphoneRestored(denied);
      expect(room.conversation.phase, OxVoicePhase.idle);
      expect(room.conversation.deniedMicrophone, isNull);
      expect(phases, isNot(contains(OxVoicePhase.recording)));
      room.audio.denied = false;
      await room.conversation.start(room.settings);
      await room.conversation.finish();
      expect(room.conversation.notice, contains('没有检测到'));
      expect(room.chat.messages, isEmpty);
      expect(requests, isEmpty);
    });

    test('late transcription and native focus events cannot stop the replacement turn', () async {
      final old = _Speech()..recognition = Completer<String>();
      final next = _Speech()..transcript = 'new question';
      room.speech.addAll([old, next]);
      await room.listen();
      final oldFrame = room.audio.frames.last, oldLoss = room.audio.losses.last;
      final task = room.conversation.finish();
      await old.requested.future;
      await room.conversation.cancel();
      expect(old.closed, isTrue);
      await room.listen();
      oldFrame(_samples(22000, amplitude: 0));
      oldLoss('old focus event');
      old.recognition!.complete('obsolete transcript');
      await task;
      expect(room.conversation.phase, OxVoicePhase.recording);
      await room.conversation.finish();
      expect(room.chat.messages.map((row) => row.text), [
        'new question',
        'Hello, listener. 次の文。',
      ]);
      expect(old.words, isEmpty);
    });

    test('a late model reply cannot stop a new ordinary chat operation or start playback', () async {
      final speech = _Speech();
      room.speech.add(speech);
      gate = Completer();
      await room.listen();
      final first = room.conversation.finish();
      await received.future;
      await room.conversation.cancel();
      final oldGate = gate!;
      gate = Completer();
      received = Completer();
      final next = room.chat.sendMessageWithActiveConfig('typed separately');
      await received.future;
      final operation = room.chat.activeOperationToken;
      oldGate.complete();
      await first;
      expect(room.chat.activeOperationToken, same(operation));
      expect(room.audio.plays, isEmpty);
      gate!.complete();
      await next;
      expect(room.chat.messages.last.text, 'Hello, listener. 次の文。');
    });

    test('助手语音使用绑定会话，转入聊天后继续文本回复并释放音频', () async {
      final target = room.chat.activeSession;
      room.chat.saveDraft('voice room draft');
      final foreground = room.chat.createSession('other', agentId: 'voice-agent');
      room.chat.saveDraft('foreground draft');
      final speech = _Speech();
      final voice = OxVoiceConversation(
        room.chat,
        room.providers,
        target: target,
        assistantRequestId: 'assistant-turn',
        audio: room.audio,
        transport: () => speech,
      );
      addTearDown(voice.dispose);
      gate = Completer<void>();

      await voice.start(room.settings);
      expect(voice.phase, OxVoicePhase.recording);
      room.audio.frames.single(_samples(1600));
      final finishing = voice.finish();
      await received.future;
      expect(voice.boundReply, same(room.chat.messagesOf(target.id).last));
      await voice.handoff();
      gate!.complete();
      await finishing;

      expect(room.chat.activeSessionId, foreground.id);
      expect(room.chat.currentDraft, 'foreground draft');
      expect(room.chat.messages, isEmpty);
      final history = room.chat.messagesOf(target.id);
      expect(history.map((message) => message.text), [
        'voice question', 'Hello, listener. 次の文。',
      ]);
      expect(history.last.deliveryState, 'sent');
      expect(room.audio.plays, isEmpty);
      expect(speech.closed, isTrue);
      room.chat.switchSession(target.id);
      expect(room.chat.currentDraft, 'voice room draft');
    });

    test('switching session during TTS discards the clip and keeps both histories scoped', () async {
      final speech = _Speech()..synthesis = Completer<OxPcmAudio>();
      room.speech.add(speech);
      await room.listen();
      final task = room.conversation.finish();
      await speech.synthesizing.future;
      room.chat.createSession('other', agentId: 'voice-agent');
      expect(room.conversation.active, isFalse);
      speech.synthesis!.complete(speech.clip);
      await task;
      expect(room.audio.plays, isEmpty);
      expect(room.chat.messages, isEmpty);
      expect(room.chat.messagesOf('voice-room').length, 2);
    });

    test('focus loss during playback drops remaining sentences and permits another recording', () async {
      final speech = _Speech();
      room.speech.add(speech);
      room.audio.playback = Completer();
      final playing = Completer<void>();
      room.conversation.addListener(() {
        if (!playing.isCompleted &&
            room.conversation.phase == OxVoicePhase.playing) {
          playing.complete();
        }
      });
      await room.listen();
      final task = room.conversation.finish();
      await playing.future;
      room.audio.losses.last('音频焦点已转移');
      expect(room.conversation.notice, contains('音频焦点'));
      await room.listen();
      room.audio.playback!.complete();
      await task;
      expect(room.conversation.phase, OxVoicePhase.recording);
      expect(speech.words, ['Hello, listener.']);
      expect(room.audio.plays.length, 1);
    });

    test('changing the configured destination while receiving cannot send the transcript to a new server', () async {
      final speech = _Speech()..recognition = Completer();
      room.speech.add(speech);
      await room.listen();
      final task = room.conversation.finish();
      await speech.requested.future;
      room.providers.upsertProvider(
        room.settings.provider.copyWith(endpoint: 'http://127.0.0.1:1/v1'),
      );
      speech.recognition!.complete('must stay private');
      await task;
      expect(room.conversation.active, isFalse);
      expect(requests, isEmpty);
      expect(room.chat.messages, isEmpty);
    });
  });

  test('录音柱保留最近的 23 段实测电平，每段长 80 毫秒', () {
    final capture = OxVoiceCapture();
    capture.add(_samples(1280, amplitude: 0));
    capture.add(_samples(1280, amplitude: 8192));
    expect(capture.recentLevels, [0, .25]);
    final first = capture.recentLevels;
    for (var i = 0; i < 24; i++) {
      capture.add(_samples(1280, amplitude: 4096));
    }
    expect(first, [0, .25]);
    expect(capture.recentLevels, hasLength(OxVoiceCapture.meterBars));
    expect(capture.recentLevels, everyElement(.125));
  });

  testWidgets('选择手动发送和开口等待，静音提示后可重录或丢弃原音', (tester) async {
    final room = _Room('http://${InternetAddress.loopbackIPv4.address}/v1');
    await tester.pumpWidget(OxThemeScope(
      tokens: OxThemes.paperInk,
      child: MaterialApp(home: VoiceCallPage(
        chat: room.chat, providers: room.providers, conversation: room.conversation,
      )),
    ));
    Future<void> tap(String text) async {
      final target = find.text(text).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await tap('语音档案');
    await tap('1 秒');
    await tap('手动发送');
    await tap('60 秒');
    await tap('10 秒');
    await tap('保存语音档案');
    final saved = room.providers.activeAgentById('voice-agent')!.voiceProfile!;
    expect([saved.pauseMs, saved.waitSeconds], [0, 10]);
    await tap('开始录音');
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('还没听到声音，请靠近麦克风'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap('重新说话');
    final button = tester.widget(find.text('结束录音并发送'));
    for (var n = 0; n < 10; n++) {
      room.audio.frames.last(Uint8List(2560));
      await tester.pump();
    }
    expect(tester.widget(find.text('结束录音并发送')), same(button));
    room.audio.frames.last(Uint8List(160000));
    await tester.pump();
    expect(find.text('还没听到声音，请靠近麦克风'), findsOneWidget);
    room.audio.frames.last(_samples(1600, amplitude: 32));
    await tester.pump();
    expect(find.text('声音较轻，可手动发送'), findsOneWidget);
    room.audio.frames.last(_samples(1600));
    room.audio.frames.last(Uint8List(64000));
    await tester.pump();
    expect(room.conversation.phase, OxVoicePhase.recording);
    expect(find.text('声音较轻，可手动发送'), findsNothing);
    room.audio.frames.last(Uint8List(OxVoiceCapture.maxFrames * 2));
    await tester.pumpAndSettle();
    expect(find.text('发送录音'), findsOneWidget);
    await tap('丢弃录音');
    expect(room.conversation.active, isFalse);
    expect(room.chat.messages, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    room.dispose(callDisposed: true);
  });

  for (final reduced in [false, true]) {
    testWidgets('大字号录音保留操作和时长，减弱动态为 $reduced', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final room = _Room('http://127.0.0.1:8020/v1');
      await tester.pumpWidget(
        OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.65),
                disableAnimations: reduced,
              ),
              child: child!,
            ),
            home: VoiceCallPage(
              chat: room.chat,
              providers: room.providers,
              conversation: room.conversation,
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('开始录音'));
      await tester.tap(find.text('开始录音'));
      await tester.pumpAndSettle();
      final glow = find.byType(OxLevelGlow);
      if (!reduced) expect(tester.widget<OxLevelGlow>(glow).level, 0);
      room.audio.frames.last(_samples(16000));
      await tester.pump();
      expect(find.text('0:01'), findsOneWidget);
      if (reduced) {
        expect(glow, findsNothing);
      } else {
        expect(tester.widget<OxLevelGlow>(glow).level, greaterThan(0));
      }
      expect(
        find.byKey(const ValueKey('voice-input-levels')),
        reduced ? findsNothing : findsOneWidget,
      );
      await tester.ensureVisible(find.text('停止语音'));
      await tester.tap(find.text('停止语音'));
      await tester.pumpAndSettle();
      expect(find.text('开始录音'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      room.dispose(callDisposed: true);
    });
  }

  testWidgets(
    'front page only opens the microphone after a tap, releases it in background, and waits on return',
    (tester) async {
      final room = _Room('http://127.0.0.1:8020/v1');
      await tester.pumpWidget(
        OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            home: VoiceCallPage(
              chat: room.chat,
              providers: room.providers,
              conversation: room.conversation,
            ),
          ),
        ),
      );
      expect(find.text('Voice room'), findsOneWidget);
      expect(room.audio.frames, isEmpty);
      await tester.tap(find.text('开始录音'));
      await tester.pumpAndSettle();
      expect(room.audio.frames.length, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(room.audio.stopped.length, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(room.audio.frames.length, 1);
      expect(find.text('开始录音'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      room.dispose(callDisposed: true);
    },
  );

  testWidgets('系统助手在语音页获焦后启动一次录音，系统返回收起', (tester) async {
    final room = _Room('http://127.0.0.1:8020/v1');
    var dismissed = 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => VoiceCallPage(
                      chat: room.chat,
                      providers: room.providers,
                      conversation: room.conversation,
                      startOnFocus: true,
                      onReturnToCaller: () async => dismissed++,
                    ),
                  ),
                ),
                child: const Text('打开语音'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开语音'));
    await tester.pump();
    expect(room.audio.frames, isEmpty);
    await tester.pumpAndSettle();
    expect(room.audio.frames, hasLength(1));
    expect(room.conversation.phase, OxVoicePhase.recording);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(room.audio.stopped, hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(room.audio.frames, hasLength(1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(VoiceCallPage), findsNothing);
    expect(dismissed, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    room.dispose(callDisposed: true);
  });

  testWidgets('会话忙碌时语音入口展示当前状态，结束后等待用户手动录音', (tester) async {
    final room = _Room('http://127.0.0.1:8020/v1');
    room.chat.sendStreaming('进行中的回复');
    room.chat.saveDraft('待补充草稿');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: VoiceCallPage(
            chat: room.chat,
            providers: room.providers,
            conversation: room.conversation,
            startOnFocus: true,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('有一轮回复正在进行。'), findsOneWidget);
    expect(room.audio.frames, isEmpty);
    room.chat.stopStream();
    await tester.pumpAndSettle();
    expect(room.audio.frames, isEmpty);
    expect(find.text('有一轮回复正在进行。'), findsNothing);
    expect(room.chat.currentDraft, '待补充草稿');
    await tester.tap(find.text('开始录音'));
    await tester.pumpAndSettle();
    expect(room.audio.frames, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    room.dispose(callDisposed: true);
  });

  group('连续对话', () {
    final toggle = find.byType(OxSwitch);
    late _Room room;
    late GlobalKey<NavigatorState> navigator;

    Future<void> open(
      WidgetTester tester, {
      required bool continuous,
      OxVoiceAudio? channelAudio,
      OxChatStreamService? streamService,
    }) async {
      room = _Room(
        'http://127.0.0.1:8020/v1',
        streamService: streamService ?? _ReplyStream(),
        channelAudio: channelAudio,
      );
      navigator = GlobalKey<NavigatorState>();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            navigatorKey: navigator,
            home: VoiceCallPage(
              chat: room.chat,
              providers: room.providers,
              conversation: room.conversation,
            ),
          ),
        ),
      );
      expect(tester.widget<OxSwitch>(toggle).value, isFalse);
      if (continuous) {
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(tester.widget<OxSwitch>(toggle).value, isTrue);
        expect(room.audio.frames, isEmpty);
      }
    }

    Future<_Speech> startTurn(
      WidgetTester tester, {
      required bool holdPlayback,
    }) async {
      final speech = _Speech();
      room.speech.add(speech);
      if (holdPlayback) room.audio.playback = Completer<void>();
      await tester.tap(find.text('开始录音'));
      await tester.pumpAndSettle();
      expect(
        room.conversation.phase,
        OxVoicePhase.recording,
        reason: room.conversation.notice,
      );
      room.audio.frames.last(_samples(1600));
      await tester.tap(find.text('结束录音并发送'));
      await tester.pumpAndSettle();
      return speech;
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      room.dispose(callDisposed: true);
    }

    testWidgets('停止确认前的同轮尾帧进入转写，主动停止和旧帧不会提交', (tester) async {
      const channel = MethodChannel('orionekox/voice-audio');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final captures = <String>[], ends = <String>[], cancels = <String>[];
      final acknowledgements = <String, Completer<void>>{};
      messenger.setMockMethodCallHandler(channel, (call) async {
        final ticket = (call.arguments as Map)['ticket'] as String;
        switch (call.method) {
          case 'capture':
            captures.add(ticket);
            return {'aec': false};
          case 'endCapture':
            ends.add(ticket);
            await (acknowledgements[ticket] = Completer<void>()).future;
          case 'cancel':
            cancels.add(ticket);
            await acknowledgements[ticket]?.future;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> frame(String ticket, Uint8List pcm) =>
          messenger.handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(
              MethodCall('frame', {'ticket': ticket, 'pcm': pcm}),
            ),
            (_) {},
          );

      await open(
        tester,
        continuous: false,
        channelAudio: OxAndroidVoiceAudio(),
      );
      final initial = _samples(960), tail = _samples(160, amplitude: 1200);
      Future<String> start() async {
        await tester.tap(find.text('开始录音'));
        await tester.pumpAndSettle();
        expect(room.conversation.phase, OxVoicePhase.recording);
        await frame(captures.last, initial);
        await tester.pump();
        return captures.last;
      }

      Future<void> finish(String ticket) async {
        await tester.tap(find.text('结束录音并发送'));
        await tester.pump();
        expect(ends.last, ticket);
        expect(room.conversation.phase, OxVoicePhase.recognizing);
      }

      final late = _Speech()..transcript = '尾帧延迟到达';
      room.speech.add(late);
      final first = await start();
      await finish(first);
      await frame(first, tail);
      expect(late.recordings, isEmpty);
      acknowledgements[first]!.complete();
      await tester.pumpAndSettle();
      expect(late.recordings.single.samples, [...initial, ...tail]);
      expect(late.recordings.single.rate, 16000);
      expect(late.recordings.single.channels, 1);
      await frame(first, _samples(100, amplitude: 32000));

      final canceled = await start();
      await finish(canceled);
      await tester.tap(find.text('停止语音'));
      await tester.pump();
      expect(cancels.last, canceled);
      await frame(canceled, tail);
      acknowledgements[canceled]!.complete();
      await tester.pumpAndSettle();
      expect(room.conversation.lastTurnEnd?.replyRevision, isNull);
      expect(room.chat.messagesOf('voice-room').map((row) => row.text), [
        '尾帧延迟到达',
        'First sentence. Second sentence.',
      ]);

      final early = _Speech()..transcript = '尾帧提前到达';
      room.speech.add(early);
      final third = await start();
      await frame(first, _samples(100, amplitude: 32000));
      await frame(canceled, _samples(100, amplitude: 32000));
      await frame(third, tail);
      await finish(third);
      acknowledgements[third]!.complete();
      await tester.pumpAndSettle();
      expect(early.recordings.single.samples, late.recordings.single.samples);
      expect(captures.toSet(), hasLength(3));
      expect(cancels, captures);
      expect(room.chat.messagesOf('voice-room').map((row) => row.text), [
        '尾帧延迟到达',
        'First sentence. Second sentence.',
        '尾帧提前到达',
        'First sentence. Second sentence.',
      ]);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('启用后等待所有语音片段和音频释放，每轮只续听一次', (tester) async {
      await open(tester, continuous: true);
      await startTurn(tester, holdPlayback: true);
      expect(room.audio.plays, hasLength(1));
      expect(room.audio.frames, hasLength(1));
      final first = room.audio.playback!;
      room.audio.playback = Completer<void>();
      first.complete();
      await tester.pumpAndSettle();
      expect(room.audio.plays, hasLength(2));
      expect(room.audio.frames, hasLength(1));
      final release = room.audio.release = Completer<void>();
      room.audio.playback!.complete();
      await tester.pumpAndSettle();
      expect(room.audio.frames, hasLength(1));
      room.audio.release = null;
      release.complete();
      await tester.pumpAndSettle();
      expect(room.conversation.phase, OxVoicePhase.recording);
      expect(room.audio.frames, hasLength(2));
      expect(room.chat.messages.map((row) => row.text), [
        'voice question',
        'First sentence. Second sentence.',
      ]);
      await close(tester);
    });

    testWidgets('同一语音回复依次确认工具，完成后才朗读并续听', (tester) async {
      tester.view.devicePixelRatio = 1.75;
      tester.view.physicalSize = const Size(720, 1520);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final stream = _ToolReplyStream();
      await open(tester, continuous: true, streamService: stream);
      stream.registerTool(room.providers);
      final speech = await startTurn(tester, holdPlayback: false);
      final reply = room.chat.messages.last;
      final firstApproval = room.conversation.toolApproval!;
      expect(reply.deliveryState, 'sent');
      expect(find.text('等待工具确认'), findsOneWidget);
      expect(find.text(_ToolReplyStream.toolName), findsOneWidget);
      expect(find.text('{"entry":"first"}'), findsOneWidget);
      expect(find.text('允许一次').hitTestable(), findsOneWidget);
      expect(find.text('拒绝').hitTestable(), findsOneWidget);
      expect(speech.words, isEmpty);
      expect(room.audio.frames, hasLength(1));

      await tester.tap(find.text('允许一次'));
      await tester.pumpAndSettle();
      expect(find.text('等待工具确认'), findsOneWidget);
      expect(find.text('{"entry":"second"}'), findsOneWidget);
      expect(speech.words, isEmpty);
      firstApproval.decide(OxApprovalStatus.approved);
      expect(stream.executed, ['first']);

      await tester.tap(find.text('拒绝'));
      await tester.pumpAndSettle();
      expect(find.text('等待工具确认'), findsNothing);
      expect(stream.requests, 2);
      expect(speech.words, isEmpty);
      expect(room.audio.frames, hasLength(1));

      stream.continuation.complete();
      await tester.pumpAndSettle();
      expect(stream.executed, ['first']);
      expect(speech.words, ['目录查询完成。']);
      expect(reply.toolChain.last.resolvedOutcome, OxToolCallOutcome.rejected);
      expect(room.chat.messages, [room.chat.messages.first, same(reply)]);
      expect(
        room.conversation.lastTurnEnd?.replyRevision,
        room.chat.requestRevision,
      );
      expect(room.audio.frames, hasLength(2));
      expect(room.conversation.phase, OxVoicePhase.recording);
      await close(tester);
    });

    testWidgets('停止语音会撤销续跑后再次等待的工具确认', (tester) async {
      final stream = _ToolReplyStream();
      await open(tester, continuous: true, streamService: stream);
      stream.registerTool(room.providers);
      final speech = await startTurn(tester, holdPlayback: false);
      final reply = room.chat.messages.last;
      final initialRevision = room.chat.requestRevision;
      await tester.tap(find.text('允许一次'));
      await tester.pumpAndSettle();
      final paused = room.conversation.toolApproval!;
      expect(room.chat.requestRevision, greaterThan(initialRevision));
      expect(reply.deliveryState, 'sent');
      expect(paused.detail, '{"entry":"second"}');

      await tester.ensureVisible(find.text('停止语音'));
      await tester.tap(find.text('停止语音'));
      await tester.pumpAndSettle();
      paused.decide(OxApprovalStatus.approved);
      expect(find.text('等待工具确认'), findsNothing);
      expect(find.text('允许一次'), findsNothing);
      expect(room.chat.approvalFor(reply.id), isNull);
      expect(reply.deliveryState, 'interrupted');
      expect(reply.toolChain.last.resolvedOutcome, OxToolCallOutcome.cancelled);
      expect(stream.requests, 1);
      expect(stream.executed, ['first']);
      expect(speech.words, isEmpty);
      expect(room.audio.frames, hasLength(1));
      expect(tester.widget<OxSwitch>(toggle).value, isFalse);
      await close(tester);
    });

    testWidgets('默认单轮，手动打断只立即开始一次新录音', (tester) async {
      await open(tester, continuous: false);
      await startTurn(tester, holdPlayback: false);
      expect(room.audio.frames, hasLength(1));
      expect(room.conversation.phase, OxVoicePhase.idle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await startTurn(tester, holdPlayback: true);
      await tester.tap(find.text('打断并说话'));
      await tester.pumpAndSettle();
      room.audio.playback!.complete();
      await tester.pumpAndSettle();
      expect(room.audio.frames, hasLength(3));
      expect(room.conversation.phase, OxVoicePhase.recording);
      expect(tester.widget<OxSwitch>(toggle).value, isTrue);
      await close(tester);
    });

    for (final (stage, phase) in [
      ('收音', OxVoicePhase.recording),
      ('转写', OxVoicePhase.recognizing),
      ('合成', OxVoicePhase.synthesizing),
      ('释放音频', OxVoicePhase.playing),
    ]) {
      testWidgets('$stage时原生音频中断，显示原因并等待重新说话', (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const channel = MethodChannel('orionekox/voice-audio');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final captures = <String>[], plays = <String>[], cancels = <String>[];
        final release = phase == OxVoicePhase.playing
            ? Completer<void>()
            : null;
        const reason = '系统正在通话，语音已停止。';
        var inCall = false;
        messenger.setMockMethodCallHandler(channel, (call) async {
          final ticket = (call.arguments as Map)['ticket'] as String;
          switch (call.method) {
            case 'capture':
              if (inCall) {
                throw PlatformException(code: 'VOICE_AUDIO', message: reason);
              }
              captures.add(ticket);
              return {'aec': false};
            case 'play':
              plays.add(ticket);
            case 'cancel':
              cancels.add(ticket);
              await release?.future;
          }
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        Future<void> emit(String name, Map<String, Object> arguments) =>
            messenger.handlePlatformMessage(
              channel.name,
              channel.codec.encodeMethodCall(MethodCall(name, arguments)),
              (_) {},
            );

        await open(
          tester,
          continuous: true,
          channelAudio: OxAndroidVoiceAudio(),
        );
        expect(captures, isEmpty);
        final speech = _Speech();
        if (phase == OxVoicePhase.recognizing) {
          speech.recognition = Completer<String>();
        }
        if (phase == OxVoicePhase.synthesizing) {
          speech.synthesis = Completer<OxPcmAudio>();
        }
        room.speech.add(speech);
        await tester.tap(find.text('开始录音'));
        await tester.pumpAndSettle();
        final ticket = captures.single;
        await emit('frame', {'ticket': ticket, 'pcm': _samples(1600)});
        await tester.pump();
        final levels = find.byKey(const ValueKey('voice-input-levels'));
        expect(levels, findsOneWidget);
        if (phase != OxVoicePhase.recording) {
          await tester.tap(find.text('结束录音并发送'));
          await tester.pumpAndSettle();
        }
        expect(room.conversation.phase, phase);
        expect(plays, hasLength(release == null ? 0 : 2));
        expect(cancels, release == null ? isEmpty : [ticket]);

        await emit('lost', {'ticket': ticket, 'reason': reason});
        await tester.pump();
        expect(find.text(reason), findsOneWidget);
        final accessibleStatus = find.bySemanticsLabel(reason);
        expect(accessibleStatus, findsOneWidget);
        expect(
          tester.getSemantics(accessibleStatus),
          matchesSemantics(label: reason, isLiveRegion: true),
        );
        expect(levels, findsNothing);
        expect(room.conversation.meter.value.$2, isEmpty);
        expect(tester.widget<OxSwitch>(toggle).value, isFalse);
        expect(room.conversation.lastTurnEnd?.replyRevision, isNull);
        expect(cancels, [ticket]);

        speech.recognition?.complete('迟到的转写');
        speech.synthesis?.complete(speech.clip);
        release?.complete();
        await tester.pumpAndSettle();
        expect(captures, [ticket]);
        expect(plays, hasLength(release == null ? 0 : 2));
        final messages = room.chat.messagesOf('voice-room');
        if (phase == OxVoicePhase.synthesizing || release != null) {
          expect(messages.map((row) => row.text), [
            'voice question',
            'First sentence. Second sentence.',
          ]);
          expect(
            messages.map((row) => row.deliveryState),
            everyElement('sent'),
          );
          expect(find.text('Voice room'), findsOneWidget);
        } else {
          expect(messages, isEmpty);
        }

        final retry = find.text('重新说话');
        if (phase == OxVoicePhase.recording) {
          inCall = true;
          await tester.tap(retry);
          await tester.pumpAndSettle();
          expect(find.text(reason), findsOneWidget);
          expect(room.conversation.phase, OxVoicePhase.failed);
          expect(captures, [ticket]);
          expect(levels, findsNothing);
          inCall = false;
          await tester.pumpAndSettle();
          expect(captures, [ticket]);
        }
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(captures, hasLength(2));
        expect(captures.last, isNot(ticket));
        await emit('frame', {'ticket': ticket, 'pcm': _samples(1600)});
        await emit('lost', {'ticket': ticket, 'reason': reason});
        await tester.pumpAndSettle();
        expect(room.conversation.phase, OxVoicePhase.recording);
        expect(room.conversation.recordedMs, 0);
        expect(find.text(reason), findsNothing);
        expect(tester.takeException(), isNull);
        await close(tester);
      });
    }

    for (final interruption in [
      '后台',
      '窗口失焦',
      '音频失焦',
      '页面覆盖',
      '切换会话',
      '新聊天轮次',
      '主动停止',
    ]) {
      testWidgets('$interruption 后结束续听，迟到的朗读不会重新打开麦克风', (tester) async {
        await open(tester, continuous: true);
        await startTurn(tester, holdPlayback: true);
        expect(room.audio.plays, hasLength(1));
        switch (interruption) {
          case '后台':
            final messenger = TestDefaultBinaryMessengerBinding
                .instance
                .defaultBinaryMessenger;
            for (final state in [
              AppLifecycleState.paused,
              AppLifecycleState.resumed,
            ]) {
              await messenger.handlePlatformMessage(
                SystemChannels.lifecycle.name,
                const StringCodec().encodeMessage(state.toString()),
                null,
              );
            }
          case '窗口失焦':
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );
          case '音频失焦':
            room.audio.losses.last('音频焦点已转移');
          case '页面覆盖':
            unawaited(
              navigator.currentState!.push<void>(
                MaterialPageRoute(
                  builder: (_) =>
                      VoiceCallPage(chat: room.chat, providers: room.providers),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(room.conversation.active, isFalse);
            navigator.currentState!.pop();
          case '切换会话':
            room.chat.createSession('另一个会话', agentId: 'voice-agent');
            room.chat.switchSession('voice-room');
          case '新聊天轮次':
            await room.chat.sendMessageWithActiveConfig('同时发出的文字');
          case '主动停止':
            await tester.tap(find.text('停止语音'));
        }
        room.audio.playback!.complete();
        await tester.pumpAndSettle();
        expect(room.audio.frames, hasLength(1));
        expect(room.conversation.active, isFalse);
        expect(tester.widget<OxSwitch>(toggle).value, isFalse);
        await close(tester);
      });
    }
  });
}
