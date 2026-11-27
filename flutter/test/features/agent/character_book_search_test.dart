import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_character_book.dart';
import 'package:orionekox/core/services/agents/ox_standalone_character_book.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/character_book_sheet.dart';

Finder _action(String label) => find.byWidgetPredicate(
  (widget) => widget is OxIconButton && widget.semanticLabel == label,
);

Finder _useEntry(int number) => find.byWidgetPredicate(
  (widget) =>
      widget is OxSwitch &&
      widget.semanticLabel?.startsWith('此 Agent 使用条目 $number，') == true,
);

Finder _excerpt(String text) => find.byWidgetPredicate(
  (widget) => widget is OxSearchHighlight && widget.text.contains(text),
);

Future<void> _open(
  WidgetTester tester,
  OxCharacterBook book, {
  Future<bool> Function(int, bool)? onChange,
}) async {
  tester.view.physicalSize = const Size(360, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = OxAppProviders();
  addTearDown(app.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(1.3)),
        child: OxThemeHost(controller: app.themeController, child: child!),
      ),
      home: Scaffold(
        body: CharacterBookTile(
          book: book,
          enabled: true,
          pausedEntries: const {},
          onEntryChanged: onChange,
        ),
      ),
    ),
  );
  await tester.tap(find.text('角色书'));
  await tester.pumpAndSettle();
  expect(find.byType(TextField), findsNothing);
  await tester.tap(_action('查找词条'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('卡内词条检索原字段与原索引，窄屏键盘上方可展开、暂停和退出', (tester) async {
    final content = '门口外有青苔。' * 12 + '船头刻着🪶[L.3]。';
    final book = OxCharacterBook.fromStored(
      jsonEncode({
        'data': {
          'character_book': {
            'name': '码头志',
            'entries': [
              {
                'name': '摆渡人',
                'keys': ['早班'],
                'content': '头班渡船',
                'enabled': true,
              },
              null,
              {
                'name': '摆渡人',
                'comment': '夜班备注',
                'keys': ['SunSet'],
                'selective': true,
                'secondary_keys': ['蓝线', 'Blue'],
                'content': content,
                'enabled': true,
              },
            ],
          },
        },
      }),
    )!;
    final changes = <(int, bool)>[];
    await _open(
      tester,
      book,
      onChange: (index, enabled) async {
        changes.add((index, enabled));
        return true;
      },
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    Future<void> query(String value) async {
      await tester.enterText(find.byType(TextField), value);
      await tester.pumpAndSettle();
    }

    final inputTop = tester.getTopLeft(find.byType(TextField)).dy;
    await query('摆渡人');
    expect(find.text('2 条匹配'), findsOneWidget);
    await query('sunset');
    expect(_excerpt('关键词 · SunSet'), findsOneWidget);
    await query('夜班备注');
    expect(_excerpt('备注 · 夜班备注'), findsOneWidget);
    await query('blue');
    expect(_excerpt('辅助关键词 · Blue').hitTestable(), findsOneWidget);
    expect(_useEntry(1), findsNothing);
    final action = _useEntry(3);
    expect(action.hitTestable(), findsOneWidget);
    expect(tester.getRect(action).bottom, lessThan(440));
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(changes, [(2, false)]);
    expect(find.text('条目 3 · 已为此 Agent 暂停'), findsOneWidget);
    await query('[L.3]');
    expect(_excerpt('正文 · …'), findsOneWidget);
    final passage = tester.widget<OxSearchHighlight>(_excerpt('🪶[L.3]'));
    expect(passage.text.length, lessThan(content.length));
    await tester.tap(find.text('摆渡人', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text(content), findsOneWidget);
    await query('[Lz3]');
    expect(find.text('没有匹配的词条'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(TextField)).dy, inputTop);
    await tester.tap(_action('返回词条列表').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(_action('查找词条').hitTestable(), findsOneWidget);
    await tester.tap(_action('关闭面板').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('角色书 · 码头志'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('长 World Info 保持书中顺序、原辅助条件和只读条目，快速改词仅显示当前结果', (tester) async {
    final source = OxStandaloneBookSource.read(
      '航路.json',
      jsonEncode({
        'entries': {
          '94': {
            'comment': '浮标',
            'key': ['Red'],
            'keysecondary': ['Blue'],
            'selectiveLogic': 2,
            'content': '外港的坐标。',
          },
          '4': {
            'comment': '浮标',
            'key': ['Red'],
            'keysecondary': ['Gold'],
            'disable': true,
            'content': '旧版航路。' * 10500,
          },
          '56': {
            'comment': '候潮点',
            'key': ['Red'],
            'content': '第二泊位。',
          },
        },
      }),
    );
    final book = source.book!;
    final changes = <(int, bool)>[];
    await _open(
      tester,
      book,
      onChange: (index, value) async {
        changes.add((index, value));
        return true;
      },
    );
    Future<void> ready(String text) async {
      for (var i = 0; i < 80 && find.text(text).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump();
      }
      expect(find.text(text), findsOneWidget);
    }

    final field = find.byType(TextField);
    await tester.enterText(field, 'Red');
    await tester.enterText(field, 'blUE');
    await ready('1 条匹配');
    expect(_excerpt('辅助关键词 · Blue'), findsOneWidget);
    expect(_useEntry(1), findsNothing);
    await tester.tap(find.text('浮标', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('NOT ANY（全部未命中）'), findsOneWidget);
    await tester.tap(_useEntry(3));
    await tester.pumpAndSettle();
    expect(changes, [(2, false)]);
    expect(book.match(['Red Blue'], {}).hits.map((h) => h.entry.index), [1]);
    expect(
      book
          .match(['Red'], {}, pausedEntries: {2})
          .hits
          .map((h) => h.entry.index),
      [1],
    );
    await tester.enterText(field, 'Gold');
    await ready('条目 1 · 原书已停用');
    expect(_excerpt('辅助关键词 · Gold'), findsOneWidget);
    expect(_useEntry(1), findsNothing);
    expect(_useEntry(3), findsNothing);
    await tester.enterText(field, 'Red');
    await tester.tap(_action('返回词条列表'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('面板内暂停后能直接换书，确认期间其他编辑不能被覆盖', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 920);
    addTearDown(tester.view.reset);
    final app = OxAppProviders();
    addTearDown(app.dispose);
    app.upsertAgent(
      OxAgentSummary(
        id: 'pilot',
        name: '引航员',
        characterBookEnabled: true,
        characterCardJson: jsonEncode({
          'data': {
            'character_book': {
              'name': '潮窗',
              'entries': [
                {
                  'name': '堤',
                  'keys': ['hill'],
                  'content': '上坡',
                  'enabled': true,
                },
                {
                  'name': '滩',
                  'keys': ['Blue'],
                  'content': '落水',
                  'enabled': true,
                },
              ],
            },
          },
        }),
      ),
    );
    final dir = Directory.systemTemp.createTempSync('chart_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = File('${dir.path}/新航路.json')
      ..writeAsStringSync(
        jsonEncode({
          'entries': {
            '5': {
              'key': ['low'],
              'content': '低水位',
            },
          },
        }),
      );
    const channel = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickFiles');
      return [source.path];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            OxThemeHost(controller: app.themeController, child: child!),
        home: AgentDetailPage(providers: app, agentId: 'pilot'),
      ),
    );
    Future<void> searchPauseAndChoose() async {
      final tile = find.text('角色书');
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(_action('查找词条'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'blue');
      await tester.pumpAndSettle();
      await tester.tap(_useEntry(2));
      await tester.pumpAndSettle();
      expect(app.activeAgentById('pilot')!.pausedBookEntries, {1});
      await tester.tap(_action('返回词条列表'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('导入独立角色书'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 60 && find.text('导入并启用').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.pumpAndSettle();
      expect(find.text('导入并启用'), findsOneWidget);
    }

    await searchPauseAndChoose();
    final current = app.activeAgentById('pilot')!;
    expect(await app.saveCharacterBookEntryUse(current, 1, true), isTrue);
    await tester.tap(find.text('导入并启用'));
    await tester.pumpAndSettle();
    expect(app.activeAgentById('pilot')!.standaloneBook, isNull);
    await searchPauseAndChoose();
    await tester.tap(find.text('导入并启用'));
    await tester.pumpAndSettle();
    final saved = app.activeAgentById('pilot')!;
    expect(saved.characterBook!.name, '新航路');
    expect(saved.pausedCharacterBookEntries, {1});
    expect(saved.pausedBookEntries, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
