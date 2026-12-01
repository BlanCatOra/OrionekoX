import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_horizontal_scroll_fade.dart';
import 'package:orionekox/core/widgets/ox_image_tint.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Widget _wrap({
  required Widget child,
  OxThemeTokens? tokens,
  OxMotionConfig motion = const OxMotionConfig(),
}) {
  final t = tokens ?? OxThemes.paperInk;
  return OxMotionScope(
    config: motion,
    child: MaterialApp(
      theme: OxThemes.toMaterialTheme(t),
      home: OxThemeScope(
        tokens: t,
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  group('v3.1.0 设计系统与统一控件契约', () {
    testWidgets('导航下划线沿两端弹簧展开，收到选中值后切换视图', (tester) async {
      final selection = ValueNotifier(0);
      addTearDown(selection.dispose);
      var allow = false;
      await tester.pumpWidget(_wrap(
        child: Center(
          child: SizedBox(
            width: 360,
            child: ValueListenableBuilder(
              valueListenable: selection,
              builder: (_, selected, _) => OxNavigationTabs(
                items: const [
                  OxSegmentItem(value: 0, label: '文件'),
                  OxSegmentItem(value: 1, label: '作品'),
                  OxSegmentItem(value: 2, label: '历史'),
                ],
                selectedValue: selected,
                onChanged: (value) {
                  if (allow) selection.value = value;
                },
              ),
            ),
          ),
        ),
      ));
      final line = find.descendant(
        of: find.byType(OxNavigationTabs<int>),
        matching: find.byWidgetPredicate(
          (w) => w is PositionedDirectional && w.height == 2,
        ),
      );
      final first = tester.getRect(line);
      await tester.tap(find.text('历史'));
      await tester.pumpAndSettle();
      expect(tester.getRect(line), first);

      allow = true;
      await tester.tap(find.text('历史'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      final moving = tester.getRect(line);
      expect(moving.left, greaterThan(first.left));
      expect(moving.width, greaterThan(first.width));
      await tester.pumpAndSettle();
      expect(tester.getRect(line).width, closeTo(first.width, 0.1));
      expect(tester.getRect(line).center.dx, closeTo(
        tester.getCenter(find.text('历史')).dx, 0.1,
      ));
    });

    for (final direction in TextDirection.values) {
      testWidgets('滚动边缘只在有隐藏内容的一侧渐隐，方向为 $direction', (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        const snapshot = ValueKey('scroll-fade-snapshot');
        await tester.pumpWidget(_wrap(
          child: Center(
            child: Directionality(
              textDirection: direction,
              child: RepaintBoundary(
                key: snapshot,
                child: SizedBox(
                  width: 160,
                  child: ColoredBox(
                    color: Colors.blue,
                    child: OxHorizontalScrollFade(
                      controller: controller,
                      child: SingleChildScrollView(
                        controller: controller,
                        scrollDirection: Axis.horizontal,
                        child: const SizedBox(
                          width: 500,
                          height: 48,
                          child: ColoredBox(color: Colors.red),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        Future<(int, int)> blueAtEdges() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(snapshot),
          );
          final image = await boundary.toImage();
          final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          final left = pixels.getUint8((image.width * 24 + 2) * 4 + 2);
          final right = pixels.getUint8((image.width * 25 - 3) * 4 + 2);
          image.dispose();
          return (left, right);
        }

        final visibleBlue = Colors.red.toARGB32() & 0xff;
        final (left, right) = (await tester.runAsync(blueAtEdges))!;
        expect(direction == TextDirection.ltr ? left : right, visibleBlue);
        expect(direction == TextDirection.ltr ? right : left, greaterThan(150));
        controller.jumpTo(controller.position.maxScrollExtent);
        await tester.pumpAndSettle();
        final (endLeft, endRight) = (await tester.runAsync(blueAtEdges))!;
        expect(direction == TextDirection.ltr ? endLeft : endRight, greaterThan(150));
        expect(direction == TextDirection.ltr ? endRight : endLeft, visibleBlue);
      });
    }

    testWidgets('列表划过吸顶顶栏，动态标题高度和固定底栏保持稳定', (tester) async {
      for (final listKind in ['children', 'delegate', 'slivers']) {
        final controller = ScrollController();
        const firstRow = ValueKey('scroll-under-header');
        const headerAction = ValueKey('pin-header-action');
        const bottomAction = ValueKey('pin-bottom-action');
        const rows = [
          SizedBox(key: firstRow, height: 192, child: ColoredBox(color: Colors.red)),
          SizedBox(height: 700),
        ];
        await tester.pumpWidget(_wrap(
          child: OxPageScaffold(
            key: ValueKey(listKind),
            title: '详情',
            trailing: const SizedBox(key: headerAction, height: 60, width: 44),
            bottom: const SizedBox(key: bottomAction, height: 48),
            scrollController: controller,
            children: listKind == 'children' ? rows : const [],
            listDelegate: listKind == 'delegate'
                ? SliverChildListDelegate(rows)
                : null,
            slivers: listKind == 'slivers'
                ? [SliverList(delegate: SliverChildListDelegate(rows))]
                : null,
          ),
        ));
        await tester.pumpAndSettle();
        final title = find.text('详情');
        final titleBefore = tester.getRect(title);
        final bottomBefore = tester.getRect(find.byKey(bottomAction));
        expect(tester.getTopLeft(find.byKey(firstRow)).dy,
            greaterThan(tester.getBottomLeft(find.byKey(headerAction)).dy));
        final activeBlur = find.byWidgetPredicate(
          (widget) => widget is BackdropFilter && widget.enabled,
        );
        expect(activeBlur, findsNothing);

        controller.jumpTo(90);
        await tester.pumpAndSettle();
        expect(tester.getRect(title), titleBefore);
        expect(tester.getRect(find.byKey(bottomAction)), bottomBefore);
        expect(tester.getTopLeft(find.byKey(firstRow)).dy, lessThan(titleBefore.top));
        expect(tester.getBottomLeft(find.byKey(firstRow)).dy,
            greaterThan(titleBefore.bottom));
        expect(activeBlur, findsOneWidget);
        expect(tester.getSize(activeBlur).height, lessThan(100));

        controller.jumpTo(0);
        await tester.pumpAndSettle();
        expect(activeBlur, findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      }
    });

    testWidgets('局部取色跟随当前图片，高对比度与移除图片恢复基础色', (tester) async {
      const sample = ValueKey('image-toolbar-color');
      const base = Color(0xfff5ede0);
      const ink = Color(0xff1b1714);
      Future<MemoryImage> artwork(Color color) async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(color, BlendMode.src);
        final picture = recorder.endRecording();
        final bitmap = await picture.toImage(48, 48);
        final data = (await bitmap.toByteData(format: ui.ImageByteFormat.png))!;
        bitmap.dispose();
        picture.dispose();
        return MemoryImage(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      }

      final sources = (await tester.runAsync(() async => (
        await artwork(const Color(0xffcb512d)),
        await artwork(const Color(0xff125395)),
      )))!;

      Future<void> show(ImageProvider<Object>? source, {bool contrast = false}) =>
          tester.pumpWidget(_wrap(
            child: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(highContrast: contrast),
                child: OxImageTint(
                  image: source,
                  child: Builder(
                    builder: (context) => ColoredBox(
                      key: sample,
                      color: OxImageTint.surface(context, base, ink: ink),
                    ),
                  ),
                ),
              ),
            ),
          ));

      Color current() => tester.widget<ColoredBox>(find.byKey(sample)).color;
      Future<Color> sampled() async {
        for (var frame = 0; frame < 40 && current() == base; frame++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump();
        }
        return current();
      }

      await show(sources.$1);
      final warm = await sampled();
      expect(warm, isNot(base));
      await show(sources.$2);
      expect(current(), base);
      final cool = await sampled();
      expect(cool, isNot(base));
      expect(cool, isNot(warm));
      await show(sources.$2, contrast: true);
      expect(current(), base);
      await show(null);
      expect(current(), base);
    });

    testWidgets('OxIconButton 始终满足 >=44x44dp 触控热区并响应点击与禁用态', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _wrap(
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OxIconButton(
                  key: const ValueKey('btn_active'),
                  icon: Icons.tune_rounded,
                  semanticLabel: '参数设置',
                  tone: OxIconButtonTone.bordered,
                  minSize: 32.0, // 即使传入更小值，内部也强制钳制到 >=44dp
                  onPressed: () => taps++,
                ),
                const OxIconButton(
                  key: ValueKey('btn_disabled'),
                  icon: Icons.delete_outline,
                  semanticLabel: '禁用按钮',
                  tone: OxIconButtonTone.danger,
                  onPressed: null,
                ),
              ],
            ),
          ),
        ),
      );

      final size = tester.getSize(find.byKey(const ValueKey('btn_active')));
      expect(size.width, greaterThanOrEqualTo(44.0));
      expect(size.height, greaterThanOrEqualTo(44.0));

      await tester.tap(find.byKey(const ValueKey('btn_active')));
      await tester.pumpAndSettle();
      expect(taps, 1);

      await tester.tap(find.byKey(const ValueKey('btn_disabled')));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets('OxPageRoute 支持正常推入弹出与 reduceMotion 退化淡入', (tester) async {
      for (final motion in <OxMotionConfig>[
        const OxMotionConfig(),
        const OxMotionConfig(reduceMotion: true),
        const OxMotionConfig(enabled: false),
      ]) {
        await tester.pumpWidget(
          _wrap(
            motion: motion,
            child: Builder(
              builder: (context) => Center(
                child: OxButton(
                  label: '打开二级页',
                  onPressed: () {
                    oxPushPage<void>(
                      context,
                      const OxPageScaffold(
                        title: '子页面详情',
                        children: [Text('子页面内容')],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开二级页'));
        await tester.pumpAndSettle();
        expect(find.text('子页面详情'), findsOneWidget);
        expect(find.text('子页面内容'), findsOneWidget);

        // 验证顶栏返回控件触控热区 >= 44x44dp
        final backFinder = find.byType(OxTopBarBackAction);
        expect(backFinder, findsOneWidget);
        final backSize = tester.getSize(backFinder);
        expect(backSize.width, greaterThanOrEqualTo(44.0));
        expect(backSize.height, greaterThanOrEqualTo(44.0));

        await tester.tap(backFinder);
        await tester.pumpAndSettle();
        expect(find.text('子页面详情'), findsNothing);
      }
    });

    testWidgets('OxTextField 多行自然语言不再强制等宽字体，且 mono=true 保留等宽字体',
        (tester) async {
      final proseKey = const ValueKey('prose_field');
      final monoKey = const ValueKey('mono_field');
      await tester.pumpWidget(
        _wrap(
          child: Column(
            children: [
              OxTextField(
                key: proseKey,
                label: '系统提示词',
                maxLines: 4,
                initialValue: '你好，请用简洁中文回答。',
              ),
              OxTextField(
                key: monoKey,
                label: '端点地址',
                mono: true,
                maxLines: 2,
                initialValue: 'https://api.example.com/v1',
              ),
            ],
          ),
        ),
      );

      final proseEditable = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(proseKey),
          matching: find.byType(EditableText),
        ),
      );
      final monoEditable = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(monoKey),
          matching: find.byType(EditableText),
        ),
      );

      expect(proseEditable.style.fontFamily, OxThemes.paperInk.typography.body.fontFamily);
      expect(monoEditable.style.fontFamily, OxThemes.paperInk.typography.mono.fontFamily);
    });

    testWidgets('全局 fontScale 正确缩放 OxButton / OxBadge / OxParameterSlider 文本',
        (tester) async {
      final baseTokens = OxThemes.paperInk;
      final largeTokens = baseTokens.withAccessibility(fontScale: 1.35);

      Future<(double, double)> measure(OxThemeTokens tokens) async {
        await tester.pumpWidget(
          _wrap(
            tokens: tokens,
            child: Column(
              children: [
                OxButton(label: '主操作', onPressed: () {}),
                const OxBadge(label: '已就绪', tone: OxBadgeTone.success),
                OxParameterSlider(
                  label: '色相',
                  value: 180,
                  min: 0,
                  max: 360,
                  valueLabel: '180°',
                  defaultValue: 120,
                  trackGradient: const LinearGradient(
                    colors: [Color(0xFFFF0000), Color(0xFF00FF00), Color(0xFF0000FF)],
                  ),
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        );
        final btnText = tester.widget<Text>(find.text('主操作'));
        final badgeText = tester.widget<Text>(find.text('已就绪'));
        return (btnText.style!.fontSize!, badgeText.style!.fontSize!);
      }

      final (baseBtn, baseBadge) = await measure(baseTokens);
      final (largeBtn, largeBadge) = await measure(largeTokens);
      expect(largeBtn, greaterThan(baseBtn + 2.0));
      expect(largeBadge, greaterThan(baseBadge + 2.0));
    });

    testWidgets('OxSheet 顶部关闭按钮满足 >=44x44dp 并正常关闭', (tester) async {
      await tester.pumpWidget(
        _wrap(
          child: Builder(
            builder: (context) => OxButton(
              label: '打开底栏',
              onPressed: () {
                OxSheet.show<void>(
                  context,
                  title: '测试面板',
                  child: const Text('面板主体'),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开底栏'));
      await tester.pumpAndSettle();
      expect(find.text('测试面板'), findsOneWidget);

      final closeBtn = find.bySemanticsLabel('关闭面板');
      expect(closeBtn, findsOneWidget);
      final sz = tester.getSize(closeBtn);
      expect(sz.width, greaterThanOrEqualTo(44.0));
      expect(sz.height, greaterThanOrEqualTo(44.0));

      await tester.tap(closeBtn);
      await tester.pumpAndSettle();
      expect(find.text('测试面板'), findsNothing);
    });
  });
}
