import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/widgets/ox_thinking_card.dart';

const _preview = '正在核对配色和键盘输入，确认标题与正文的位置。';
const _compactCard = ValueKey('compact');
const _openCard = ValueKey('open');
const _tick = Duration(milliseconds: 250);

Future<void> _mount(
  WidgetTester tester,
  Widget child, {
  required bool reduceMotion,
}) {
  const size = Size(320, 740);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(1.8),
        ),
        child: OxMotionScope(
          config: OxMotionConfig(reduceMotion: reduceMotion),
          child: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      ),
    ),
  );
}

Finder _inCard(Key card, Finder child) =>
    find.descendant(of: find.byKey(card), matching: child);

Finder _durationLabel(Key card) => _inCard(
  card,
  find.byWidgetPredicate(
    (widget) =>
        widget is Text && RegExp(r'^\d+\.\ds$').hasMatch(widget.data ?? ''),
  ),
);

RichText _renderedText(WidgetTester tester, Finder text) =>
    tester.widget<RichText>(
      find.descendant(of: text, matching: find.byType(RichText)),
    );

({Rect title, Rect icon, Rect chevron}) _headerGeometry(
  WidgetTester tester,
  Key card,
) => (
  title: tester.getRect(_inCard(card, find.text('深度思考中'))),
  icon: tester.getRect(_inCard(card, find.byType(OxStatusMorph))),
  chevron: tester.getRect(
    _inCard(card, find.byIcon(Icons.chevron_right_rounded)),
  ),
);

void main() {
  for (final reduced in [false, true]) {
    testWidgets('思考计时不重建标题和正文，位数变化时位置稳定（减弱动态 $reduced）', (
      tester,
    ) async {
      final text = ValueNotifier(_preview);
      addTearDown(text.dispose);
      final longText = '逐步核对配色与停顿，再记录结果。' * 12;
      await _mount(
        tester,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ValueListenableBuilder<String>(
              valueListenable: text,
              builder: (_, value, _) => OxThinkingCard(
                key: _compactCard,
                thinkingText: value,
                expanded: false,
                isStreamingThinking: true,
                onToggle: () {},
              ),
            ),
            Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 210,
                child: OxThinkingCard(
                  key: _openCard,
                  thinkingText: longText,
                  expanded: true,
                  isStreamingThinking: true,
                  onToggle: () {},
                ),
              ),
            ),
          ],
        ),
        reduceMotion: reduced,
      );
      final title = _inCard(_compactCard, find.text('深度思考中'));
      final preview = _inCard(_compactCard, find.text(_preview));
      final openBody = _inCard(_openCard, find.byType(SelectableText));
      final originalTitle = _renderedText(tester, title);
      final originalPreview = _renderedText(tester, preview);
      final originalBody = tester.widget<SelectableText>(openBody);
      final compactGeometry = _headerGeometry(tester, _compactCard);
      final openGeometry = _headerGeometry(tester, _openCard);
      expect(_durationLabel(_compactCard), findsNothing);
      expect(_durationLabel(_openCard), findsNothing);

      Future<void> sample(Duration time, String label) async {
        await tester.pump(time);
        for (final key in [_compactCard, _openCard]) {
          expect(_inCard(key, find.text(label)), findsOneWidget);
        }
        expect(_renderedText(tester, title), same(originalTitle));
        expect(_renderedText(tester, preview), same(originalPreview));
        expect(tester.widget<SelectableText>(openBody), same(originalBody));
        expect(_headerGeometry(tester, _compactCard), compactGeometry);
        expect(_headerGeometry(tester, _openCard), openGeometry);
        expect(tester.takeException(), isNull);
      }

      await tester.pump(const Duration(milliseconds: 249));
      expect(_durationLabel(_compactCard), findsNothing);
      await sample(const Duration(milliseconds: 1), '0.3s');
      await sample(const Duration(milliseconds: 9500), '9.8s');
      await sample(_tick, '10.0s');

      text.value = '$_preview 再检查归档。';
      await tester.pump();
      expect(_inCard(_compactCard, find.text(text.value)), findsOneWidget);
      expect(_inCard(_compactCard, find.text('10.0s')), findsOneWidget);
      expect(preview, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('思考计时暂停屏外和后台刷新，恢复后计入经过时间，新流重新计时', (tester) async {
    Future<void> lifecycle(AppLifecycleState state) async {
      const channel = SystemChannels.lifecycle;
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMessage(state.toString()),
        null,
      );
    }

    await lifecycle(AppLifecycleState.resumed);
    addTearDown(() => lifecycle(AppLifecycleState.resumed));
    late StateSetter update;
    var shown = true;
    var streaming = true;
    var expanded = false;
    await _mount(
      tester,
      StatefulBuilder(
        builder: (_, setState) {
          update = setState;
          return TickerMode(
            enabled: shown,
            child: OxThinkingCard(
              key: _compactCard,
              thinkingText: _preview,
              expanded: expanded,
              isStreamingThinking: streaming,
              onToggle: () => setState(() => expanded = !expanded),
            ),
          );
        },
      ),
      reduceMotion: true,
    );
    String? label() {
      final finder = _durationLabel(_compactCard);
      return finder.evaluate().isEmpty
          ? null
          : tester.widget<Text>(finder).data;
    }

    await tester.pump(const Duration(milliseconds: 500));
    expect(label(), '0.5s');
    await tester.tap(find.text('深度思考中'));
    await tester.pump();
    expect(find.byType(SelectableText), findsOneWidget);
    expect(label(), '0.5s');

    update(() => shown = false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(label(), '0.5s');
    update(() => shown = true);
    await tester.pump();
    expect(label(), '0.5s');
    await tester.pump(_tick);
    expect(label(), '2.8s');

    await lifecycle(AppLifecycleState.inactive);
    await tester.pump(_tick);
    expect(label(), '3.0s');
    await lifecycle(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 2));
    await lifecycle(AppLifecycleState.resumed);
    await tester.pump();
    expect(label(), '3.0s');
    await tester.pump(_tick);
    expect(label(), '5.3s');

    update(() => streaming = false);
    await tester.pump();
    expect(label(), isNull);
    expect(find.text('思考过程 · 收起'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    update(() => streaming = true);
    await tester.pump();
    expect(label(), isNull);
    await tester.pump(_tick);
    expect(label(), '0.3s');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
