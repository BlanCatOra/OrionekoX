import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer, RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/chat/chat_export_sheet.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

const _capture = ValueKey('chat-frame');
const _first = '上午沿着林间小路。';
const _second = '下午到达河岸。';
const _third = '傍晚返回营地。';
const _wallpaperDark = Color(0xFF202035);
const _wallpaperLight = Color(0xFFF5F6EF);
final _android = TargetPlatformVariant.only(TargetPlatform.android);

Finder _count(int selection) => find.text('多选模式 · 已选 $selection 条');

Finder _action(String label) =>
    find.byWidgetPredicate((widget) => widget is OxButton && widget.label == label);

Future<OxChatRuntimeController> _openChat(
  WidgetTester tester, {
  required double width,
  required double fontScale,
  required OxBrightnessMode mode,
  File? wallpaper,
  bool alreadySelecting = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 760);
  tester.platformDispatcher.textScaleFactorTestValue = fontScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final providers = OxAppProviders();
  addTearDown(providers.dispose);
  expect(providers.applyThemePreset(OxThemeVariant.paperInk), isTrue);
  providers.themeController.setBrightnessMode(mode);
  providers.updateBackgroundIntensity(1);
  if (wallpaper != null) {
    await tester.runAsync(() async {
      final decoded = Completer<void>();
      final stream = FileImage(wallpaper).resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener((info, _) {
        info.dispose();
        if (!decoded.isCompleted) decoded.complete();
      }, onError: decoded.completeError);
      stream.addListener(listener);
      try {
        await decoded.future.timeout(const Duration(seconds: 5));
      } finally {
        stream.removeListener(listener);
      }
    });
    expect(providers.updateCustomWallpaperPath(wallpaper.path), isTrue);
    providers.updateWallpaperBlurRadius(0);
  }
  final runtime = OxChatRuntimeController(
    appProviders: providers,
    seedInitialDemo: false,
    seedCardGreeting: false,
    resumeHarness: false,
  );
  addTearDown(runtime.dispose);
  runtime.messages.addAll([
    OxChatMessage(id: 'morning', isUser: true, text: _first),
    OxChatMessage(id: 'afternoon', isUser: true, text: _second),
    OxChatMessage(id: 'evening', isUser: true, text: _third),
  ]);
  if (alreadySelecting) runtime.enterMultiSelect('morning');
  await tester.pumpWidget(
    MaterialApp(
      home: RepaintBoundary(
        key: _capture,
        child: OxThemeHost(
          controller: providers.themeController,
          child: ChatWorkbenchPage(providers: providers, runtime: runtime),
        ),
      ),
    ),
  );
  if (wallpaper != null) {
    await tester.pump();
    final backdrop = find.byWidgetPredicate(
      (widget) => widget is Image && widget.image == FileImage(wallpaper),
    );
    expect(backdrop, findsOneWidget);
    expect(
      tester
          .widget<RawImage>(find.descendant(of: backdrop, matching: find.byType(RawImage)))
          .image
          ?.width,
      64,
    );
  }
  await tester.pumpAndSettle();
  return runtime;
}

Future<File> _writeWallpaper(Directory output, {required bool lightLeft}) async {
  final pictureRecorder = ui.PictureRecorder();
  Canvas(pictureRecorder)
    ..drawRect(
      const Rect.fromLTWH(0, 0, 32, 64),
      Paint()..color = lightLeft ? _wallpaperLight : _wallpaperDark,
    )
    ..drawRect(
      const Rect.fromLTWH(32, 0, 32, 64),
      Paint()..color = lightLeft ? _wallpaperDark : _wallpaperLight,
    );
  final picture = pictureRecorder.endRecording();
  final image = await picture.toImage(64, 64);
  picture.dispose();
  try {
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return File('${output.path}/${lightLeft ? 'bright' : 'dark'}.png')
      ..writeAsBytesSync(png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes));
  } finally {
    image.dispose();
  }
}

RenderParagraph _paragraph(WidgetTester tester, Finder label) => tester
    .renderObject<RenderParagraph>(find.descendant(of: label, matching: find.byType(RichText)));

Future<({Color foreground, Color background, int glyphDelta})?> _paintedCount(
  WidgetTester tester,
  Finder label,
) async {
  final rect = tester.getRect(label);
  final foreground = tester.widget<Text>(label).style!.color!;
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_capture));
  final layer = boundary.debugLayer! as OffsetLayer;
  const ratio = 2.0;
  return tester.runAsync(() async {
    final image = await layer.toImage(
      Rect.fromLTWH(0, 0, boundary.size.width, 255),
      pixelRatio: ratio,
    );
    try {
      final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      Color sample(int x, int y) {
        final index = 4 * (y * image.width + x);
        return Color.fromARGB(
          pixels.getUint8(index + 3),
          pixels.getUint8(index),
          pixels.getUint8(index + 1),
          pixels.getUint8(index + 2),
        );
      }

      final background = sample(
        ((rect.left - 3) * ratio).round(),
        (rect.center.dy * ratio).round(),
      );
      int delta = 765;
      final argb = foreground.toARGB32();
      for (int y = (rect.top * ratio).ceil(); y < (rect.bottom * ratio).floor(); y++) {
        for (int x = (rect.left * ratio).ceil(); x < (rect.right * ratio).floor(); x++) {
          final rgba = sample(x, y).toARGB32();
          delta = math.min(
            delta,
            (((argb >> 16) & 255) - ((rgba >> 16) & 255)).abs() +
                (((argb >> 8) & 255) - ((rgba >> 8) & 255)).abs() +
                ((argb & 255) - (rgba & 255)).abs(),
          );
        }
      }
      return (foreground: foreground, background: background, glyphDelta: delta);
    } finally {
      image.dispose();
    }
  });
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  Directory? temp;
  late File darkWallpaper;
  late File lightWallpaper;
  setUpAll(() async {
    for (final (family, asset) in const [
      ('Noto Serif SC', 'assets/fonts/NotoSerifSC-Variable.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final changed = Completer<void>();
      void fontChanged() {
        if (!changed.isCompleted) changed.complete();
      }

      binding.systemFonts.addListener(fontChanged);
      try {
        final loader = FontLoader(family)..addFont(rootBundle.load(asset));
        await loader.load();
        await changed.future.timeout(const Duration(seconds: 10));
      } finally {
        binding.systemFonts.removeListener(fontChanged);
      }
    }
    final directory = temp = Directory.systemTemp.createTempSync('ox-batch-wallpaper-');
    darkWallpaper = await _writeWallpaper(directory, lightLeft: false);
    lightWallpaper = await _writeWallpaper(directory, lightLeft: true);
  });
  tearDownAll(() => temp?.deleteSync(recursive: true));

  for (final (name, width, scale, mode, photo) in const [
    ('浅色默认壁纸', 560.0, 1.0, OxBrightnessMode.light, false),
    ('浅色图片壁纸', 560.0, 1.0, OxBrightnessMode.light, true),
    ('深色图片壁纸', 560.0, 1.0, OxBrightnessMode.dark, true),
    ('浅色窄屏大字', 320.0, 1.8, OxBrightnessMode.light, false),
    ('深色窄屏大字', 320.0, 1.8, OxBrightnessMode.dark, false),
  ]) {
    testWidgets('聊天多选数量完整且清楚可读（$name）', (tester) async {
      await _openChat(
        tester,
        width: width,
        fontScale: scale,
        mode: mode,
        wallpaper: !photo
            ? null
            : mode == OxBrightnessMode.dark
            ? lightWallpaper
            : darkWallpaper,
      );
      final layoutIssue = tester.takeException();
      final label = _count(1);
      expect(label, findsOneWidget);
      final truncated = _paragraph(tester, label).didExceedMaxLines;
      final painted = (await _paintedCount(tester, label))!;
      expect(layoutIssue, isNull);
      expect(truncated, isFalse);
      expect(painted.glyphDelta, lessThan(32));
      expect(
        OxContrastAudit.contrastRatio(painted.foreground, painted.background),
        greaterThanOrEqualTo(4.5),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: _android);
  }

  testWidgets('窄屏大字下用消息菜单进入多选并操作所选消息', (tester) async {
    final runtime = await _openChat(
      tester,
      width: 320,
      fontScale: 1.8,
      mode: OxBrightnessMode.light,
      alreadySelecting: false,
    );
    final firstMessage = find.text(_first, findRichText: true).hitTestable();
    expect(_count(0), findsNothing);
    expect(firstMessage, findsOneWidget);
    await tester.longPress(firstMessage);
    await tester.pumpAndSettle();
    final enter = find.text('进入多选模式');
    await tester.ensureVisible(enter);
    await tester.pumpAndSettle();
    await _tap(tester, enter);
    expect(runtime.selectedIds, {'morning'});
    expect(_count(1).hitTestable(), findsOneWidget);
    for (final label in ['全选', '导出', '删除', '退出']) {
      final action = _action(label);
      expect(action.hitTestable(), findsOneWidget);
      final hitArea = tester.getRect(action);
      expect(hitArea.height, greaterThanOrEqualTo(44));
      expect(hitArea.width, greaterThanOrEqualTo(44));
      expect(hitArea.left, greaterThanOrEqualTo(0));
      expect(hitArea.right, lessThanOrEqualTo(320));
      expect(
        _paragraph(
          tester,
          find.descendant(of: action, matching: find.text(label)),
        ).didExceedMaxLines,
        isFalse,
      );
    }

    await _tap(tester, _action('导出'));
    expect(find.text('导出所选消息'), findsOneWidget);
    final exported = tester.widget<OxChatExportSheet>(find.byType(OxChatExportSheet));
    expect(exported.transcript.messages, hasLength(1));
    expect(exported.transcript.messages.single.text, _first);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await _tap(tester, firstMessage);
    expect(_count(0).hitTestable(), findsOneWidget);
    expect(
      tester.getSemantics(_count(0)),
      matchesSemantics(label: '多选模式 · 已选 0 条', isLiveRegion: true),
    );
    for (final label in ['导出', '删除']) {
      final action = _action(label);
      expect(tester.widget<OxButton>(action).onPressed, isNull);
      await tester.tapAt(tester.getCenter(action));
      await tester.pumpAndSettle();
    }
    expect(find.byType(OxChatExportSheet), findsNothing);
    expect(find.text('删除已选消息'), findsNothing);
    expect(runtime.messages, hasLength(3));
    await _tap(tester, _action('全选'));
    expect(_count(3).hitTestable(), findsOneWidget);
    expect(
      tester.getSemantics(_count(3)),
      matchesSemantics(label: '多选模式 · 已选 3 条', isLiveRegion: true),
    );
    expect(runtime.selectedIds, {'morning', 'afternoon', 'evening'});

    await _tap(tester, _action('删除'));
    expect(find.textContaining('永久删除已选中的 3 条消息'), findsOneWidget);
    await _tap(tester, _action('取消'));
    expect(_count(3).hitTestable(), findsOneWidget);
    expect(runtime.messages, hasLength(3));
    await _tap(tester, _action('退出'));
    expect(_count(0), findsNothing);
    expect(runtime.multiSelect, isFalse);
    expect(runtime.selectedIds, isEmpty);
    expect(runtime.messages, hasLength(3));

    await tester.longPress(firstMessage);
    await tester.pumpAndSettle();
    await tester.ensureVisible(enter);
    await tester.pumpAndSettle();
    await _tap(tester, enter);
    await _tap(tester, _action('删除'));
    await _tap(tester, _action('确认删除'));
    expect(runtime.messages.map((message) => message.text), [_second, _third]);
    expect(runtime.multiSelect, isFalse);
    expect(find.text('已删除 1 条消息'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);
}
