import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_attachment_preview.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (name, asset) in const [
      ('Noto Serif SC', 'assets/fonts/NotoSerifSC-Variable.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final changed = Completer<void>();
      void onChanged() {
        if (!changed.isCompleted) changed.complete();
      }

      binding.systemFonts.addListener(onChanged);
      try {
        final font = FontLoader(name)..addFont(rootBundle.load(asset));
        await font.load();
        await changed.future.timeout(const Duration(seconds: 10));
      } finally {
        binding.systemFonts.removeListener(onChanged);
      }
    }
  });
  for (final tail in [false, true]) {
    testWidgets('分页附件从${tail ? '末段' : '首段'}全选后恢复完整草稿', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 600);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final dir = Directory.systemTemp.createTempSync('ox-document-selection-');
      addTearDown(() => dir.deleteSync(recursive: true));
      const draft = 'Reading notes';
      final text = 'Head 🌊\r\n${'river level 47\r\n' * 147}Tail 🌙\r\n';
      final file = File('${dir.path}/river.txt')..writeAsStringSync(text);
      final bytes = file.readAsBytesSync();
      final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
      final runtime = OxChatRuntimeController(
        persistence: disk,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);
      runtime.saveDraft(draft);
      final attachment = OxChatAttachment.local(
        id: 'river',
        name: 'river.txt',
        path: file.path,
        bytes: bytes.length,
        mime: 'text/plain',
      );
      runtime.addPendingAttachment(attachment);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: OxThemes.toMaterialTheme(OxThemes.paperInk),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showChatAttachmentPreview(
                  context,
                  attachment,
                  runtime: runtime,
                ),
                child: const Text('预览'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> press(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        expect(target.hitTestable(), findsOneWidget);
        await tester.tap(target);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      Future<void> waitFor(Finder item) async {
        await tester.runAsync(() async {
          final watch = Stopwatch()..start();
          while (item.evaluate().isEmpty &&
              watch.elapsed < const Duration(seconds: 5)) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump();
          }
        });
        await tester.pumpAndSettle();
        expect(item, findsOneWidget);
      }

      final commit = find.widgetWithText(OxButton, '用选区替换待发附件');
      final pageText = find.descendant(
        of: find.byType(OxTextPassage),
        matching: find.byWidgetPredicate(
          (w) => w is Text && (w.data ?? '').contains('river level'),
        ),
      );
      Future<void> open() async {
        await press(find.text('预览'));
        await waitFor(find.text('阅读全文'));
        await press(find.text('阅读全文'));
        await waitFor(pageText);
        if (tail) await press(find.byTooltip('下一段原文'));
        expect(tester.widget<OxButton>(commit).onPressed, isNull);
      }

      Future<void> selectAll() async {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: pageText, matching: find.byType(RichText)).first,
        );
        final positions = paragraph.getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 1),
        );
        final at = paragraph.localToGlobal(positions.first.toRect().center);
        await tester.longPressAt(at);
        await tester.pumpAndSettle();
        final label = MaterialLocalizations.of(tester.element(pageText))
            .selectAllButtonLabel;
        final all = find.text(label);
        if (all.hitTestable().evaluate().isEmpty) {
          await press(
            find.byTooltip(
              MaterialLocalizations.of(tester.element(pageText))
                  .moreButtonTooltip,
            ),
          );
        }
        expect(all.hitTestable(), findsOneWidget);
        await tester.tap(all);
        await tester.pumpAndSettle();
      }

      await open();
      final field = find.descendant(
        of: find.byType(OxExcerptReader),
        matching: find.byType(TextField),
      );
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(
              find.descendant(of: field, matching: find.byType(EditableText)),
            )
            .focusNode
            .hasFocus,
        isTrue,
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 168);
      await tester.pumpAndSettle();
      final viewport = find.descendant(
        of: find.byType(OxTextPassage),
        matching: find.byType(SingleChildScrollView),
      );
      expect(tester.getSize(viewport).height, greaterThan(24));
      expect(tester.getRect(commit).bottom, lessThanOrEqualTo(432));
      expect(
        tester
            .renderObject<RenderParagraph>(find.text('用选区替换待发附件'))
            .didExceedMaxLines,
        isFalse,
      );
      final searchEdit = tester.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      searchEdit.focusNode.unfocus();
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await selectAll();
      if (!tail) {
        String? copied;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData')
            copied = call.arguments['text'] as String?;
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        final copy = MaterialLocalizations.of(tester.element(pageText))
            .copyButtonLabel;
        await press(find.text(copy));
        expect(copied, text);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      if (find.byType(OxTextPassage).evaluate().isNotEmpty) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('预览').hitTestable(), findsOneWidget);
      expect(runtime.currentDraft, draft);
      expect(runtime.pendingAttachments.single.id, attachment.id);
      expect(file.readAsBytesSync(), bytes);

      await open();
      await selectAll();
      final region = tester
          .widgetList<SelectionContainer>(
            find.descendant(
              of: find.byType(OxTextPassage),
              matching: find.byType(SelectionContainer),
            ),
          )
          .firstWhere((w) => w.delegate != null)
          .delegate!;
      final actual = region.getSelectedContent()?.plainText;
      // 同一次系统全选必须保存完整原文，含原始换行和补充平面字符。
      expect(actual?.length, text.length);
      expect(actual, text);
      final range = region.getSelection()!;
      expect(range.startOffset, 0);
      expect(range.endOffset, text.length);
      expect(find.text('已选全文'), findsOneWidget);
      final control = tester.getRect(commit);
      expect(control.bottom, lessThanOrEqualTo(600));
      expect(control.height, greaterThanOrEqualTo(44));
      expect(tester.getSize(pageText).height, greaterThan(0));
      await press(commit);
      await tester.pumpAndSettle();
      expect(find.byType(OxExcerptReader), findsNothing);
      expect(runtime.currentDraft, '$draft\n\n$text');
      expect(runtime.pendingAttachments, isEmpty);
      expect(file.readAsBytesSync(), bytes);
      final reopened = OxChatRuntimeController(
        persistence: disk,
        seedInitialDemo: false,
      );
      addTearDown(reopened.dispose);
      expect(reopened.currentDraft, '$draft\n\n$text');
      expect(reopened.pendingAttachments, isEmpty);
      expect(utf8.encode(text), bytes);
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }
}
