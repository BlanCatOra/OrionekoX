import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/settings/ox_legacy_theme_archive.dart';
import 'package:orionekox/core/services/settings/ox_skin_fonts.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/widgets/typography_motion_panel.dart';

const _snapshot = <String, Object?>{
  'name': 'River notes',
  'mode': 'custom',
  'backgroundMode': 'gradient',
  'backgroundArgb': -15456969,
  'background2Argb': -14202580,
  'backgroundAlpha': 255,
  'backgroundDim': 0,
  'backgroundBlur': 1,
  'gradientIndex': 1,
  'inBubbleArgb': -13946842,
  'outBubbleArgb': -11772849,
  'bubbleAlpha': 180,
  'cornerRadius': 15,
  'bubbleStyle': 'frosted',
  'borderArgb': 0,
  'borderWidth': 2,
  'textArgb': 0,
  'fontScale': 1.1,
  'lineHeight': 1.28,
  'fontPath': '/old-device/fonts/chat.ttf',
  'codeFontPath': '/old-device/fonts/code.ttf',
  'backgroundImage': '/old-device/photos/photo.jpg',
  'extraPalette': {'name': 'notes'},
};

Uint8List _zip(Map<String, Object?> theme, Map<String, Uint8List> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.addFile(ArchiveFile.bytes(entry.key, entry.value));
  }
  archive.addFile(
    ArchiveFile.bytes('theme.json', utf8.encode(jsonEncode(theme))),
  );
  return ZipEncoder().encodeBytes(archive);
}

class _Picker extends OxFilePickerService {
  final requests = <Completer<OxFilePickResult>>[];

  @override
  Future<OxFilePickResult> pickFiles({bool allowMultiple = true}) {
    expect(allowMultiple, isFalse);
    final result = Completer<OxFilePickResult>();
    requests.add(result);
    return result.future;
  }
}

void main() {
  late Directory dir;
  late _Picker picker;
  late OxThemeSkinService service;
  late OxThemeController controller;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ox-theme-import-');
    picker = _Picker();
    service = OxThemeSkinService.withRoot(dir);
    controller = OxThemeController(OxThemeVariant.paperInk);
    service.restore(controller: controller);
  });
  tearDown(() {
    controller.dispose();
    service.dispose();
    dir.deleteSync(recursive: true);
  });

  OxFilePickResult selected(File file) => OxFilePickResult(
    outcome: OxPickOutcome.selected,
    files: [OxPickedFile(path: file.path, name: 'theme.json', sizeBytes: 0)],
  );

  Future<void> mount(
    WidgetTester tester, {
    Size viewport = const Size(420, 1100),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = viewport;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: AppearanceCenterPage(
            themeController: controller,
            skinService: service,
            filePicker: picker,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final importButton = find.text('导入主题');
    await tester.ensureVisible(importButton);
    await tester.pumpAndSettle();
    await tester.tap(importButton);
    await tester.pumpAndSettle();
  }

  testWidgets('选取 JSON 只更新预览，确认后写盘', (tester) async {
    const variant = OxThemeVariant.paperInk;
    final saved = service.saveCommitted(
      variant: variant,
      config: OxAppearanceConfig.forVariant(variant),
      controller: controller,
    );
    expect(saved.ok, isTrue);
    await mount(tester, viewport: const Size(360, 760));
    final file = File('${dir.path}/theme.json')
      ..writeAsStringSync('{"accent":"#427869","background":"#19232D"}');
    final button = tester.widget<OxButton>(
      find.widgetWithText(OxButton, '选择文件'),
    );
    final chooseFile = button.onPressed! as Future<void> Function();
    await tester.runAsync(() async {
      final completion = chooseFile();
      picker.requests.single.complete(selected(file));
      await completion;
    });
    await tester.pumpAndSettle();
    expect(find.text('导入外观方案'), findsNothing);
    expect(
      OxThemeScope.of(tester.element(find.text('导入主题'))).colors.accent
          .toARGB32(),
      0xFF427869,
    );
    final comparison = find.byType(OxImageCompare);
    expect(comparison.hitTestable(), findsOneWidget);
    final compare = tester.widget<OxImageCompare>(comparison);
    final before = find.byWidget(compare.before);
    final after = find.byWidget(compare.after);
    expect(tester.getRect(before), tester.getRect(after));
    Finder body(Finder layer) =>
        find.descendant(of: layer, matching: find.text('把灵感写下来'));
    final savedTheme = OxThemeScope.of(tester.element(body(before)));
    final draftTheme = OxThemeScope.of(tester.element(body(after)));
    expect(savedTheme.brightness, Brightness.light);
    expect(
      savedTheme.colors.accent.toARGB32(),
      saved.snapshot!.config.accentHex,
    );
    expect(draftTheme.brightness, Brightness.dark);
    expect(draftTheme.colors.accent.toARGB32(), 0xFF427869);

    await tester.drag(comparison, const Offset(56, 0));
    await tester.pumpAndSettle();
    final slider = find.bySemanticsLabel('已保存主题与草稿对比');
    expect(tester.getSemantics(slider).value, isNot('已保存 50%，草稿 50%'));
    expect(service.savedSnapshot, same(saved.snapshot));
    await tester.tap(find.text('保存方案'));
    await tester.pumpAndSettle();
    expect(service.savedSnapshot!.config.accentHex, 0xFF427869);
    expect(comparison, findsNothing);
  });

  testWidgets('取消文件选择可继续粘贴，关闭面板后忽略迟到的选择', (tester) async {
    await mount(tester);
    await tester.enterText(find.byType(TextField).last, '{"accent":"#abcdef"}');
    await tester.tap(find.text('选择文件'));
    await tester.pump();
    picker.requests.first.complete(
      const OxFilePickResult(outcome: OxPickOutcome.cancelled),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      '{"accent":"#abcdef"}',
    );
    await tester.tap(find.text('选择文件'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    picker.requests.last.complete(
      const OxFilePickResult(
        outcome: OxPickOutcome.permissionDenied,
        message: '读取失败',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('读取失败'), findsNothing);
    expect(find.text('已保存'), findsOneWidget);
    expect(service.savedSnapshot, isNull);
  });

  testWidgets('旧版主题包在预览和取消阶段不写资源，微调后确认恢复原件', (tester) async {
    final photo = File('test/fixtures/avatars/orientation-6.jpg')
        .readAsBytesSync();
    final chat = File('assets/fonts/IBMPlexSans-Regular.ttf').readAsBytesSync();
    final code = File('assets/fonts/IBMPlexSans-Bold.ttf').readAsBytesSync();
    final file = File('${dir.path}/appearance.oxtheme')
      ..writeAsBytesSync(
        _zip(
          {
            ..._snapshot,
            'assets': {
              'background': 'background.img',
              'font': 'chat-font.ttf',
              'codeFont': 'code-font.ttf',
            },
          },
          {
            'background.img': photo,
            'chat-font.ttf': chat,
            'code-font.ttf': code,
          },
        ),
      );
    final previous = service
        .saveCommitted(
          variant: OxThemeVariant.paperInk,
          config: OxAppearanceConfig.forVariant(OxThemeVariant.paperInk),
        )
        .snapshot!;
    final wallpapers = Directory('${service.statePath}.wallpapers');
    final fonts = Directory('${service.statePath}.theme-fonts');

    Future<void> preview() async {
      final button = tester.widget<OxButton>(
        find.widgetWithText(OxButton, '选择文件'),
      );
      await tester.runAsync(() async {
        final pending = (button.onPressed! as Future<void> Function())();
        picker.requests.last.complete(selected(file));
        await pending;
      });
      await tester.pumpAndSettle();
      final toolbar = tester.element(find.text('导入主题'));
      final tokens = OxThemeScope.of(toolbar);
      expect(tokens.typography.body.fontFamily, startsWith('OxThemeFont-'));
      expect(tokens.typography.mono.fontFamily, startsWith('OxThemeFont-'));
      expect(
        tokens.typography.body.fontFamily,
        isNot(tokens.typography.mono.fontFamily),
      );
      expect(tokens.colors.inkPrimary.a, 1);
      expect(service.savedSnapshot, same(previous));
      expect(wallpapers.existsSync(), isFalse);
      expect(fonts.existsSync(), isFalse);
      expect(find.byType(OxImageCompare), findsOneWidget);
    }

    await mount(tester);
    await preview();
    await tester.tap(find.widgetWithText(OxButton, '取消'));
    await tester.pumpAndSettle();
    expect(find.byType(OxImageCompare), findsNothing);
    expect(service.savedSnapshot, same(previous));
    expect(fonts.existsSync(), isFalse);
    expect(wallpapers.existsSync(), isFalse);

    final importButton = find.text('导入主题');
    await tester.ensureVisible(importButton);
    await tester.tap(importButton);
    await tester.pumpAndSettle();
    await preview();
    await tester.scrollUntilVisible(
      find.byType(TypographyMotionPanel),
      360,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final typography = tester.widget<TypographyMotionPanel>(
      find.byType(TypographyMotionPanel),
    );
    typography.onChanged(typography.config.copyWith(lineHeight: 1.48));
    await tester.pumpAndSettle();
    final save = tester.widget<OxButton>(find.widgetWithText(OxButton, '保存方案'));
    await tester.runAsync(() async {
      final confirmed = Completer<void>();
      void observe() {
        if (!identical(service.savedSnapshot, previous) &&
            !confirmed.isCompleted) {
          confirmed.complete();
        }
      }

      service.addListener(observe);
      try {
        save.onPressed!();
        await confirmed.future.timeout(const Duration(seconds: 5));
      } finally {
        service.removeListener(observe);
      }
    });
    await tester.pumpAndSettle();

    final updated = service.savedSnapshot!;
    expect(updated.config.lineHeight, 1.48);
    expect(updated.document.extensions['extraPalette'], {'name': 'notes'});
    expect(
      updated.document.toJson().toString(),
      isNot(contains('/old-device')),
    );
    expect(File(updated.config.customWallpaperPath!).readAsBytesSync(), photo);
    expect(File(updated.config.customFontPath!).readAsBytesSync(), chat);
    expect(File(updated.config.customCodeFontPath!).readAsBytesSync(), code);
    expect(find.byType(OxImageCompare), findsNothing);
    final reopened = OxThemeSkinService.withRoot(dir)..restore();
    addTearDown(reopened.dispose);
    expect(
      reopened.savedSnapshot!.config.customFontPath,
      updated.config.customFontPath,
    );
    expect(
      reopened.savedSnapshot!.config.customCodeFontPath,
      updated.config.customCodeFontPath,
    );
    expect(
      reopened.savedSnapshot!.config.customWallpaperPath,
      updated.config.customWallpaperPath,
    );
  });

  test('包内资源按声明和原版单文件限额校验，未声明的关联不猜测', () async {
    final duplicate = Uint8List.fromList([1]);
    final files = {'background.img': duplicate, 'background.jpg': duplicate};
    final selected = oxReadLegacyThemeArchive(
      _zip({
        ..._snapshot,
        'assets': {'background': 'background.jpg'},
      }, files),
    );
    expect(selected.wallpaper, [1]);
    expect(
      () => oxReadLegacyThemeArchive(_zip(_snapshot, files)),
      throwsA(isA<OxSkinImportException>()),
    );
    for (final reference in [
      '../background.jpg',
      'background.png',
      'chat-font.ttf',
    ]) {
      expect(
        () => oxReadLegacyThemeArchive(
          _zip({
            ..._snapshot,
            'assets': {'background': reference},
          }, files),
        ),
        throwsA(isA<OxSkinImportException>()),
      );
    }
    expect(
      () => oxReadLegacyThemeArchive(
        _zip(
          {
            ..._snapshot,
            'assets': {'font': 'chat-font.ttf'},
          },
          {'chat-font.ttf': Uint8List(8 * 1024 * 1024 + 1)},
        ),
      ),
      throwsA(isA<OxSkinImportException>()),
    );
    final invalidFont = oxReadLegacyThemeArchive(
      _zip(
        {
          ..._snapshot,
          'assets': {'font': 'chat-font.ttf'},
        },
        {'chat-font.ttf': duplicate},
      ),
    );
    await expectLater(
      service.importForPreview(invalidFont.json, package: invalidFont),
      throwsA(isA<OxSkinImportException>()),
    );
  });

  test('旧版气泡和渐变进入渲染，字体与壁纸在状态保存失败时一并回收', () async {
    final package = oxReadLegacyThemeArchive(
      _zip({..._snapshot, 'assets': {}}, {}),
    );
    final preview = await service.importForPreview(
      package.json,
      package: package,
    );
    expect(
      preview.previewTokens.resolvedCanvasGradient.begin,
      Alignment.centerLeft,
    );
    expect(
      preview.previewTokens.resolvedCanvasGradient.end,
      Alignment.centerRight,
    );
    for (final outgoing in [false, true]) {
      final fill = OxSkinProjection.chatBubble(
        config: preview.config,
        document: preview.document,
        tokens: preview.previewTokens,
        outgoing: outgoing,
      )!;
      expect(fill.color!.a, closeTo(180 / 255, 0.004));
      expect(fill.borderRadius, BorderRadius.circular(15));
      expect((fill.border as Border).top.width, 2.0);
      final color = outgoing
          ? preview.config.bubbleOutHex
          : preview.config.bubbleInHex;
      expect(fill.color!.toARGB32() & 0xffffff, color! & 0xffffff);
    }
    final photo = File('test/fixtures/avatars/orientation-6.jpg')
        .readAsBytesSync();
    final rawFont = File('assets/fonts/IBMPlexSans-Regular.ttf')
        .readAsBytesSync();
    final packaged = oxReadLegacyThemeArchive(
      _zip(_snapshot, {'background.jpg': photo, 'chat-font.ttf': rawFont}),
    );
    final draft = await service.importForPreview(
      packaged.json,
      package: packaged,
    );
    final memory = OxMemorySkinStore()..failWrites = true;
    final receiver = OxThemeSkinService(
      store: memory,
      statePath: service.statePath,
    );
    addTearDown(receiver.dispose);
    await receiver.publishDraftAssets(
      draft.config,
      fonts: draft.fonts,
      wallpaper: draft.wallpaper,
      current: () => true,
      publish: (config) {
        expect(
          OxSkinFont.familyAtPath(config.customFontPath),
          draft.fonts!.chat!.family,
        );
        expect(File(config.customWallpaperPath!).readAsBytesSync(), photo);
        return receiver
            .saveCommitted(
              variant: draft.baseVariant,
              config: config,
              document: draft.document,
            )
            .ok;
      },
    );
    expect(receiver.savedSnapshot, isNull);
    for (final root in ['wallpapers', 'theme-fonts']) {
      expect(
        Directory('${service.statePath}.$root').listSync(recursive: true),
        isEmpty,
      );
    }
  });

  test('旧版主题的深色顶栏、消息和浅色控件各自保留文字对比度', () async {
    const requestedInk = Color(0xFFF8F2DF);
    final package = oxReadLegacyThemeArchive(
      _zip({
        ..._snapshot,
        'backgroundMode': 'solid',
        'backgroundArgb': 0xFF204648,
        'surfaceHex': 0xFFFFFDF9,
        'textArgb': requestedInk.toARGB32(),
        'inBubbleArgb': 0xFF326780,
        'outBubbleArgb': 0xFF17624E,
        'bubbleAlpha': 255,
      }, {}),
    );
    final draft = await service.importForPreview(package.json, package: package);
    final tokens = draft.previewTokens;
    expect(draft.config.inkHex, requestedInk.toARGB32());
    expect(tokens.colors.contentOnCanvas, requestedInk);
    expect(
      OxContrastAudit.contrastRatio(tokens.colors.contentOnCanvas, tokens.colors.canvas),
      greaterThanOrEqualTo(4.5),
    );
    for (final surface in [tokens.colors.surfaceElevated, tokens.colors.glassFallback]) {
      expect(
        OxContrastAudit.contrastRatio(tokens.colors.inkPrimary, surface),
        greaterThanOrEqualTo(4.5),
      );
    }
    for (final outgoing in [false, true]) {
      final fill = OxSkinProjection.chatBubble(
        config: draft.config,
        document: draft.document,
        tokens: tokens,
        outgoing: outgoing,
      )!.color;
      expect(
        OxSkinProjection.legacyBubbleInk(
          config: draft.config,
          document: draft.document,
          tokens: tokens,
          fill: fill,
        ),
        requestedInk,
      );
    }
  });

  test('校验文件内容、实际大小及编码', () async {
    final file = File('${dir.path}/theme.json')
      ..writeAsBytesSync([0xef, 0xbb, 0xbf, 0x7b, 0x7d]);
    Future<String?> read() {
      final value = service.pickImportJson(picker);
      picker.requests.last.complete(selected(file));
      return value;
    }

    expect(await read(), '{}');
    file.writeAsBytesSync([0xff]);
    await expectLater(read(), throwsA(isA<OxSkinImportException>()));
    final handle = file.openSync(mode: FileMode.write);
    handle.truncateSync(OxFilePickerService.maxAttachmentBytes + 1);
    handle.closeSync();
    await expectLater(read(), throwsA(isA<OxSkinImportException>()));
    file.deleteSync();
    await expectLater(read(), throwsA(isA<OxSkinImportException>()));
  });
}
