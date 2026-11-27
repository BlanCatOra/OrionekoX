import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_character_book.dart';
import 'package:orionekox/core/services/agents/ox_standalone_character_book.dart';
import 'package:orionekox/features/agent/character_book_sheet.dart';

Map<String, dynamic> filterRow(
  int mode, {
  List<String> keys = const ['Reed'],
  List<String> secondary = const ['Blue', 'Gold'],
  bool selective = true,
  bool sensitive = true,
  bool constant = false,
  bool disable = false,
  int order = 100,
  String? body,
}) => {
  'key': keys,
  'keysecondary': secondary,
  'selectiveLogic': mode,
  'selective': selective,
  'content': body ?? '设定 $mode',
  'caseSensitive': sensitive,
  'disable': disable,
  'constant': constant,
  'position': 0,
  'order': order,
  'probability': 100,
};
OxCharacterBook world(List<Map<String, dynamic>> rows) =>
    OxStandaloneBookSource.read(
      '河闸.json',
      jsonEncode({
        'entries': {for (final (i, row) in rows.indexed) '$i': row},
      }),
    ).book!;

void main() {
  test('原生 World Info 四种辅助词模式同查最近两条正文，并如实标明命中或未命中', () {
    final b = world([
      for (final i in [0, 1, 2, 3]) filterRow(i),
    ]);
    List<int> ids(List<String> recent) =>
        b.match(recent, {}).hits.map((h) => h.entry.index).toList();
    expect(ids(['Reed']), [1, 2]);
    expect(ids(['Reed Blue']), [0, 1]);
    expect(ids(['Reed Gold']), [0, 1]);
    expect(ids(['Reed Blue Gold']), [0, 3]);
    expect(ids(['Blue Gold']), isEmpty);
    expect(ids(['reed Blue Gold']), isEmpty);
    expect(ids(['Reed blue gold']), [1, 2]);
    expect(ids(['Reed Blue', '旧文有 Gold']), [0, 3]);
    expect(ids(['Reed Blue', '旧文', '更旧才有 Gold']), [0, 1]);
    final some = b.match(['Reed Blue'], {});
    expect(some.sources.first, contains('AND ANY · 命中「Blue」'));
    expect(some.sources.last, contains('NOT ALL · 未命中「Gold」'));
    final none = b.match(['Reed'], {});
    expect(none.sources.last, contains('NOT ANY · 2 个辅助词全部未命中'));
    expect(
      b.match(['Reed Blue Gold'], {}).sources.last,
      contains('AND ALL · 2 个辅助词全部命中'),
    );
    final insensitive = world([
      for (final i in [0, 1, 2, 3]) filterRow(i, sensitive: false),
    ]);
    expect(
      insensitive.match(['rEEd blUE GOld'], {}).hits.map((h) => h.entry.index),
      [0, 3],
    );
  });

  test('无辅助词或关闭筛选只看主词，空字符串与空列表分别处理，原生常驻忽略关键词', () {
    for (final rows in [
      [
        for (final i in [0, 1, 2, 3, 9]) filterRow(i, secondary: []),
      ],
      [
        for (final i in [0, 1, 2, 3, 9]) filterRow(i, selective: false),
      ],
    ]) {
      final b = world(rows);
      expect(b.match(['Reed'], {}).hits, hasLength(5));
      expect(b.match(['Blue Gold'], {}).hits, isEmpty);
      expect(b.entries.every((e) => e.worldInfoFilter == null), true);
    }
    final emptyString = world([
      for (final i in [0, 1, 2, 3]) filterRow(i, secondary: ['']),
    ]);
    expect(emptyString.match(['Reed'], {}).hits.map((h) => h.entry.index), [
      1,
      2,
    ]);
    expect(
      emptyString.match(['Reed'], {}).sources.first,
      contains('未命中「空字符串」'),
    );
    final b = world([
      for (final i in [0, 1, 2, 3]) filterRow(i, keys: [], constant: true),
      filterRow(2, disable: true),
      filterRow(1, keys: []),
      filterRow(9),
      filterRow(9, constant: true),
      {...filterRow(3), 'vectorized': true},
    ]);
    expect(b.match(['未提主词'], {}).hits.map((h) => h.entry.index), [
      0,
      1,
      2,
      3,
      7,
    ]);
    expect(
      b
          .match(['Reed'], {}, pausedEntries: {0, 7})
          .hits
          .map((h) => h.entry.index),
      [1, 2, 3],
    );
    expect(b.entries[4].inactiveReason, '原书已停用');
    expect(b.entries[5].inactiveReason, '缺少关键词');
    expect(b.entries[6].inactiveReason, contains('未支持'));
    expect(b.entries[8].inactiveReason, contains('未支持'));
  });

  test('辅助词过滤在预算选择之前，暂停和未命中的高优先级条目不占用余量', () {
    final high = 'H' * 6000, low = 'L' * 2600;
    final b = world([
      filterRow(3, order: 200, body: high),
      filterRow(0, order: 100, body: low),
    ]);
    final yes = b.match(['Reed Blue Gold'], {});
    expect(yes.hits.single.text, high);
    expect(yes.omitted, 1);
    for (final result in [
      b.match(['Reed Blue'], {}),
      b.match(['Reed Blue Gold'], {}, pausedEntries: {0}),
    ]) {
      expect(result.hits.single.text, low);
      expect(result.omitted, 0);
    }
  });

  test('角色卡标准继续按任一辅助词匹配，独立 Character Book 扩展不借用原生规则', () {
    final canonical = {
      'keys': ['Reed'],
      'secondary_keys': ['Blue', 'Gold'],
      'selective': true,
      'content': '标准词条',
      'enabled': true,
      'insertion_order': 100,
      'selectiveLogic': 2,
    };
    final b = OxCharacterBook.read({
      'entries': [canonical],
    })!;
    expect(b.match(['Reed'], {}).hits, isEmpty);
    expect(b.match(['Reed Blue'], {}).sources.single, contains('辅助词「Blue」'));
    final book = OxStandaloneBookSource.read(
      '标准.json',
      jsonEncode({
        'spec': 'lorebook_v3',
        'data': {
          'entries': [
            {
              ...canonical,
              'extensions': {'selectiveLogic': 2},
            },
          ],
        },
      }),
    );
    expect(book.book!.entries.single.inactiveReason, contains('未支持'));
    expect(book.book!.match(['Reed'], {}).hits, isEmpty);
  });
  testWidgets('角色书条目展开后显示实际辅助条件和作者声明的词', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 1000);
    addTearDown(tester.view.reset);
    final app = OxAppProviders();
    addTearDown(app.dispose);
    final b = world([for (var i = 0; i < 4; i++) filterRow(i)]);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            OxThemeHost(controller: app.themeController, child: child!),
        home: Scaffold(
          body: CharacterBookTile(
            book: b,
            enabled: true,
            pausedEntries: const {},
          ),
        ),
      ),
    );
    await tester.tap(find.text('角色书'));
    await tester.pumpAndSettle();
    final labels = [
      'AND ANY（至少命中一个）',
      'NOT ALL（至少有一个未命中）',
      'NOT ANY（全部未命中）',
      'AND ALL（全部命中）',
    ];
    for (final (i, label) in labels.indexed) {
      final title = find.text('条目 ${i + 1}');
      await tester.ensureVisible(title);
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(find.text('辅助关键词 · $label\nBlue、Gold'), findsOneWidget);
      await tester.tap(title);
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });
}
