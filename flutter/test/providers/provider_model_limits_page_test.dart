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
            {'id': 'catalog-small', 'max_output_tokens': 2048},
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

  testWidgets('上游输出上限随模型切换，恢复思考预设不发网络请求', (tester) async {
    await open(tester);
    final fetch = find.widgetWithText(OxButton, '拉取上游模型');
    await tester.ensureVisible(fetch);
    await tester.runAsync(
      tester.widget<OxButton>(fetch).onPressed! as Future<void> Function(),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      final item = find.text(text).last;
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap('协议与高级参数');
    expect(find.text('上游 (2048)'), findsOneWidget);
    await tap('catalog-large');
    expect(find.text('上游 (65536)'), findsOneWidget);
    await tap('catalog-unspecified');
    expect(find.text('上游 (65536)'), findsNothing);
    await tap('自定义');
    final input = find.byWidgetPredicate(
      (w) => w is OxTextField && w.hint == '输入自定义上限（如 16384）',
    );
    expect(tester.widget<OxTextField>(input).controller!.text, isEmpty);
    await tap('恢复模型预设');
    expect(requests, 1);
    expect(
      store.activeProvider!
          .capabilitiesForModel('catalog-unspecified')
          .supportedThinkingLevels,
      ['auto', 'none'],
    );
  });
  testWidgets('从清单继续浏览并选中第 25 个模型', (tester) async {
    final models = [for (var i = 1; i <= 30; i++) 'book-model-${i.toString().padLeft(2, '0')}'];
    store.upsertProvider(OxProviderConfig(id: 'models', name: 'Models', isCustom: true,
      userAdded: true, endpoint: 'http://127.0.0.1:${host.port}/v1',
      models: models, selectedModel: models.first));
    await tester.pumpWidget(MaterialApp(home: OxThemeHost(
      controller: store.themeController, child: ProvidersPage(providersState: store),
    )));
    await tester.pumpAndSettle();
    expect(find.text(models[24]), findsNothing);
    final more = find.text('显示更多模型（24/30）');
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    final model = find.text(models[24]);
    await tester.ensureVisible(model);
    await tester.tap(model);
    await tester.pumpAndSettle();
    expect(store.activeProvider?.selectedModel, models[24]);
    expect(requests, 0);
  });

  testWidgets('取消慢速探测后可立即拉取，新回执仍属于当前操作', (tester) async {
    await open(tester);
    final fetch = find.widgetWithText(OxButton, '拉取上游模型');
    final action = tester.widget<OxButton>(fetch).onPressed! as Future<void> Function();
    late Future<void> old;
    await tester.runAsync(() async {
      requestArrived = Completer<void>();
      replyGate = Completer<void>();
      old = action();
      await requestArrived!.future.timeout(const Duration(seconds: 4));
    });
    await tester.pump();
    final cancel = find.widgetWithText(OxButton, '取消拉取');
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
    expect(find.text('上游模型 (3)'), findsOneWidget);
  });

  testWidgets('修改主机时忽略前一个主机迟到的模型清单', (tester) async {
    await open(tester);
    final fetch = find.widgetWithText(OxButton, '拉取上游模型');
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
    expect(find.text('上游模型 (3)'), findsNothing);
  });
}
