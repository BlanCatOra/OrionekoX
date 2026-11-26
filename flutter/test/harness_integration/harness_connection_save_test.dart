import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _agent = OxAgentSummary(
  id: 'catalog',
  name: 'Catalog',
  harness: 'codex',
  harnessEndpoint: 'https://desk.example',
  harnessModel: 'first-model',
);

void main() {
  late OxAppProviders providers;

  setUp(() {
    providers = OxAppProviders()..upsertAgent(_agent);
  });
  tearDown(() => providers.dispose());

  Future<void> open(WidgetTester tester, {String id = 'catalog'}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: HarnessConnectionPage(providers: providers, agentId: id),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String label, String value) async {
    final field = find.descendant(
      of: find.byWidgetPredicate((w) => w is OxTextField && w.label == label),
      matching: find.byType(TextField),
    );
    await tester.ensureVisible(field);
    await tester.enterText(field, value);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('保存').first);
    await tester.pumpAndSettle();
  }

  testWidgets('连接表单只保存改动，保留另一入口保存的资料、提示词及当前凭据', (tester) async {
    await open(tester);
    await enter(tester, '指定模型 (model)', 'next-model');
    await providers.saveAgentProfile(
      _agent,
      _agent.copyWith(name: 'Library', systemPrompt: 'Sort by title.'),
    );
    const module = OxPromptModule(
      id: 'rule',
      title: 'Order',
      category: 'FUNCTION',
      content: 'Keep the author.',
    );
    await providers.saveAgentPromptModule(_agent.id, module);
    final current = providers.resolveAgent(_agent.id);
    await providers.saveAgent(
      current.copyWith(harnessToken: 'sample-current', harnessCwd: '/library'),
    );
    await save(tester);
    final saved = providers.resolveAgent(_agent.id);
    expect(saved.name, 'Library');
    expect(saved.systemPrompt, 'Sort by title.');
    expect(saved.promptModules.single.toJson(), module.toJson());
    expect(saved.harnessToken, 'sample-current');
    expect(saved.harnessCwd, '/library');
    expect(saved.harnessModel, 'next-model');
    expect(find.text('/library'), findsOneWidget);
  });

  testWidgets('归档已打开的助手后连接表单无法恢复它', (tester) async {
    await open(tester);
    await enter(tester, '指定模型 (model)', 'draft');
    providers.upsertAgent(_agent.copyWith(archived: true));
    await tester.pumpAndSettle();
    if (find.text('保存').evaluate().isNotEmpty) await save(tester);
    expect(providers.agents.any((item) => item.id == _agent.id), isFalse);
    expect(find.textContaining('已删除或归档'), findsOneWidget);
  });

  testWidgets('打开缺失的助手时显示目标状态，不能编辑默认助手', (tester) async {
    await open(tester, id: 'missing');
    expect(find.textContaining('已删除或归档'), findsOneWidget);
    expect(find.text('执行后端'), findsNothing);
    expect(find.text('保存'), findsNothing);
  });

  testWidgets('同一连接字段有冲突时保留已保存值与当前草稿', (tester) async {
    await open(tester);
    await enter(tester, '指定模型 (model)', 'draft-model');
    await providers.saveAgent(_agent.copyWith(harnessModel: 'other-model'));
    await save(tester);
    expect(providers.resolveAgent(_agent.id).harnessModel, 'other-model');
    expect(find.text('draft-model'), findsOneWidget);
    expect(find.textContaining('连接配置已在其他页面更改'), findsOneWidget);
  });

  test('另一入口切换鉴权方式后，原方式的令牌编辑需要重新核对', () async {
    final original = _agent.copyWith(harnessToken: 'sample-original');
    await providers.saveAgent(original);
    final switched = await providers.saveHarnessConnection(
      original,
      original.copyWith(
        harnessAuthType: 'header',
        harnessHeaderName: 'X-Catalog',
      ),
    );
    await expectLater(
      providers.saveHarnessConnection(
        original,
        original.copyWith(harnessToken: 'sample-draft'),
      ),
      throwsA(isA<OxHarnessException>()),
    );
    expect(providers.resolveAgent(original.id).toJson(), switched.toJson());
  });

  test('其他页面更换主机后，原主机草稿不能修改新主机参数', () async {
    final latest = await providers.saveHarnessConnection(
      _agent,
      _agent.copyWith(harnessEndpoint: 'https://next.example'),
    );
    await expectLater(
      providers.saveHarnessConnection(
        _agent,
        _agent.copyWith(harnessCwd: '/catalog'),
      ),
      throwsA(isA<OxHarnessException>()),
    );
    final unchanged = await providers.saveHarnessConnection(_agent, _agent);
    expect(unchanged.toJson(), latest.toJson());
  });

  group('连接持久化', () {
    late Directory directory;
    late String path;
    late SyntheticKeyedVault vault;

    setUp(() {
      directory = Directory.systemTemp.createTempSync(
        'harness_connection_edit_',
      );
      path = '${directory.path}/state.json';
      vault = SyntheticKeyedVault();
    });
    tearDown(() => directory.deleteSync(recursive: true));

    Future<OxAppProviders> reopen([SyntheticKeyedVault? device]) async {
      final state = OxAppProviders(
        persistence: OxPersistenceService(
          filePath: path,
          vaultClient: device ?? vault,
        ),
      );
      addTearDown(state.dispose);
      await state.restoreFromDiskAsync();
      return state;
    }

    test('目标从已载入的数据中删除后，旧草稿不能新增或改写其他助手', () async {
      final state = await reopen();
      await state.saveAgent(_agent);
      final storage = state.persistence!;
      final retained = storage.loadForBackupExportSync();
      (retained['agents'] as List).removeWhere((a) => a['id'] == _agent.id);
      await storage.saveConfirmed(retained);
      await state.restoreFromDiskAsync();
      final before = File(path).readAsStringSync();
      await expectLater(
        state.saveHarnessConnection(
          _agent,
          _agent.copyWith(harnessModel: 'draft'),
        ),
        throwsA(isA<OxHarnessException>()),
      );
      expect(File(path).readAsStringSync(), before);
      expect(state.agents.any((a) => a.id == _agent.id), isFalse);
    });

    test('确认写入期间归档助手，连接编辑不能在磁盘恢复它', () async {
      final state = await reopen();
      expect(await state.saveAgent(_agent), isTrue);
      final started = vault.wrapStarted = Completer<void>();
      final release = vault.wrapGate = Completer<void>();
      final writing = state.saveHarnessConnection(
        _agent,
        _agent.copyWith(harnessToken: 'sample-replacement'),
      );
      final rejected = expectLater(writing, throwsA(isA<OxHarnessException>()));
      await started.future.timeout(const Duration(seconds: 5));
      state.upsertAgent(_agent.copyWith(archived: true));
      release.complete();
      await rejected;
      final fresh = await reopen();
      expect(fresh.agents.any((item) => item.id == _agent.id), isFalse);
      final archived =
          (jsonDecode(File(path).readAsStringSync())['agents'] as List)
              .singleWhere((a) => a['id'] == _agent.id);
      expect(archived['archived'], isTrue);
      expect(archived['harnessToken'], isEmpty);
    });

    test('排队时合并独立编辑，已清除凭据不会随旧表单恢复', () async {
      final state = await reopen();
      final original = _agent.copyWith(
        harnessToken: 'sample-first',
        harnessCustomHeaders: '{"X-Archive":"first"}',
        harnessKeyPool: 'sample-pool',
      );
      expect(await state.saveAgent(original), isTrue);
      final started = vault.wrapStarted = Completer<void>();
      final release = vault.wrapGate = Completer<void>();
      final rotating = state.saveHarnessConnection(
        original,
        original.copyWith(harnessToken: 'sample-next', harnessModel: 'rotated'),
      );
      await started.future.timeout(const Duration(seconds: 5));
      final clearing = state.saveHarnessConnection(
        original,
        original.copyWith(
          harnessCwd: '/library',
          harnessCustomHeaders: '',
          harnessKeyPool: '',
        ),
      );
      final profile = state.saveAgentProfile(
        original,
        original.copyWith(name: 'Library'),
      );
      release.complete();
      await rotating;
      await clearing;
      expect(await profile, isTrue);
      final saved = (await reopen()).resolveAgent(original.id);
      expect(saved.harnessToken, 'sample-next');
      expect(saved.harnessModel, 'rotated');
      expect(saved.harnessCwd, '/library');
      expect(saved.harnessCustomHeaders, isEmpty);
      expect(saved.harnessKeyPool, isEmpty);
      expect(saved.name, 'Library');
      await expectLater(
        state.saveHarnessConnection(
          original,
          original.copyWith(harnessToken: ''),
        ),
        throwsA(isA<OxHarnessException>()),
      );
      await expectLater(
        state.saveHarnessConnection(
          original,
          original.copyWith(
            harnessEndpoint: 'https://other.example',
            harnessToken: '',
          ),
        ),
        throwsA(isA<OxHarnessException>()),
      );
      final unchanged = (await reopen()).resolveAgent(original.id);
      expect(unchanged.harnessEndpoint, original.harnessEndpoint);
      expect(unchanged.harnessToken, 'sample-next');
    });

    test('普通参数修改保留无法解封的凭据，换主机清除旧主机的三个密文', () async {
      final first = await reopen();
      final original = _agent.copyWith(
        harnessToken: 'sample-token',
        harnessCustomHeaders: '{"X-Catalog":"sample"}',
        harnessKeyPool: 'sample-pool',
      );
      expect(await first.saveAgent(original), isTrue);
      final other = await reopen(
        SyntheticKeyedVault(deviceKeyId: 'other-device'),
      );
      final locked = other.resolveAgent(original.id);
      expect(locked.harnessToken, isEmpty);
      expect(other.corruptedCredentialSlots, hasLength(3));
      final sameHost = await other.saveHarnessConnection(
        locked,
        locked.copyWith(harnessCwd: '/archive'),
      );
      final recovered = (await reopen()).resolveAgent(original.id);
      expect(recovered.harnessToken, original.harnessToken);
      expect(recovered.harnessCustomHeaders, original.harnessCustomHeaders);
      expect(recovered.harnessKeyPool, original.harnessKeyPool);

      await other.saveHarnessConnection(
        sameHost,
        sameHost.copyWith(harnessEndpoint: 'https://next.example'),
      );
      final raw = (jsonDecode(File(path).readAsStringSync())['agents'] as List)
          .singleWhere((a) => a['id'] == original.id);
      for (final field in [
        'harnessToken',
        'harnessCustomHeaders',
        'harnessKeyPool',
      ]) {
        expect(raw[field], '', reason: field);
      }
      final next = (await reopen()).resolveAgent(original.id);
      expect(next.harnessEndpoint, 'https://next.example');
      expect(next.harnessToken, isEmpty);
      expect(next.harnessCustomHeaders, isEmpty);
      expect(next.harnessKeyPool, isEmpty);
    });
  });
}
