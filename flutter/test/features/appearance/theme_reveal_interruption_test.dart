import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDownEvent, PointerUpEvent;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/widgets/preset_manager_panel.dart';

const _capture = ValueKey('theme-reveal-frame');
const _screen = Size(420, 870);

Finder _themeButton(OxThemeVariant variant) =>
    find.bySemanticsLabel('预览主题 ${variant.label}').hitTestable();

Future<OxThemeController> _mountCenter(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _screen;
  addTearDown(tester.view.reset);
  final theme = OxThemeController()..setBrightnessMode(OxBrightnessMode.light);
  addTearDown(theme.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: RepaintBoundary(
        key: _capture,
        child: OxThemeHost(
          controller: theme,
          child: AppearanceCenterPage(themeController: theme),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return theme;
}

Future<void> _tapTheme(WidgetTester tester, OxThemeVariant variant) async {
  final control = _themeButton(variant);
  expect(control, findsOneWidget);
  await tester.tap(control);
  OxThemeVariant? active() => tester
      .widget<PresetManagerPanel>(find.byType(PresetManagerPanel))
      .activeVariant;
  for (var attempt = 0; attempt < 40 && active() != variant; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump();
  }
  expect(active(), variant);
}

Future<Color> _readFooter(WidgetTester tester, String phase) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_capture),
  );
  final color = (await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final index = ((image.height - 6) * image.width + 8) * 4;
      return Color.fromARGB(
        bytes.getUint8(index + 3),
        bytes.getUint8(index),
        bytes.getUint8(index + 1),
        bytes.getUint8(index + 2),
      );
    } finally {
      image.dispose();
    }
  }))!;
  debugPrint('主题波纹 $phase 远处色值 #${color.toARGB32().toRadixString(16)}');
  return color;
}

void main() {
  testWidgets('外观中心在波纹落定前再次点预设，接续画面保持连续', (tester) async {
    final theme = await _mountCenter(tester);

    final initial = await _readFooter(tester, '纸墨落定');
    await _tapTheme(tester, OxThemeVariant.obsidianGlass);
    await tester.pump(const Duration(milliseconds: 64));
    final before = await _readFooter(tester, '玻璃中途');
    await _tapTheme(tester, OxThemeVariant.terminalMono);
    final after = await _readFooter(tester, '终端首帧');
    await tester.pumpAndSettle();
    final finalColor = await _readFooter(tester, '终端落定');
    expect(theme.value, OxThemeVariant.paperInk);
    expect(find.text('未保存草稿'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(before, initial, reason: '取样应位于第一段波纹之外');
    expect(finalColor, isNot(initial), reason: '同一位置应在最终方案变化');
    expect(after, before, reason: '第二次点按应沿显示中的画面继续过渡');
  });

  testWidgets('波纹途中开启系统减少动效，当前主题当帧完整显示', (tester) async {
    await _mountCenter(tester);
    final initial = await _readFooter(tester, '减弱前原色');
    await _tapTheme(tester, OxThemeVariant.obsidianGlass);
    await tester.pump(const Duration(milliseconds: 64));
    expect(await _readFooter(tester, '减弱前中途'), initial);

    final dispatcher = tester.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    final reduced = await _readFooter(tester, '减弱当帧');
    await tester.pumpAndSettle();
    final settled = await _readFooter(tester, '减弱落定');
    expect(settled, isNot(initial));
    expect(reduced, settled);
    expect(find.text('未保存草稿'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('退出外观中心会释放进行中的快照及稍后才返回的快照', (tester) async {
    await _mountCenter(tester);
    final snapshots = Map<ui.Image, int>.identity();
    final released = <int>[];
    final beforeCreate = ui.Image.onCreate;
    final beforeDispose = ui.Image.onDispose;
    ui.Image.onCreate = (image) {
      beforeCreate?.call(image);
      if (image.width == _screen.width && image.height == _screen.height) {
        snapshots[image] = snapshots.length + 1;
      }
    };
    ui.Image.onDispose = (image) {
      beforeDispose?.call(image);
      if (snapshots[image] case final id?) released.add(id);
    };
    try {
      await _tapTheme(tester, OxThemeVariant.obsidianGlass);
      await tester.pump(const Duration(milliseconds: 64));
      expect(snapshots.length, 1);
      expect(released, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(released, [1]);

      await _mountCenter(tester);
      final glass = _themeButton(OxThemeVariant.obsidianGlass);
      expect(glass, findsOneWidget);
      final center = tester.state(find.byType(AppearanceCenterPage));
      final point = tester.getCenter(glass);
      final binding = tester.binding;
      const pointer = 71;
      binding.handlePointerEvent(
        PointerDownEvent(pointer: pointer, position: point),
      );
      binding.handlePointerEvent(
        PointerUpEvent(pointer: pointer, position: point),
      );

      // 卸载先于下一次微任务交付，保证第二张快照交付时原页面已销毁。
      binding.attachRootWidget(
        binding.wrapWithDefaultView(const SizedBox.shrink()),
      );
      binding.buildOwner!.buildScope(binding.rootElement!);
      binding.buildOwner!.finalizeTree();
      expect(center.mounted, isFalse);
      // 原生句柄可能已创建。此刻只有已用于绘制的第一张由 dispose 释放。
      expect(released, [1]);
      for (var attempt = 0; attempt < 40 && released.length < 2; attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump();
      }
      expect(snapshots.length, 2);
      expect(released, [1, 2]);
      debugPrint('主题波纹退出已交付及晚回快照各释放一次 $released');
      expect(tester.takeException(), isNull);
    } finally {
      ui.Image.onCreate = beforeCreate;
      ui.Image.onDispose = beforeDispose;
    }
  });
}
