import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_search.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/search/search_page.dart';

import '../../data_migration/synthetic_keyed_vault.dart';

const _composed = 'café';
const _decomposed = 'cafe\u0301';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('等价查询返回原文 UTF-16 范围，兼容字与无重音写法保持区别', () {
    for (final (composed, decomposed) in [
      (_composed, _decomposed),
      ('각', '\u1100\u1161\u11a8'),
      ('à\u0315', 'a\u0315\u0300'),
      ('豈録', '\uf900録'),
    ]) {
      const prefix = '原文😀 | ';
      final subject = prefix + decomposed + ' · ' + composed;
      final second = prefix.length + decomposed.length + 3;
      for (final query in [composed, decomposed]) {
        final pattern = OxSearchText.literal(query);
        final matches = pattern.allMatches(subject).toList();
        expect(matches.map((m) => (m.start, m.end, m.group(0))), [
          (prefix.length, prefix.length + decomposed.length, decomposed),
          (second, subject.length, composed),
        ]);
        expect(pattern.firstMatch(subject)!.input, subject);
        expect(pattern.matchAsPrefix(subject, second)?.group(0), composed);
        expect(
          pattern.allMatches(subject, prefix.length + 1).single.start,
          second,
        );
      }
    }
    expect(OxSearchText.literal('cafe').hasMatch(_decomposed), isFalse);
    expect(OxSearchText.literal('cafe').hasMatch(_composed), isFalse);
    expect(OxSearchText.literal('Ａ').hasMatch('A'), isFalse);
    expect(OxSearchText.literal('[k]+').stringMatch('😀[K]+'), '[K]+');
    expect(
      OxSearchText.literal('istanbul').stringMatch('I\u0307stanbul'),
      'I\u0307stanbul',
    );
    final replaced = '😀 ' + _decomposed + ' & ' + _composed;
    expect(
      replaced.replaceAll(OxSearchText.literal(_composed), '标记'),
      '😀 标记 & 标记',
    );
  });

  test('长文多次定位在独立计算后仍命中对应的原文范围', () async {
    const row = '开头😀 cafe\u0301 / café\n';
    final text = row * 3700;
    expect(text.length, greaterThan(OxTextMatches.backgroundThreshold));
    final matches = await OxTextMatches.scanLong(text, _composed);
    final pattern = OxSearchText.literal(_composed);
    expect(matches.count, 7400);
    for (final index in [0, 1, 31, 32, 1193, 7399]) {
      final original = index.isEven ? _decomposed : _composed;
      final start = index ~/ 2 * row.length + row.indexOf(original);
      final hit = matches.at(text, pattern, index);
      expect(
        (hit.start, hit.end, hit.group(0)),
        (start, start + original.length, original),
      );
    }
  });

  test('工作区快照具备双向等价搜索及原文位置', () async {
    const prefix = '测量😀 ';
    final documents = [
      (name: 'first.txt', keyName: 'first.txt', text: prefix + _decomposed),
      (name: 'second.txt', keyName: 'second.txt', text: prefix + _composed),
    ];
    for (final query in [_composed, _decomposed]) {
      final rows = await searchWorkspaceText(query, documents);
      expect(rows.map((row) => row.index), [0, 1]);
      expect(rows.map((row) => row.start), everyElement(prefix.length));
      expect(rows.map((row) => row.end), [
        prefix.length + _decomposed.length,
        prefix.length + _composed.length,
      ]);
      expect(rows.map((row) => row.snippet), [
        prefix + _decomposed,
        prefix + _composed,
      ]);
    }
  });

  test('工作区归档沿用旧索引命中等价正文和成员名，显示原文', () async {
    final root = await Directory.systemTemp.createTemp('ox-unicode-index-');
    addTearDown(() => root.delete(recursive: true));
    final app = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: root.path + '/state.json',
        vaultClient: SyntheticKeyedVault(),
      ),
    );
    addTearDown(app.dispose);
    final bundle = Archive()
      ..add(ArchiveFile.string('one.txt', '钢笔😀 cafe\u0301'))
      ..add(ArchiveFile.string('two.txt', '涂料😀 café'))
      ..add(ArchiveFile.string('cafe\u0301-plan.txt', '检查数量'));
    final path = File(root.path + '/papers.zip');
    await path.writeAsBytes(ZipEncoder().encodeBytes(bundle));
    final file = await app.importWorkspaceOriginal(
      path: path.path,
      name: 'papers.zip',
      ownerId: '',
    );
    final index = app.workspaceDocumentIndex!;
    await index.preview(file);
    for (final query in [_composed, _decomposed]) {
      final found = await index.search([file], query);
      expect(
        found.map((hit) => hit.memberPath),
        unorderedEquals(['one.txt', 'two.txt', 'cafe\u0301-plan.txt']),
      );
      expect(
        found.singleWhere((hit) => hit.memberPath == 'one.txt').snippet,
        contains(_decomposed),
      );
      expect(
        found.singleWhere((hit) => hit.memberPath == 'two.txt').snippet,
        contains(_composed),
      );
    }
    expect(await index.search([file], 'cafe'), isEmpty);
    expect((await index.search([file], '涂料')).single.snippet, '涂料😀 café');
    expect(
      (await index.search([file], '检查数量')).single.memberPath,
      'cafe\u0301-plan.txt',
    );
  });

  testWidgets('会话搜索高亮两种原文写法并保留消息归属', (tester) async {
    final root = Directory.systemTemp.createTempSync('ox-unicode-search-');
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: root.path + '/state.json'),
    );
    final runtime = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    addTearDown(() {
      runtime.dispose();
      app.dispose();
      root.deleteSync(recursive: true);
    });
    runtime.createSession('航线备注');
    final sessionId = runtime.activeSessionId;
    runtime.messages.addAll([
      OxChatMessage(id: 'sketch', isUser: true, text: '摘要😀 cafe\u0301 今日'),
      OxChatMessage(id: 'edit', isUser: false, text: '确认😀 café 明日'),
    ]);
    SearchResultHit? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: SearchPage(
            providers: app,
            runtime: runtime,
            onNavigateHit: (hit) => opened = hit,
          ),
        ),
      ),
    );
    Finder result(String original) => find.byWidgetPredicate(
      (widget) => widget is OxSearchHighlight && widget.text.contains(original),
    );
    for (final query in [_composed, _decomposed]) {
      await tester.enterText(find.byType(EditableText).first, query);
      await tester.pumpAndSettle();
      for (final original in [_composed, _decomposed]) {
        final row = result(original);
        expect(row, findsOneWidget);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: row, matching: find.byType(RichText)),
        );
        final highlighted = <String?>[];
        paragraph.text.visitChildren((span) {
          if (span is TextSpan && span.style?.backgroundColor != null) {
            highlighted.add(span.text);
          }
          return true;
        });
        expect(highlighted, [original]);
      }
    }
    await tester.tap(result(_decomposed));
    await tester.pumpAndSettle();
    expect((opened?.sessionId, opened?.messageId), (sessionId, 'sketch'));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
