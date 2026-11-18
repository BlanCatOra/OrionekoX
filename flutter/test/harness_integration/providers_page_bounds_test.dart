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
    // 说明：removeProvider 有 `if (_providers.length <= 1) return;` 保护，
    // 正常路径下删不到零个。页面的空态分支是防御性的，
    // 这里只验证「删到只剩一个」这个真实可达的边界。
    testWidgets('删到只剩一个 Provider 不崩', (tester) async {
      while (store.providers.length > 1) {
        store.removeProvider(store.providers.last.id);
      }
      expect(store.providers.length, 1);

      await pump(tester);

      expect(tester.takeException(), isNull, reason: '只剩一个不应抛异常');
      expect(find.byType(ProvidersPage), findsOneWidget);
    });

    testWidgets('最后一个 Provider 删不掉（既有保护）', (tester) async {
      while (store.providers.length > 1) {
        store.removeProvider(store.providers.last.id);
      }
      final last = store.providers.first;
      store.removeProvider(last.id);

      expect(store.providers.length, 1, reason: '最后一个 Provider 应被保留');
      expect(store.providers.first.id, last.id);
    });
  });

  group('索引越界', () {
    testWidgets('删掉当前选中的 Provider 后页面不崩', (tester) async {
      expect(store.providers, isNotEmpty);
      await pump(tester);
      expect(tester.takeException(), isNull);

      // 外部删除第一个 Provider（页面不监听，索引仍指向 0）
      final first = store.providers.first;
      store.removeProvider(first.id);

      // 重建页面触发读取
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
    });

    testWidgets('删到只剩一个 Provider 仍可用', (tester) async {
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

  group('正常路径', () {
    testWidgets('有 Provider 时正常渲染', (tester) async {
      expect(store.providers, isNotEmpty);
      await pump(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(ProvidersPage), findsOneWidget);
      expect(find.textContaining('服务商'), findsWidgets);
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
