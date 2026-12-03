import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/attachments/ox_attachment_text.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_attachment_preview.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

bool _active() => true;
Future<OxAttachmentText> inspect(File f, {String sha = '', int bytes = -1}) =>
    OxAttachmentText.inspect(
      path: f.path,
      expectedSha: sha,
      expectedBytes: bytes,
      textCandidate: true,
      active: _active,
    );

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ox-text-reading-');
    file = File('${dir.path}/syslog');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('UTF-8 截断预览和完整解码保留换行、控制台色码及跨块字符', () async {
    final text = "${'a' * 8191}🌊\r\n\t${'记' * 27001}\u001b[1m末行\u001b[0m";
    final bytes = utf8.encode(text);
    await file.writeAsBytes(bytes);
    final preview = await inspect(
      file,
      bytes: bytes.length,
      sha: sha256.convert(bytes).toString(),
    );
    expect(preview.excerpt, 'a' * 8191);
    expect(await preview.read(_active), text);
    expect(await file.readAsBytes(), bytes);
  });

  test('空文件、二进制前缀或后半段无效字节以及丢失的本地文件', () async {
    await file.create();
    final empty = await inspect(file);
    expect(empty.excerpt, '');
    expect(await empty.read(_active), '');
    await file.writeAsBytes([0x01, 0xfe]);
    expect((await inspect(file)).excerpt, isNull);
    for (final suffix in [
      [0],
      [0xf0, 0x80],
      [0xef],
    ]) {
      await file.writeAsBytes([...List.filled(10000, 97), ...suffix]);
      final preview = await inspect(file);
      expect(preview.truncated, isTrue);
      await expectLater(
        preview.read(_active),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            '文件格式',
            contains('非 UTF-8'),
          ),
        ),
      );
    }
    await file.delete();
    await expectLater(
      inspect(file),
      throwsA(
        isA<FormatException>().having((e) => e.message, '路径', contains('找不到')),
      ),
    );
  });

  test('大小、已有摘要、预览后原件更换、读取中离开均能结束', () async {
    final original = utf8.encode('a' * 150000);
    await file.writeAsBytes(original);
    final hash = sha256.convert(original).toString();
    final changed = throwsA(
      isA<FormatException>().having((e) => e.message, '原件', contains('更改')),
    );
    await expectLater(inspect(file, bytes: 32), changed);
    await expectLater(inspect(file, sha: 'b' * 64), changed);
    final preview = await inspect(file, sha: hash);
    var calls = 0;
    await expectLater(
      preview.read(() => ++calls < 3),
      throwsA(
        isA<FormatException>().having((e) => e.message, '取消', contains('关闭')),
      ),
    );
    final before = await file.lastModified();
    original[original.length - 7] = 98;
    await file.writeAsBytes(original);
    await file.setLastModified(before);
    await expectLater(preview.read(_active), changed);
    final oversized = await file.open(mode: FileMode.write);
    await oversized.truncate(OxAttachmentText.limit + 1);
    await oversized.close();
    final huge = await inspect(file);
    await expectLater(
      huge.read(_active),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          '上限',
          contains('16 MiB'),
        ),
      ),
    );
  });

  test('摘取待发文件核对原件与会话，保留其他附件、文件及历史，冷启动恢复草稿', () {
    final disk = OxPersistenceService(filePath: '${dir.path}/draft.json');
    final runtime = OxChatRuntimeController(
      persistence: disk,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    final session = runtime.activeSession;
    const excerpt = '  第一行🌊\r\n第二行\t';
    file.writeAsStringSync(excerpt * 3100);
    OxChatAttachment ref(String id, String path) => OxChatAttachment.local(
      id: id,
      path: path,
      name: id,
      bytes: file.lengthSync(),
    );
    final old = ref('old', file.path);
    final updated = ref('current', file.path);
    final other = ref('other', '${dir.path}/other.txt');
    runtime.addPendingAttachments([old, other, updated], session: session);
    final row = OxChatMessage(
      id: 'sent',
      isUser: true,
      text: '上次的文件',
      attachments: [updated],
    );
    runtime.messages.add(row);
    runtime.saveDraft('已有正文');
    String? use(OxChatAttachment source, {String? message, String? draft}) =>
        runtime.useAttachmentPassage(
          session: session,
          source: source,
          text: excerpt,
          messageId: message,
          visibleDraft: draft,
        );
    expect(use(old), contains('更换'));
    expect(use(updated, message: 'another'), contains('移除'));
    expect(use(updated, draft: '字' * 8000), contains('上限'));
    runtime.createSession('另一会话');
    expect(use(updated), contains('会话'));
    runtime.switchSession(session.id);
    expect(runtime.currentDraft, '已有正文');
    expect(runtime.pendingAttachments, [updated, other]);
    expect(use(updated, message: 'sent', draft: '刚刚输入'), isNull);
    expect(runtime.pendingAttachments, [updated, other]);
    expect(use(updated), isNull);
    expect(use(updated), contains('移除'));
    expect(row.attachments.single, same(updated));
    final restored = OxChatRuntimeController(
      persistence: disk,
      seedInitialDemo: false,
    );
    addTearDown(restored.dispose);
    expect(restored.currentDraft, '刚刚输入\n\n$excerpt\n\n$excerpt');
    expect(restored.pendingAttachments.single.id, 'other');
    expect(
      restored.messages
          .singleWhere((m) => m.id == 'sent')
          .attachments
          .single
          .id,
      'current',
    );
    expect(file.readAsStringSync(), excerpt * 3100);
  });

  testWidgets('图片、音频和无法按文本阅读的附件使用各自的预览', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final runtime = OxChatRuntimeController(seedInitialDemo: false);
    addTearDown(runtime.dispose);
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aNTsAAAAASUVORK5CYII=',
    );
    for (final (kind, mime, name, content, detail) in [
      (OxAttachmentKind.image, 'image/png', 'map.png', png, 'image/png'),
      (OxAttachmentKind.audio, 'audio/wav', 'day.wav', [0, 255], '00:34'),
      (
        OxAttachmentKind.file,
        'text/plain',
        'day.log',
        [0, 255],
        '此附件无法按 UTF-8 文本预览。',
      ),
      (OxAttachmentKind.file, 'text/plain', 'empty.log', <int>[], '空文件'),
    ]) {
      file.writeAsBytesSync(content);
      final att = OxChatAttachment(
        id: 'a',
        name: name,
        path: file.path,
        bytes: content.length,
        mime: mime,
        kind: kind,
        sizeLabel: '',
        durationLabel: kind == OxAttachmentKind.audio ? '00:34' : null,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showChatAttachmentPreview(context, att, runtime: runtime),
                child: const Text('查看'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('查看'));
      await tester.runAsync(() async {
        final deadline = Stopwatch()..start();
        while (find.textContaining(detail).evaluate().isEmpty &&
            deadline.elapsed < const Duration(seconds: 3)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(find.textContaining(detail), findsOneWidget);
      expect(
        find.byType(OxExpandableImage),
        kind == OxAttachmentKind.image ? findsOneWidget : findsNothing,
      );
      expect(find.text('阅读全文'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('从聊天和会话附件打开长日志，定位 8 KiB 之后的匹配，返回草稿和原附件', (tester) async {
    final text = "${'风🌊向东\r\n' * 1800}港口停航一\r\n${'余波🌊' * 2100}港口停航二";
    file.writeAsStringSync(text);
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    disk.saveSync({'onboardingCompleted': true});
    final router = OxRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(OxApp(persistence: disk, router: router));
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final owner = runtime.activeSessionId;
    final att = OxChatAttachment.local(
      id: 'log',
      name: 'syslog',
      path: file.path,
      bytes: file.lengthSync(),
      mime: 'application/octet-stream',
    );
    runtime.messages.add(
      OxChatMessage(
        id: 'logged',
        isUser: true,
        text: '当班日志',
        attachments: [att],
      ),
    );
    runtime.addPendingAttachment(att);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '未发送的草稿');
    await tester.pumpAndSettle();

    Future<void> waitFor(Finder target) async {
      await tester.runAsync(() async {
        final elapsed = Stopwatch()..start();
        while (target.evaluate().isEmpty &&
            elapsed.elapsed < const Duration(seconds: 5)) {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(target, findsWidgets);
    }

    Future<void> press(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    for (final list in [false, true]) {
      if (list) {
        await press(find.bySemanticsLabel('更多操作'));
        await press(find.text('已发送的附件'));
        await press(find.text('syslog').last);
      } else {
        await press(find.bySemanticsLabel('预览已发送附件 syslog'));
      }
      await waitFor(find.text('阅读全文'));
      expect(find.text('前 8 KiB 摘录'), findsOneWidget);
      await press(find.text('阅读全文'));
      await waitFor(find.byType(OxExcerptReader));
      final field = find.descendant(
        of: find.byType(OxExcerptReader),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, '港口停航');
      await tester.pump(const Duration(milliseconds: 200));
      await waitFor(find.text('1 / 2'));
      await press(find.byTooltip('下一处匹配'));
      expect(find.textContaining('港口停航二', findRichText: true), findsWidgets);
      await back();
      if (find.byType(OxExcerptReader).evaluate().isNotEmpty) await back();
      expect(find.text('附件预览 · syslog'), findsOneWidget);
      await back();
      if (list) {
        expect(router.activeSubEntry?.subRoute, OxSubRouteId.chatAttachments);
        await back();
      }
    }
    await press(find.bySemanticsLabel('预览已发送附件 syslog'));
    await waitFor(find.text('阅读全文'));
    file.writeAsStringSync('已替换的记录。');
    await press(find.text('阅读全文'));
    await waitFor(find.text('本机文件已更改，请重新选择附件。'));
    expect(find.byType(OxExcerptReader), findsNothing);
    await back();
    await back();
    file.writeAsStringSync(text);
    await press(find.bySemanticsLabel('预览已发送附件 syslog'));
    await waitFor(find.text('阅读全文'));
    await press(find.text('阅读全文'));
    await waitFor(find.byType(OxExcerptReader));
    runtime.createSession('另一会话');
    runtime.switchSession(owner);
    await tester.pumpAndSettle();
    expect(find.text('已离开原会话。'), findsWidgets);
    expect(find.byType(OxExcerptReader), findsNothing);
    await back();
    await back();
    expect(runtime.activeSessionId, owner);
    expect(runtime.currentDraft, '未发送的草稿');
    expect(runtime.pendingAttachments.single.id, 'log');
    var expectedDraft = '未发送的草稿';
    for (final pending in [false, true]) {
      if (!pending) {
        await press(find.bySemanticsLabel('更多操作'));
        await press(find.text('已发送的附件'));
        await press(find.text('syslog').last);
      } else {
        await press(find.bySemanticsLabel(RegExp('预览附件 syslog')));
      }
      await waitFor(find.text('阅读全文'));
      await press(find.text('阅读全文'));
      await waitFor(find.byType(OxExcerptReader));
      final area = find.descendant(
        of: find.byType(OxExcerptReader),
        matching: find.byType(SelectionArea),
      );
      final body = find.descendant(of: area, matching: find.byType(Text));
      final selection = tester.state<SelectableRegionState>(
        find.descendant(of: area, matching: find.byType(SelectableRegion)),
      );
      selection.selectAll(SelectionChangedCause.keyboard);
      await tester.pump();
      await press(find.text(pending ? '用选区替换待发附件' : '将选区加入草稿'));
      expect(find.textContaining('8000 字符上限'), findsOneWidget);
      expect(runtime.currentDraft, expectedDraft);
      expect(runtime.pendingAttachments.single.id, 'log');
      selection.clearSelection();
      await tester.pump();
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: body, matching: find.byType(RichText)).first,
      );
      final letter = paragraph
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 1),
          )
          .first;
      await tester.longPressAt(paragraph.localToGlobal(letter.toRect().center));
      await tester.pumpAndSettle();
      final selected = tester
          .widgetList<SelectionContainer>(
            find.descendant(
              of: area,
              matching: find.byType(SelectionContainer),
            ),
          )
          .firstWhere((w) => w.delegate != null)
          .delegate!
          .getSelectedContent();
      final original = selected!.plainText;
      expect(original, isNotEmpty);
      expect(original.length, lessThan(OxTextPassage.pageLength));
      expect(text.startsWith(original), isTrue);
      expect(find.text('已选片段'), findsOneWidget);
      await press(find.text(pending ? '用选区替换待发附件' : '将选区加入草稿'));
      await tester.pumpAndSettle();
      expect(find.byType(OxExcerptReader), findsNothing);
      expect(find.text('附件预览 · syslog'), findsNothing);
      if (!pending) await back();
      expectedDraft += '\n\n$original';
      expect(runtime.currentDraft, expectedDraft);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        expectedDraft,
      );
      expect(runtime.pendingAttachments.length, pending ? 0 : 1);
    }
    expect(
      runtime.messages
          .singleWhere((m) => m.id == 'logged')
          .attachments
          .single
          .id,
      'log',
    );
    expect(file.readAsStringSync(), text);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
