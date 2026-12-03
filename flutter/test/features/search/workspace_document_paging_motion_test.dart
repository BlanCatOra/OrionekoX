import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/search/search_page.dart';

const _query = 'harbor trace';
const _largeName = '北岸记录.zip';
const _smallName = '南岸记录.zip';
const _frame = Duration(milliseconds: 16);

Finder get _search => find.byType(SearchPage);
Finder get _input =>
    find.descendant(of: _search, matching: find.byType(EditableText));
Finder get _more => find.descendant(of: _search, matching: find.text('查看更多'));
Finder _status(int page) =>
    find.text(page == 1 ? '已显示 60 条' : '第 $page 页 · ${page == 5 ? 2 : 60} 条');

String _marker(int section) => '记录 ${section.toString().padLeft(3, '0')}';
Finder _row(int section) => find.descendant(
  of: _search,
  matching: find.textContaining(_marker(section), findRichText: true),
);

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(
        of: _search,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      ),
    )
    .position;

Future<void> _until(WidgetTester tester, Finder finder) async {
  for (var frame = 0; frame < 150 && finder.evaluate().isEmpty; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump(_frame);
  }
  expect(finder, findsOneWidget);
}

Future<void> _makeZip(
  OxAppProviders providers,
  Directory root,
  String name,
  int count,
) async {
  final archive = Archive();
  for (var section = 1; section <= count; section++) {
    final ordinal = section.toString().padLeft(3, '0');
    final marker = count == 1 ? '南岸摘要' : _marker(section);
    archive.add(
      ArchiveFile.string('section-$ordinal.txt', '$_query · $marker'),
    );
  }
  final input = await File('${root.path}/$name')
      .writeAsBytes(ZipEncoder().encode(archive));
  final file = await providers.importWorkspaceOriginal(
    path: input.path,
    name: name,
    ownerId: '',
  );
  await providers.workspaceDocumentIndex!.prepare(file);
}

Future<List<SearchResultHit>> _openSearch(
  WidgetTester tester, {
  required Size size,
  required double textScale,
  required bool reducedMotion,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: reducedMotion);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final root = Directory.systemTemp.createTempSync('ox-search-paging-');
  addTearDown(() => root.deleteSync(recursive: true));
  final persistence = OxPersistenceService(filePath: '${root.path}/state.json');
  final providers = OxAppProviders(persistence: persistence)..restoreFromDisk();
  addTearDown(providers.dispose);
  final autofocusBlocked = ValueNotifier(false);
  addTearDown(autofocusBlocked.dispose);
  await tester.runAsync(() async {
    await _makeZip(providers, root, _largeName, 241);
    await _makeZip(providers, root, _smallName, 1);
  });
  final opened = <SearchResultHit>[];
  final history = PageStorageBucket();
  Object? inputResume;
  await tester.pumpWidget(
    MaterialApp(
      home: OxThemeHost(
        controller: providers.themeController,
        child: StatefulBuilder(
          builder: (context, setState) => SearchPage(
            providers: providers,
            history: history,
            autofocusBlocked: autofocusBlocked,
            inputResume: inputResume,
            onNavigateHit: (hit) async {
              opened.add(hit);
              FocusManager.instance.primaryFocus?.unfocus();
              await Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: Text(hit.title)),
                    body: Text(hit.snippet),
                  ),
                ),
              );
              if (context.mounted &&
                  defaultTargetPlatform == TargetPlatform.linux) {
                setState(() => inputResume = Object());
              }
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(OxMotionScope.of(tester.element(_search)).isReduced, reducedMotion);
  final scope = find.text('便签与文件');
  await tester.ensureVisible(scope);
  await tester.pumpAndSettle();
  expect(scope.hitTestable(), findsOneWidget);
  await tester.tap(scope.hitTestable());
  await tester.runAsync(() => tester.enterText(_input, _query));
  await _until(tester, _status(1));
  return opened;
}

Future<void> _reachTail(WidgetTester tester, int lastSection) async {
  // Position the long list at its real end. The paging button and result are tapped below.
  final position = _position(tester);
  for (var attempt = 0; attempt < 4; attempt++) {
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle(_frame);
    if ((position.pixels - position.maxScrollExtent).abs() < 1) break;
  }
  expect(position.pixels, closeTo(position.maxScrollExtent, 1));
  expect(_row(lastSection).hitTestable(), findsOneWidget);
}

Future<double> _firstFrameOfPage(WidgetTester tester, int page) async {
  final first = _row((page - 1) * 60).hitTestable();
  await _until(tester, _status(page));
  final top = first.evaluate().isEmpty ? null : tester.getTopLeft(first).dy;
  debugPrint(
    'page=$page firstVisible=${top != null} firstY=$top '
    'scroll=${_position(tester).pixels} keyboard=${tester.testTextInput.isVisible}',
  );
  expect(_status(page).hitTestable(), findsOneWidget);
  expect(first, findsOneWidget);
  return tester.getTopLeft(first).dy;
}

void main() {
  for (final (platform, size, textScale, reducedMotion, lastPage) in const [
    (TargetPlatform.android, Size(320, 640), 1.8, false, 5),
    (TargetPlatform.linux, Size(640, 480), 1.0, true, 3),
  ]) {
    testWidgets('页尾可继续查找，下一页首条可见，返回仍是原条目', (tester) async {
      final opened = await _openSearch(
        tester,
        size: size,
        textScale: textScale,
        reducedMotion: reducedMotion,
      );
      if (platform == TargetPlatform.android) {
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
      }
      for (var page = 2; page <= lastPage; page++) {
        final lastSection = (page - 1) * 60 - 1;
        final atTail = platform != TargetPlatform.linux || page != 2;
        if (atTail) await _reachTail(tester, lastSection);
        if (page == 3) {
          final target = _row(lastSection).hitTestable();
          final before = tester.getTopLeft(target).dy;
          final scrollBefore = _position(tester).pixels;
          await tester.tap(target);
          await tester.pumpAndSettle();
          expect(opened.single.workspace?.documentSection, lastSection - 1);
          expect(find.textContaining(_marker(lastSection)), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          debugPrint(
            'return page=2 section=$lastSection y=$before '
            'scrollBefore=$scrollBefore scrollAfter=${_position(tester).pixels} '
            'visible=${target.evaluate().isNotEmpty}',
          );
          expect(target, findsOneWidget);
          expect(tester.getTopLeft(target).dy, closeTo(before, 1));
          expect(_row(60), findsOneWidget);
          if (platform == TargetPlatform.linux) {
            expect(
              tester.widget<EditableText>(_input).focusNode.hasFocus,
              isFalse,
            );
            await tester.sendKeyEvent(LogicalKeyboardKey.enter);
            await tester.pumpAndSettle();
            expect(opened, hasLength(2));
            expect(opened.last.workspace?.documentSection, lastSection - 1);
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
            expect(tester.getTopLeft(target).dy, closeTo(before, 1));
          }
        }
        final position = _position(tester);
        debugPrint(
          '${atTail ? 'tail' : 'head'} page=${page - 1} scroll=${position.pixels} '
          'nextVisible=${_more.hitTestable().evaluate().length}',
        );
        expect(_more.hitTestable(), findsOneWidget);
        await tester.tap(_more.hitTestable());
        final top = await _firstFrameOfPage(tester, page);
        await tester.pump(const Duration(milliseconds: 160));
        expect(
          tester.getTopLeft(_row((page - 1) * 60).hitTestable()).dy,
          closeTo(top, 1),
        );
      }
      if (lastPage == 5) {
        expect(_more, findsNothing);
        final previous = find.text('上一页').hitTestable();
        expect(previous, findsOneWidget);
        await tester.tap(previous);
        await _firstFrameOfPage(tester, 4);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('Android 键盘展开时翻页后关闭输入法，Enter 打开新页首条', (tester) async {
    final opened = await _openSearch(
      tester,
      size: const Size(320, 640),
      textScale: 1.8,
      reducedMotion: true,
    );
    await tester.showKeyboard(_input);
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(_more.hitTestable(), findsOneWidget);
    await tester.tap(_more.hitTestable());
    final top = await _firstFrameOfPage(tester, 2);
    expect(tester.widget<EditableText>(_input).focusNode.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    tester.view.viewInsets = const FakeViewPadding(bottom: 120);
    await tester.pump(_frame);
    tester.view.resetViewInsets();
    await tester.pump(_frame);
    expect(tester.getTopLeft(_row(60).hitTestable()).dy, closeTo(top, 1));
    expect(tester.widget<EditableText>(_input).controller.text, _query);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(opened.single.workspace?.documentSection, 59);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
