import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:orionekox/features/agent_edit/variants/paper_ink/agent_edit_page.dart';
import 'package:orionekox/features/agent_edit/variants/obsidian_glass/agent_edit_page.dart';
import 'package:orionekox/features/agent_edit/variants/terminal_mono/agent_edit_page.dart';

void main() {
  final variants = <String, (Widget, String)>{
    '纸张与墨': (const PaperInkAgentEditPage(), '保存'),
    '黑曜玻璃': (const ObsidianGlassAgentEditPage(), '保存'),
    '终端等宽': (const TerminalMonoAgentEditPage(), 'COMMIT'),
  };

  variants.forEach((name, variant) {
    final (page, saveLabel) = variant;
    testWidgets('$name Agent 编辑页可渲染', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: page,
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$name 不应抛异常');
      expect(find.byType(TextField).first.hitTestable(), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '记录员');
      expect(find.text('记录员'), findsWidgets);
      expect(find.text(saveLabel).hitTestable(), findsOneWidget);
    });
  });
}
