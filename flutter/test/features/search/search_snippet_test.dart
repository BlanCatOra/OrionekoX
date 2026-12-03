import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/search/search_page.dart';

void main() {
  test('片段两端省略完整字素，命中本身则保留整个字素', () {
    for (final cluster in ['👩‍👩‍👧‍👦', '🇨🇳', '👍🏽', '✈️', 'e\u0301']) {
      final text = 'head ' + cluster + '|needle|' + cluster + ' tail';
      final match = OxSearchText.literal('needle').firstMatch(text)!;
      final padding = 1 + cluster.length ~/ 2;
      final range = OxSearchText.window(
        text,
        match.start,
        match.end,
        before: padding,
        after: padding,
      );
      expect(text.substring(range.start, range.end), '|needle|');
    }
    const family = '👩‍👩‍👧‍👦';
    final match = OxSearchText.literal('👩').firstMatch(family)!;
    final range = OxSearchText.window(
      family,
      match.start,
      match.end,
      before: 0,
      after: 0,
    );
    expect(family.substring(range.start, range.end), family);
  });

  testWidgets('大字下全局搜索片段保留命中并打开原消息', (tester) async {
    const size = Size(320, 660);
    const family = '👩‍👩‍👧‍👦';
    const query = 'needle';
    final padding = 'a' * 24;
    final body = 'prefix $family' + padding + 'needle tail';
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final data = Directory.systemTemp.createTempSync('ox-search-snippet-');
    final providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: data.path + '/state.json'),
    );
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(() {
      runtime.dispose();
      providers.dispose();
      data.deleteSync(recursive: true);
    });
    runtime.createSession('观察记录');
    final session = runtime.activeSessionId;
    runtime.messages.add(
      OxChatMessage(id: 'observation', isUser: false, text: body),
    );
    SearchResultHit? opened;

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(1.8),
          ),
          child: OxMotionScope(
            config: const OxMotionConfig(reduceMotion: true),
            child: OxThemeHost(
              controller: providers.themeController,
              child: SearchPage(
                providers: providers,
                runtime: runtime,
                onNavigateHit: (hit) => opened = hit,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(EditableText).first, query);
    await tester.pumpAndSettle();
    final preview = find.byWidgetPredicate(
      (widget) =>
          widget is OxSearchHighlight && widget.text.contains('$query tail'),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: preview, matching: find.byType(RichText)),
    );
    final display = paragraph.text.toPlainText();
    final start = display.indexOf(query);
    List<Rect> boxes(int from, int to) => paragraph
        .getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: to))
        .map((box) => box.toRect())
        .toList();

    expect(start, greaterThanOrEqualTo(0));
    final bounds = Offset.zero & paragraph.size;
    expect(boxes(start, start + 1).any((box) => box.overlaps(bounds)), isTrue);
    expect(
      boxes(
        start + query.length - 1,
        start + query.length,
      ).any((box) => box.overlaps(bounds)),
      isTrue,
    );
    expect(display.replaceAll(family, '').contains('\u200d'), isFalse);
    expect(tester.takeException(), isNull);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(opened?.sessionId, session);
    expect(opened?.messageId, 'observation');
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
