import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/providers/providers_page.dart';

/// Provider 页在列表为空或索引越界时不得崩。
///
/// 页面的 `_current` 直接按 `_selectedProviderIndex` 索引列表。
/// 若外部删掉当前 Provider，索引会越界，读取即抛 RangeError。
/// 页面不监听 store 变化，因此必须自己夹紧索引 + 处理空列表。
void main() {
  late OxAppProviders store;

  setUp(() {
    store = OxAppProviders();
  });

  tearDown(() {
    store.dispose();
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: store.themeController,
          child: ProvidersPage(providersState: store),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  group('空列表', () {
    testWidgets('删除全部 Provider 后展示干净空态且不崩', (tester) async {
      while (store.providers.isNotEmpty) {
        store.removeProvider(store.providers.last.id);
      }
      expect(store.providers, isEmpty);

      await pump(tester);

      expect(tester.takeException(), isNull, reason: '空列表不应抛异常');
      expect(find.byType(ProvidersPage), findsOneWidget);
      expect(find.textContaining('添加 Provider'), findsWidgets);
    });

    testWidgets('支持逐个删除直至空列表', (tester) async {
      while (store.providers.length > 1) {
        store.removeProvider(store.providers.last.id);
      }
      final last = store.providers.first;
      store.removeProvider(last.id);

      expect(store.providers, isEmpty);
    });
  });

  group('索引越界', () {
    testWidgets('删掉当前选中的 Provider 后页面不崩', (tester) async {
      store.upsertProvider(store.providers.first.copyWith(userAdded: true));
      await pump(tester);
      expect(tester.takeException(), isNull);

      // 外部删除当前 Provider
      final first = store.visibleProviders.first;
      store.removeProvider(first.id);

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: store.themeController,
            child: ProvidersPage(providersState: store),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull, reason: '索引越界不应抛 RangeError');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(OxButton, '添加 Provider'), findsOneWidget);
      expect(find.text('保存'), findsNothing);
    });

    testWidgets('删到只剩一个 Provider 仍可用', (tester) async {
      store.upsertProvider(store.providers.first.copyWith(userAdded: true));
      await pump(tester);

      while (store.providers.length > 1) {
        store.removeProvider(store.providers.last.id);
      }
      expect(store.providers.length, 1);

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: store.themeController,
            child: ProvidersPage(providersState: store),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(find.byType(ProvidersPage), findsOneWidget);
    });
  });

  Future<void> choosePreset(WidgetTester tester, String name) async {
    final current = find.widgetWithText(OxListTile, 'OpenAI').last;
    await tester.ensureVisible(current);
    await tester.tap(current);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(OxTextField, '搜索 Provider'), name);
    await tester.pumpAndSettle();
    final option = find.widgetWithText(OxListTile, name).last;
    await tester.ensureVisible(option);
    await tester.tap(option);
    await tester.pumpAndSettle();
  }

  group('正常路径', () {
    testWidgets('首次添加失败后保留表单，重试成功后才启用 Provider', (tester) async {
      final retryStore = _RetryProviderStore();
      addTearDown(retryStore.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: retryStore.themeController,
            child: ProvidersPage(providersState: retryStore),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final previousProviderId = retryStore.activeProviderId;
      await tester.tap(find.widgetWithText(OxButton, '添加 Provider'));
      await tester.pumpAndSettle();

      await choosePreset(tester, 'Ollama');
      final manual = find.widgetWithText(OxButton, '手动添加');
      await tester.ensureVisible(manual);
      await tester.tap(manual);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(OxTextField, '模型 ID'), 'fixture-model');
      await tester.tap(find.text('保存').last);
      await tester.pumpAndSettle();
      final name = find.widgetWithText(OxTextField, '名称');
      await tester.ensureVisible(name);
      await tester.enterText(name, '本地测试');
      final submit = find.widgetWithText(OxButton, '添加并启用');
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pump(const Duration(milliseconds: 250));

      expect(tester.widget<OxButton>(submit).busy, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(submit, findsOneWidget);
      expect(retryStore.visibleProviders, isEmpty);

      retryStore.firstSave.complete(false);
      await tester.pumpAndSettle();
      expect(find.text('保存失败，请重试。'), findsOneWidget);
      expect(tester.widget<OxTextField>(name).controller!.text, '本地测试');
      expect(retryStore.activeProviderId, previousProviderId);

      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(submit, findsNothing);
      expect(retryStore.visibleProviders.single.name, '本地测试');
      expect(retryStore.activeProviderId, 'ollama_local');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('更新同一预设地址时保留密钥，切换地址后需要重新填写', (tester) async {
      const fixtureKey = 'fixture-token';
      final saved = store.providers
          .firstWhere((p) => p.id == 'deepseek')
          .copyWith(
              apiKey: fixtureKey, userAdded: true,
              models: const ['fixture-model'], selectedModel: 'fixture-model',
          );
      store.upsertProvider(saved);
      await pump(tester);

      final add = find.widgetWithText(OxButton, '添加');
      final update = find.widgetWithText(OxButton, '更新并启用');
      Future<void> submit() async {
        await tester.ensureVisible(update);
        await tester.pumpAndSettle();
        await tester.tap(update);
        await tester.pumpAndSettle();
      }

      await tester.tap(add);
      await tester.pumpAndSettle();
      await choosePreset(tester, 'DeepSeek');
      expect(find.text('已加密保存'), findsOneWidget);
      await submit();
      expect(store.visibleProviders.single.apiKey, fixtureKey);

      await tester.tap(add);
      await tester.pumpAndSettle();
      await choosePreset(tester, 'DeepSeek');
      final endpoint = find.widgetWithText(OxTextField, 'Base URL').last;
      await tester.ensureVisible(endpoint);
      await tester.enterText(endpoint, 'https://example.com/v1');
      await tester.pumpAndSettle();
      expect(find.text('已加密保存'), findsNothing);
      await submit();
      expect(store.visibleProviders.single.endpoint, 'https://example.com/v1');
      expect(store.visibleProviders.single.apiKey, isEmpty);
    });

    testWidgets('有 Provider 时正常渲染', (tester) async {
      store.upsertProvider(store.providers.first.copyWith(userAdded: true));
      await pump(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(ProvidersPage), findsOneWidget);
      expect(find.textContaining('Provider'), findsWidgets);
    });

    testWidgets('切换 Provider 不抛异常', (tester) async {
      if (store.providers.length < 2) {
        store.upsertProvider(
          const OxProviderConfig(
            id: 'extra',
            name: '额外服务商',
            endpoint: 'http://127.0.0.1:9000/v1',
            models: ['m'],
            selectedModel: 'm',
          ),
        );
      }
      await pump(tester);

      final buttons = find.byType(OxButton);
      expect(buttons, findsWidgets);
      await tester.ensureVisible(buttons.last);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(buttons.last);
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
    });
  });
}

class _RetryProviderStore extends OxAppProviders {
  final firstSave = Completer<bool>();
  bool _attempted = false;

  @override
  Future<bool> saveProvider(OxProviderConfig config) {
    if (_attempted) return super.saveProvider(config);
    _attempted = true;
    return firstSave.future;
  }
}
