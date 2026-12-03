import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/main.dart';

const _touchInstruction = '在「聊天」顶栏点按「全局搜索」。';

Future<OxRouter> _mountApp(WidgetTester tester, Size size) async {
  final root = Directory.systemTemp.createTempSync('ox-shortcut-guide-');
  final persistence = OxPersistenceService(filePath: '${root.path}/state.json');
  persistence.saveSync({'onboardingCompleted': true});
  final providers = OxAppProviders();
  final router = OxRouter();
  addTearDown(() {
    router.dispose();
    providers.dispose();
    root.deleteSync(recursive: true);
  });
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    OxApp(persistence: persistence, providers: providers, router: router),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> _pressSearch(
  WidgetTester tester,
  LogicalKeyboardKey modifier,
) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

Finder _inGuide(Finder matching) =>
    find.descendant(of: find.byType(CrossPlatformPage), matching: matching);

void _expectSearchGuide(WidgetTester tester, {String? keyLabel}) {
  final searchRow = _inGuide(
    find.byWidgetPredicate(
      (widget) => widget is OxListTile && widget.title == '全局搜索',
    ),
  );
  expect(searchRow.hitTestable(), findsOneWidget);
  expect(tester.widget<OxListTile>(searchRow).subtitle, _touchInstruction);
  for (final label in ['Ctrl+K', '⌘K', '⌘N', '⌘⇧T', 'Esc']) {
    final desktopLabel =
        label == keyLabel || keyLabel != null && label == 'Esc';
    expect(
      _inGuide(find.text(label)),
      desktopLabel ? findsOneWidget : findsNothing,
    );
  }
}

void main() {
  testWidgets('Android 窄屏和宽屏显示聊天触摸入口', (tester) async {
    final router = await _mountApp(tester, const Size(420, 860));
    await _tapVisible(tester, find.text('OrionekoX'));
    await _tapVisible(tester, find.text('设备').hitTestable().last);
    await _tapVisible(tester, find.bySemanticsLabel('更多操作'));
    await _tapVisible(tester, find.text('跨端与导出'));
    await _tapVisible(tester, find.text('桌面键鼠适配'));
    final guide = router.activeSubEntry;
    expect(guide?.subRoute, OxSubRouteId.crossPlatform);

    for (final width in [420.0, 960.0]) {
      tester.view.physicalSize = Size(width, 860);
      await tester.pumpAndSettle();
      _expectSearchGuide(tester);
      await _pressSearch(tester, LogicalKeyboardKey.metaLeft);
      await _pressSearch(tester, LogicalKeyboardKey.controlLeft);
      expect(router.activeSubEntry, same(guide));
      expect(find.byType(SearchPage), findsNothing);
    }

    while (router.hasSubRoute || router.tab != OxMainTab.chat) {
      expect(router.pop(), isTrue);
      await tester.pumpAndSettle();
    }
    await _tapVisible(tester, find.bySemanticsLabel('全局搜索').hitTestable());
    expect(find.byType(SearchPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
    '跨端说明显示本机实际的桌面搜索快捷键',
    (tester) async {
      final router = await _mountApp(tester, const Size(990, 860));
      router.pushSubRoute(OxSubRouteId.crossPlatform);
      await tester.pumpAndSettle();
      final guide = router.activeSubEntry;
      final mac = defaultTargetPlatform == TargetPlatform.macOS;
      final keyLabel = mac ? '⌘K' : 'Ctrl+K';
      _expectSearchGuide(tester, keyLabel: keyLabel);

      await _tapVisible(tester, find.text('桌面键鼠适配'));
      _expectSearchGuide(tester, keyLabel: keyLabel);
      tester.view.physicalSize = const Size(600, 860);
      await tester.pumpAndSettle();
      _expectSearchGuide(tester, keyLabel: keyLabel);

      await _pressSearch(
        tester,
        mac ? LogicalKeyboardKey.controlLeft : LogicalKeyboardKey.metaLeft,
      );
      expect(router.activeSubEntry, same(guide));
      await _pressSearch(
        tester,
        mac ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft,
      );
      expect(find.byType(SearchPage), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(router.activeSubEntry, same(guide));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(CrossPlatformPage), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
  );
}
