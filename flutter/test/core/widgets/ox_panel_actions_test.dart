import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

void main() {
  for (final narrow in [true, false]) {
    testWidgets('卡片和弹窗保留完整操作文字与触控宽度 · $narrow', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = narrow
          ? const Size(320, 460)
          : const Size(1024, 640);
      tester.platformDispatcher.textScaleFactorTestValue = narrow ? 2 : 1;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const open = '重新选择本机保存的备份文件';
      const confirm = '确认并重新选择文件';
      final theme = narrow ? OxThemes.paperInkDark : OxThemes.paperInk;
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: OxThemes.toMaterialTheme(theme),
          builder: (context, child) =>
              OxThemeScope(tokens: theme, child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) => ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  OxEmptyState(
                    title: '没有备份',
                    actionHint: '从本机选择一个备份文件。',
                    actionLabel: open,
                    onAction: () async {
                      result = await OxDialog.confirm(
                        context,
                        title: '重新选择？',
                        message: '上次选择的文件已移动。',
                        confirmLabel: confirm,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Finder button(String name) => find.widgetWithText(OxButton, name);
      Future<void> activate(String label) async {
        final target = button(label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        final bounds = tester.getRect(target);
        expect(bounds.height, greaterThanOrEqualTo(44));
        expect(
          tester
              .renderObject<RenderParagraph>(find.text(label))
              .didExceedMaxLines,
          isFalse,
        );
        await tester.tapAt(Offset(bounds.right - 8, bounds.center.dy));
        await tester.pumpAndSettle();
      }

      final rect = tester.getRect(button(open));
      expect(rect.left, closeTo(tester.getRect(find.text('没有备份')).left, 0.5));
      expect(rect.width, narrow ? greaterThan(228) : 420);
      await activate(open);
      final cancel = tester.getRect(button('取消'));
      final proceed = tester.getRect(button(confirm));
      expect(cancel.width, closeTo(proceed.width, 0.5));
      if (narrow) expect(cancel.bottom, lessThanOrEqualTo(proceed.top));
      await activate('取消');
      expect(result, isFalse);
      await activate(open);
      await activate(confirm);
      expect(result, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('阅读错误说明后仍可关闭并从原位置重试', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 320);
    addTearDown(tester.view.reset);
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            OxThemeScope(tokens: OxThemes.paperInk, child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) => ListView(
              children: [
                OxErrorState(
                  whatHappened: '文件未同步',
                  howToFix: '稍后可再次同步。',
                  onRetry: () => attempts++,
                  secondaryLabel: '查看详情',
                  onSecondary: () => OxDialog.alert(
                    context,
                    title: '同步详情',
                    message: '连接中断。\n' * 32,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看详情'));
    await tester.pumpAndSettle();
    final close = find.widgetWithText(OxButton, '知道了');
    await tester.ensureVisible(close);
    await tester.pumpAndSettle();
    expect(tester.getSize(close).width, greaterThan(300));
    await tester.tap(close);
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试'));
    expect(attempts, 1);
    expect(tester.takeException(), isNull);
  });
}
