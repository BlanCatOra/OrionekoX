import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/providers/providers_page.dart';

class _Binding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _Binding();
  late HttpServer host;
  late OxAppProviders store;
  late int requests;
  Completer<void>? requestArrived, replyGate;
  setUp(() async {
    host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    store = OxAppProviders();
    requests = 0;
    requestArrived = null;
    replyGate = null;
    host.listen((req) async {
      requests++;
      requestArrived?.complete();
      await replyGate?.future;
      req.response.write(
        jsonEncode({
          'data': [
            {
              'id': 'catalog-small',
              'max_output_tokens': 2048,
              'context_length': 32768,
              'input_modalities': ['text', 'image'],
              'supported_parameters': ['tools', 'reasoning_effort'],
              'reasoning_efforts': ['low', 'high'],
            },
            {
              'id': 'catalog-large',
              'top_provider': {'max_completion_tokens': 65536},
            },
            {'id': 'catalog-unspecified', 'context_length': 100000},
          ],
        }),
      );
      await req.response.close();
    });
  });
  tearDown(() async {
    if (replyGate != null && !replyGate!.isCompleted) replyGate!.complete();
    store.dispose();
    await host.close(force: true);
  });
  Future<void> open(WidgetTester tester) async {
    store.upsertProvider(
      OxProviderConfig(
        id: 'catalog',
        name: 'Catalog',
        endpoint: 'http://127.0.0.1:${host.port}/v1',
        isCustom: true,
        userAdded: true,
        models: const ['catalog-small'],
        selectedModel: 'catalog-small',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: store.themeController,
          child: ProvidersPage(providersState: store),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder option(String label) => find.widgetWithText(OxListTile, label).last;
  Finder field(String label) => find.widgetWithText(OxTextField, label);

  testWidgets('添加 Provider 后在短弹层中同时看到结构化回执和模型选择', (tester) async {
    tester.view.physicalSize = const Size(400, 648);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: OxThemeHost(
        controller: store.themeController,
        child: ProvidersPage(providersState: store),
      ),
    ));
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(OxButton, '添加 Provider'));
    final endpoint = field('Base URL');
    await tester.ensureVisible(endpoint);
    await tester.enterText(endpoint, 'http://127.0.0.1:${host.port}/v1');
    final fetch = find.widgetWithText(OxButton, '测试连接');
    await tester.ensureVisible(fetch);
    await tester.runAsync(
      tester.widget<OxButton>(fetch).onPressed! as Future<void> Function(),
    );
    await tester.pumpAndSettle();
    final result = find.textContaining('发现 3 个模型').hitTestable();
    final model = find.widgetWithText(OxSelectField, '默认模型').hitTestable();
    expect(result, findsOneWidget);
    expect(model, findsOneWidget);
    expect(tester.getBottomLeft(result).dy,
        lessThan(tester.getTopLeft(find.widgetWithText(OxButton, '添加并启用')).dy));
    expect(requests, 1);
  });

  testWidgets('拉取能力和限制，逐模型修改后按各自设置发起请求', (tester) async {
    await open(tester);
    final fetch = find.widgetWithText(OxButton, '测试连接');
    await tester.ensureVisible(fetch);
    await tester.runAsync(
      tester.widget<OxButton>(fetch).onPressed! as Future<void> Function(),
    );
    await tester.pumpAndSettle();

    await tap(tester, find.text('协议与高级参数'));
    expect(tester.widget<OxTextField>(field('最大输出')).hint, '2048');
    expect(tester.widget<OxTextField>(field('上下文容量')).hint, '32768');
    expect(find.widgetWithText(OxSelectField, 'Thinking Effort'), findsOneWidget);
    await tester.ensureVisible(field('最大输出'));
    await tester.enterText(field('最大输出'), '1024');

    await tap(tester, option('catalog-small'));
    await tap(tester, option('catalog-large'));
    expect(tester.widget<OxTextField>(field('最大输出')).hint, '65536');
    expect(tester.widget<OxTextField>(field('最大输出')).controller!.text, isEmpty);
    await tester.ensureVisible(field('上下文容量'));
    await tester.enterText(field('上下文容量'), '131072');
    await tap(tester, find.widgetWithText(OxButton, '保存'));

    final config = OxProviderConfig.fromJson(store.activeProvider!.toJson());
    expect(config.selectedModel, 'catalog-large');
    expect(config.modelSettings['catalog-large']?.contextTokens, 131072);
    expect(config.modelCatalog['catalog-small']?.contextTokens, 32768);
    expect(config.toRequestOptions(model: 'catalog-small').maxTokens, 1024);
    expect(config.toRequestOptions(model: 'catalog-large').maxTokens, isNull);
    final caps = config.capabilitiesForModel('catalog-small');
    expect(caps.supportsVision, isTrue);
    expect(caps.supportsThinking, isTrue);
    expect(caps.supportedThinkingLevels, ['auto', 'low', 'high']);
    expect(requests, 1);
  });

  testWidgets('关闭模型选择再保存时保留目录中的未选模型', (tester) async {
    await open(tester);
    final fetch = find.widgetWithText(OxButton, '测试连接');
    await tester.ensureVisible(fetch);
    await tester.runAsync(
      tester.widget<OxButton>(fetch).onPressed! as Future<void> Function(),
    );
    await tester.pumpAndSettle();
    await tap(tester, option('catalog-small'));
    expect(option('catalog-large'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(OxButton, '保存'));
    expect(store.activeProvider!.selectedModel, 'catalog-small');
    expect(store.activeProvider!.models, contains('catalog-large'));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(MaterialApp(
      home: OxThemeHost(
        controller: store.themeController,
        child: ProvidersPage(providersState: store),
      ),
    ));
    await tester.pumpAndSettle();
    await tap(tester, option('catalog-small'));
    expect(option('catalog-large'), findsOneWidget);
    expect(requests, 1);
  });

  testWidgets('搜索并选择第 25 个模型，保存前当前配置保持不变', (tester) async {
    final models = [for (var i = 1; i <= 30; i++) 'book-model-${i.toString().padLeft(2, '0')}'];
    store.upsertProvider(OxProviderConfig(id: 'models', name: 'Models', isCustom: true,
      userAdded: true, endpoint: 'http://127.0.0.1:${host.port}/v1',
      models: models, selectedModel: models.first));
    await tester.pumpWidget(MaterialApp(home: OxThemeHost(
      controller: store.themeController, child: ProvidersPage(providersState: store),
    )));
    await tester.pumpAndSettle();
    expect(find.text(models[24]), findsNothing);
    await tap(tester, option(models.first));
    await tester.enterText(find.widgetWithText(OxTextField, '搜索模型'), models[24]);
    await tester.pumpAndSettle();
    await tap(tester, option(models[24]));
    expect(store.activeProvider?.selectedModel, models.first);
    await tap(tester, find.widgetWithText(OxButton, '保存'));
    expect(store.activeProvider?.selectedModel, models[24]);
    expect(requests, 0);
  });

  testWidgets('取消慢速探测后可立即拉取，新回执仍属于当前操作', (tester) async {
    await open(tester);
    final fetch = find.widgetWithText(OxButton, '测试连接');
    final action = tester.widget<OxButton>(fetch).onPressed! as Future<void> Function();
    late Future<void> old;
    await tester.runAsync(() async {
      requestArrived = Completer<void>();
      replyGate = Completer<void>();
      old = action();
      await requestArrived!.future.timeout(const Duration(seconds: 4));
    });
    await tester.pump();
    final cancel = find.widgetWithText(OxButton, '取消测试');
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pump();
    final blocked = replyGate!;
    requestArrived = null;
    replyGate = null;
    await tester.runAsync(() async {
      await old.timeout(const Duration(seconds: 3));
      await (tester.widget<OxButton>(fetch).onPressed! as Future<void> Function())();
      blocked.complete();
    });
    await tester.pumpAndSettle();
    expect(requests, 2);
    expect(find.textContaining('发现 3 个模型'), findsOneWidget);
  });

  testWidgets('修改主机时忽略前一个主机迟到的模型清单', (tester) async {
    await open(tester);
    final fetch = find.widgetWithText(OxButton, '测试连接');
    final action =
        tester.widget<OxButton>(fetch).onPressed! as Future<void> Function();
    late Future<void> pending;
    await tester.runAsync(() async {
      requestArrived = Completer<void>();
      replyGate = Completer<void>();
      pending = action();
      await requestArrived!.future.timeout(const Duration(seconds: 4));
    });
    final field = find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is OxTextField && w.label == 'Base URL',
      ),
      matching: find.byType(EditableText),
    );
    await tester.ensureVisible(field);
    await tester.enterText(field, 'http://127.0.0.1:${host.port}/other');
    await tester.runAsync(() async {
      replyGate!.complete();
      await pending;
    });
    await tester.pumpAndSettle();
    expect(find.text('catalog-large'), findsNothing);
    expect(find.textContaining('发现 3 个模型'), findsNothing);
  });
}
