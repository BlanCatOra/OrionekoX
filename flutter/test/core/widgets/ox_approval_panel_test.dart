import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_approval_panel.dart';
import 'package:orionekox/core/widgets/ox_button.dart';

void main() {
  testWidgets('审批状态跟随调用方，提交和等待确认时禁用决定，失败提示保留', (tester) async {
    final decisions = <bool>[];
    var state = OxApprovalPanelState.waiting;
    String? feedback;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return OxApprovalPanel(
                state: state,
                title: '读取便签',
                detail: 'summary.txt',
                statusMessage: feedback,
                onApprove: () => decisions.add(true),
                onReject: () => decisions.add(false),
              );
            },
          ),
        ),
      ),
    );

    Future<void> show(OxApprovalPanelState next, [String? message]) async {
      update(() {
        state = next;
        feedback = message;
      });
      await tester.pumpAndSettle();
    }

    void expectStatus(String label) {
      final status = find.bySemanticsLabel(label);
      expect(find.text(label), findsOneWidget);
      expect(status, findsOneWidget);
      expect(
        tester.getSemantics(status),
        matchesSemantics(label: label, isLiveRegion: true),
      );
    }

    final allow = find.widgetWithText(OxButton, '允许一次');
    final reject = find.widgetWithText(OxButton, '拒绝');
    expectStatus('等待审批');
    expect(find.text('summary.txt'), findsOneWidget);
    expect(find.text('查看详情'), findsNothing);
    await tester.tap(allow);
    expect(decisions, [true]);
    expectStatus('等待审批');

    await show(OxApprovalPanelState.submitting);
    expectStatus('正在提交…');
    expect(tester.widget<OxButton>(allow).onPressed, isNull);
    expect(tester.widget<OxButton>(reject).onPressed, isNull);
    await tester.tap(reject);
    expect(decisions, [true]);
    expect(find.text('已允许一次。'), findsNothing);

    const error = '主机未确认接续（HTTP 503）。';
    await show(OxApprovalPanelState.retry, error);
    expectStatus(error);
    await tester.pump(const Duration(seconds: 2));
    expectStatus(error);
    await tester.tap(reject);
    expect(decisions, [true, false]);

    await show(OxApprovalPanelState.awaitingConfirmation);
    expectStatus('已提交，等待确认。');
    expect(tester.widget<OxButton>(allow).onPressed, isNull);
    expect(tester.widget<OxButton>(reject).onPressed, isNull);
    expect(find.text('已拒绝。'), findsNothing);

    for (final (outcome, label) in [
      (OxApprovalPanelState.rejected, '已拒绝。'),
      (OxApprovalPanelState.approved, '已允许一次。'),
      (OxApprovalPanelState.expired, '审批已过期。'),
      (OxApprovalPanelState.unavailable, '审批已在别处处理。'),
    ]) {
      await show(outcome, label);
      expectStatus(label);
      if (outcome != OxApprovalPanelState.unavailable) {
        expect(allow, findsNothing);
        expect(reject, findsNothing);
      } else {
        expect(tester.widget<OxButton>(allow).onPressed, isNull);
        expect(tester.widget<OxButton>(reject).onPressed, isNull);
      }
    }
    expect(decisions, [true, false]);
  });

  testWidgets('窄屏和大字下在深浅主题展开详情，减少动态效果时直接展开', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final detail = List.generate(
      12,
      (index) => '便签目录 第 ${index + 1} 项',
    ).join('\n');

    for (final tokens in [OxThemes.paperInk, OxThemes.paperInkDark]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(1.75),
              disableAnimations: true,
            ),
            child: OxThemeScope(
              tokens: tokens,
              child: Scaffold(
                body: OxApprovalPanel(
                  key: ValueKey(tokens.brightness),
                  title: '整理项目便签目录',
                  detail: detail,
                  state: OxApprovalPanelState.waiting,
                  onApprove: () {},
                  onReject: () {},
                ),
              ),
            ),
          ),
        ),
      );

      final panel = find.byType(OxApprovalPanel);
      final collapsedHeight = tester.getSize(panel).height;
      final expand = find.bySemanticsLabel('查看详情');
      expect(
        tester.getSemantics(expand),
        isSemantics(isButton: true, hasTapAction: true, hasExpandedState: true),
      );
      expect(find.byType(SelectableText), findsNothing);
      await tester.tap(find.text('查看详情'));
      await tester.pump();
      final expandedHeight = tester.getSize(panel).height;
      expect(expandedHeight, greaterThan(collapsedHeight));
      expect(find.byType(SelectableText), findsOneWidget);
      expect(find.byType(AnimatedSize), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('收起详情')),
        isSemantics(isButton: true, hasTapAction: true, isExpanded: true),
      );
      expect(find.text('允许一次').hitTestable(), findsOneWidget);
      await tester.tap(find.text('收起详情'));
      await tester.pump();
      expect(tester.getSize(panel).height, collapsedHeight);
      expect(tester.takeException(), isNull);
    }
  });
}
