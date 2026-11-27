import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('sampling_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
  });

  tearDown(() async {
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(builder: (context) => page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('采样参数模型', () {
    test('旧版初始值恢复为继承，新版显式初始值与逐项清除可往返', () {
      final old = OxAgentSummary.fromJson({
        'id': 'old',
        'name': '校对',
        'temperature': 0.7,
        'maxTokens': 4096,
      });
      expect(old.temperatureOverride, isNull);
      expect(old.maxTokensOverride, isNull);
      expect(
        OxAgentSummary.fromJson({'maxTokens': 0}).maxTokensOverride,
        isNull,
      );
      final oldChanged = OxAgentSummary.fromJson({
        ...old.toJson(),
        'maxTokens': 8192,
      });
      expect(oldChanged.maxTokensOverride, 8192);
      final saved = OxAgentSummary.fromJson(
        old.copyWith(temperature: 0.7, maxTokens: 4096).toJson(),
      );
      expect(saved.temperatureOverride, 0.7);
      expect(saved.maxTokensOverride, 4096);
      final inherited = OxAgentSummary.fromJson(
        saved.copyWith(inheritTemperature: true).toJson(),
      );
      expect(inherited.temperatureOverride, isNull);
      expect(inherited.maxTokensOverride, 4096);
      expect(saved.copyWith(inheritMaxTokens: true).temperatureOverride, 0.7);
    });

    test('只恢复明确设置的概率和候选词数，分别撤销', () {
      final imported = OxAgentSummary.fromJson({'topP': .3, 'topK': 99});
      expect(imported.topPOverride, isNull);
      expect(imported.topKOverride, isNull);
      final saved = imported.copyWith(topPOverride: 0, topKOverride: 1);
      final reopened = OxAgentSummary.fromJson(saved.toJson());
      expect(reopened.topPOverride, 0);
      expect(reopened.topKOverride, 1);
      final inherited = reopened.copyWith(inheritTopK: true);
      expect(inherited.topPOverride, 0);
      expect(inherited.toJson(), isNot(contains('topKOverride')));
      final invalid = OxAgentSummary.fromJson({
        'topPOverride': 2,
        'topKOverride': 3.5,
      });
      expect(invalid.topPOverride, isNull);
      expect(invalid.topKOverride, isNull);
    });

    test('默认值与原生编辑器一致', () {
      const a = OxAgentSummary(id: 'a1', name: 'A');
      expect(a.temperature, 0.7);
      expect(a.maxTokens, 4096);
      expect(a.toolPolicy, 'auto');
    });

    test('copyWith 保留未指定字段', () {
      const a = OxAgentSummary(
        id: 'a1',
        name: 'A',
        model: 'm1',
        temperature: 1.2,
        maxTokens: 8192,
        toolPolicy: 'never',
      );
      final b = a.copyWith(temperature: 0.3);
      expect(b.temperature, 0.3);
      expect(b.maxTokens, 8192);
      expect(b.toolPolicy, 'never');
      expect(b.model, 'm1');
      expect(b.name, 'A');
    });

    test('序列化往返保留三个字段', () {
      const a = OxAgentSummary(
        id: 'a1',
        name: 'A',
        temperature: 1.55,
        maxTokens: 16384,
        toolPolicy: 'always',
      );
      final back = OxAgentSummary.fromJson(a.toJson());
      expect(back.temperature, 1.55);
      expect(back.maxTokens, 16384);
      expect(back.toolPolicy, 'always');
    });

    test('旧记录缺字段时用默认值', () {
      final back = OxAgentSummary.fromJson(<String, dynamic>{
        'id': 'old',
        'name': '旧 Agent',
      });
      expect(back.temperature, 0.7);
      expect(back.maxTokens, 4096);
      expect(back.toolPolicy, 'auto');
    });

    test('越界与非法值被夹紧或归一', () {
      final high = OxAgentSummary.fromJson(<String, dynamic>{
        'id': 'a',
        'name': 'A',
        'temperature': 9.9,
        'maxTokens': 999999,
        'toolPolicy': '乱写',
      });
      expect(high.temperature, 2.0);
      expect(high.maxTokens, 200000);
      expect(high.toolPolicy, 'auto');

      final bad = OxAgentSummary.fromJson(<String, dynamic>{
        'id': 'a',
        'name': 'A',
        'temperature': '坏',
        'maxTokens': '坏',
      });
      expect(bad.temperature, 0.7);
      expect(bad.maxTokens, 4096);
    });
  });

  group('详情页采样参数', () {
    setUp(() {
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'studio',
          name: '本地模型',
          endpoint: 'http://127.0.0.1/v1',
          selectedModel: 'studio-text',
          models: ['studio-text'],
          temperature: .9,
          maxTokens: 2048,
        ),
      );
      providers.setActiveProvider('studio');
    });
    testWidgets('显示当前 Agent 的真实参数', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'a1',
          name: '审阅者',
          temperature: 1.25,
          maxTokens: 8192,
          toolPolicy: 'never',
        ),
      );
      providers.setAgent('a1');
      await pump(tester, AgentDetailPage(providers: providers));
      expect(find.text('采样温度 · 本 Agent 1.25'), findsOneWidget);
      expect(find.text('最大输出 Token · 本 Agent 8192'), findsOneWidget);
      expect(find.text('从不调用'), findsOneWidget);
    });

    testWidgets('两个继承选项独立，切换模型后展示实际请求来源', (tester) async {
      providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '校对'));
      providers.setAgent('a1');
      await pump(tester, AgentDetailPage(providers: providers));
      Future<void> tap(Finder item) async {
        await Scrollable.ensureVisible(tester.element(item), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      Finder inherit(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.text('继承'),
      );
      expect(find.text('采样温度 · 继承服务商 0.90'), findsOneWidget);
      await tap(find.text('均衡'));
      await tap(find.text('4096'));
      await tap(inherit('agent-temperature'));
      expect(find.text('采样温度 · 继承服务商 0.90'), findsOneWidget);
      expect(find.text('最大输出 Token · 本 Agent 4096'), findsOneWidget);
      await tap(inherit('agent-output-limit'));
      expect(find.text('最大输出 Token · 继承服务商 2048'), findsOneWidget);
      await tap(find.text('精准严谨'));
      providers.upsertAgent(providers.currentAgent.copyWith(model: 'o3-mini'));
      await tester.pumpAndSettle();
      expect(find.text('采样温度 · 当前模型请求省略温度'), findsOneWidget);
      expect(find.text('精准严谨'), findsNothing);
      await tap(inherit('agent-temperature'));
      expect(providers.currentAgent.temperatureOverride, isNull);
    });

    testWidgets('候选词与概率可分别继承，切换模型后仍可清除原覆盖', (tester) async {
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'studio',
          name: '校对',
          endpoint: 'http://127.0.0.1/v1',
          protocol: 'anthropic',
          models: ['claude-sonnet-4-6'],
          selectedModel: 'claude-sonnet-4-6',
          temperature: .9,
          topP: .88,
          topK: 17,
        ),
      );
      providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '校对'));
      providers.setAgent('a1');
      await pump(tester, AgentDetailPage(providers: providers));
      Finder toggle(String label) => find.byWidgetPredicate(
        (widget) => widget is OxSwitch && widget.semanticLabel == '覆盖 $label',
      );
      Future<void> flip(String label) async {
        final field = toggle(label);
        await Scrollable.ensureVisible(tester.element(field), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(field);
        await tester.pumpAndSettle();
      }

      expect(find.text('Top P · 继承服务商 0.88 · 本轮省略'), findsOneWidget);
      expect(find.text('Top K · 继承服务商 17'), findsOneWidget);
      await flip('Top P');
      expect(find.text('采样温度 · 当前请求使用本 Agent 的 Top P'), findsOneWidget);
      await flip('Top K');
      await flip('Top P');
      expect(providers.currentAgent.topPOverride, isNull);
      expect(providers.currentAgent.topKOverride, 17);
      providers.upsertAgent(
        providers.currentAgent.copyWith(model: 'claude-opus-4-7'),
      );
      await tester.pumpAndSettle();
      expect(toggle('Top P'), findsNothing);
      expect(find.textContaining('已存 17'), findsOneWidget);
      await flip('Top K');
      expect(toggle('Top K'), findsNothing);
      expect(providers.currentAgent.topKOverride, isNull);
    });

    test('服务商指定新的 Anthropic 版本或由自定义请求体替换模型时继承', () {
      const provider = OxProviderConfig(
        id: 'editor',
        name: '校对',
        endpoint: 'http://127.0.0.1/v1',
        protocol: 'anthropic',
        selectedModel: 'claude-sonnet-4-6',
        models: ['claude-sonnet-4-6'],
        topK: 17,
      );
      const agent = OxAgentSummary(id: 'a1', name: '校对', topKOverride: 31);
      for (final changed in [
        provider.copyWith(customHeaders: {'Anthropic-Version': '2026-10-21'}),
        provider.copyWith(extraBody: '{"model":"claude-opus-4-7"}'),
        provider.copyWith(extraBody: '{"thinking":{"type":"adaptive"}}'),
      ]) {
        expect(
          changed.agentSamplingSupport(provider.selectedModel).topK,
          false,
        );
        expect(changed.toRequestOptions(agent: agent).topK, 17);
      }
    });

    testWidgets('点击工具策略写回并持久化', (tester) async {
      providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '审阅者'));
      providers.setAgent('a1');
      await pump(tester, AgentDetailPage(providers: providers));

      await tester.tap(find.text('总是允许'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(providers.resolveAgent('a1').toolPolicy, 'always');
      expect(providers.resolveAgent('a1').name, '审阅者');
    });

    testWidgets('点击 token 档位写回', (tester) async {
      providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '审阅者'));
      providers.setAgent('a1');
      await pump(tester, AgentDetailPage(providers: providers));

      await tester.tap(find.text('16384'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(providers.resolveAgent('a1').maxTokens, 16384);
    });

    testWidgets('未传 providers 时不显示采样参数卡', (tester) async {
      await pump(tester, const AgentDetailPage());
      expect(find.text('采样参数'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
