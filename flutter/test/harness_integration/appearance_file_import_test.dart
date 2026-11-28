import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';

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
    final importButton = find.text('导入 JSON');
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
    expect(find.text('导入预设 JSON'), findsNothing);
    expect(
      OxThemeScope.of(tester.element(find.text('导入 JSON'))).colors.accent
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
