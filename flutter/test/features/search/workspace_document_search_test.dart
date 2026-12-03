import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:orionekox/main.dart';
import 'package:sqlite3/sqlite3.dart';

const _frame = ValueKey('workspace-search-frame');
const _large = '北岸记录.zip';
const _small = '南岸记录.zip';
const _editable = '原文对照.md';
const _smallMember = '南岸摘要.txt';
const _common = 'harbor trace';
const _unique = '南岸专有标记';
const _dotted = 'İzmir kaydı';

Finder _result(String title) =>
    find.descendant(of: find.byType(SearchPage), matching: find.text(title, findRichText: true));

Finder get _input =>
    find.descendant(of: find.byType(SearchPage), matching: find.byType(EditableText));

Future<void> _waitFor(WidgetTester tester, Finder target) async {
  for (var attempt = 0; attempt < 135 && target.evaluate().isEmpty; attempt++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
  }
  expect(target, findsWidgets);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  if (finder.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String query) async {
  await tester.runAsync(() => tester.enterText(_input, query));
  await tester.pumpAndSettle();
  expect(tester.widget<EditableText>(_input).controller.text, query);
}

Future<void> _openPassage(
  WidgetTester tester,
  Finder row, {
  required String file,
  required int section,
  required String query,
  required String original,
  String? highlighted,
}) async {
  await _tap(tester, row);
  final page = find.byType(WorkspacePage);
  expect(page, findsOneWidget);
  final hit = tester.widget<WorkspacePage>(page).searchHit!;
  expect(hit.title, file);
  expect(hit.documentSection, section);
  expect(hit.query, query);
  final passage = find.byWidgetPredicate(
    (widget) => widget is OxTextPassage && widget.text.contains(original),
  );
  await _waitFor(tester, passage);
  expect(tester.widget<OxTextPassage>(passage).query, query);
  final excerpts = find.descendant(of: passage, matching: find.byType(RichText));
  final marked = <String>[];
  for (final rich in tester.widgetList<RichText>(excerpts)) {
    rich.text.visitChildren((span) {
      if (span is TextSpan && span.style?.backgroundColor != null && span.text != null) {
        marked.add(span.text!);
      }
      return true;
    });
  }
  expect(marked, contains(highlighted ?? query));
}

Future<void> _backToResults(WidgetTester tester, String query) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  expect(find.byType(SearchPage), findsOneWidget);
  expect(tester.widget<EditableText>(_input).controller.text, query);
}

Future<void> _returnToPager(WidgetTester tester, Finder result, String status) async {
  await _waitFor(tester, result);
  final scroll = find.descendant(
    of: find.byType(SearchPage),
    matching: find.byWidgetPredicate(
      (widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down,
    ),
  );
  expect(scroll, findsOneWidget);
  final pager = find.text(status);
  await tester.scrollUntilVisible(pager, -200, scrollable: scroll, maxScrolls: 12);
  await tester.pumpAndSettle();
  expect(pager.hitTestable(), findsOneWidget);
}

ArchiveFile _member(String name, String text) =>
    ArchiveFile.string(name, text)..lastModTime = 1700000000;

Future<OxAppProviders> _openSearch(
  WidgetTester tester, {
  required Size size,
  required double textScale,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const terminalEvents = MethodChannel('orionekox/terminal_events');
  messenger.setMockMethodCallHandler(terminalEvents, (_) async => null);
  addTearDown(() => messenger.setMockMethodCallHandler(terminalEvents, null));
  final root = Directory.systemTemp.createTempSync('ox-workspace-search-');
  addTearDown(() => root.deleteSync(recursive: true));
  final storage = OxPersistenceService(filePath: '${root.path}/state.json');
  storage.saveSync({'onboardingCompleted': true});
  final providers = OxAppProviders(persistence: storage)..restoreFromDisk();
  addTearDown(providers.dispose);
  final router = OxRouter()..pushSubRoute(OxSubRouteId.search);
  addTearDown(router.dispose);
  await tester.runAsync(() async {
    final large = Archive();
    for (var member = 1; member <= 241; member++) {
      large.add(
        _member(
          '北岸记录-${member.toString().padLeft(3, '0')}.txt',
          '$_common · 北岸第 $member 段${member == 1 ? '\n$_dotted' : ''}',
        ),
      );
    }
    final encoder = ZipEncoder();
    final largeBytes = encoder.encode(large);
    final largeDigest = sha256.convert(largeBytes).toString();
    final largeInput = await File('${root.path}/large.zip').writeAsBytes(largeBytes);
    List<int>? smallBytes;
    for (var n = 0; n < 512; n++) {
      final archive = Archive()..add(_member(_smallMember, '$_common · $_unique $n\nIzmir kaydı'));
      final bytes = encoder.encode(archive);
      if (sha256.convert(bytes).toString().compareTo(largeDigest) > 0) {
        smallBytes = bytes;
        break;
      }
    }
    expect(smallBytes, isNotNull);
    final smallInput = await File('${root.path}/small.zip').writeAsBytes(smallBytes!);
    final first = await providers.importWorkspaceOriginal(
      path: largeInput.path,
      name: _large,
      ownerId: '',
    );
    final second = await providers.importWorkspaceOriginal(
      path: smallInput.path,
      name: _small,
      ownerId: '',
    );
    expect(first.original!.sha256!.compareTo(second.original!.sha256!), lessThan(0));
    await providers.saveWorkspaceFile(
      const OxWorkspaceFile(path: _editable, content: _dotted),
      newCopy: true,
    );
  });
  await tester.pumpWidget(
    RepaintBoundary(
      key: _frame,
      child: OxApp(providers: providers, persistence: storage, router: router),
    ),
  );
  await tester.pumpAndSettle();
  await _tap(tester, find.text('便签与文件'));
  return providers;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, asset) in const [
      ('Noto Serif SC', 'assets/fonts/NotoSerifSC-Variable.ttf'),
      ('JetBrains Mono', 'assets/fonts/JetBrainsMono-Variable.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final changed = Completer<void>();
      void notice() {
        if (!changed.isCompleted) changed.complete();
      }

      binding.systemFonts.addListener(notice);
      try {
        final loader = FontLoader(family)..addFont(rootBundle.load(asset));
        await loader.load();
        await changed.future.timeout(const Duration(seconds: 10));
      } finally {
        binding.systemFonts.removeListener(notice);
      }
    }
  });

  for (final (platform, size, scale, description) in const [
    (TargetPlatform.android, Size(320, 640), 1.8, '手机窄屏'),
    (TargetPlatform.linux, Size(640, 480), 1.0, '桌面短窗'),
  ]) {
    testWidgets('共同正文命中时可找到两份 ZIP（$description）', (tester) async {
      final providers = await _openSearch(tester, size: size, textScale: scale);
      if (platform == TargetPlatform.android) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      }
      await _type(tester, _common);
      await _waitFor(tester, _result(_large));
      final db = sqlite3.open(
        '${providers.persistence!.filePath}.workspace-search-v1.sqlite3',
        mode: OpenMode.readOnly,
      );
      try {
        expect(db.select('SELECT count(*) AS n FROM documents').single['n'], 2);
        expect(db.select('SELECT count(*) AS n FROM sections').single['n'], 242);
      } finally {
        db.close();
      }
      expect(_result(_small), findsOneWidget);
      expect(_result(_large), findsNWidgets(59));
      expect(find.text('已显示 60 条').hitTestable(), findsOneWidget);
      expect(find.text('共 60 条'), findsNothing);
      final more = find.text('查看更多');
      expect(more.hitTestable(), findsOneWidget);
      if (platform == TargetPlatform.android) {
        expect(tester.widget<EditableText>(_input).focusNode.hasPrimaryFocus, isTrue);
        await tester.testTextInput.receiveAction(TextInputAction.search);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(tester.widget<EditableText>(_input).focusNode.hasPrimaryFocus, isFalse);
      }

      await _openPassage(
        tester,
        _result(_small),
        file: _small,
        section: 0,
        query: _common,
        original: _unique,
      );
      await _backToResults(tester, _common);
      await _returnToPager(tester, _result(_small), '已显示 60 条');

      final lastPage = platform == TargetPlatform.android ? 2 : 5;
      for (var page = 2; page <= lastPage; page++) {
        await _tap(tester, more);
        await _waitFor(tester, find.text('第 $page 页 · ${page == 5 ? 2 : 60} 条'));
        expect(_result(_small), findsNothing);
      }
      if (platform == TargetPlatform.android) {
        final sixty = find.textContaining('北岸第 60 段', findRichText: true);
        await _openPassage(
          tester,
          sixty,
          file: _large,
          section: 59,
          query: _common,
          original: '北岸第 60 段',
        );
        await _backToResults(tester, _common);
        await _returnToPager(tester, sixty, '第 2 页 · 60 条');
      } else {
        expect(more, findsNothing);
        final last = find.textContaining('北岸第 241 段', findRichText: true);
        await _openPassage(
          tester,
          last,
          file: _large,
          section: 240,
          query: _common,
          original: '北岸第 241 段',
        );
        await _backToResults(tester, _common);
        await _returnToPager(tester, last, '第 5 页 · 2 条');
      }
      await _tap(tester, find.text('上一页'));
      await _waitFor(tester, find.text(lastPage == 5 ? '第 4 页 · 60 条' : '已显示 60 条'));
      await _type(tester, _unique);
      await _waitFor(tester, find.text('共 1 条'));
      expect(more, findsNothing);
      expect(find.text('上一页'), findsNothing);
      expect(_result(_small), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('扩展查询仍匹配两个 ZIP 成员中的 I、i 与 İ', (tester) async {
    await _openSearch(tester, size: const Size(680, 500), textScale: 1);
    for (final query in ['iz', 'izm', 'izmir', 'İzm']) {
      await _type(tester, query);
      await _waitFor(tester, _result(_small));
      expect(_result(_editable), findsOneWidget);
      expect(_result(_large), findsOneWidget, reason: query);
      if (query == 'izmir' || query == 'İzm') {
        await _openPassage(
          tester,
          _result(_large),
          file: _large,
          section: 0,
          query: query,
          original: _dotted,
          highlighted: _dotted.substring(0, query.length),
        );
        await _backToResults(tester, query);
      }
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
