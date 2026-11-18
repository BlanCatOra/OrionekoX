import 'dart:io';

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
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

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
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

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
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('内容正文'), findsNothing);
    });
  });
}
