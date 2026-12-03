import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/session_settings_page.dart';

const _agentId = 'reader';
const _keyA = 'fixture-service-a';
const _keyB = 'fixture-service-b';
const _reply = '观测记录已收到。';
const _draft = '下一轮补上当天的云量。';
final _android = TargetPlatformVariant.only(TargetPlatform.android);

typedef _Request = ({
  String source,
  String path,
  String model,
  bool hasAuthorization,
  bool usesBearerA,
  bool hasServiceKey,
  bool usesServiceKeyB,
});

class _RealHttp extends HttpOverrides {}

class _Storage extends OxPersistenceService {
  _Storage({required super.filePath});

  bool defer = false;

  @override
  void saveSync(Map<String, dynamic> state) {
    if (!defer) super.saveSync(state);
  }
}

class _Fixture {
  _Fixture(this.providers, this.storage, this.requests);

  final OxAppProviders providers;
  final _Storage storage;
  final List<_Request> requests;

  static Future<_Fixture> open(WidgetTester tester) async {
    final folder = Directory.systemTemp.createTempSync('ox-session-model-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final requests = <_Request>[];
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    const catalogs = {
      'a': ['a-base', 'a-alt', 'same-id'],
      'b': ['b-only', 'same-id'],
    };
    for (final source in catalogs.keys) {
      final server = (await tester.runAsync(() async {
        final listener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        listener.listen((request) async {
          final body =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          final model = body['model'] as String;
          final auth = request.headers.value(HttpHeaders.authorizationHeader);
          final serviceKey = request.headers.value('x-fixture-service');
          requests.add((
            source: source,
            path: request.uri.path,
            model: model,
            hasAuthorization: auth != null,
            usesBearerA: auth == 'Bearer $_keyA',
            hasServiceKey: serviceKey != null,
            usesServiceKeyB: serviceKey == _keyB,
          ));
          if (!catalogs[source]!.contains(model)) {
            request.response.statusCode = HttpStatus.notFound;
          } else {
            request.response.headers.contentType = ContentType(
              'text',
              'event-stream',
              charset: 'utf-8',
            );
            request.response.write(
              'data: {"choices":[{"delta":{"content":"$_reply"}}]}\n\ndata: [DONE]\n\n',
            );
          }
          await request.response.close();
        });
        return listener;
      }))!;
      addTearDown(() => server.close(force: true));
      providers.upsertProvider(
        OxProviderConfig(
          id: source,
          name: '合成服务商 ${source.toUpperCase()}',
          endpoint: 'http://127.0.0.1:${server.port}/$source/v1',
          models: catalogs[source]!,
          selectedModel: catalogs[source]!.first,
          protocol: 'openai',
          apiKey: source == 'a' ? _keyA : _keyB,
          authType: source == 'a' ? 'bearer' : 'header',
          authHeaderName: source == 'a' ? '' : 'X-Fixture-Service',
          maxRetries: 0,
        ),
      );
    }
    providers.upsertAgent(
      const OxAgentSummary(
        id: _agentId,
        name: '校对',
        providerId: 'a',
        model: 'a-base',
      ),
    );
    return _Fixture(
      providers,
      _Storage(filePath: '${folder.path}/state.json'),
      requests,
    );
  }

  OxChatRuntimeController runtime({bool cold = false}) {
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      persistence: cold
          ? OxPersistenceService(filePath: storage.filePath)
          : storage,
      seedInitialDemo: false,
      seedCardGreeting: false,
      resumeHarness: false,
    );
    addTearDown(runtime.dispose);
    return runtime;
  }

  Map storedSession(String id) {
    final loaded = OxPersistenceService(filePath: storage.filePath).loadSync();
    return (loaded['chatSessions'] as List).cast<Map>().singleWhere(
      (row) => row['id'] == id,
    );
  }

  Future<void> mount(
    WidgetTester tester,
    OxChatRuntimeController runtime,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 850);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      OxMotionScope(
        config: const OxMotionConfig(reduceMotion: true),
        child: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            home: SessionSettingsPage(providers: providers, runtime: runtime),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<bool> send(
    WidgetTester tester,
    OxChatRuntimeController runtime,
  ) async {
    final accepted = (await tester.runAsync(
      () => HttpOverrides.runWithHttpOverrides(
        () => runtime.sendMessageWithActiveConfig('请整理这一条观测记录。'),
        _RealHttp(),
      ).timeout(const Duration(seconds: 7)),
    ))!;
    await tester.pumpAndSettle();
    if (accepted) {
      expect(runtime.messages.last.deliveryState, 'sent');
      expect(runtime.messages.last.text, _reply);
    }
    return accepted;
  }

  void expectRequest(String source, String model) {
    final isA = source == 'a';
    expect(requests.last, (
      source: source,
      path: '/$source/v1/chat/completions',
      model: model,
      hasAuthorization: isA,
      usesBearerA: isA,
      hasServiceKey: !isA,
      usesServiceKeyB: !isA,
    ));
  }
}

Finder _group(String provider) =>
    find.byKey(ValueKey('session-model-$provider'));

Finder _option(String provider, String model) =>
    find.descendant(of: _group(provider), matching: find.text(model));

Future<void> _choose(WidgetTester tester, Finder option) async {
  await tester.ensureVisible(option);
  await tester.tap(option);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('会话设置同时切换服务商和模型，冷重开按原选择发送', (tester) async {
    final fixture = await _Fixture.open(tester);
    final original = fixture.runtime();
    final sibling = original.createSession('另外一份记录', agentId: _agentId);
    final session = original.createSession(
      '河边的观测',
      agentId: _agentId,
      modelOverride: 'a-alt',
    );

    await fixture.mount(tester, original);
    expect(
      fixture.storedSession(session.id).containsKey('providerOverride'),
      isFalse,
    );
    expect(find.text('合成服务商 A · a-alt'), findsOneWidget);
    expect(await fixture.send(tester, original), isTrue);
    fixture.expectRequest('a', 'a-alt');

    expect(_option('a', 'same-id'), findsOneWidget);
    expect(_option('b', 'same-id'), findsOneWidget);
    await _choose(tester, _option('b', 'same-id'));
    expect(
      tester.widget<OxChoiceChipGroup<String>>(_group('a')).selectedValue,
      '',
    );
    expect(
      tester.widget<OxChoiceChipGroup<String>>(_group('b')).selectedValue,
      'same-id',
    );
    expect(find.text('合成服务商 B · same-id'), findsOneWidget);
    await _choose(tester, _option('b', 'b-only'));
    expect(find.text('此会话已切换为 合成服务商 B · b-only'), findsOneWidget);
    expect(fixture.storedSession(session.id)['providerOverride'], 'b');
    expect(fixture.storedSession(session.id)['modelOverride'], 'b-only');

    await tester.pumpWidget(const SizedBox.shrink());
    final cold = fixture.runtime(cold: true);
    expect(cold.activeSession.id, session.id);
    expect(cold.apiProviderOf(cold.activeSession)?.id, 'b');
    expect(cold.activeEffectiveModel, 'b-only');
    expect(await fixture.send(tester, cold), isTrue);
    fixture.expectRequest('b', 'b-only');

    cold.switchSession(sibling.id);
    expect(await fixture.send(tester, cold), isTrue);
    fixture.expectRequest('a', 'a-base');
    expect(fixture.providers.activeAgentById(_agentId)?.providerId, 'a');
    expect(fixture.providers.activeAgentById(_agentId)?.model, 'a-base');

    cold.switchSession(session.id);
    await fixture.mount(tester, cold);
    expect(find.text('合成服务商 B · b-only'), findsOneWidget);
    await _choose(tester, find.text('跟随默认'));
    expect(find.text('合成服务商 A · a-base'), findsOneWidget);
    final reset = fixture.storedSession(session.id);
    expect(reset.containsKey('providerOverride'), isFalse);
    expect(reset['modelOverride'], '');
    expect(await fixture.send(tester, cold), isTrue);
    fixture.expectRequest('a', 'a-base');
    expect(fixture.requests, hasLength(4));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);

  testWidgets('会话模型保存延迟时保留原绑定，服务商失效后重选才发送', (tester) async {
    final fixture = await _Fixture.open(tester);
    final runtime = fixture.runtime();
    final session = runtime.createSession('重选模型', agentId: _agentId);
    await fixture.mount(tester, runtime);
    await _choose(tester, _option('b', 'b-only'));
    runtime.saveDraft(_draft);
    runtime.flushDraftNow();

    fixture.storage.defer = true;
    await _choose(tester, _option('a', 'a-alt'));
    expect(find.text('会话模型未保存，请重试。'), findsOneWidget);
    expect(find.text('合成服务商 B · b-only'), findsOneWidget);
    expect(fixture.storedSession(session.id)['providerOverride'], 'b');
    expect(fixture.storedSession(session.id)['modelOverride'], 'b-only');
    fixture.storage.defer = false;

    final providerB = fixture.providers.providers.singleWhere(
      (p) => p.id == 'b',
    );
    fixture.providers.upsertProvider(
      providerB.copyWith(models: const ['same-id'], selectedModel: 'same-id'),
    );
    await tester.pumpAndSettle();
    expect(find.text('此会话所选服务商或模型不可用，请重新选择。'), findsOneWidget);
    expect(_option('b', 'b-only'), findsNothing);
    expect(await fixture.send(tester, runtime), isFalse);

    fixture.providers.removeProvider('b');
    await tester.pumpAndSettle();
    expect(find.text('此会话所选服务商或模型不可用，请重新选择。'), findsOneWidget);
    expect(await fixture.send(tester, runtime), isFalse);
    expect(fixture.requests, isEmpty);
    expect(runtime.errorForSession(session.id), contains('重新选择服务商和模型'));
    expect(runtime.currentDraft, _draft);

    await _choose(tester, _option('a', 'a-alt'));
    expect(fixture.storedSession(session.id)['providerOverride'], 'a');
    expect(fixture.storedSession(session.id)['modelOverride'], 'a-alt');
    expect(await fixture.send(tester, runtime), isTrue);
    fixture.expectRequest('a', 'a-alt');
    expect(fixture.requests, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);
}
