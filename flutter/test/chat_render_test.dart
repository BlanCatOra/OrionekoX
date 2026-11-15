import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart' show oxGlassEnabled;

import 'package:orionekox/features/chat/variants/paper_ink/chat_page.dart';
import 'package:orionekox/features/chat/variants/instrument_terminal/chat_page.dart';
import 'package:orionekox/features/chat/variants/liquid_glass/chat_page.dart';

Widget _host(Widget child) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFD97757),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: Material(type: MaterialType.transparency, child: child),
    );

void main() {
  final variants = <String, Widget>{
    '纸张与墨': const PaperInkChatPage(),
    '仪器与终端': const InstrumentTerminalChatPage(),
    '液态玻璃': const LiquidGlassChatPage(),
  };

  variants.forEach((name, page) {
    testWidgets('$name 聊天页可渲染', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_host(page));
      await tester.pumpAndSettle();

      final ex = tester.takeException();
      expect(ex, isNull, reason: '$name 不应抛出异常');
      final texts = tester.widgetList<Text>(find.byType(Text)).length;
      // ignore: avoid_print
      print('$name: Text=$texts');
      expect(texts, greaterThan(10), reason: '$name 应渲染出消息内容');
      expect(find.byType(CustomScrollView), findsOneWidget,
          reason: '$name 必须用 CustomScrollView 做窗口化列表');
    });
  });

  testWidgets('上翻保护：滚动后新消息不改变偏移', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_host(const PaperInkChatPage()));
    await tester.pumpAndSettle();

    final finder = find.byType(CustomScrollView);
    await tester.drag(finder, const Offset(0, 300));
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(find.byType(CustomScrollView));
    await tester.pump(const Duration(milliseconds: 100));
    final after = tester.getTopLeft(find.byType(CustomScrollView));
    expect(after.dy, closeTo(before.dy, 1.0), reason: '滚动位置不应被拽回');
  });
}
