import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/features/terminal/terminal_models.dart';
import 'package:orionekox/features/terminal/variants/instrument_terminal/instrument_terminal_view.dart';

/// 终端日志时间戳的截取。
///
/// instrument_terminal 变体显示 `timestamp.substring(3)`（去掉 "HH:" 前缀）。
/// 时间戳可能为空或短于 3 字符（旧数据、导入数据、外部构造），
/// substring 会抛 RangeError。
///
/// 说明：`_InstrumentLogRow` 是私有类，测试无法直接构造。
/// 因此分两层验证：
/// 1. 直接验证截取逻辑（与实现同构）
/// 2. 验证整个视图能渲染真实日志行而不崩
void main() {
  /// 与 instrument_terminal_view 中的截取逻辑同构。
  String displayTimestamp(String ts) => ts.length > 3 ? ts.substring(3) : ts;

  group('截取逻辑', () {
    test('标准 HH:MM:SS 截取后是 MM:SS', () {
      expect(displayTimestamp('14:20:01'), '20:01');
    });

    test('空字符串原样返回，不抛 RangeError', () {
      expect(() => displayTimestamp(''), returnsNormally);
      expect(displayTimestamp(''), '');
    });

    test('短于 3 字符原样返回', () {
      for (final ts in ['1', '12']) {
        expect(() => displayTimestamp(ts), returnsNormally, reason: 'ts=$ts');
        expect(displayTimestamp(ts), ts);
      }
    });

    test('恰好 3 字符原样返回', () {
      expect(displayTimestamp('123'), '123');
    });

    test('4 字符截取后剩 1 字符', () {
      expect(displayTimestamp('1234'), '4');
    });

    test('对照：直接 substring(3) 在短串上会抛异常', () {
      expect(() => ''.substring(3), throwsA(isA<RangeError>()));
      expect(() => '12'.substring(3), throwsA(isA<RangeError>()));
    });
  });

  group('视图渲染', () {
    testWidgets('instrument_terminal 视图正常渲染不崩', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
          home: const Scaffold(body: InstrumentTerminalView()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(find.byType(InstrumentTerminalView), findsOneWidget);
    });

    testWidgets('视图渲染出实际内容', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
          home: const Scaffold(body: InstrumentTerminalView()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(Text), findsWidgets, reason: '应有文字内容');
    });
  });

  group('日志行数据', () {
    test('TerminalLogLine 允许空时间戳（数据层不强制）', () {
      final l = TerminalLogLine(
        id: 'l1',
        timestamp: '',
        kind: LogLineKind.stdout,
        text: 'x',
      );
      expect(l.timestamp, '');
      // 数据层允许，因此 UI 必须自己防护
      expect(() => displayTimestamp(l.timestamp), returnsNormally);
    });
  });
}
