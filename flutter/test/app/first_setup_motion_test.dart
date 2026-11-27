import 'dart:io';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/main.dart';

void main() {
  Future<OxAppProviders> launch(
    WidgetTester tester, {
    Map<String, Object?>? progress,
    bool reduced = false,
    bool settle = true,
    Size size = const Size(360, 780),
    double scale = 1,
  }) async {
    final dir = Directory.systemTemp.createTempSync('ox-step-motion-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final storage = OxPersistenceService(filePath: '${dir.path}/state.json');
    if (progress != null) {
      storage.saveSync({
        'firstSetupPending': true,
        'firstSetupProgress': progress,
      });
    }
    final providers = OxAppProviders(persistence: storage);
    addTearDown(providers.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: reduced);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(OxApp(persistence: storage, providers: providers));
    if (settle) await tester.pumpAndSettle();
    return providers;
  }

  testWidgets('欢迎、同一步编辑与前进返回都有稳定的位置和唯一可交互内容', (tester) async {
    await launch(tester);
    await tester.tap(find.text('现在配置'));
    await tester.pump();
    final title = find.text('开源协议与 AI 编码说明');
    final enterX = tester.getTopLeft(title).dx;
    expect(find.text('现在配置'), findsNothing);
    await tester.pump(const Duration(milliseconds: 90));
    final movingX = tester.getTopLeft(title).dx;
    await tester.pumpAndSettle();
    final settledX = tester.getTopLeft(title).dx;
    expect(enterX, greaterThan(movingX + 1));
    expect(movingX, greaterThan(settledX + 1));
    final check = find.bySemanticsLabel('我已阅读并理解开源协议与 AI 编码说明');
    await tester.ensureVisible(check);
    await tester.tap(check);
    await tester.pump();
    expect(tester.getTopLeft(title).dx, settledX);
    await tester.tap(find.text('继续'));
    await tester.pump();
    final second = find.text('数据留存与执行边界');
    final secondStart = tester.getTopLeft(second).dx;
    expect(title, findsNothing);
    expect(check, findsNothing);
    await tester.pumpAndSettle();
    expect(secondStart, greaterThan(tester.getTopLeft(second).dx + 8));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(tester.getTopLeft(title).dx, lessThan(settledX - 8));
    expect(second, findsNothing);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(title).dx, settledX);
    expect(tester.takeException(), isNull);
  });
  testWidgets('外部键盘可从欢迎页进入，局域网分段的读屏操作和触摸范围完整', (tester) async {
    await launch(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('开源协议与 AI 编码说明'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await launch(
      tester,
      progress: {
        'currentStep': 'credentials',
        'connectionMode': 'lanService',
        'acceptedOpenSource': true,
        'acceptedLegal': true,
      },
    );
    final api = find.bySemanticsLabel('模型 API');
    expect(
      tester
          .getSemantics(api)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isTrue,
    );
    expect(tester.getSize(api).height, greaterThanOrEqualTo(44));
    final node = tester.getSemantics(api);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(find.text('Provider'), findsOneWidget);
    final height = tester.getSize(find.widgetWithText(OxButton, '继续')).height;
    expect(height, greaterThanOrEqualTo(44));
  });
  testWidgets('中断恢复直接显示第四步，切换连接入口保持分段与底部按钮固定', (tester) async {
    final providers = await launch(
      tester,
      settle: false,
      progress: {
        'currentStep': 'credentials',
        'connectionMode': 'lanService',
        'acceptedOpenSource': true,
        'acceptedLegal': true,
      },
    );
    final heading = find.text('局域网服务');
    final first = tester.getTopLeft(heading);
    expect(find.text('现在配置'), findsNothing);
    final segment = find.bySemanticsLabel('模型 API');
    final segmentAt = tester.getTopLeft(segment);
    final forward = find.widgetWithText(OxButton, '继续');
    final footerAt = tester.getRect(forward);
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getTopLeft(heading), first);
    await tester.tap(segment);
    await tester.pump();
    expect(find.text('配置 Host 连接'), findsNothing);
    expect(providers.firstSetupProgress!.lanModelApi, isTrue);
    expect(tester.getTopLeft(segment), segmentAt);
    expect(tester.getRect(forward), footerAt);
    final provider = find.text('Provider');
    final entered = tester.getTopLeft(provider).dx;
    await tester.pumpAndSettle();
    expect(entered, greaterThan(tester.getTopLeft(provider).dx + 5));
    await tester.tap(provider);
    await tester.pumpAndSettle();
    await tester.timedDragFrom(
      const Offset(3, 300),
      const Offset(55, 0),
      const Duration(milliseconds: 420),
    );
    await tester.pumpAndSettle();
    expect(find.text('添加 Provider'), findsWidgets);
    await tester.timedDragFrom(
      const Offset(3, 300),
      const Offset(290, 0),
      const Duration(milliseconds: 420),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(forward), footerAt);
    expect(providers.firstSetupProgress!.lanModelApi, isTrue);
  });

  testWidgets('系统减弱动效和中途返回不遗留上一页或拦住交互', (tester) async {
    await launch(tester, reduced: true);
    await tester.tap(find.text('现在配置'));
    await tester.pump();
    final title = find.text('开源协议与 AI 编码说明');
    final start = tester.getTopLeft(title);
    await tester.pump(const Duration(milliseconds: 75));
    expect((tester.getTopLeft(title) - start).distance, lessThan(.01));
    await tester.binding.handlePopRoute();
    await tester.pump();
    final welcome = find.text('现在配置');
    final before = tester.getCenter(welcome);
    expect(title, findsNothing);
    await tester.pump(const Duration(milliseconds: 140));
    expect(tester.getCenter(welcome), before);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: false);
    await tester.pump();
    await tester.tap(welcome);
    await tester.pump(const Duration(milliseconds: 35));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(title, findsNothing);
    await tester.tap(welcome);
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);
    expect(welcome, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏大字下可取消或完成步骤边缘返回，输入法收起后仍在当前配置', (tester) async {
    final providers = await launch(
      tester,
      size: const Size(320, 640),
      scale: 2,
      progress: {
        'currentStep': 'credentials',
        'connectionMode': 'lanService',
        'lanModelApi': true,
        'acceptedOpenSource': true,
        'acceptedLegal': true,
      },
    );
    final title = find.text('局域网服务');
    final start = tester.getTopLeft(title);
    final drag = await tester.startGesture(const Offset(3, 250));
    await drag.moveBy(const Offset(24, 0));
    await tester.pump(const Duration(milliseconds: 140));
    await drag.moveBy(const Offset(35, 0));
    await tester.pump(const Duration(milliseconds: 170));
    expect(tester.getTopLeft(title).dx, greaterThan(start.dx));
    await drag.up();
    await tester.pumpAndSettle();
    expect((tester.getTopLeft(title) - start).distance, lessThan(.01));
    final provider = find.text('Provider');
    await tester.ensureVisible(provider);
    await tester.tap(provider);
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加 Provider'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('自定义'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    final input = find.descendant(
      of: find.byWidgetPredicate((w) => w is OxTextField && w.label == '名称'),
      matching: find.byType(EditableText),
    );
    await tester.ensureVisible(input);
    await tester.showKeyboard(input);
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.enterText(input, '局域网编辑');
    await tester.pumpAndSettle();
    expect(find.text('局域网编辑'), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(providers.firstSetupProgress!.lanModelApi, isTrue);
    await tester.timedDragFrom(
      const Offset(3, 250),
      const Offset(245, 0),
      const Duration(milliseconds: 440),
    );
    await tester.pumpAndSettle();
    expect(find.text('选择模型接入方式'), findsOneWidget);
    expect(find.text('Provider'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
