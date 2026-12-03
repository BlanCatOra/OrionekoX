import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show LogicalKeyboardKey, MethodChannel;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/home_apps/ox_companion_art.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/services/providers/ox_request_parameters.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/life/ox_companion_editor.dart';
import 'package:orionekox/features/life/ox_companion_page.dart';
import 'package:orionekox/features/life/ox_v4_apps_desk_page.dart';

class _ReplyStream extends OxChatStreamService {
  final endpoints = <Uri>[];
  Completer<void>? replyGate;
  String reply = '收到你的互动。';

  @override
  Future<void> streamWithProtocol({
    required OxProviderProtocol protocol,
    int? timeoutSec,
    int maxRetries = 0,
    void Function(OxStreamCompletion)? onProtocolEnd,
    void Function(OxRequestParameters?)? onRequestSent,
    void Function(int, int)? onRequestBodyProgress,
    FutureOr<void> Function()? beforeRequestWrite,
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String, String) onDelta,
    required FutureOr<void> Function(String) onDone,
    required void Function(String, String) onError,
    void Function(String, String)? onThinking,
    void Function(String, OxStreamToolCallDelta)? onToolCall,
    void Function(String, OxProviderContentBlockDelta)? onContentBlock,
    void Function(String, OxProviderUsage)? onUsage,
    void Function(String, OxProviderResponseBoundary)? onResponseBoundary,
  }) async {
    await beforeRequestWrite?.call();
    endpoints.add(endpoint);
    onRequestSent?.call(null);
    await replyGate?.future;
    onDelta(sessionId, reply);
    onProtocolEnd?.call(OxStreamCompletion.completed);
    await onDone(sessionId);
  }
}

const _appId = 'companion';
const _art = '''
<svg viewBox="0 0 100 100">
  <circle cx="50" cy="50" r="22" fill="#D97A44"/>
</svg>
''';

Future<void> _desk(
  WidgetTester tester,
  OxAppProviders providers, {
  OxChatRuntimeController? chat,
  VoidCallback? openChat,
  bool settleEntry = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: OxMotionScope(
        config: providers.motion,
        child: OxThemeHost(
          controller: providers.themeController,
          fontScale: providers.fontScale,
          child: Scaffold(
            body: OxV4AppsDeskPage(
              providers: providers,
              chat: chat,
              onOpenChat: openChat,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('窗边伙伴'));
  if (settleEntry) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() ready,
  String message,
) async {
  final elapsed = Stopwatch()..start();
  while (!ready() && elapsed.elapsed < const Duration(seconds: 5)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pumpAndSettle();
  }
  expect(ready(), isTrue, reason: message);
}

void _configureViewport(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

const _wideSvg = '''<svg viewBox="10 20 120 60">
  <g transform="translate(10 20)">
    <path d="M12 12H108V48H12Z M36 20H54V40H36Z" fill="#D34F26" fill-rule="evenodd"/>
  </g>
</svg>''';

Future<Uint8List> _transparentPng() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final shape = ui.Path()
    ..fillType = ui.PathFillType.evenOdd
    ..addRect(const Rect.fromLTWH(12, 12, 96, 36))
    ..addRect(const Rect.fromLTWH(36, 20, 18, 20));
  canvas.drawPath(shape, ui.Paint()..color = const Color(0xffd34f26));
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(120, 60);
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
          .asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

void main() {
  for (final useFile in [false, true]) {
    testWidgets('${useFile ? "本地 PNG" : "带变换的 SVG"} 按实际画面渲染，透明孔洞和等比留白可穿透', (
      tester,
    ) async {
      final boundary = GlobalKey();
      final taps = <Offset>[],
          holds = <Offset>[],
          strokes = <(Offset, Offset)>[];
      var backgroundTaps = 0;
      var ready = false;
      var content = _wideSvg;
      if (useFile) {
        final directory = Directory.systemTemp.createTempSync(
          'companion-portrait-',
        );
        addTearDown(() => directory.deleteSync(recursive: true));
        final bytes = (await tester.runAsync(_transparentPng))!;
        final file = File('${directory.path}/portrait.img')
          ..writeAsBytesSync(bytes);
        content = 'image:${file.path}';
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 240,
                child: RepaintBoundary(
                  key: boundary,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => backgroundTaps++,
                        child: const ColoredBox(color: Colors.white),
                      ),
                      OxCompanionPortrait(
                        content: content,
                        onAvailabilityChanged: (value) => ready = value,
                        onTap: taps.add,
                        onHold: holds.add,
                        onDragEnd: (from, to) => strokes.add((from, to)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _pumpUntil(tester, () => ready, '形象未渲染');
      final view = tester.getRect(find.byKey(boundary));
      Offset point(double x, double y) =>
          view.topLeft + Offset(x * 240, 60 + y * 120);
      final pixels = await tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage();
        try {
          final rgba = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          int rgb(int x, int y) =>
              rgba.getUint32(4 * (y * image.width + x)) >> 8;
          return [rgb(144, 120), rgb(90, 120), rgb(144, 40)];
        } finally {
          image.dispose();
        }
      });
      expect(pixels, [0xd34f26, 0xffffff, 0xffffff]);
      await tester.tapAt(point(.375, .5));
      await tester.tapAt(view.topLeft + const Offset(144, 40));
      await tester.dragFrom(point(.375, .5), const Offset(70, 0));
      await tester.longPressAt(point(.375, .5));
      expect(taps, isEmpty);
      expect(holds, isEmpty);
      expect(strokes, isEmpty);
      expect(backgroundTaps, greaterThanOrEqualTo(2));

      await tester.tapAt(point(.60, .50));
      await tester.longPressAt(point(.75, .50));
      final drag = await tester.startGesture(point(.60, .70));
      await drag.moveTo(point(.70, .62));
      await drag.moveTo(point(.85, .40));
      await drag.up();
      final interrupted = await tester.startGesture(point(.62, .40));
      await interrupted.moveTo(point(.85, .50));
      await interrupted.cancel();
      expect(taps, [const Offset(.6, .5)]);
      expect(holds, [const Offset(.75, .5)]);
      expect(strokes, [(const Offset(.6, .7), const Offset(.85, .4))]);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(taps, hasLength(2));
      expect(taps.last.dx, inInclusiveRange(.5, 1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test('静态 SVG 限制外部资源、脚本、图元数量、分组深度和 UTF-8 字节数', () {
    for (final invalid in [
      '<!-- 缺少形象 -->',
      '<svg><image href="example.png"/></svg>',
      '<svg><circle r="3" onload="action()"/></svg>',
      '<svg><circle r="3" fill="URL (#external)"/></svg>',
      '<!DOCTYPE svg><svg><circle r="3"/></svg>',
      '<svg>${'<circle r="1"/>' * 257}</svg>',
      '<svg>${'<g>' * 40}<circle r="1"/>${'</g>' * 40}</svg>',
      '<svg><title>${'形' * 24000}</title><circle r="3"/></svg>',
    ]) {
      expect(() => OxCompanionArt.validate(invalid), throwsFormatException);
    }
    for (final source in OxCompanionArt.templates.values) {
      OxCompanionArt.validate(source);
    }
  });

  testWidgets('保存时等待实际预览，透明草稿可修复为省略尺寸的旧版 SVG', (tester) async {
    _configureViewport(tester, const Size(430, 860));
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    providers.homeAppsStore.add(
      const OxHomeApp(
        id: _appId,
        type: OxHomeAppType.desktopPet,
        title: '窗边伙伴',
      ),
    );
    await _desk(tester, providers);
    final choose = find.text('选择形象');
    final chooseAt = tester.getCenter(choose);
    await tester.tapAt(chooseAt.translate(0, -100));
    await tester.pumpAndSettle();
    expect(find.byType(OxCompanionEditor), findsNothing);
    await tester.tap(find.text('选择形象'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SVG 源码'));
    await tester.pumpAndSettle();
    final source = find
        .descendant(
          of: find.byType(OxCompanionEditor),
          matching: find.byType(EditableText),
        )
        .last;
    await tester.ensureVisible(source);
    await tester.enterText(
      source,
      '<svg><rect width="100" height="100" opacity="0"/></svg>',
    );
    await tester.tap(find.text('保存'));
    await _pumpUntil(
      tester,
      () => find.textContaining('没有可显示的画面').evaluate().isNotEmpty,
      '保存时未提示草稿完全透明',
    );
    expect(providers.homeAppsStore.apps.single.content, isEmpty);
    const legacy = '<svg><circle cx="50" cy="50" r="20" fill="blue"/></svg>';
    await tester.enterText(source, legacy);
    await tester.tap(find.text('保存'));
    await _pumpUntil(
      tester,
      () => find.text('轻触、长按或轻抚').evaluate().isNotEmpty,
      '旧版 SVG 没有进入互动页',
    );
    expect(providers.homeAppsStore.apps.single.content, legacy);
    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('companion-portrait'))),
    );
    expect(providers.homeAppsStore.eventsFor(_appId).single.fromX, 500);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('窄屏设置固定标题和保存，改绑后需开启新接收者，原对话可打开', (tester) async {
    _configureViewport(tester, const Size(360, 712));
    final providers = OxAppProviders()
      ..updateFontScale(1.35)
      ..updateMotion(const OxMotionConfig(enabled: true, reduceMotion: true));
    for (final (id, name) in [('first', '窗边搭档'), ('second', '接力搭档')]) {
      providers.upsertProvider(
        OxProviderConfig(
          id: 'provider-$id',
          name: '服务 $id',
          endpoint: 'https://$id.example.test/v1',
          authType: 'none',
          models: const ['fixture'],
          selectedModel: 'fixture',
        ),
      );
      providers.upsertAgent(
        OxAgentSummary(
          id: id,
          name: name,
          providerId: 'provider-$id',
          model: 'fixture',
        ),
      );
    }
    providers.homeAppsStore.add(
      const OxHomeApp(
        id: _appId,
        type: OxHomeAppType.desktopPet,
        title: '窗边伙伴',
        content: _art,
        linkedAgentId: 'first',
        deliverToAgent: true,
      ),
    );
    final gate = Completer<void>();
    final stream = _ReplyStream()..replyGate = gate;
    final chat = OxChatRuntimeController(
      appProviders: providers,
      streamService: stream,
      seedInitialDemo: false,
    )..createSession('手记', agentId: 'first');
    final original = chat.activeSessionId;
    var chatOpened = false;
    addTearDown(() {
      chat.dispose();
      providers.dispose();
    });
    await _desk(
      tester,
      providers,
      chat: chat,
      openChat: () => chatOpened = true,
    );
    await _pumpUntil(
      tester,
      () => find.text('轻触、长按或轻抚').evaluate().isNotEmpty,
      '未显示可互动的形象',
    );
    final portrait = find.byKey(const ValueKey('companion-portrait'));
    final before = tester.getRect(portrait);
    final hint = tester.getRect(find.text('轻触、长按或轻抚'));
    expect(hint.center.dx, closeTo(before.center.dx, 1));
    expect(hint.top - before.bottom, inInclusiveRange(0, 24));
    await tester.tapAt(before.topLeft + const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(providers.homeAppsStore.eventsFor(_appId), isEmpty);
    expect(stream.endpoints, isEmpty);

    await tester.tapAt(before.center);
    await tester.pumpAndSettle();
    final recorded = providers.homeAppsStore.eventsFor(_appId);
    expect(recorded, hasLength(1));
    await _pumpUntil(
      tester,
      () => stream.endpoints.isNotEmpty,
      '互动状态 ${recorded.first.deliveryStatus} ${recorded.first.deliveryNote}',
    );
    expect(stream.endpoints.single.host, 'first.example.test');
    await tester.tapAt(before.center);
    await tester.pumpAndSettle();
    expect(
      providers.homeAppsStore.eventsFor(_appId).first.deliveryStatus,
      OxPetDeliveryStatus.recorded,
    );
    expect(find.text('收到你的互动。'), findsNothing);
    expect(find.textContaining('发送中'), findsOneWidget);
    expect(find.textContaining('聊天正忙'), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('收到你的互动。'), findsOneWidget);
    expect(find.textContaining('已送达'), findsOneWidget);
    expect(tester.getRect(portrait), before);
    final reply = tester.getRect(find.text('收到你的互动。'));
    expect(reply.top - before.bottom, inInclusiveRange(0, 30));
    expect(find.text('轻触、长按或轻抚'), findsNothing);
    expect(chat.activeSessionId, original);
    final previous = chat.desktopPetSession(_appId, 'first')!;
    await tester.tap(find.byTooltip('展开回复'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SelectableText, '收到你的互动。'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    expect(tester.getRect(portrait), before);

    await tester.tap(find.bySemanticsLabel('陪伴设置'));
    await tester.pumpAndSettle();
    final title = tester.getRect(find.text('陪伴设置'));
    final save = find.text('保存').hitTestable();
    final saveRect = tester.getRect(save);
    final editor = find.byType(OxCompanionEditor);
    final sectionScroll = find.descendant(
      of: editor,
      matching: find.byType(SingleChildScrollView),
    );
    final recipient = find.text('接力搭档');
    expect(recipient.hitTestable(), findsOneWidget);
    final recipientChoices = find.byWidgetPredicate(
      (w) => w is OxChoiceChipGroup<String>,
    );
    expect(
      tester.getRect(recipientChoices).bottom,
      lessThanOrEqualTo(tester.getRect(sectionScroll).bottom),
    );
    await tester.drag(sectionScroll, const Offset(0, -350));
    await tester.pumpAndSettle();
    await tester.ensureVisible(recipient);
    expect(tester.getRect(find.text('陪伴设置')), title);
    expect(tester.getRect(save), saveRect);
    final toggle = find.byWidgetPredicate(
      (w) => w is OxSwitch && w.semanticLabel == '发送互动',
    );
    expect(tester.widget<OxSwitch>(toggle).value, isTrue);
    await tester.tap(recipient);
    await tester.pumpAndSettle();
    expect(tester.widget<OxSwitch>(toggle).value, isFalse);
    expect(find.textContaining('已关闭。开启后'), findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle();
    final app = providers.homeAppsStore.apps.single;
    expect(app.linkedAgentId, 'second');
    expect(app.deliverToAgent, isFalse);
    expect(find.text('收到你的互动。'), findsNothing);

    await tester.tapAt(tester.getCenter(portrait));
    await tester.pumpAndSettle();
    expect(stream.endpoints, hasLength(1));
    expect(
      providers.homeAppsStore.eventsFor(_appId).first.deliveryStatus,
      OxPetDeliveryStatus.localOnly,
    );

    await tester.tap(find.text('查看对话'));
    await tester.pumpAndSettle();
    final history = find.text('此前绑定 · 窗边搭档');
    expect(history, findsOneWidget);
    await tester.tap(history);
    await tester.pumpAndSettle();
    expect(find.byType(OxCompanionPage), findsNothing);
    expect(chatOpened, isTrue);
    expect(chat.activeSessionId, previous.id);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('陪伴入场隔离连点，电脑键盘可翻阅回复并返回', (tester) async {
    _configureViewport(tester, const Size(920, 680));
    final providers = OxAppProviders()
      ..upsertProvider(
        const OxProviderConfig(
          id: 'reply-service',
          name: '回复服务',
          endpoint: 'https://reply.example.test/v1',
          authType: 'none',
          models: ['reply'],
          selectedModel: 'reply',
        ),
      )
      ..upsertAgent(
        const OxAgentSummary(
          id: 'reader',
          name: '伙伴',
          providerId: 'reply-service',
          model: 'reply',
        ),
      );
    providers.homeAppsStore.add(
      const OxHomeApp(
        id: _appId,
        type: OxHomeAppType.desktopPet,
        title: '窗边伙伴',
        content: _art,
        linkedAgentId: 'reader',
        deliverToAgent: true,
      ),
    );
    final stream = _ReplyStream()
      ..reply = List.generate(90, (i) => '第 ${i + 1} 段：窗外的光。').join('\n');
    final chat = OxChatRuntimeController(
      appProviders: providers,
      streamService: stream,
      seedInitialDemo: false,
    );
    addTearDown(() {
      chat.dispose();
      providers.dispose();
    });
    await _desk(tester, providers, chat: chat, settleEntry: false);
    await tester.pump(const Duration(milliseconds: 110));
    final portrait = find.byKey(const ValueKey('companion-portrait'));
    expect(
      ModalRoute.of(tester.element(portrait))?.animation?.status,
      AnimationStatus.forward,
    );
    await tester.tapAt(tester.getCenter(portrait));
    await tester.pumpAndSettle();
    expect(providers.homeAppsStore.eventsFor(_appId), isEmpty);
    expect(stream.endpoints, isEmpty);
    await _pumpUntil(
      tester,
      () => find.text('轻触、长按或轻抚').evaluate().isNotEmpty,
      '未显示可互动的形象',
    );
    await tester.tap(portrait);
    await _pumpUntil(
      tester,
      () => find.byTooltip('展开回复').evaluate().isNotEmpty,
      '未收到陪伴回复',
    );
    await tester.tap(find.byTooltip('展开回复'));
    await tester.pumpAndSettle();
    final reply = find.widgetWithText(SelectableText, stream.reply);
    final position = Scrollable.of(tester.element(reply)).position;
    expect(position.maxScrollExtent, greaterThan(0));

    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(position.pixels, position.maxScrollExtent);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(position.pixels, position.minScrollExtent);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(reply, findsNothing);
    expect(find.byType(OxCompanionPage), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(OxCompanionPage), findsNothing);

    await tester.tap(find.text('窗边伙伴'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(find.byType(OxCompanionPage), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('通过相册重选原图，同一路径的损坏形象恢复显示与触摸', (tester) async {
    _configureViewport(tester, const Size(390, 844));
    final dir = Directory.systemTemp.createTempSync('companion-repair-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final storePath = '${dir.path}/state.json';
    final bytes = (await tester.runAsync(_transparentPng))!;
    final selected = File('${dir.path}/selected.png')..writeAsBytesSync(bytes);
    final path = (await tester.runAsync(
      () => OxWallpaperPhoto.persist(storePath, bytes, companion: true),
    ))!;
    File(path).writeAsBytesSync([10, 20, 30]);
    final providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: storePath),
    );
    addTearDown(providers.dispose);
    providers.homeAppsStore.add(
      OxHomeApp(
        id: _appId,
        type: OxHomeAppType.desktopPet,
        title: '窗边伙伴',
        content: 'image:$path',
      ),
    );
    const channel = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => switch (call.method) {
        'pickWallpaper' => {'name': 'selected.png', 'path': selected.path},
        'pickImages' => [selected.path],
        _ => null,
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _desk(tester, providers);
    await _pumpUntil(
      tester,
      () => find.text('修复形象').evaluate().isNotEmpty,
      '损坏的图片未进入修复状态',
    );
    await tester.tap(find.text('修复形象'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('更换图片'));
    await _pumpUntil(
      tester,
      () => find
          .byWidgetPredicate(
            (w) => w is OxCompanionPortrait && w.imageBytes != null,
          )
          .evaluate()
          .isNotEmpty,
      '相册形象未完成读取',
    );
    await tester.tap(find.text('保存'));
    await _pumpUntil(
      tester,
      () => find.text('轻触、长按或轻抚').evaluate().isNotEmpty,
      '同一路径的原图尚未恢复',
    );
    expect(File(path).readAsBytesSync(), bytes);
    expect(providers.homeAppsStore.apps.single.content, 'image:$path');
    final rect = tester.getRect(
      find.byKey(const ValueKey('companion-portrait')),
    );
    await tester.tapAt(
      rect.topLeft + Offset(rect.width * .65, rect.height * .5),
    );
    expect(providers.homeAppsStore.eventsFor(_appId).single.fromX, 650);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('模板能替换无法读取的旧图片，选择状态可辨认', (tester) async {
    _configureViewport(tester, const Size(390, 844));
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    providers.homeAppsStore.add(
      const OxHomeApp(
        id: _appId,
        type: OxHomeAppType.desktopPet,
        title: '窗边伙伴',
        content: 'image:unknown-companion-image',
      ),
    );
    await _desk(tester, providers);
    await _pumpUntil(
      tester,
      () => find.text('修复形象').evaluate().isNotEmpty,
      '未显示形象修复入口',
    );
    await tester.tap(find.text('修复形象'));
    await tester.pumpAndSettle();
    await _pumpUntil(
      tester,
      () => find.text('重新选择图片').evaluate().isNotEmpty,
      '未显示图片修复入口',
    );
    expect(find.text('重新选择图片'), findsOneWidget);
    expect(find.text('更换图片'), findsOneWidget);
    expect(find.text('橘猫'), findsOneWidget);
    expect(find.text('月亮'), findsOneWidget);
    await tester.tap(find.text('松树'));
    await tester.pumpAndSettle();
    final selection = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == '松树',
    );
    expect(tester.widget<Semantics>(selection).properties.selected, isTrue);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(
      providers.homeAppsStore.apps.single.content,
      OxCompanionArt.templates['松树'],
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
