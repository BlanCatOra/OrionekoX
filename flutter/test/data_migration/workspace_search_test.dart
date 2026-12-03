import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_search.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:orionekox/main.dart';

void main() {
  const one = OxWorkspaceFile(
    path: 'book.txt',
    sourceName: '藏本.txt',
    content: '第一本内容',
  );
  const two = OxWorkspaceFile(
    path: 'book (2).txt',
    sourceName: '藏本.txt',
    content: '第二本内容',
    previousVersion: '已废弃刻号',
    selectedExcerpt: '单独摘录',
  );
  const image = OxWorkspaceFile(path: 'cover.png', content: '禁止按正文匹配的图像');
  const missing = OxWorkspaceFile(
    path: 'lost.txt',
    status: OxWorkspaceStatus.noPermission,
    content: '失效内容',
  );

  test('原文下标支持字面量、大小写与增补字符，片段不会截出半个代理对', () {
    expect(OxSearchText.literal('iz').stringMatch('İZ'), 'İZ');
    final text = 'İ边页😀𐐀[K].txt';
    final match = OxSearchText.literal('𐐨[k].').firstMatch(text)!;
    expect(text.substring(match.start, match.end), '𐐀[K].');
    expect(OxSearchText.literal('[.]+').hasMatch('something'), isFalse);
    final row = '${'😀' * 30}目标${'😀' * 40}';
    final m = OxSearchText.literal('目标').firstMatch(row)!;
    final w = OxSearchText.window(row, m.start, m.end, before: 7, after: 5);
    final preview = row.substring(w.start, w.end);
    expect(preview.runes, isNot(contains(0xfffd)));
    expect(
      RegExp(r'[\uD800-\uDFFF]', unicode: true).hasMatch(preview),
      isFalse,
    );
    expect(
      OxSearchText.snippet(
        '前行\r\n当前目标\n次行',
        OxSearchText.literal('目标').firstMatch('前行\r\n当前目标\n次行'),
      ),
      '…当前目标\n次行',
    );
  });

  testWidgets('只查工作区的显示名、逻辑文件名和可读当前文本', (tester) async {
    final disk = Directory.systemTemp.createTempSync('ox-search-snapshot-');
    addTearDown(() => disk.deleteSync(recursive: true));
    final source = File('${disk.path}/sundial.txt')
      ..writeAsStringSync('只在物理原件');
    final store = OxWorkspaceStore();
    for (final file in [
      one,
      two,
      image,
      missing,
      OxWorkspaceFile(path: source.path, content: '已登记快照\n对照汉字'),
      const OxWorkspaceFile(path: 'wrapped.txt', content: '%PDF-1.7 假文本'),
      const OxWorkspaceFile(path: 'broken.txt', content: '\uD800非UTF正文'),
    ]) {
      store.upsert(file);
    }
    final search = OxWorkspaceSearch();
    addTearDown(store.dispose);
    addTearDown(search.dispose);
    Future<List<OxWorkspaceSearchHit>> query(String q) async {
      search.update(store, q);
      await tester.pump(const Duration(milliseconds: 125));
      return search.hits;
    }

    expect((await query('藏本.txt')).map((h) => h.file.path), [
      one.path,
      two.path,
    ]);
    expect((await query('book (2)')).single.file, same(two));
    final found = (await query('汉字')).single;
    expect(found.title, 'sundial.txt');
    expect(found.snippet, '…对照汉字');
    expect(found.file.content.substring(found.start!, found.end!), '汉字');
    for (final word in [
      '只在物理原件',
      disk.path,
      '已废弃刻号',
      '单独摘录',
      '图像',
      '失效内容',
      '假文本',
      '非UTF正文',
    ]) {
      expect(await query(word), isEmpty, reason: word);
    }
    for (final name in ['cover.png', 'lost.txt', 'wrapped.txt', 'broken.txt']) {
      final hit = (await query(name)).single;
      expect(hit.start, isNull);
      expect(hit.readable, isFalse);
      expect(hit.snippet, isEmpty);
    }
    final repeat = OxWorkspaceFile(
      path: '${disk.path}/another/book.txt',
      sourceName: '藏本.txt',
      content: '其他版',
    );
    store.upsert(repeat);
    final duplicates = await query('藏本.txt');
    expect(duplicates.map((h) => h.file.path).toSet(), hasLength(3));
    expect(duplicates.any((h) => h.location.contains(disk.path)), isFalse);
    expect(duplicates.map((h) => h.location).toSet(), hasLength(3));
  });

  testWidgets('快速查询和文件变化只发布最新结果，释放后迟到任务不通知', (tester) async {
    final store = OxWorkspaceStore()..upsert(one);
    final started = <String>[],
        snapshots = <String?>[],
        jobs = <Completer<List<OxWorkspaceSearchRow>>>[];
    final search = OxWorkspaceSearch(
      run: (q, docs) {
        started.add(q);
        snapshots.add(docs.single.text);
        final job = Completer<List<OxWorkspaceSearchRow>>();
        jobs.add(job);
        return job.future;
      },
    );
    int notifications = 0;
    search.addListener(() => notifications++);
    search.update(store, '旧');
    await tester.pump(const Duration(milliseconds: 125));
    search.update(store, '二');
    search.update(store, '三');
    store.updateContent(one.path, '最新正文');
    await tester.pump(const Duration(milliseconds: 125));
    expect(started, ['旧']);
    expect(search.hits, isEmpty);
    jobs[0].complete([
      (index: 0, snippet: '不应出现', readable: true, start: 0, end: 1),
    ]);
    await tester.pump();
    expect(started, ['旧', '三']);
    expect(snapshots.last, '最新正文');
    expect(search.hits, isEmpty);
    jobs[1].complete([
      (index: 0, snippet: '最新正文', readable: true, start: 0, end: 1),
    ]);
    await tester.pump();
    expect(search.hits.single.snippet, '最新正文');
    search.update(store, '三');
    await tester.pump(const Duration(milliseconds: 130));
    expect(started, hasLength(2));
    store.remove(one.path);
    expect(search.hits, isEmpty);
    expect(search.pending, isFalse);
    store.upsert(two);
    await tester.pump(const Duration(milliseconds: 125));
    search.dispose();
    final n = notifications;
    jobs[2].complete([]);
    await tester.pump();
    expect(notifications, n);
    store.dispose();
  });

  test('大文档通过独立计算查到末端，结果只携带命中小段', () async {
    const marker = '终端短句';
    final text = '${'古籍｜' * 700000}\n末行 $marker 👋';
    final store = OxWorkspaceStore()
      ..upsert(OxWorkspaceFile(path: 'split.txt', content: text));
    final search = OxWorkspaceSearch();
    addTearDown(store.dispose);
    addTearDown(search.dispose);
    final done = Completer<void>();
    search.addListener(() {
      if (!search.pending && !done.isCompleted) done.complete();
    });
    search.update(store, marker);
    await done.future.timeout(const Duration(seconds: 10));
    final hit = search.hits.single;
    expect(hit.start, text.indexOf(marker));
    expect(hit.snippet, '…末行 $marker 👋');
    expect(hit.snippet.length, lessThan(90));
  });

  testWidgets('从两层导航打开同名长文的当前匹配，返回保留查询并反映修改与移除', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-search-route-');
    addTearDown(() => dir.deleteSync(recursive: true));
    const needle = '第 K 号 [42]';
    final long = '${'书卷\n' * 11800}中段旁注 $needle，检验天球。\n${'尾行\n' * 100}附录 $needle，核对终页。';
    final second = two.copyWith(content: long, previousVersion: '旧本 $needle');
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    disk.saveSync({
      'onboardingCompleted': true,
      'firstSetupPending': false,
      'workspaceStore': {
        'files': [one.toJson(), second.toJson(), image.toJson()],
      },
      'homeAppsStore': {
        'apps': [
          {'id': 'note', 'type': 'note', 'title': '便签集', 'content': '笔记本签贴'},
        ],
      },
    });
    final router = OxRouter()
      ..pushSubRoute(OxSubRouteId.about)
      ..pushSubRoute(OxSubRouteId.search);
    addTearDown(router.dispose);
    tester.view.physicalSize = const Size(412, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(OxApp(persistence: disk, router: router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('便签与文件'));
    await tester.pumpAndSettle();
    Future<void> type(String q) async {
      await tester.enterText(find.byType(TextField), q);
      await tester.pump(const Duration(milliseconds: 180));
      await tester.pumpAndSettle();
    }

    await type('第 k 号 [42]');
    final line = find.textContaining('检验天球', findRichText: true);
    expect(line, findsOneWidget);
    await tester.tap(line);
    await tester.pumpAndSettle();
    final view = tester.widget<WorkspacePage>(find.byType(WorkspacePage));
    final store = view.providers!.workspaceStore;
    expect(view.searchHit!.file.path, two.path);
    final selected = tester
        .widgetList<OxListTile>(find.byType(OxListTile))
        .where((tile) => tile.selected);
    expect(selected.single.title, two.path);
    final preview = tester.widget<SelectableText>(
      find.byType(SelectableText).first,
    );
    final span = preview.textSpan!;
    expect(span.toPlainText(), contains(needle));
    expect(span.toPlainText(), isNot(contains('旧本')));
    expect(span.toPlainText().length, lessThan(430));
    expect(
      span.children!.whereType<TextSpan>().any(
        (s) => s.text == needle && s.style?.backgroundColor != null,
      ),
      isTrue,
    );
    expect(find.byType(SelectableText).first.hitTestable(), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('下一处匹配'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(tester.widget<SelectableText>(find.byType(SelectableText).first).textSpan!.toPlainText(),
        contains('核对终页'));
    await tester.tap(find.text('从头查看'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SelectableText>(find.byType(SelectableText).first)
          .textSpan!
          .toPlainText(),
      startsWith('书卷'),
    );
    final pages = StringBuffer();
    String currentText() =>
        tester.widget<SelectableText>(find.byType(SelectableText).first).textSpan!.toPlainText();
    pages.write(currentText());
    while (!currentText().endsWith('核对终页。')) {
      await tester.ensureVisible(find.byTooltip('文件下一页'));
      await tester.tap(find.byTooltip('文件下一页'));
      await tester.pumpAndSettle();
      pages.write(currentText());
    }
    expect(pages.toString(), long);
    await Scrollable.ensureVisible(tester.element(find.text('定位匹配处')), alignment: 0.5);
    await tester.pumpAndSettle();
    expect(find.text('定位匹配处').hitTestable(), findsOneWidget);
    await tester.tap(find.text('定位匹配处'));
    await tester.pumpAndSettle();
    expect(find.text('从头查看'), findsOneWidget);
    expect(find.text('2 / 2'), findsOneWidget);
    expect(
      tester
          .widget<SelectableText>(find.byType(SelectableText).first)
          .textSpan!
          .toPlainText(),
      contains(needle),
    );
    store.updateContent(two.path, '修订后的刻号');
    await tester.pumpAndSettle();
    expect(find.textContaining('当前版本已更新'), findsOneWidget);
    expect(
      tester
          .widget<SelectableText>(find.byType(SelectableText).first)
          .textSpan!
          .toPlainText(),
      '修订后的刻号',
    );
    await tester.tap(find.byType(OxTopBarBackAction).first);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '第 k 号 [42]',
    );
    expect(find.textContaining('未找到'), findsOneWidget);
    await type('修订后');
    await tester.tap(find.textContaining('修订后的刻号', findRichText: true));
    await tester.pumpAndSettle();
    store.remove(two.path);
    await tester.pumpAndSettle();
    expect(find.text('这个工作区文件已移除。'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('未找到'), findsOneWidget);
    await type('笔记本签贴');
    await tester.tap(find.text('便签集', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('编辑便笺'), findsOneWidget);
    expect(find.text('笔记本签贴'), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '笔记本签贴');
    expect(tester.takeException(), isNull);
  });

  testWidgets('同名桌面便笺按正文准确打开，编辑与移除后回到原搜索位置', (tester) async {
    tester.view.physicalSize = const Size(1100, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final root = Directory.systemTemp.createTempSync('ox-note-search-');
    addTearDown(() => root.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${root.path}/state.json');
    disk.saveSync({'onboardingCompleted': true});
    final providers = OxAppProviders(persistence: disk);
    final router = OxRouter();
    addTearDown(providers.dispose);
    addTearDown(router.dispose);
    final notes = providers.homeAppsStore;
    notes.add(const OxHomeApp(id: 'a', type: OxHomeAppType.note, title: '记录', content: '潮汐'));
    notes.add(const OxHomeApp(id: 'b', type: OxHomeAppType.note, title: '记录', content: '林间\n晨雾'));
    providers.persistNow();
    await tester.pumpWidget(OxApp(providers: providers, persistence: disk, router: router));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    final entry = router.activeSubEntry;
    final page = find.byType(SearchPage);
    final pageElement = tester.element(page);
    final query = find.descendant(of: page, matching: find.byType(EditableText));
    await tester.tap(find.text('便签与文件'));
    await tester.enterText(query, '晨雾');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('编辑便笺'), findsOneWidget);
    final body = find.byWidgetPredicate((w) => w is EditableText && w.maxLines == 6);
    expect(tester.widget<EditableText>(body).controller.text, '林间\n晨雾');
    notes.updateApp(notes.apps.last.copyWith(span: 2));
    await tester.enterText(body, '晨雾渐散');
    await tester.tap(find.text('保存便笺'));
    await tester.pumpAndSettle();
    expect(notes.apps.first.content, '潮汐');
    expect((notes.apps.last.content, notes.apps.last.span), ('晨雾渐散', 2));
    final stored = (disk.loadSync()!['homeAppsStore'] as Map)['apps'] as List;
    expect(stored.last['content'], '晨雾渐散');
    expect(router.activeSubEntry, same(entry));
    expect(tester.element(page), same(pageElement));
    expect(tester.widget<EditableText>(query).controller.text, '晨雾');
    expect(tester.widget<EditableText>(query).focusNode.hasPrimaryFocus, isTrue);
    await tester.tap(find.text('记录', findRichText: true));
    await tester.pumpAndSettle();
    notes.remove('b');
    providers.persistNow();
    await tester.tap(find.text('保存便笺'));
    await tester.pumpAndSettle();
    expect(find.text('便笺已移除'), findsOneWidget);
    expect(tester.widget<EditableText>(body).controller.text, '晨雾渐散');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(entry));
    expect(find.textContaining('未找到'), findsOneWidget);
    expect(notes.apps.map((n) => n.id), ['a']);
    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.linux}));

  testWidgets('全局搜索打开的文件保存后可用 Esc 和 Alt+左键返回', (tester) async {
    tester.view.physicalSize = const Size(1140, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = OxRouter();
    final providers = OxAppProviders();
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    const file = OxWorkspaceFile(path: 'tide.txt', content: '潮汐记录。');
    const comparison = OxWorkspaceFile(path: 'lake.txt', content: '湖泊记录。');
    final store = providers.workspaceStore;
    store.upsert(file);
    store.upsert(comparison);
    await tester.pumpWidget(OxApp(router: router, providers: providers));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    final entry = router.activeSubEntry;
    expect(entry?.subRoute, OxSubRouteId.search);
    final page = find.byType(SearchPage);
    final pageElement = tester.element(page);
    final search = find.descendant(of: page, matching: find.byType(EditableText));
    final workspace = find.byType(WorkspacePage);
    await tester.tap(find.text('便签与文件'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(search).focusNode.hasPrimaryFocus, isTrue);
    tester.testTextInput.enterText('潮汐记录');
    await tester.pumpAndSettle();

    Future<void> openFile() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(tester.widget<WorkspacePage>(workspace).searchHit?.file.path, file.path);
    }

    Future<void> altLeft() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
    }

    void expectSearch(String query) {
      expect(workspace, findsNothing);
      expect(router.activeSubEntry, same(entry));
      expect(tester.element(page), same(pageElement));
      final input = tester.widget<EditableText>(search);
      expect(input.controller.text, query);
      expect(input.focusNode.hasPrimaryFocus, isTrue);
    }

    await openFile();
    await tester.tap(find.text('编辑副本'));
    await tester.pumpAndSettle();
    final editor = find.descendant(
      of: workspace,
      matching: find.byWidgetPredicate(
        (widget) => widget is EditableText && !widget.readOnly,
      ),
    );
    const revised = '潮汐记录。新增夜间观测。';
    await tester.enterText(editor, revised);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await altLeft();
    expect(tester.widget<EditableText>(editor).controller.text, revised);
    expect(store.byPath(file.path), same(file));

    await tester.tap(find.text('保存版本'));
    await tester.pumpAndSettle();
    expect(editor, findsNothing);
    expect(store.byPath(file.path)?.content, revised);
    expect(store.byPath(file.path)?.previousVersion, file.content);
    expect(store.byPath(comparison.path), same(comparison));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expectSearch('潮汐记录');

    await openFile();
    final preview = tester.widget<SelectableText>(find.byType(SelectableText).first);
    expect(preview.textSpan?.toPlainText() ?? preview.data, contains('新增夜间观测'));
    await altLeft();
    expectSearch('潮汐记录');

    await openFile();
    await tester.tap(find.byType(OxTopBarBackAction).first);
    await tester.pumpAndSettle();
    expectSearch('潮汐记录');
    tester.testTextInput.enterText('新增夜间观测');
    await tester.pumpAndSettle();
    expectSearch('新增夜间观测');
    await openFile();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: const TargetPlatformVariant({TargetPlatform.linux}));
}
