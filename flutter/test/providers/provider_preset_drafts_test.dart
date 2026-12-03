import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/providers/providers_page.dart';

import '../data_migration/synthetic_keyed_vault.dart';

class _PendingClient extends Fake implements HttpClient {
  final request = Completer<HttpClientRequest>();
  bool cancelled = false;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) => request.future;

  @override
  void close({bool force = false}) => cancelled = force;
}

void main() {
  late WidgetTester tester;
  late File state;
  late String baseline;
  late SyntheticKeyedVault vault;
  late OxAppProviders store;

  Future<void> tap(Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target.hitTestable());
    await tester.pumpAndSettle();
  }

  Future<void> press(String label) => tap(find.text(label).last);

  Finder field(String label) => find.descendant(
    of: find
        .byWidgetPredicate((w) => w is OxTextField && w.label == label)
        .last,
    matching: find.byType(EditableText),
  );

  String text(String label) =>
      tester.widget<EditableText>(field(label)).controller.text;

  Finder select(String label) => find
      .byWidgetPredicate((w) => w is OxSelectField && w.label == label)
      .last;

  Future<void> choose(String label, String value) async {
    await tap(select(label));
    await press(value);
  }

  Future<void> edit(String label, String value) async {
    await tester.ensureVisible(field(label));
    await tester.enterText(field(label), value);
    await tester.pumpAndSettle();
  }

  Future<void> fill(String name) async {
    await edit('名称', name);
    await edit('Base URL', 'https://$name.example/v1');
    await edit('API Key', '$name-placeholder');
    await press('手动添加');
    await tester.enterText(find.byType(EditableText).last, '$name-model');
    await tester.pumpAndSettle();
    await press('保存');
  }

  void checkDraft(String name) {
    expect(
      (
        text('名称'),
        text('Base URL'),
        text('API Key') == '$name-placeholder',
        find.text('$name-model').evaluate().isNotEmpty,
      ),
      (name, 'https://$name.example/v1', true, true),
    );
  }

  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester t) async {
    tester = t;
    final root = Directory.systemTemp.createTempSync('provider-presets-');
    addTearDown(() => root.deleteSync(recursive: true));
    state = File('${root.path}/state.json');
    vault = SyntheticKeyedVault();
    store = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: state.path,
        vaultClient: vault,
      ),
    );
    addTearDown(store.dispose);
    store.upsertProvider(
      const OxProviderConfig(
        id: 'existing',
        name: 'Existing',
        endpoint: 'https://existing.example/v1',
        models: ['existing-model'],
        selectedModel: 'existing-model',
        isCustom: true,
        userAdded: true,
      ),
    );
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: store.themeController,
          child: ProvidersPage(
            providersState: store,
            preferCustomEndpoint: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    baseline = state.readAsStringSync();
    await press('添加');
  }

  const android = TargetPlatformVariant({TargetPlatform.android});
  testWidgets('切换预设分别保留草稿，关闭新增表单后丢弃', (t) async {
    await open(t);
    await fill('gateway');
    await choose('协议', 'Anthropic');
    await tap(select('Provider'));
    await back();
    checkDraft('gateway');

    await choose('Provider', 'Ollama');
    expect(text('名称'), 'Ollama');
    expect(text('API Key'), isEmpty);
    expect(find.text('gateway-model'), findsNothing);
    await fill('local');
    await choose('Provider', '自定义');
    checkDraft('gateway');
    expect(t.widget<OxSelectField>(select('协议')).value, 'anthropic');
    await choose('Provider', 'Ollama');
    checkDraft('local');
    expect(t.widget<OxSelectField>(select('协议')).value, 'openai');
    await back();
    expect(store.activeProvider!.id, 'existing');
    expect(state.readAsStringSync(), baseline);

    await press('添加');
    expect(text('名称'), isEmpty);
    expect(text('API Key'), isEmpty);
    expect(find.text('gateway-model'), findsNothing);
    await choose('Provider', 'Ollama');
    expect(text('名称'), 'Ollama');
    expect(text('API Key'), isEmpty);
    expect(find.text('local-model'), findsNothing);
  }, variant: android);

  testWidgets('切换预设遮挡密钥，保存失败可重试且只保存当前草稿', (t) async {
    await open(t);
    await fill('gateway');
    await tap(find.byIcon(Icons.visibility_outlined).last);
    expect(t.widget<EditableText>(field('API Key')).obscureText, isFalse);
    await choose('Provider', 'Ollama');
    expect(t.widget<EditableText>(field('API Key')).obscureText, isTrue);
    await fill('local');
    await choose('Provider', '自定义');
    expect(t.widget<EditableText>(field('API Key')).obscureText, isTrue);
    vault.failWrap = true;
    await press('添加并启用');
    checkDraft('gateway');
    expect(state.readAsStringSync(), baseline);
    expect(store.activeProvider!.id, 'existing');

    vault.failWrap = false;
    await press('添加并启用');
    expect(find.text('添加 Provider'), findsNothing);
    final active = store.activeProvider!;
    expect(active.name, 'gateway');
    expect(active.endpoint, 'https://gateway.example/v1');
    expect(active.apiKey == 'gateway-placeholder', isTrue);
    expect(active.selectedModel, 'gateway-model');
    expect(
      store.visibleProviders.map((p) => p.id),
      unorderedEquals(['existing', active.id]),
    );
    final stored = state.readAsStringSync();
    expect(stored.contains('gateway-placeholder'), isFalse);
    expect(
      stored.contains(vault.encodeForCurrentDevice('gateway-placeholder')),
      isTrue,
    );
    expect(stored.contains('local-placeholder'), isFalse);
    expect(
      stored.contains(vault.encodeForCurrentDevice('local-placeholder')),
      isFalse,
    );
  }, variant: android);

  testWidgets('切换预设取消探测并忽略迟到的连接反馈', (t) async {
    await open(t);
    await edit('Base URL', 'https://gateway.example/v1');
    final client = _PendingClient();
    await HttpOverrides.runZoned(
      () => press('测试连接'),
      createHttpClient: (_) => client,
    );
    expect(find.text('取消测试'), findsOneWidget);
    await choose('Provider', 'Ollama');
    expect(client.cancelled, isTrue);
    client.request.completeError(const SocketException('cancelled'));
    await t.pumpAndSettle();
    expect(find.textContaining('连接失败'), findsNothing);
    expect(find.text('取消测试'), findsNothing);
    expect(text('名称'), 'Ollama');
    expect(state.readAsStringSync(), baseline);
  }, variant: android);
}
