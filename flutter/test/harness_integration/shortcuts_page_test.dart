import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/about/shortcuts_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('shortcuts_');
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

  testWidgets('只列真实存在的终端按键', (tester) async {
    await pump(tester, const ShortcutsPage());
    expect(find.textContaining('提交当前行'), findsOneWidget);
    expect(find.textContaining('删除前一个字符'), findsOneWidget);
    expect(find.textContaining('发送转义序列'), findsOneWidget);
  });

  testWidgets('不列未实现的全局快捷键', (tester) async {
    await pump(tester, const ShortcutsPage());
    // 这些键在代码里没有绑定，不能列出来。
    expect(find.textContaining('⌘K'), findsNothing);
    expect(find.textContaining('⌘N'), findsNothing);
    expect(find.textContaining('⌘⇧T'), findsNothing);
    expect(find.textContaining('⌘Enter'), findsNothing);
  });

  testWidgets('如实说明全局快捷键未绑定', (tester) async {
    await pump(tester, const ShortcutsPage());
    expect(find.text('全局快捷键'), findsOneWidget);
    expect(find.textContaining('没有绑定全局快捷键'), findsOneWidget);
  });

  testWidgets('终端快捷键盘与控制器一致', (tester) async {
    final controller = OxTerminalController();
    addTearDown(controller.dispose);
    final realKeys = controller.shortcutKeys;

    await pump(tester, const ShortcutsPage());
    for (final key in realKeys) {
      expect(
        find.text(key),
        findsWidgets,
        reason: '控制器里的 $key 应出现在页面上',
      );
    }
  });
}
