import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/providers/providers_page.dart';

void main() {
  late Directory dir;
  late OxPersistenceService persistence;
  late OxAppProviders store;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('providers_page_proto_');
    persistence = OxPersistenceService(filePath: '${dir.path}/state.json');
    store = OxAppProviders(persistence: persistence);
  });

  tearDown(() async {
    store.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  testWidgets('切换或添加 Provider 时保留编辑，只向选定配置保存', (tester) async {
    for (final id in ['Alpha', 'Beta']) {
      store.upsertProvider(OxProviderConfig(
        id: id,
        name: id,
        endpoint: 'https://${id.toLowerCase()}.example/v1',
        models: const ['model'],
        selectedModel: 'model',
        isCustom: true,
        userAdded: true,
      ));
    }
    store.setActiveProvider('Alpha');
    await tester.pumpWidget(MaterialApp(
      home: OxThemeHost(
        controller: store.themeController,
        child: ProvidersPage(providersState: store),
      ),
    ));
    await tester.pumpAndSettle();
    final endpoint = find.descendant(
      of: find.byWidgetPredicate((w) => w is OxTextField && w.label == 'Base URL'),
      matching: find.byType(EditableText),
    );
    String currentUrl() => tester.widget<EditableText>(endpoint).controller.text;
    Future<void> press(String label) async {
      final button = find.text(label).first;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    Future<void> edit(String value) async {
      await tester.ensureVisible(endpoint);
      await tester.enterText(endpoint, value);
      await tester.pump();
    }

    await edit('https://alpha-draft.example/v1');
    store.setActiveProvider('Beta');
    await tester.pump();
    expect(currentUrl(), 'https://alpha-draft.example/v1');
    await press('Alpha');
    await press('Beta');
    await press('继续编辑');
    expect(currentUrl(), 'https://alpha-draft.example/v1');
    await press('添加');
    await press('继续编辑');
    expect(currentUrl(), 'https://alpha-draft.example/v1');
    await press('Alpha');
    await press('Beta');
    await press('放弃更改');
    expect(currentUrl(), 'https://beta.example/v1');
    expect(store.providers.singleWhere((p) => p.id == 'Alpha').endpoint,
        'https://alpha.example/v1');

    await edit('https://beta-edited.example/v1');
    await press('Beta');
    await press('Alpha');
    await press('保存并继续');
    expect(currentUrl(), 'https://alpha.example/v1');
    expect(store.providers.singleWhere((p) => p.id == 'Beta').endpoint,
        'https://beta-edited.example/v1');
    final restored = OxAppProviders(persistence: persistence)..restoreFromDisk();
    addTearDown(restored.dispose);
    expect(restored.providers.singleWhere((p) => p.id == 'Beta').endpoint,
        'https://beta-edited.example/v1');
  });

  testWidgets('ProvidersPage 切换自定义与预设 Provider 协议并显式持久化恢复', (tester) async {
    store.upsertProvider(
      const OxProviderConfig(
        id: 'custom_gw',
        name: 'Custom Gateway',
        endpoint: 'http://127.0.0.1:9999/v1',
        models: <String>['gw-model'],
        selectedModel: 'gw-model',
        isCustom: true,
        userAdded: true,
      ),
    );
    expect(store.activeProvider!.protocol, 'openai');

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: store.themeController,
          child: ProvidersPage(providersState: store),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    Future<void> press(String label) async {
      final row = find.text(label).last;
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    await press('OpenAI Chat');
    expect(find.widgetWithText(OxListTile, 'OpenAI Responses'), findsOneWidget);
    expect(find.widgetWithText(OxListTile, 'Anthropic'), findsOneWidget);
    expect(find.widgetWithText(OxListTile, 'Gemini'), findsOneWidget);
    await press('Anthropic');
    expect(store.activeProvider!.protocol, 'openai');
    await press('保存');
    expect(store.activeProvider!.protocol, 'anthropic');
    expect(find.text('工具搜索'), findsNothing);

    await press('Anthropic');
    await press('OpenAI Responses');
    expect(store.activeProvider!.protocol, 'anthropic');
    await press('保存');
    expect(store.activeProvider!.protocol, 'openai-responses');

    final restoredStore = OxAppProviders(persistence: persistence);
    addTearDown(restoredStore.dispose);
    restoredStore.restoreFromDisk();
    final restoredCustom = restoredStore.providers.singleWhere(
      (p) => p.id == 'custom_gw',
    );
    expect(restoredCustom.protocol, 'openai-responses');
    expect(
      restoredStore.providers.singleWhere((p) => p.id == 'anthropic').protocol,
      'anthropic',
    );
    expect(
      restoredStore.providers.singleWhere((p) => p.id == 'gemini').protocol,
      'gemini',
    );
    expect(
      restoredStore.providers
          .singleWhere((p) => p.id == 'openai_responses')
          .protocol,
      'openai-responses',
    );
    expect(
      restoredStore.providers
          .singleWhere((p) => p.id == 'ollama_local')
          .protocol,
      'openai',
    );
  });
}
