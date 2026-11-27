import 'package:flutter_test/flutter_test.dart';

/// Flutter 的测试时钟不驱动后台 isolate，等到页面收到真实查询结果再断言。
Future<void> pumpMemoryRecall(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(() async {
    await tester.tap(find.text('检索'));
    await tester.pump();
    final elapsed = Stopwatch()..start();
    final pending = find.text('正在检索记忆…');
    while (pending.evaluate().isNotEmpty) {
      if (elapsed.elapsed > const Duration(seconds: 5)) fail('后台记忆查询超时');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump();
    }
  });
  await tester.pumpAndSettle();
}
