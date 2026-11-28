import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';

Widget _host(
  OxStatusPhase phase, {
  OxMotionConfig config = const OxMotionConfig(),
  bool systemReduced = false,
  bool tickerEnabled = true,
  String? label,
}) {
  return MediaQuery(
    data: MediaQueryData(disableAnimations: systemReduced),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: OxMotionScope(
        config: config,
        child: TickerMode(
          enabled: tickerEnabled,
          child: Center(
            child: OxStatusMorph(
              phase: phase,
              color: const Color(0xff275a58),
              semanticLabel: label,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('状态连续更新时显示当前符号，短形变结束后停止调度', (tester) async {
    await tester.pumpWidget(_host(OxStatusPhase.running, label: '执行中'));
    expect(find.bySemanticsLabel('执行中'), findsOneWidget);
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.pumpWidget(
      _host(OxStatusPhase.waitingApproval, label: '等待审批'),
    );
    expect(find.byIcon(Icons.shield_outlined), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(_host(OxStatusPhase.success, label: '已完成'));
    expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
    expect(find.bySemanticsLabel('已完成'), findsOneWidget);
    expect(tester.getSize(find.byType(OxStatusMorph)), const Size.square(16));
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pumpWidget(_host(OxStatusPhase.success, label: '工具已完成'));
    expect(find.bySemanticsLabel('工具已完成'), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('关闭动效、减少动态效果或暂停页面时显示静态符号', (tester) async {
    await tester.pumpWidget(_host(OxStatusPhase.thinking));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(
      _host(
        OxStatusPhase.failure,
        config: const OxMotionConfig(enabled: false),
      ),
    );
    expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pumpWidget(
      _host(
        OxStatusPhase.blocked,
        config: const OxMotionConfig(reduceMotion: true),
      ),
    );
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pumpWidget(_host(OxStatusPhase.running, systemReduced: true));
    expect(find.byIcon(Icons.sync_rounded), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pumpWidget(
      _host(OxStatusPhase.unconfirmed, tickerEnabled: false),
    );
    expect(find.byIcon(Icons.help_outline_rounded), findsOneWidget);
    await tester.pumpWidget(_host(OxStatusPhase.unconfirmed));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('恢复前台时保留后台收到的终态', (tester) async {
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    addTearDown(() {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    await tester.pumpWidget(_host(OxStatusPhase.running));
    expect(binding.transientCallbackCount, greaterThan(0));

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(binding.transientCallbackCount, 0);
    await tester.pumpWidget(_host(OxStatusPhase.failure));

    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    expect(binding.transientCallbackCount, 0);
  });
}
