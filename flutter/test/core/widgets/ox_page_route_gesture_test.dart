import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_route.dart';

const _sourcePage = ValueKey('source-page');
const _detailPage = ValueKey('detail-page');

Future<GlobalKey<NavigatorState>> _openPage(
  WidgetTester tester, {
  OxMotionConfig motion = const OxMotionConfig(),
  PopInvokedWithResultCallback<void>? onPop,
}) async {
  final navigation = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    OxMotionScope(
      config: motion,
      child: MaterialApp(
        navigatorKey: navigation,
        home: const Scaffold(
          key: _sourcePage,
          body: Center(child: TextField()),
        ),
      ),
    ),
  );
  await tester.enterText(find.byType(TextField), 'Draft on the previous page');
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
  unawaited(
    navigation.currentState!.push<void>(
      OxPageRoute(
        motionConfig: motion,
        builder: (_) {
          const page = Scaffold(key: _detailPage, body: Text('Detail'));
          return onPop == null
              ? page
              : PopScope<void>(
                  canPop: false,
                  onPopInvokedWithResult: onPop,
                  child: page,
                );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return navigation;
}

Future<Object?> _systemBack(String method, [double? progress]) async {
  final channel = SystemChannels.backGesture;
  final result = Completer<Object?>();
  final event = progress == null
      ? null
      : {
          'touchOffset': [18.0 + 800 * progress, 320.0],
          'progress': progress,
          'swipeEdge': 0,
        };
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, event)),
        (data) => result.complete(
          data == null ? null : channel.codec.decodeEnvelope(data),
        ),
      );
  return result.future;
}

void main() {
  testWidgets('应用内边缘滑动跟手，取消和返回均从松手位置继续', (tester) async {
    final navigation = await _openPage(tester);
    final navigator = navigation.currentState!;
    final detail = find.byKey(_detailPage);
    double left() => tester.getTopLeft(detail).dx;

    final cancel = await tester.startGesture(const Offset(12, 320));
    await cancel.moveBy(const Offset(120, 0));
    await tester.pump();
    expect(left(), closeTo(120, 1));
    expect(navigator.userGestureInProgress, isTrue);
    await cancel.cancel();
    await tester.pump();
    expect(left(), closeTo(120, 1));
    await tester.pump(const Duration(milliseconds: 16));
    expect(left(), inExclusiveRange(0, 120));
    await tester.pumpAndSettle();
    expect(left(), 0);
    expect(navigator.userGestureInProgress, isFalse);

    final leave = await tester.startGesture(const Offset(12, 320));
    await leave.moveBy(const Offset(462, 0));
    await tester.pump(const Duration(milliseconds: 120));
    expect(left(), closeTo(462, 1));
    await leave.up();
    await tester.pump();
    expect(left(), closeTo(462, 1));
    await tester.pumpAndSettle();
    expect(detail, findsNothing);
    expect(find.text('Draft on the previous page'), findsOneWidget);
    expect(navigator.userGestureInProgress, isFalse);
  });

  testWidgets('Android 系统手势取消后可再次滑动并继续同一退场动画', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final navigation = await _openPage(tester);
    final detail = find.byKey(_detailPage);
    double left() => tester.getTopLeft(detail).dx;
    expect(await _systemBack('startBackGesture', .0), isTrue);
    await _systemBack('updateBackGestureProgress', .25);
    await tester.pump();
    expect(left(), closeTo(200, 1));
    await _systemBack('cancelBackGesture');
    await tester.pump();
    expect(left(), closeTo(200, 1));
    await tester.pumpAndSettle();
    expect(left(), 0);
    expect(navigation.currentState!.userGestureInProgress, isFalse);

    expect(await _systemBack('startBackGesture', .0), isTrue);
    await _systemBack('updateBackGestureProgress', .55);
    await tester.pump();
    expect(left(), closeTo(440, 1));
    await _systemBack('commitBackGesture');
    await tester.pump();
    expect(left(), closeTo(440, 1));
    await tester.pumpAndSettle();
    expect(detail, findsNothing);
    expect(find.text('Draft on the previous page'), findsOneWidget);
    expect(navigation.currentState!.userGestureInProgress, isFalse);
  });

  testWidgets('Android 脏表单在手势提交时收到一次返回确认', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    var attempts = 0;
    final navigation = await _openPage(
      tester,
      onPop: (didPop, _) {
        expect(didPop, isFalse);
        attempts++;
      },
    );
    final detail = find.byKey(_detailPage);
    expect(await _systemBack('startBackGesture', .0), isFalse);
    await _systemBack('updateBackGestureProgress', .65);
    await tester.pump();
    expect(tester.getTopLeft(detail).dx, 0);
    expect(attempts, 0);
    await _systemBack('commitBackGesture');
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(detail, findsOneWidget);
    expect(navigation.currentState!.userGestureInProgress, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手势期间打开其他页面时恢复原页面位置', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final navigation = await _openPage(tester);
    final navigator = navigation.currentState!;
    final detail = find.byKey(_detailPage);
    expect(await _systemBack('startBackGesture', .0), isTrue);
    await _systemBack('updateBackGestureProgress', .4);
    await tester.pump();
    expect(tester.getTopLeft(detail).dx, closeTo(320, 1));
    unawaited(
      navigator.push<void>(
        OxPageRoute(
          builder: (_) => const Scaffold(body: Text('New destination')),
        ),
      ),
    );
    await _systemBack('commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('New destination'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(detail).dx, 0);
    expect(navigator.userGestureInProgress, isFalse);
  });

  testWidgets('减弱动态效果时返回手势没有页面位移', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await _openPage(tester, motion: const OxMotionConfig(reduceMotion: true));
    final detail = find.byKey(_detailPage);
    expect(await _systemBack('startBackGesture', .0), isTrue);
    await _systemBack('updateBackGestureProgress', .4);
    await tester.pump();
    expect(tester.getTopLeft(detail).dx, 0);
    await _systemBack('commitBackGesture');
    await tester.pumpAndSettle();
    expect(detail, findsNothing);
  });
}
