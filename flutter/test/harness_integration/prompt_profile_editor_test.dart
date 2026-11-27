import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:ox_motion/ox_motion.dart';

class _Store extends OxPersistenceService {
  _Store({required super.filePath});
  bool fail = false;
  @override
  Future<void> saveConfirmed(
    Map<String, dynamic> state, {
    Set<String> deletedSlots = const {},
  }) {
    if (fail) throw const FileSystemException('本次测试写入失败');
    return super.saveConfirmed(state, deletedSlots: deletedSlots);
  }
}

void main() {
  testWidgets('从人设页导入旧配置和匹配规则，预览草稿、撤销并在保存失败后重试', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    final dir = Directory.systemTemp.createTempSync('profile_editor_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = _Store(filePath: '${dir.path}/state.json');
    final app = OxAppProviders(persistence: store);
    addTearDown(app.dispose);
    app.upsertProvider(
      const OxProviderConfig(
        id: 'local',
        name: '本机目录',
        endpoint: 'http://127.0.0.1',
        models: ['catalog-A'],
        selectedModel: 'catalog-A',
        reasoningEffort: 'xhigh',
      ),
    );
    app.upsertAgent(
      const OxAgentSummary(
        id: 'a',
        name: '编目员',
        systemPrompt: '保留作者名。',
        providerId: 'local',
        toolPolicy: 'never',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(1.7)),
          child: OxThemeHost(controller: app.themeController, child: child!),
        ),
        home: PersonaEditorPage(providers: app, agentId: 'a'),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> button(String label) => tap(find.text(label).last);
    Future<void> field(String label, String content) async {
      final target = find.descendant(
        of: find.byWidgetPredicate((w) => w is OxTextField && w.label == label),
        matching: find.byType(EditableText),
      );
      await tester.ensureVisible(target);
      await tester.enterText(target, content);
      await tester.pumpAndSettle();
    }

    Future<void> open() => button('高级提示词配置');
    Future<void> import(String text) async {
      await button('导入配置');
      await field('配置 JSON', text);
      await button('应用到草稿');
    }

    final legacy = File('test/fixtures/prompt_profiles/catalog-v3.json')
        .readAsStringSync();
    await open();
    await import(legacy);
    await tap(
      find.byWidgetPredicate(
        (w) => w is OxSwitch && w.semanticLabel == '使用匹配规则',
      ),
    );
    await tap(find.byTooltip('配置操作'));
    await button('添加匹配');
    await field('服务商 ID', 'local');
    await field('模型模式', 'catalog-*');
    await field('思考等级', 'xhigh');
    await button('对话');
    await button('应用匹配');
    expect(find.text('local / catalog-* / xhigh / chat'), findsOneWidget);
    await tap(find.byTooltip('配置操作'));
    await button('添加匹配');
    await field('服务商 ID', 'local');
    await field('模型模式', 'catalog-A');
    await field('思考等级', 'xhigh');
    await field('优先级', '6');
    await button('对话');
    await button('应用匹配');
    expect(find.text('优先级 6 · 草稿命中'), findsOneWidget);
    expect(app.resolveAgent('a').promptProfiles.isEmpty, isTrue);
    await button('预览匹配与请求');
    await field('本轮输入', '查询一本书');
    await button('生成预览');
    expect(find.text('草稿 · 馆藏编目 · v3 · 匹配规则'), findsOneWidget);
    expect(find.text('已保存 · 沿用已有人设'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
    await button('匹配详情');
    expect(find.text('模型 · catalog-A'), findsOneWidget);
    expect(find.text('思考等级 · xhigh'), findsOneWidget);
    expect(find.text('请求来源 · 对话'), findsOneWidget);
    expect(
      find.text('草稿命中 · local / catalog-A / xhigh / chat · 优先级 6'),
      findsOneWidget,
    );
    expect(find.textContaining('草稿命中 · local / catalog-*'), findsNothing);
    final disclosure = find.widgetWithText(OxElasticAccordion, '匹配详情');
    final rotation = find.descendant(
      of: disclosure,
      matching: find.byType(AnimatedRotation),
    );
    expect(tester.widget<AnimatedRotation>(rotation).duration, Duration.zero);
    await button('区块布局');
    expect(find.textContaining('人设 · system ·'), findsOneWidget);
    await button('请求上下文');
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is SelectableText &&
            (w.data ?? '').contains('块 persona 编目员') &&
            (w.data ?? '').contains('查询一本书'),
      ),
      findsOneWidget,
    );
    await button('语音');
    expect(find.text('请求上下文'), findsNothing);
    await button('生成预览');
    expect(find.text('草稿 · 无匹配，沿用已有人设'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(app.resolveAgent('a').promptProfiles.isEmpty, isTrue);
    await open();
    await import(legacy);
    await tap(
      find.byWidgetPredicate(
        (w) => w is OxSwitch && w.semanticLabel == '使用匹配规则',
      ),
    );
    store.fail = true;
    await button('保存');
    expect(find.textContaining('保存失败'), findsOneWidget);
    expect(app.resolveAgent('a').promptProfiles.isEmpty, isTrue);
    store.fail = false;
    await button('保存');
    final fresh = OxAppProviders(persistence: store)..restoreFromDisk();
    addTearDown(fresh.dispose);
    final saved = fresh.resolveAgent('a').promptProfiles;
    expect(saved.enabled, isTrue);
    expect(saved.includeRecall, isFalse);
    expect(saved.profiles.single.version, 3);
    expect(tester.takeException(), isNull);
  });
}
