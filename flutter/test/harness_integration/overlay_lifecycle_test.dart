import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('overlay_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
  });

  tearDown(() async {
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  /// 挂一个带按钮的宿主页，按钮触发指定浮层。
  Future<void> pumpHost(
    WidgetTester tester, {
    required String label,
    required Future<void> Function(BuildContext) onPressed,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: OxButton(
                  label: label,
                  onPressed: () => onPressed(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  group('确认框生命周期', () {
    testWidgets('进入：打开后标题与两个按钮可见', (tester) async {
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (ctx) => OxDialog.confirm(
          ctx,
          title: '确认删除',
          message: '不可恢复',
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('确认删除'), findsOneWidget);
      expect(find.text('不可恢复'), findsOneWidget);
      expect(find.text('确认'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
    });

    testWidgets('退出：点确认返回 true 并关闭', (tester) async {
      bool? result;
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (ctx) async {
          result = await OxDialog.confirm(
            ctx,
            title: '请确认操作',
            message: '继续？',
          );
        },
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();

      expect(result, isTrue);
      expect(find.text('继续？'), findsNothing, reason: '浮层已关闭');
    });

    testWidgets('退出：点取消返回 false 并关闭', (tester) async {
      bool? result;
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (ctx) async {
          result = await OxDialog.confirm(
            ctx,
            title: '请确认操作',
            message: '继续？',
          );
        },
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(result, isFalse);
      expect(find.text('继续？'), findsNothing);
    });

    testWidgets('中断：点遮罩关闭时返回 false 而非挂起', (tester) async {
      bool? result;
      var completed = false;
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (ctx) async {
          result = await OxDialog.confirm(
            ctx,
            title: '请确认操作',
            message: '继续？',
          );
          completed = true;
        },
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      // 点遮罩外部中断。
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(completed, isTrue, reason: 'Future 必须完成，不能挂起');
      expect(result, isFalse, reason: '中断按取消处理');
      expect(find.text('继续？'), findsNothing);
    });

    testWidgets('危险操作使用 danger 色调', (tester) async {
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (ctx) => OxDialog.confirm(
          ctx,
          title: '危险',
          message: '不可恢复',
          destructive: true,
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      final button = tester.widget<OxButton>(
        find.widgetWithText(OxButton, '确认'),
      );
      expect(button.tone, OxButtonTone.danger);
    });
  });

  group('提示框生命周期', () {
    testWidgets('进入与退出：点确定后关闭', (tester) async {
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (ctx) => OxDialog.alert(
          ctx,
          title: '提示',
          message: '已保存',
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('已保存'), findsOneWidget);

      await tester.tap(find.text('知道了'));
      await tester.pumpAndSettle();
      expect(find.text('已保存'), findsNothing);
    });
  });

  group('输入框生命周期', () {
    testWidgets('进入：带默认值', (tester) async {
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (ctx) => OxDialog.prompt(
          ctx,
          title: '重命名',
          label: '输入新名称',
          initialValue: '旧名',
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('旧名'), findsWidgets);
    });

    testWidgets('退出：确定返回输入值', (tester) async {
      String? result;
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (ctx) async {
          result = await OxDialog.prompt(
            ctx,
            title: '重命名',
            label: '输入新名称',
            initialValue: '旧名',
          );
        },
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '新名');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('保存'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(result, '新名');
    });

    testWidgets('中断：取消返回 null', (tester) async {
      String? result = '初始';
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (ctx) async {
          result = await OxDialog.prompt(
            ctx,
            title: '重命名',
            label: '输入新名称',
          );
        },
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(result, isNull);
    });

    for (final (size, scale, inset) in [
      (const Size(844, 390), 1.0, 230.0),
      (const Size(844, 390), 1.0, 260.0),
      (const Size(380, 570), 2.0, 350.0),
    ]) {
      testWidgets('模型 ID 在键盘升降时可编辑，键盘展开时可滚动保存 $size/$scale/$inset', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        void setInsets(double bottom) {
          tester.view.viewInsets = FakeViewPadding(bottom: bottom);
          tester.view.padding = FakeViewPadding(
            top: 24,
            bottom: bottom > 0 ? 0 : 24,
          );
        }

        setInsets(0);
        String? result;
        await pumpHost(
          tester,
          label: '打开',
          onPressed: (context) async {
            result = await OxDialog.prompt(
              context,
              title: '添加模型',
              label: '模型 ID',
            );
          },
        );
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        final input = find.byType(EditableText);
        final state = tester.state<EditableTextState>(input);
        final body = find.ancestor(
          of: input,
          matching: find.byType(SingleChildScrollView),
        );
        final save = find.widgetWithText(OxButton, '保存');
        await tester.tap(input);
        await tester.pump();
        const draft = TextEditingValue(
          text: 'fixture-model',
          selection: TextSelection.collapsed(offset: 7),
        );
        tester.testTextInput.updateEditingValue(draft);
        await tester.pumpAndSettle();

        const frame = Duration(milliseconds: 16);
        for (final step in [
          for (var step = 1; step <= 12; step++) step,
          for (var step = 11; step >= 0; step--) step,
        ]) {
          final keyboardHeight = inset * step / 12;
          setInsets(keyboardHeight);
          await tester.pump(frame);
          expect(tester.takeException(), isNull);
          final editor = tester.widget<EditableText>(input);
          expect(tester.state(input), same(state));
          expect(editor.focusNode.hasFocus, isTrue);
          expect(editor.controller.value, draft);
          expect(
            MediaQuery.textScalerOf(tester.element(input)).scale(10),
            10 * scale,
          );
          final viewport = tester.getRect(body);
          final bounds = tester.getRect(input);
          expect(
            viewport.bottom,
            lessThanOrEqualTo(size.height - keyboardHeight),
          );
          expect(bounds.top, greaterThanOrEqualTo(viewport.top - 0.01));
          expect(bounds.bottom, lessThanOrEqualTo(viewport.bottom + 0.01));
          expect(input.hitTestable(), findsOneWidget);
        }

        setInsets(inset);
        await tester.pump(frame);
        await tester.pump();
        await tester.drag(body, const Offset(0, -180));
        await tester.pumpAndSettle();
        expect(save.hitTestable(), findsOneWidget);
        expect(
          tester.getRect(save).bottom,
          lessThanOrEqualTo(size.height - inset),
        );
        expect(tester.testTextInput.isVisible, isTrue);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(result, draft.text);
        expect(input, findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Sheet 生命周期', () {
    testWidgets('进入与退出：内容可见，关闭后消失', (tester) async {
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (ctx) => OxSheet.show<void>(
          ctx,
          title: '输出回放',
          child: const Text('内容正文'),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('输出回放'), findsOneWidget);
      expect(find.text('内容正文'), findsOneWidget);

      // 点遮罩关闭。
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('内容正文'), findsNothing);
    });

    testWidgets('拖动、取消和回弹保持面板位置与底层进度同步', (tester) async {
      late ValueListenable<double> backdrop;
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (context) {
          backdrop = OxSheet.backdropOf(context);
          return OxSheet.show<void>(
            context,
            title: '会话选项',
            child: const SizedBox(height: 180),
          );
        },
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final title = find.text('会话选项');
      final settledY = tester.getCenter(title).dy;
      expect(backdrop.value, 1);

      final gesture = await tester.startGesture(tester.getCenter(title));
      await gesture.moveBy(const Offset(0, 24));
      await tester.pump();
      final grabbedY = tester.getCenter(title).dy;
      await gesture.moveBy(const Offset(0, 39));
      await tester.pump();
      expect(tester.getCenter(title).dy, closeTo(grabbedY + 39, 1));
      expect(backdrop.value, inExclusiveRange(0, 1));

      final beforeCancel = backdrop.value;
      await gesture.cancel();
      await tester.pump();
      expect(backdrop.value, closeTo(beforeCancel, 0.015));
      await tester.pumpAndSettle();
      expect(backdrop.value, 1);
      expect(tester.getCenter(title).dy, closeTo(settledY, 0.5));

      await tester.drag(title, const Offset(0, 140));
      await tester.pumpAndSettle();
      expect(title, findsNothing);
      expect(backdrop.value, 0);
    });

    testWidgets('进场中点遮罩关闭，从当前帧反向', (tester) async {
      late ValueListenable<double> backdrop;
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (context) {
          backdrop = OxSheet.backdropOf(context);
          return OxSheet.show<void>(
            context,
            title: '会话选项',
            child: const SizedBox(height: 180),
          );
        },
      );
      await tester.tap(find.text('打开'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      final beforeClose = backdrop.value;
      expect(beforeClose, inExclusiveRange(0, 1));

      await tester.tapAt(const Offset(12, 12));
      await tester.pump();
      expect(backdrop.value, closeTo(beforeClose, 0.03));
      await tester.pumpAndSettle();
      expect(find.text('会话选项'), findsNothing);
      expect(backdrop.value, 0);
    });

    testWidgets('下拉被返回保护拦截时恢复位置并允许继续操作', (tester) async {
      var canPop = false;
      late StateSetter update;
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (context) => OxSheet.show<void>(
          context,
          title: '会话选项',
          child: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return PopScope(
                canPop: canPop,
                child: const SizedBox(height: 160),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final title = find.text('会话选项');
      final y = tester.getCenter(title).dy;
      await tester.drag(title, const Offset(0, 130));
      await tester.pumpAndSettle();
      expect(tester.getCenter(title).dy, closeTo(y, 0.5));

      update(() => canPop = true);
      await tester.pump();
      await tester.drag(title, const Offset(0, 130));
      await tester.pumpAndSettle();
      expect(title, findsNothing);
    });

    testWidgets('关闭上层面板时保留下层面板的景深', (tester) async {
      late ValueListenable<double> backdrop;
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (context) {
          backdrop = OxSheet.backdropOf(context);
          return OxSheet.show<void>(
            context,
            title: '会话选项',
            child: Builder(
              builder: (context) => OxButton(
                label: '详情',
                onPressed: () => OxSheet.show<void>(
                  context,
                  title: '详情面板',
                  child: Builder(
                    builder: (context) => OxButton(
                      label: '完成查看',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('详情'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('完成查看'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(backdrop.value, 1);
      await tester.pumpAndSettle();
      expect(find.text('会话选项'), findsOneWidget);
      expect(backdrop.value, 1);
    });

    testWidgets('横屏键盘出现时，长标题和输入仍可滚动到安全区内', (tester) async {
      tester.view.physicalSize = const Size(700, 360);
      tester.view.devicePixelRatio = 1;
      tester.view.viewPadding = const FakeViewPadding(left: 32, top: 20);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(tester.view.resetViewInsets);
      const title = '将所选资料保存到当前会话并填写一个可供搜索的标题';
      await pumpHost(
        tester,
        label: '打开',
        onPressed: (context) => OxSheet.show<void>(
          context,
          title: title,
          child: const Column(
            children: [
              SizedBox(height: 150),
              TextField(decoration: InputDecoration(labelText: '写入名称')),
            ],
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(title)).maxLines, isNull);
      final input = find.byType(TextField);
      await tester.ensureVisible(input);
      await tester.enterText(input, '示例名称');
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      await tester.pumpAndSettle();
      await tester.ensureVisible(input);
      await tester.pumpAndSettle();
      final inputBounds = tester.getRect(input);
      expect(inputBounds.left, greaterThan(32));
      expect(inputBounds.top, greaterThanOrEqualTo(20));
      expect(inputBounds.bottom, lessThanOrEqualTo(140));
      expect(tester.takeException(), isNull);
    });
  });
}
