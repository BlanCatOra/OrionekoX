import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_parameter_slider.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/widgets/chat_style_panel.dart';
import 'package:orionekox/features/appearance/widgets/typography_motion_panel.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

const _prompt = '下一站是河边的图书馆。';
const _reply = '路线已经记下。';
const _draft = '随后核对闭馆时间。';
final _android = TargetPlatformVariant.only(TargetPlatform.android);

class _SkinStore extends OxFileSkinStore {
  _SkinStore(super.rootDir);

  bool reject = false;

  @override
  bool saveCurrent(Map<String, dynamic> payload) =>
      !reject && super.saveCurrent(payload);
}

class _Room {
  _Room() {
    final folder = Directory.systemTemp.createTempSync('ox-appearance-draft-');
    disk = OxPersistenceService(filePath: '${folder.path}/state.json');
    providers = OxAppProviders(persistence: disk)..restoreFromDisk();
    store = _SkinStore(Directory('${folder.path}/oxskin'));
    service = OxThemeSkinService(store: store, statePath: disk.filePath)
      ..restore(controller: providers.themeController);
    chat = _runtime(providers);
    chat.messages.addAll([
      OxChatMessage(
        id: 'walk-note',
        isUser: true,
        text: _prompt,
        timestampLabel: '10:41',
      ),
      OxChatMessage(
        id: 'walk-reply',
        isUser: false,
        text: _reply,
        timestampLabel: '10:42',
      ),
    ]);
    providers.persistNow();
    chat.saveDraft(_draft);
    chat.flushDraftNow();
    addTearDown(() {
      chat.dispose();
      service.dispose();
      providers.dispose();
      folder.deleteSync(recursive: true);
    });
  }

  late final OxPersistenceService disk;
  late final OxAppProviders providers;
  late final _SkinStore store;
  late final OxThemeSkinService service;
  late final OxChatRuntimeController chat;

  static OxChatRuntimeController _runtime(OxAppProviders providers) =>
      OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
        seedCardGreeting: false,
        resumeHarness: false,
      );

  OxAppProviders coldProviders() {
    final cold = OxAppProviders(
      persistence: OxPersistenceService(filePath: disk.filePath),
    )..restoreFromDisk();
    addTearDown(cold.dispose);
    return cold;
  }

  Future<void> mount(WidgetTester tester, {OxAppProviders? cold}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 850);
    addTearDown(tester.view.reset);
    final current = cold ?? providers;
    final runtime = cold == null ? chat : _runtime(cold);
    if (cold != null) {
      addTearDown(runtime.dispose);
      expect(runtime.messages.map((row) => row.id), [
        'walk-note',
        'walk-reply',
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    await tester.pumpWidget(
      OxMotionScope(
        config: const OxMotionConfig(reduceMotion: true),
        child: MaterialApp(
          builder: (context, child) =>
              OxThemeHost(controller: current.themeController, child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: ChatWorkbenchPage(
                      providers: current,
                      runtime: runtime,
                      showTopBar: false,
                    ),
                  ),
                  TextButton(
                    onPressed: cold == null
                        ? () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => AppearanceCenterPage(
                                themeController: providers.themeController,
                                providers: providers,
                                skinService: service,
                                initialFontScale: providers.fontScale,
                                onFontScaleChanged: providers.updateFontScale,
                                onMotionChanged: providers.updateMotion,
                                onConfigCommitted: providers.applySkinWallpaper,
                              ),
                            ),
                          )
                        : null,
                    child: const Text('打开外观'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double messageDistance(WidgetTester tester) {
    final sent = tester.getTopLeft(find.text(_prompt, findRichText: true));
    final answer = tester.getTopLeft(find.text(_reply, findRichText: true));
    return answer.dy - sent.dy;
  }
}

final _appearance = find.byType(AppearanceCenterPage);
final _scaleSlider = find.byWidgetPredicate(
  (widget) => widget is OxParameterSlider && widget.label == '字号缩放',
);

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  final scrollable = find
      .descendant(of: _appearance, matching: find.byType(Scrollable))
      .first;
  tester.state<ScrollableState>(scrollable).position.jumpTo(0);
  await tester.pump();
  await tester.scrollUntilVisible(target, 210, scrollable: scrollable);
  await tester.pumpAndSettle();
}

Future<void> _setTypography(WidgetTester tester) async {
  await _scrollTo(tester, _scaleSlider);
  tester.widget<OxParameterSlider>(_scaleSlider).onChanged(1.2);
  await tester.pumpAndSettle();
  await _scrollTo(tester, find.text('界面字体'));
  await _tap(tester, '界面字体');
  await _tap(tester, 'Aa 现代黑体');
}

Future<void> _changeDensity(WidgetTester tester) async {
  await _scrollTo(tester, find.text('舒展'));
  await _tap(tester, '舒展');
  final panel = tester.widget<ChatStylePanel>(find.byType(ChatStylePanel));
  expect(panel.styleDraft?.density, 'relaxed');
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

Future<void> _finish(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  testWidgets('取消一起恢复字号、字体和消息样式，原对话与冷开间距一致', (tester) async {
    final room = _Room();
    await room.mount(tester);
    final distance = room.messageDistance(tester);
    await _tap(tester, '打开外观');
    await _scrollTo(tester, _scaleSlider);
    final original = tester
        .widget<TypographyMotionPanel>(find.byType(TypographyMotionPanel))
        .config;
    final oldStyle = room.providers.chatStyleSettings;
    await _setTypography(tester);
    await _changeDensity(tester);
    await _scrollTo(tester, find.text('圆角气泡'));
    await _tap(tester, '圆角气泡');
    final preview = tester.widget<ChatStylePanel>(find.byType(ChatStylePanel));
    expect(preview.styleDraft?.bubbleStyle, 'bubble');
    expect(preview.draft?.fontScale, closeTo(1.2, .001));
    expect(preview.draft?.uiFontFamily, 'Noto Sans SC');
    expect(room.providers.chatStyleSettings, oldStyle);
    expect(room.disk.loadSync()['chatDensity'], 'standard');
    await _tap(tester, '取消');
    final reset = tester.widget<ChatStylePanel>(find.byType(ChatStylePanel));
    expect(reset.styleDraft, oldStyle);
    expect(reset.draft?.fontScale, original.fontScale);
    expect(reset.draft?.uiFontFamily, original.uiFontFamily);
    expect(find.text('保存方案'), findsNothing);

    await _back(tester);
    expect(_appearance, findsNothing);
    expect(room.messageDistance(tester), distance);
    final cold = room.coldProviders();
    expect(cold.chatStyleSettings, oldStyle);
    expect(cold.fontScale, 1.0);
    await room.mount(tester, cold: cold);
    expect(room.messageDistance(tester), distance);
    await _finish(tester);
  }, variant: _android);

  testWidgets('只改消息密度也询问放弃，继续编辑保留，确认离开后恢复', (tester) async {
    final room = _Room();
    await room.mount(tester);
    await _tap(tester, '打开外观');
    await _changeDensity(tester);
    expect(find.text('保存方案'), findsOneWidget);
    await _back(tester);
    expect(find.text('放弃未保存的外观草稿？'), findsOneWidget);
    await _tap(tester, '继续编辑');
    expect(_appearance, findsOneWidget);
    expect(
      tester
          .widget<ChatStylePanel>(find.byType(ChatStylePanel))
          .styleDraft
          ?.density,
      'relaxed',
    );
    await _back(tester);
    await _tap(tester, '放弃并离开');
    expect(_appearance, findsNothing);
    expect(room.providers.chatDensity, 'standard');
    expect(room.coldProviders().chatDensity, 'standard');
    expect(room.chat.currentDraft, _draft);
    await _finish(tester);
  }, variant: _android);

  testWidgets('同一次保存提交字号和密度，失败时保留草稿可重试', (tester) async {
    final room = _Room();
    final oldState = File(room.disk.filePath).readAsBytesSync();
    await room.mount(tester);
    await _tap(tester, '打开外观');
    await _setTypography(tester);
    await _changeDensity(tester);
    room.store.reject = true;
    await _tap(tester, '保存方案');
    expect(find.text('外观方案已生效'), findsNothing);
    expect(find.text('保存方案'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text('皮肤写入本地存储失败，未覆盖已保存方案'),
      ),
      findsOneWidget,
    );
    expect(room.providers.chatDensity, 'standard');
    expect(room.providers.fontScale, 1.0);
    expect(room.service.savedSnapshot, isNull);

    room.store.reject = false;
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('保存方案').hitTestable(), findsOneWidget);
    await _tap(tester, '保存方案');
    expect(find.text('外观方案已生效'), findsOneWidget);
    expect(room.providers.chatDensity, 'relaxed');
    expect(room.disk.loadSync()['chatDensity'], 'relaxed');
    expect(room.providers.fontScale, closeTo(1.2, .001));
    expect(room.coldProviders().chatDensity, 'relaxed');

    File(room.disk.filePath).writeAsBytesSync(oldState);
    final cold = room.coldProviders();
    expect(cold.chatDensity, 'relaxed');
    expect(cold.fontScale, closeTo(1.2, .001));
    expect(cold.themeController.committedConfig?.fontScale, closeTo(1.2, .001));
    expect(cold.themeController.committedConfig?.uiFontFamily, 'Noto Sans SC');
    await _finish(tester);
  }, variant: _android);
}
