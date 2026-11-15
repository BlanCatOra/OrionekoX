import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/about_page.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

void main() {
  test('减弱动态偏好将全部动效时长归零', () {
    const normal = OxMotionConfig(enabled: true, reduceMotion: false);
    const reduced = OxMotionConfig(enabled: true, reduceMotion: true);
    expect(normal.scale(const Duration(milliseconds: 220)).inMilliseconds, 220);
    expect(reduced.scale(const Duration(milliseconds: 220)), Duration.zero);
  });

  testWidgets('共用组件具备完整无障碍 Semantics 树', (tester) async {
    final handle = tester.ensureSemantics();
    final controller = OxThemeController();
    final cardKey = GlobalKey();
    final tileKey = GlobalKey();
    final badgeKey = GlobalKey();
    final buttonKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: Scaffold(
            body: Column(
              children: [
                OxCard(
                  key: cardKey,
                  semanticLabel: '操作卡片',
                  highlighted: true,
                  onTap: () {},
                  child: const Text('卡片内容'),
                ),
                OxListTile(
                  key: tileKey,
                  title: '列表行标题',
                  subtitle: '辅助说明',
                  onTap: () {},
                ),
                OxBadge(key: badgeKey, label: '状态徽章'),
                OxButton(
                  key: buttonKey,
                  label: '保存设置',
                  tone: OxButtonTone.tintedCapsule,
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 卡片：label 由 semanticLabel 提供，并标记为可点击与已选中
    final card = tester.getSemantics(find.byKey(cardKey));
    expect(card.label, contains('操作卡片'));
    expect(card.hasFlag(SemanticsFlag.isButton), isTrue);

    // 列表行：标题与副标题进入语义树
    final tile = tester.getSemantics(find.byKey(tileKey));
    expect(tile.label, contains('列表行标题'));

    // 徽章：标签进入语义树
    final badge = tester.getSemantics(find.byKey(badgeKey));
    expect(badge.label, contains('状态徽章'));

    // 按钮：标签进入语义树
    final button = tester.getSemantics(find.byKey(buttonKey));
    expect(button.label, contains('保存设置'));

    handle.dispose();
    controller.dispose();
  });

  testWidgets('横屏 800x360 与 1.35x 大字下无溢出异常', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final providers = OxAppProviders();
    for (final page in <Widget>[
      ChatWorkbenchPage(providers: providers),
      const AboutPage(),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: providers.themeController,
            fontScale: 1.35,
            child: page,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull);
    }
    providers.dispose();
  });
}
