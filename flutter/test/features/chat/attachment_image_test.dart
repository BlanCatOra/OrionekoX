import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_attachment_image.dart';
import 'package:orionekox/core/widgets/ox_expandable_image.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_attachment_preview.dart';
import 'package:orionekox/features/chat/widgets/ox_image_generation.dart';

class _Http extends HttpOverrides {}

const _red =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC';
const _blue =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgYPgPAAEDAQAIicLsAAAAAElFTkSuQmCC';

Future<void> _wait(WidgetTester tester, bool Function() ready) async {
  final until = DateTime.now().add(const Duration(seconds: 5));
  while (!ready() && DateTime.now().isBefore(until)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump(const Duration(milliseconds: 80));
  }
  expect(ready(), isTrue);
}

void main() {
  testWidgets('本机同名等长图片替换后，历史与附件预览均只接受已发原图', (tester) async {
    final dir = Directory.systemTemp.createTempSync('photo-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${dir.path}/messages.json');
    final file = File('${dir.path}/photo.png')
      ..writeAsBytesSync(base64Decode(_red));
    final digest = sha256.convert(file.readAsBytesSync()).toString();
    final app = OxAppProviders();
    addTearDown(app.dispose);
    final calls = <String>[];
    await tester.runAsync(
      () => HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          calls.add(await utf8.decoder.bind(request).join());
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          request.response.write(
            'data: {"choices":[{"delta":{"content":"红色"},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
          );
          await request.response.close();
        });
        app.upsertProvider(
          OxProviderConfig(
            id: 'local',
            name: '色彩',
            endpoint: 'http://127.0.0.1:${server.port}/v1',
            models: const ['palette'],
            selectedModel: 'palette',
            supportsVision: true,
          ),
        );
        final chat = OxChatRuntimeController(
          appProviders: app,
          persistence: disk,
          seedInitialDemo: false,
        );
        try {
          chat.addPendingAttachment(
            OxChatAttachment.local(
              id: 'sample',
              path: file.path,
              name: '样本.png',
              bytes: file.lengthSync(),
              sha256: digest,
              mime: 'image/png',
            ),
          );
          expect(await chat.sendMessageWithActiveConfig('这是什么颜色？'), isTrue);
          expect(calls.single, contains(_red));
          await disk.flush(throwOnError: true);
        } finally {
          chat.dispose();
          await server.close(force: true);
        }
      }, _Http()),
    );

    Future<void> check(Finder scope, bool changed) async {
      final images = find.descendant(of: scope, matching: find.byType(Image));
      final raw = find.descendant(of: scope, matching: find.byType(RawImage));
      final warning = find.descendant(of: scope, matching: find.text('原图已更改'));
      if (changed) {
        await _wait(tester, () => warning.evaluate().isNotEmpty);
        expect(raw, findsNothing);
      } else {
        await _wait(
          tester,
          () =>
              images.evaluate().length == 1 &&
              raw.evaluate().isNotEmpty &&
              tester.widget<RawImage>(raw.first).image != null,
        );
        final pixels = await tester.runAsync(
          () => tester
              .widget<RawImage>(raw.first)
              .image!
              .toByteData(format: ui.ImageByteFormat.rawRgba),
        );
        expect(pixels!.buffer.asUint8List().take(4), [255, 0, 0, 255]);
      }
    }

    for (final (contents, swap) in [
      (_red, false),
      (_blue, false),
      (_red, true),
      (_red, false),
    ]) {
      final changed = contents == _blue;
      file.writeAsBytesSync(base64Decode(contents));
      final chat = OxChatRuntimeController(
        appProviders: app,
        persistence: disk,
        seedInitialDemo: false,
      );
      final row = chat.messages.firstWhere((row) => row.attachments.isNotEmpty);
      final attachment = row.attachments.single;
      expect(attachment.sha256, digest);
      expect(attachment.id, 'sample');
      expect(attachment.bytes, file.lengthSync());
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: app.themeController,
            child: Scaffold(
              body: ChatWorkbenchPage(runtime: chat, providers: app),
            ),
          ),
        ),
      );
      final thumb = find.byType(OxExpandableImage);
      await check(thumb, changed);
      await tester.ensureVisible(thumb);
      await tester.pumpAndSettle();
      if (swap) file.writeAsBytesSync(base64Decode(_blue));
      await tester.tap(thumb);
      await tester.pumpAndSettle();
      await check(find.byType(InteractiveViewer), changed || swap);
      if (swap) file.writeAsBytesSync(base64Decode(_red));
      await tester.tap(find.bySemanticsLabel('关闭全屏预览'));
      await tester.pumpAndSettle();
      unawaited(
        showChatAttachmentPreview(
          tester.element(thumb),
          attachment,
          runtime: chat,
          messageId: row.id,
        ),
      );
      await tester.pump();
      final sheet = find.byType(OxExpandableImage).last;
      await _wait(
        tester,
        () =>
            sheet.evaluate().isNotEmpty &&
            tester.widget<OxExpandableImage>(sheet).width == 180,
      );
      await check(sheet, changed);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      chat.dispose();
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    }
    expect(calls, hasLength(1));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('宽幅原图按使用场景限制解码尺寸', (tester) async {
    final dir = Directory.systemTemp.createTempSync('panorama-');
    addTearDown(() => dir.deleteSync(recursive: true));
    // 6000 x 2, monochrome PNG.
    final data = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAF3AAAAACAQAAAAAvvLRkAAAAFElEQVR42mNgGAWjYBSMglEw/AAABd4AAbgRR8cAAAAASUVORK5CYII=',
    );
    final file = File('${dir.path}/strip.png')..writeAsBytesSync(data);
    final hash = sha256.convert(data).toString();
    for (final full in [false, true]) {
      final source = OxAttachmentImage(
        file.path,
        hash,
        data.length,
        full: full,
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Image(image: source),
        ),
      );
      final raw = find.byType(RawImage);
      await _wait(tester, () => tester.widget<RawImage>(raw).image != null);
      final pixels = tester.widget<RawImage>(raw).image!;
      expect((pixels.width, pixels.height), (full ? 4096 : 480, 1));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('生成图片已改变时可在原处重读恢复的原图', (tester) async {
    final dir = Directory.systemTemp.createTempSync('photo-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/photo.png')
      ..writeAsBytesSync(base64Decode(_blue));
    final reply = OxChatMessage(
      id: 'generated',
      text: '',
      isUser: false,
      imageGenerationRequest: const OxImageGenerationRequest(
        providerId: 'pictures',
        model: 'palette',
        prompt: '红色',
        size: OxImageGenerationSize.square,
      ),
      attachments: [
        OxChatAttachment.local(
          id: 'paint',
          path: file.path,
          name: '红色.png',
          bytes: file.lengthSync(),
          sha256: sha256.convert(base64Decode(_red)).toString(),
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OxImageGenerationCard(message: reply)),
      ),
    );
    await _wait(tester, () => find.text('原图已更改').evaluate().isNotEmpty);
    expect(find.byType(OxExpandableImage), findsNothing);
    file.writeAsBytesSync(base64Decode(_red));
    await tester.tap(find.text('重新读取'));
    await _wait(
      tester,
      () => find.byType(OxExpandableImage).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.text('原图已更改'), findsNothing);
  });
}
