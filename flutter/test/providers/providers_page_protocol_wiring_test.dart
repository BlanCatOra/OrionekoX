import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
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

  testWidgets('ProvidersPage 切换自定义与预设 Provider 协议并显式持久化恢复', (tester) async {
    store.upsertProvider(
      const OxProviderConfig(
        id: 'custom_gw',
        name: 'Custom Gateway',
        endpoint: 'http://127.0.0.1:9999/v1',
        models: <String>['gw-model'],
        selectedModel: 'gw-model',
        isCustom: true,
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

    final advancedToggle = find.text('协议与高级参数');
    await tester.ensureVisible(advancedToggle);
    await tester.tap(advancedToggle);
    await tester.pumpAndSettle();

    final anthropicChip = find.text('Anthropic Messages');
    await tester.ensureVisible(anthropicChip);
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('OpenAI Chat Completions'), findsOneWidget);
    expect(find.text('OpenAI Responses'), findsWidgets);
    expect(anthropicChip, findsOneWidget);
    expect(find.text('Gemini GenerateContent'), findsOneWidget);

    await tester.tap(anthropicChip);
    await tester.pump(const Duration(milliseconds: 100));
    expect(store.activeProvider!.protocol, 'openai');
    final save = find.text('保存');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(store.activeProvider!.protocol, 'anthropic');

    final rawSaved = persistence.loadSync();
    final rawProviders = rawSaved['providers'] as List<dynamic>;
    final savedCustom = rawProviders
        .whereType<Map<String, dynamic>>()
        .singleWhere((p) => p['id'] == 'custom_gw');
    expect(savedCustom['protocol'], 'anthropic');

    final restoredStore = OxAppProviders(persistence: persistence);
    addTearDown(restoredStore.dispose);
    restoredStore.restoreFromDisk();
    final restoredCustom = restoredStore.providers.singleWhere(
      (p) => p.id == 'custom_gw',
    );
    expect(restoredCustom.protocol, 'anthropic');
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
