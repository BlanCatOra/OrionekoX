import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/voice/ox_voice_audio.dart';
import 'package:orionekox/core/services/voice/ox_voice_pcm.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/voice_profile_sheet.dart';

class _LoopbackHttp extends HttpOverrides {}

Future<void> _waitFor(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 4));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('语音夹具未返回');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Finder _button(String label) => find.byWidgetPredicate(
  (widget) => widget is OxButton && widget.label == label,
);

void main() {
  testWidgets('Android 试听中断给出具体原因，停止与播完各有回执，音色保持原样', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 980);
    addTearDown(tester.view.reset);
    final pcm = OxPcmAudio(Uint8List.fromList([1, 10, 30, 0]));
    final requests = <Map<String, Object?>>[];
    final server = (await tester.runAsync(() async {
      final peer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      peer.listen((request) async {
        expect(request.uri.path, '/v1/audio/speech');
        requests.add(
          (jsonDecode(await utf8.decoder.bind(request).join()) as Map)
              .cast<String, Object?>(),
        );
        request.response.headers.contentType = ContentType('audio', 'wav');
        request.response.add(pcm.toWav());
        await request.response.close();
      });
      return peer;
    }))!;
    addTearDown(() => server.close(force: true));

    const audioChannel = MethodChannel('orionekox/voice-audio');
    const localChannel = MethodChannel('orionekox/local-speech');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final previews = <String, Completer<void>>{};
    final cancellations = <String>[];
    Completer<void>? holdCancel;
    messenger.setMockMethodCallHandler(
      localChannel,
      (_) async => {'supported': true, 'installed': true},
    );
    messenger.setMockMethodCallHandler(audioChannel, (call) async {
      final args = call.arguments as Map;
      final ticket = args['ticket'] as String;
      switch (call.method) {
        case 'preview':
          expect(args['pcm'], pcm.samples);
          expect(args['rate'], pcm.rate);
          expect(args['channels'], pcm.channels);
          expect(previews.containsKey(ticket), isFalse);
          await (previews[ticket] = Completer<void>()).future;
        case 'cancel':
          cancellations.add(ticket);
          await holdCancel?.future;
        case 'play':
          expect(ticket, 'other-turn');
        default:
          fail('未知音频方法 ${call.method}');
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(audioChannel, null);
      messenger.setMockMethodCallHandler(localChannel, null);
    });

    Future<void> lose(String ticket, String reason) =>
        messenger.handlePlatformMessage(
          audioChannel.name,
          audioChannel.codec.encodeMethodCall(
            MethodCall('lost', {'ticket': ticket, 'reason': reason}),
          ),
          (_) {},
        );

    final dir = Directory.systemTemp.createTempSync('ox_preview_test_');
    final path = '${dir.path}/state.json';
    final disk = OxPersistenceService(filePath: path);
    final providers = OxAppProviders(persistence: disk);
    addTearDown(() {
      providers.dispose();
      dir.deleteSync(recursive: true);
    });
    const voice = OxAgentVoiceProfile(
      providerId: 'speech',
      sttModel: 'whisper-fixture',
      ttsModel: 'tts-fixture',
      voice: 'saved-voice',
    );
    providers
      ..upsertProvider(
        OxProviderConfig(
          id: 'speech',
          name: 'Speech fixture',
          protocol: 'openai',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['chat-fixture'],
          selectedModel: 'chat-fixture',
        ),
      )
      ..upsertAgent(
        const OxAgentSummary(
          id: 'voice-agent',
          name: 'Agent A',
          providerId: 'speech',
          voiceProfile: voice,
        ),
      );

    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => OxButton(
                label: '打开档案',
                onPressed: () =>
                    showOxVoiceProfile(context, providers, 'voice-agent'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(_button('打开档案'));
    await tester.pumpAndSettle();

    final regular = OxAndroidVoiceAudio();
    addTearDown(regular.dispose);
    final regularLosses = <String>[];
    await regular.play('other-turn', pcm, regularLosses.add);

    Future<String> startPreview() async {
      final count = previews.length;
      final button = _button('试听音色');
      await tester.ensureVisible(button);
      final action = tester.widget<OxButton>(button).onPressed!;
      await tester.runAsync(() async {
        HttpOverrides.runWithHttpOverrides(action, _LoopbackHttp());
        await _waitFor(() => previews.length == count + 1);
      });
      await tester.pump();
      expect(_button('停止试听'), findsOneWidget);
      return previews.keys.last;
    }

    Future<void> complete(String ticket, {PlatformException? error}) async {
      await tester.runAsync(() async {
        final ack = previews[ticket]!;
        if (error == null) {
          ack.complete();
        } else {
          ack.completeError(error);
        }
        await _waitFor(() => cancellations.contains(ticket));
      });
      await tester.pumpAndSettle();
    }

    const focus = '音频焦点已转移，语音已停止。';
    const device = '音频输出设备已断开，语音已停止。';
    for (final reason in [focus, device]) {
      final ticket = await startPreview();
      await lose(ticket, reason);
      await complete(ticket);
      final status = '$reason 请重新试听。';
      expect(find.text(status), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel(status)),
        matchesSemantics(label: status, isLiveRegion: true),
      );
      expect(regularLosses, isEmpty);
    }

    final stopped = await startPreview();
    holdCancel = Completer<void>();
    await tester.tap(_button('停止试听').hitTestable());
    await tester.pump();
    expect(_button('正在停止试听'), findsOneWidget);
    expect(cancellations.last, stopped);
    holdCancel!.complete();
    holdCancel = null;
    await tester.pumpAndSettle();
    expect(find.text('已停止试听。'), findsOneWidget);

    final natural = await startPreview();
    await lose(stopped, focus);
    await complete(stopped);
    expect(_button('停止试听'), findsOneWidget);
    await complete(natural);
    expect(find.text('已停止试听。'), findsNothing);
    expect(find.textContaining('请重新试听'), findsNothing);
    expect(tester.widget<OxButton>(_button('试听音色')).onPressed, isNotNull);

    final rejected = await startPreview();
    const rejection = '系统未授予音频焦点。';
    await complete(
      rejected,
      error: PlatformException(code: 'VOICE_AUDIO', message: rejection),
    );
    expect(find.text(rejection), findsOneWidget);
    await lose('other-turn', focus);
    expect(regularLosses, [focus]);
    expect(cancellations, previews.keys.toList());
    expect(
      requests.map((request) => request['voice']),
      List.filled(5, voice.voice),
    );
    expect(
      requests.map((request) => request['model']),
      List.filled(5, voice.ttsModel),
    );
    final cold = OxAppProviders(
      persistence: OxPersistenceService(filePath: path),
    )..restoreFromDisk();
    try {
      expect(
        cold.activeAgentById('voice-agent')?.voiceProfile?.toJson(),
        voice.toJson(),
      );
    } finally {
      cold.dispose();
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
