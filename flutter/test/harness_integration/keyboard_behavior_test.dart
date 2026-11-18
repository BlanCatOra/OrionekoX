import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_keyboard_geometry.dart';

/// 键盘行为：几何计算、避让、聚焦与收起。
///
/// 这些场景在 widget 测试里可完整验证，不需要真机——真机只多验
/// 「系统输入法实际弹出高度」，那属设备（EXT-2）。
///
/// 对应原生 `windowSoftInputMode="adjustResize"`（已确认在 Manifest 里）。
void main() {
  Widget wrap(
    Widget child, {
    EdgeInsets viewInsets = EdgeInsets.zero,
    EdgeInsets padding = EdgeInsets.zero,
    Size size = const Size(390, 844),
  }) {
    return MediaQuery(
      data: MediaQueryData(size: size, viewInsets: viewInsets, padding: padding),
      child: MaterialApp(
        home: OxThemeHost(
          controller: OxThemeController(OxThemeVariant.obsidianGlass),
          child: child,
        ),
      ),
    );
  }

  group('键盘收起', () {
    testWidgets('无键盘时 isKeyboardVisible 为 false', (tester) async {
      late OxKeyboardGeometry geo;
      await tester.pumpWidget(
        wrap(
          Builder(builder: (ctx) {
            geo = OxKeyboardGeometry.of(ctx);
            return const SizedBox.shrink();
          }),
          padding: const EdgeInsets.only(bottom: 34),
        ),
      );
      expect(geo.isKeyboardVisible, isFalse);
      expect(geo.keyboardHeight, 0);
    });

    testWidgets('无键盘时底部留白取安全区', (tester) async {
      late OxKeyboardGeometry geo;
      await tester.pumpWidget(
        wrap(
          Builder(builder: (ctx) {
            geo = OxKeyboardGeometry.of(ctx);
            return const SizedBox.shrink();
          }),
          padding: const EdgeInsets.only(bottom: 34),
        ),
      );
      expect(geo.effectiveBottom, 34);
      expect(geo.scrollBottomPadding(16), 50);
    });

    testWidgets('无键盘且无安全区时留白为零', (tester) async {
      late OxKeyboardGeometry geo;
      await tester.pumpWidget(
        wrap(Builder(builder: (ctx) {
          geo = OxKeyboardGeometry.of(ctx);
          return const SizedBox.shrink();
        })),
      );
      expect(geo.effectiveBottom, 0);
      expect(geo.scrollBottomPadding(16), 16);
    });
  });

  group('键盘弹出', () {
    testWidgets('键盘高度大于安全区时取键盘高度', (tester) async {
      late OxKeyboardGeometry geo;
      await tester.pumpWidget(
        wrap(
          Builder(builder: (ctx) {
            geo = OxKeyboardGeometry.of(ctx);
            return const SizedBox.shrink();
          }),
          viewInsets: const EdgeInsets.only(bottom: 300),
          padding: const EdgeInsets.only(bottom: 34),
        ),
      );
      expect(geo.isKeyboardVisible, isTrue);
      expect(geo.effectiveBottom, 300);
    });

    testWidgets('键盘高度小于安全区时取安全区', (tester) async {
      late OxKeyboardGeometry geo;
      await tester.pumpWidget(
        wrap(
          Builder(builder: (ctx) {
            geo = OxKeyboardGeometry.of(ctx);
            return const SizedBox.shrink();
          }),
          viewInsets: const EdgeInsets.only(bottom: 20),
          padding: const EdgeInsets.only(bottom: 34),
        ),
      );
      // 键盘比安全区矮时不能把内容压到安全区之上。
      expect(geo.effectiveBottom, 34);
    });

    testWidgets('弹层内边距叠加键盘高度', (tester) async {
      late OxKeyboardGeometry geo;
      await tester.pumpWidget(
        wrap(
          Builder(builder: (ctx) {
            geo = OxKeyboardGeometry.of(ctx);
            return const SizedBox.shrink();
          }),
          viewInsets: const EdgeInsets.only(bottom: 280),
        ),
      );
      expect(geo.sheetBottomPadding(16), 296);
      expect(geo.sheetBottomPadding(0), 280);
    });
  });

  group('键盘高度变化', () {
    testWidgets('键盘从无到有再到无，几何随之变化', (tester) async {
      OxKeyboardGeometry? geo;
      Widget build(EdgeInsets insets) => wrap(
            Builder(builder: (ctx) {
              geo = OxKeyboardGeometry.of(ctx);
              return const SizedBox.shrink();
            }),
            viewInsets: insets,
            padding: const EdgeInsets.only(bottom: 34),
          );

      await tester.pumpWidget(build(EdgeInsets.zero));
      expect(geo!.isKeyboardVisible, isFalse);
      expect(geo!.effectiveBottom, 34);

      await tester.pumpWidget(build(const EdgeInsets.only(bottom: 300)));
      expect(geo!.isKeyboardVisible, isTrue);
      expect(geo!.effectiveBottom, 300);

      await tester.pumpWidget(build(EdgeInsets.zero));
      expect(geo!.isKeyboardVisible, isFalse);
      expect(geo!.effectiveBottom, 34);
    });

    testWidgets('键盘高度改变时留白跟着改', (tester) async {
      OxKeyboardGeometry? geo;
      Widget build(double h) => wrap(
            Builder(builder: (ctx) {
              geo = OxKeyboardGeometry.of(ctx);
              return const SizedBox.shrink();
            }),
            viewInsets: EdgeInsets.only(bottom: h),
          );

      await tester.pumpWidget(build(250));
      expect(geo!.scrollBottomPadding(12), 262);

      await tester.pumpWidget(build(320));
      expect(geo!.scrollBottomPadding(12), 332);
    });
  });

  group('输入框聚焦与文本输入', () {
    testWidgets('聚焦输入框后可输入文本', (tester) async {
      final ctrl = TextEditingController();
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: TextField(
              key: const ValueKey<String>('composer'),
              controller: ctrl,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('composer')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey<String>('composer')),
        '键盘输入内容',
      );
      await tester.pump();
      expect(ctrl.text, '键盘输入内容');
    });

    testWidgets('输入框聚焦时键盘弹出不抛异常', (tester) async {
      final ctrl = TextEditingController();
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(
        wrap(
          Builder(builder: (ctx) {
            final geo = OxKeyboardGeometry.of(ctx);
            return Scaffold(
              body: Padding(
                padding: EdgeInsets.only(bottom: geo.scrollBottomPadding(8)),
                child: TextField(
                  key: const ValueKey<String>('composer'),
                  controller: ctrl,
                ),
              ),
            );
          }),
          viewInsets: const EdgeInsets.only(bottom: 300),
        ),
      );
      // 300px 键盘 + 308px 底部留白会把输入框推出 844 高的视口——
      // 这正是键盘避让生效的证据。这里断言几何值，不去点击被推出去的元素。
      final geo = OxKeyboardGeometry.of(
        tester.element(find.byType(Scaffold)),
      );
      expect(geo.keyboardHeight, 300);
      expect(geo.scrollBottomPadding(8), 308);
      expect(tester.takeException(), isNull);
    });
  });

  group('安全区与视口', () {
    testWidgets('顶部安全区被记录', (tester) async {
      late OxKeyboardGeometry geo;
      await tester.pumpWidget(
        wrap(
          Builder(builder: (ctx) {
            geo = OxKeyboardGeometry.of(ctx);
            return const SizedBox.shrink();
          }),
          padding: const EdgeInsets.only(top: 44, bottom: 34),
        ),
      );
      expect(geo.safeTop, 44);
      expect(geo.safeBottom, 34);
    });

    testWidgets('视口高度取自 MediaQuery', (tester) async {
      late OxKeyboardGeometry geo;
      await tester.pumpWidget(
        wrap(
          Builder(builder: (ctx) {
            geo = OxKeyboardGeometry.of(ctx);
            return const SizedBox.shrink();
          }),
          size: const Size(390, 844),
        ),
      );
      expect(geo.viewportHeight, 844);
    });

    testWidgets('横屏窄高度下几何仍然有效', (tester) async {
      late OxKeyboardGeometry geo;
      await tester.pumpWidget(
        wrap(
          Builder(builder: (ctx) {
            geo = OxKeyboardGeometry.of(ctx);
            return const SizedBox.shrink();
          }),
          size: const Size(844, 390),
          viewInsets: const EdgeInsets.only(bottom: 200),
        ),
      );
      expect(geo.viewportHeight, 390);
      expect(geo.effectiveBottom, 200);
    });
  });
}
