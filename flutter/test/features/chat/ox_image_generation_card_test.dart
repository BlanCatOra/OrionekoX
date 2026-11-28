import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_image_generation.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAD0lEQVR4nGPQSDnzv0MQAAo5AvFF9HtcAAAAAElFTkSuQmCC',
);
const _request = OxImageGenerationRequest(
  providerId: 'pictures',
  prompt: '海滨灯塔',
  model: 'test-image-model',
  size: OxImageGenerationSize.landscape,
);

OxChatMessage _message({String deliveryState = 'streaming', String? path}) =>
    OxChatMessage(
      id: 'image-reply',
      isUser: false,
      text: '',
      imageGenerationRequest: _request,
      deliveryState: deliveryState,
      attachments: [if (path != null) _attachment(path)],
    );

OxChatAttachment _attachment(String path) => OxChatAttachment.local(
  id: 'image-attachment',
  name: '生成图片.png',
  path: path,
  bytes: _png.length,
  mime: 'image/png',
);

Widget _host(
  Widget child, {
  OxMotionConfig motion = const OxMotionConfig(),
  double textScale = 1,
}) => MaterialApp(
  builder: (context, content) => OxMotionScope(
    config: motion,
    child: MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: content!,
    ),
  ),
  home: Scaffold(
    body: Align(alignment: Alignment.topLeft, child: child),
  ),
);

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var attempts = 0; attempts < 100; attempts++) {
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  expect(finder, findsOneWidget);
}

final class _DelayedImage extends IOOverrides {
  _DelayedImage(this.path);

  final String path;
  final bytes = Completer<Uint8List>();

  @override
  File createFile(String path) => path == this.path
      ? _ImageFile(path, bytes.future)
      : super.createFile(path);
}

class _ImageFile extends Fake implements File {
  _ImageFile(this.path, this.bytes);

  @override
  final String path;
  final Future<Uint8List> bytes;

  @override
  Future<bool> exists() async => true;

  @override
  Future<int> length() async => _png.length;

  @override
  Future<Uint8List> readAsBytes() => bytes;
}

void main() {
  testWidgets('首帧解码后在原画幅揭开图片，完整呈现后可以全屏查看', (tester) async {
    final source = _DelayedImage('test-generated-image.png');
    final message = _message();
    final frame = find.byType(AspectRatio);
    final statusBar = find.descendant(
      of: find.byType(OxImageGenerationCard),
      matching: find.byType(AnimatedSize),
    );
    final expand = find.bySemanticsLabel('展开查看图片：生成图片.png');
    Future<void> mount() => tester.pumpWidget(
      _host(OxImageGenerationCard(message: message, onCancel: () {})),
    );

    await IOOverrides.runWithIOOverrides(() async {
      await mount();
      final bounds = tester.getRect(frame);
      final loadingHeight = tester.getSize(statusBar).height;
      expect(find.text('正在生成图片'), findsOneWidget);
      expect(find.text('停止'), findsOneWidget);

      message
        ..deliveryState = 'sent'
        ..attachments.add(_attachment(source.path));
      await mount();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(Image), findsOneWidget);
      expect(find.byType(OxExpandableImage), findsNothing);
      expect(find.text('正在读取图片'), findsOneWidget);
      expect(find.text('停止'), findsNothing);
      expect(tester.getRect(frame), bounds);
      expect(tester.getSize(statusBar).height, loadingHeight);
      await tester.tapAt(bounds.center);
      await tester.pump();
      expect(find.byType(InteractiveViewer), findsNothing);

      source.bytes.complete(_png);
      await _pumpUntil(tester, find.byType(OxExpandableImage));
      expect(tester.getRect(frame), bounds);
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
      expect(find.byType(OxImageReveal), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is ShaderMask && w.blendMode == BlendMode.dstIn), findsOneWidget);
      expect(expand, findsNothing);
      await tester.tapAt(bounds.center);
      await tester.pump();
      expect(find.byType(InteractiveViewer), findsNothing);

      await tester.pump(const Duration(milliseconds: 70));
      expect(tester.getRect(frame), bounds);
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
      expect(expand, findsNothing);

      await tester.pump(OxMotionSpec.enterDuration);
      expect(find.text('正在读取图片'), findsNothing);
      expect(find.byIcon(Icons.image_outlined), findsNothing);
      expect(expand, findsOneWidget);
      expect(tester.getRect(frame), bounds);
      expect(tester.getSize(statusBar).height, loadingHeight);
      await tester.pump(const Duration(milliseconds: 56));
      expect(
        tester.getSize(statusBar).height,
        inExclusiveRange(0, loadingHeight),
      );

      await tester.tapAt(bounds.center);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('关闭全屏预览').last);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(tester.getRect(frame), bounds);
    }, source);
  });

  testWidgets('图片解码失败可重新读取与重新生成，重新进入会话时检查本地文件', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox_image_card_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/image.png')
      ..writeAsStringSync('invalid PNG');
    final message = _message(deliveryState: 'sent', path: file.path);
    var regenerationCount = 0;
    Future<void> mount() => tester.pumpWidget(
      _host(
        SizedBox(
          width: 185,
          child: OxImageGenerationCard(
            message: message,
            onRetry: () => fail('本地读取失败应保留已经归档的回复'),
            onRegenerate: () => regenerationCount++,
          ),
        ),
        motion: const OxMotionConfig(enabled: false),
        textScale: 2.3,
      ),
    );

    await mount();
    final frame = find.byType(AspectRatio);
    final bounds = tester.getRect(frame);
    await _pumpUntil(tester, find.text('无法打开图片'));
    expect(find.byType(OxExpandableImage), findsNothing);
    expect(find.text('重试'), findsNothing);
    await tester.tap(find.text('重新生成'));
    expect(regenerationCount, 1);
    expect(tester.getRect(frame), bounds);

    file.writeAsBytesSync(_png);
    await tester.tap(find.text('重新读取'));
    await _pumpUntil(tester, find.byType(OxExpandableImage));
    expect(tester.getRect(frame), bounds);

    await tester.pumpWidget(const SizedBox.shrink());
    file.deleteSync();
    await mount();
    await _pumpUntil(tester, find.text('找不到图片文件'));
    expect(find.byType(OxExpandableImage), findsNothing);
    expect(find.text('重新读取'), findsOneWidget);
    expect(find.text('重新生成'), findsOneWidget);
    expect(tester.getRect(frame), bounds);
  });

  testWidgets('窄卡片在大字号下保留横图比例和停止重试热区', (tester) async {
    final message = _message();
    var cancels = 0;
    var retries = 0;
    Future<void> mount() => tester.pumpWidget(
      _host(
        SizedBox(
          width: 170,
          child: OxImageGenerationCard(
            message: message,
            onCancel: () => cancels++,
            onRetry: () => retries++,
          ),
        ),
        motion: const OxMotionConfig(reduceMotion: true),
        textScale: 2.3,
      ),
    );

    await mount();
    final frame = find.byType(AspectRatio);
    final bounds = tester.getRect(frame);
    expect(bounds.width / bounds.height, closeTo(1.5, 0.001));
    final button = find.byType(OxButton);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    expect(tester.getTopLeft(button).dy, greaterThanOrEqualTo(bounds.bottom));
    await tester.tap(find.text('停止'));
    expect(cancels, 1);
    for (final (state, label) in [
      ('interrupted', '已停止生成'),
      ('failed', '图片生成失败'),
      ('streaming', '正在生成图片'),
    ]) {
      message.deliveryState = state;
      await mount();
      expect(tester.getRect(frame), bounds);
      expect(find.text(label), findsOneWidget);
      if (state != 'streaming') await tester.tap(find.text('重试'));
    }
    expect(retries, 2);
    expect(tester.takeException(), isNull);
    expect(find.byType(ShaderMask), findsNothing);
  });

  testWidgets('进入视口才启动流光，滚入缓存区或切离页面后停止', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final beforeCard = ValueNotifier(300.0);
    addTearDown(beforeCard.dispose);
    final message = _message();
    final shimmer = find.byType(ShaderMask, skipOffstage: false);
    final cachedCard = find.byType(OxImageGenerationCard, skipOffstage: false);
    Future<void> mount({bool chatVisible = true}) => tester.pumpWidget(
      _host(
        SizedBox(
          width: 200,
          height: 240,
          child: ListView(
            scrollCacheExtent: const ScrollCacheExtent.pixels(600),
            controller: controller,
            children: [
              ValueListenableBuilder(
                valueListenable: beforeCard,
                builder: (context, height, _) => SizedBox(height: height),
              ),
              OxImageGenerationCard(
                message: message,
                motionVisible: chatVisible,
              ),
              const SizedBox(height: 300),
            ],
          ),
        ),
      ),
    );

    await mount();
    await tester.pumpAndSettle();
    expect(cachedCard, findsOneWidget);
    expect(shimmer, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);

    controller.jumpTo(220);
    await tester.pump();
    await tester.pump();
    expect(shimmer, findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isTrue);

    await mount(chatVisible: false);
    await tester.pumpAndSettle();
    expect(shimmer, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await mount();
    await tester.pump();
    expect(shimmer, findsOneWidget);
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    expect(cachedCard, findsOneWidget);
    expect(shimmer, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);

    beforeCard.value = 20;
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(controller.offset, 0);
    expect(shimmer, findsOneWidget);

    final dispatcher = tester.platformDispatcher;
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    await tester.pumpAndSettle();
    expect(shimmer, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('切到后台停止描边和扫光，回到前台恢复同一占位', (tester) async {
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    addTearDown(() {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    await tester.pumpWidget(_host(OxImageGenerationCard(message: _message())));
    final bounds = tester.getRect(find.byType(AspectRatio));
    final skeleton = find.byType(OxSkeletonShimmer);
    final pattern = find.byType(OxDotGrid);
    final shimmer = find.byType(ShaderMask);
    final beam = tester.widget<OxSkeletonShimmer>(skeleton).outline;
    expect(beam?.width, greaterThan(0));
    expect(shimmer, findsOneWidget);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(pattern, findsOneWidget);
    expect(shimmer, findsNothing);
    expect(binding.transientCallbackCount, 0);
    expect(tester.getRect(find.byType(AspectRatio)), bounds);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(shimmer, findsOneWidget);
    expect(binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('只有明确提供提示词的生成面板才预填原描述', (tester) async {
    Future<void> mount({String? initialPrompt}) => tester.pumpWidget(
      _host(
        OxImageGenerationComposer(
          key: ValueKey(initialPrompt),
          providers: [
            OxProviderConfig(
              id: _request.providerId,
              name: '图片服务',
              endpoint: 'https://example.test/v1',
              models: const ['test-image-model'],
              selectedModel: _request.model,
            ),
          ],
          initialRequest: _request,
          initialPrompt: initialPrompt,
          onGenerate: (_) async => null,
        ),
      ),
    );
    TextEditingController field(String label) => tester
        .widget<OxTextField>(
          find.byWidgetPredicate(
            (widget) => widget is OxTextField && widget.semanticLabel == label,
          ),
        )
        .controller!;

    await mount();
    expect(field('图像模型 ID').text, _request.model);
    expect(field('图片描述').text, isEmpty);

    await mount(initialPrompt: _request.prompt);
    expect(field('图像模型 ID').text, _request.model);
    expect(field('图片描述').text, _request.prompt);
  });
}
