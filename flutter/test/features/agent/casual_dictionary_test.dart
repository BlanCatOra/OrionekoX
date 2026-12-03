import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_casual_dictionary.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/casual_dictionary_sheet.dart';

const _raw = '''
# 示例文件
未收录的序言。
### 1. 云上散步／借双翅膀
- **含义**：想和朋友一起出去走走。
- **关键词**：放晴、周末去散步
- **应用场景**：朋友相邀
- **代表情绪**：期待
- **示例**：
  - user：明早出门走走
  - char：只供预览的示例内容。
### 2. 散步
含义：字面含义。
### 3. Pop
含义：惊喜。
### 4. 嗯
含义：认同。
''';

void main() {
  test('词库按具体短语和词界匹配，限制数量并省略前言和示例', () {
    final d = OxCasualDictionary.read('\uFEFF${_raw.replaceAll('\n', '\r\n')}');
    expect(d.entries.length, 4);
    expect(d.entries.first.contains('只供预览'), isTrue);
    expect(d.match('我想借双翅膀'), contains('朋友相邀'));
    expect(d.match('终于放晴了'), contains('期待'));
    final byExample = d.match('明早出门走走吧');
    expect(byExample, contains('云上散步'));
    expect(byExample, isNot(contains('序言')));
    expect(byExample, isNot(contains('只供预览')));
    expect(d.match('嗯嗯 popcorn 散步机'), '');
    expect(d.match('嗯'), contains('认同'));
    final match = d.match('周末去散步，pop! 散步');
    expect(jsonDecode(match), hasLength(2));
    expect(match, contains('惊喜'));
    expect(match, isNot(contains('字面含义')));
    final specific = OxCasualDictionary.read('$_raw\n### 借双翅膀\n含义：单列词条');
    expect(specific.match('借双翅膀'), contains('单列词条'));
    final long = OxCasualDictionary.read('### 词条\n含义：${'🌱' * 1000}');
    expect(long.match('词条').length, lessThan(200));
    expect(OxCasualDictionary.read('').match('刚下班'), isNotEmpty);
  });

  test('格式错误或超限不静默截断', () {
    for (final raw in [
      ' ',
      '含义：孤立字段',
      '$_raw\n### 5. 少写一行',
      '$_raw\n### POP\n含义：重复',
      '$_raw\n含义：重复',
      '$_raw\u0000',
      '中' * 180000,
    ]) {
      expect(() => OxCasualDictionary.read(raw), throwsFormatException);
    }
  });

  testWidgets('词库导入可查找、取消和确认，版本冲突及无效文件不会覆盖原设置', (tester) async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final p = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    addTearDown(p.dispose);
    OxPromptModule module(OxAppProviders provider) =>
        provider.promptModules.singleWhere((m) => m.id == 'mod_casual_chat');
    final file = File('${dir.path}/words.MD')..writeAsStringSync(_raw);
    const channel = MethodChannel('orionekox/file_picker');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'pickFiles' ? [file.path] : null,
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: p.themeController,
          child: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showCasualDictionary(ctx, p),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).hitTestable());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 70 && !ok(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(ok(), isTrue);
      await tester.pumpAndSettle();
    }

    Future<void> pick() async {
      await tap('导入 Markdown');
      await until(() => find.text('确认替换').evaluate().isNotEmpty);
    }

    await tap('打开');
    await tester.pumpAndSettle();
    await pick();
    await tester.enterText(find.byType(EditableText), '只供预览');
    await tester.pumpAndSettle();
    expect(find.textContaining('1 条'), findsOneWidget);
    expect(module(p).dictionary, '');
    await tap('取消');
    expect(module(p).dictionary, '');
    await pick();
    await tap('确认替换');
    await until(() => module(p).dictionary == _raw);
    final fresh = OxAppProviders(persistence: p.persistence)..restoreFromDisk();
    addTearDown(fresh.dispose);
    expect(module(fresh).dictionary, _raw);
    file.writeAsStringSync('无词条');
    await tap('导入 Markdown');
    await until(() => find.textContaining('没有找到词条').evaluate().isNotEmpty);
    expect(module(p).dictionary, _raw);
    await tap('恢复内置');
    final before = module(p);
    bool? changed;
    p
        .setPromptModuleEnabled(before.id, !before.enabled)
        .then((v) => changed = v);
    await until(() => changed == true);
    await tap('确认恢复');
    await until(() => find.text('恢复内置').evaluate().isNotEmpty);
    expect(module(p).dictionary, _raw);
    await tap('恢复内置');
    await tap('确认恢复');
    await until(() => module(p).dictionary.isEmpty);
    expect(module(p).enabled, !before.enabled);
    expect(tester.takeException(), isNull);
  });
}
