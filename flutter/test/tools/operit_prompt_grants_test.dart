import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_family.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';
import 'package:sqlite3/sqlite3.dart';

const archiveChannel = MethodChannel('orionekox/file_picker');
const scriptChannel = MethodChannel('orionekox/operit_script');
const hookA = 'bookshelf.reading-notes.format_long_excerpt',
    hookB = 'bookshelf.reading-notes.format_quotation';
const script =
    '''
ToolPkg.registerPromptFinalizeHook({id: "$hookA", function: () => null});
ToolPkg.registerPromptFinalizeHook({id: "$hookB", function: () => null});
ToolPkg.registerPromptHistoryHook({id: "$hookA", function: () => null});
ToolPkg.registerPromptInputHook({id: "$hookA", function: () => null});
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late OxAppProviders app;
  late OxOperitPackageStore store;
  late OxOperitPromptGrants grants;
  late String path;
  int discoveries = 0;
  Completer<void>? gate;
  bool discoveryFails = false;
  List<String> declared = [hookA, hookB];
  List<String> composition = [];
  List<String> toolComposition = [];
  List<String> history = [];
  List<String> input = [];
  List<String> summary = [];
  List<String> estimateHistory = [];
  List<String> estimateFinalize = [];

  File archive(String name, int version) {
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'manifest.json',
          jsonEncode({
            'toolpkg_id': name,
            'display_name': '书目整理',
            'main': 'main.js',
            'version': '$version',
          }),
        ),
      )
      ..addFile(ArchiveFile.string('main.js', script));
    return File('${root.path}/$name-$version.toolpkg')
      ..writeAsBytesSync(ZipEncoder().encode(archive));
  }

  Future<OxInstalledOperitPackage> install(
    File file, {
    OxInstalledOperitPackage? previous,
    OxOperitPackageStore? target,
  }) async {
    final dest = target ?? store;
    final source = OxPickedFile(
      path: file.path,
      name: file.uri.pathSegments.last,
      sizeBytes: file.lengthSync(),
    );
    final draft = await dest.prepare(source);
    await dest.install(draft, replaceDigest: previous?.sourceDigest);
    return dest.find(dest.keyFor(draft))!;
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('operit-prompt-grants-');
    path = '${root.path}/first/state.json';
    final disk = OxPersistenceService(filePath: path);
    disk.saveSync({
      'agents': [
        {'id': 'ink', 'name': '书房'},
        {'id': 'tea', 'name': '茶室'},
      ],
      'agentId': 'ink',
    });
    app = OxAppProviders(persistence: disk)..restoreFromDisk();
    store = app.operitChatTools!.store;
    grants = OxOperitPromptGrants(path);
    discoveries = 0;
    declared = [hookA, hookB];
    composition = [];
    toolComposition = [];
    history = [];
    input = [];
    summary = [];
    estimateHistory = [];
    estimateFinalize = [];
    gate = null;
    discoveryFails = false;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(archiveChannel, (call) async {
      if (call.method != 'readOperitToolPackage') return null;
      final zip = ZipDecoder().decodeBytes(
        call.arguments['archive'] as Uint8List,
      );
      final names = (call.arguments['entries'] as List).cast<String>();
      return {
        for (final entry in zip)
          if (names.contains(entry.name)) entry.name: entry.content,
      };
    });
    messenger.setMockMethodCallHandler(scriptChannel, (call) async {
      if (call.method == 'discoverHistory') return jsonEncode(history);
      if (call.method == 'discoverCompose') return jsonEncode(composition);
      if (call.method == 'discoverToolCompose') return jsonEncode(toolComposition);
      if (call.method == 'discoverInput') return jsonEncode(input);
      if (call.method == 'discoverSummary') return jsonEncode(summary);
      if (call.method == 'discoverEstimateHistory') return jsonEncode(estimateHistory);
      if (call.method == 'discoverEstimateFinalize') return jsonEncode(estimateFinalize);
      expect(call.method, 'discoverFinalize');
      expect(call.arguments['source'], script);
      expect(call.arguments['entry'], 'main.js');
      discoveries++;
      if (gate != null) await gate!.future;
      if (discoveryFails) {
        throw PlatformException(code: 'read_failed', message: '主脚本未能加载');
      }
      return jsonEncode(declared);
    });
  });
  tearDown(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(archiveChannel, null);
    messenger.setMockMethodCallHandler(scriptChannel, null);
    await app.flushPersistence();
    app.dispose();
    root.deleteSync(recursive: true);
  });

  test('授权按 Agent、安装和预处理项持久化，撤销重开使旧回合及旧编辑器失效', () async {
    final file = archive('books', 1);
    final saved = await install(file);
    expect(saved.package.tools, isEmpty);
    expect(grants.forAgent('ink'), isEmpty);
    final sqlite = File('$path.operit-prompt.sqlite3');
    expect(sqlite.existsSync(), isFalse);
    grants.setEnabled('ink', saved, hookA, enabled: true);
    grants.setEnabled('ink', saved, hookA, enabled: true);
    grants.setEnabled('tea', saved, hookB, enabled: true);
    final second = OxOperitPromptGrants(path);
    final old = second.forAgent('ink').single;
    expect(old.hookId, hookA);
    expect(grants.isCurrent(old), isTrue);
    expect(grants.forAgent('tea').single.hookId, hookB);
    second.setEnabled(
      'ink',
      saved,
      hookA,
      enabled: false,
      expectedToken: old.token,
    );
    expect(grants.isCurrent(old), isFalse);
    second.setEnabled('ink', saved, hookA, enabled: true);
    final fresh = second.forAgent('ink').single;
    expect(fresh.token, isNot(old.token));
    expect(grants.isCurrent(old), isFalse);
    expect(
      () => grants.setEnabled(
        'ink',
        saved,
        hookA,
        enabled: false,
        expectedToken: old.token,
      ),
      throwsFormatException,
    );
    expect(grants.isCurrent(fresh), isTrue);
    final db = sqlite3.open(sqlite.path);
    db.execute(
      "CREATE TRIGGER refuse BEFORE DELETE ON prompt_grant BEGIN SELECT RAISE(ABORT,'writing failed'); END",
    );
    expect(
      () => grants.setEnabled(
        'ink',
        saved,
        hookA,
        enabled: false,
        expectedToken: fresh.token,
      ),
      throwsA(isA<SqliteException>()),
    );
    expect(second.isCurrent(fresh), isTrue);
    db.execute('DROP TRIGGER refuse');
    db.close();
    grants.setEnabled(
      'ink',
      saved,
      hookA,
      enabled: false,
      expectedToken: fresh.token,
    );
    expect(grants.forAgent('ink'), isEmpty);
    expect(grants.forAgent('tea').single.hookId, hookB);
  });

  test('升级保留发送前处理的令牌，各类别同名回调分别授权', () async {
    final installed = await install(archive('books', 1));
    final db = sqlite3.open('$path.operit-prompt.sqlite3');
    try {
      db.execute('''
        CREATE TABLE prompt_grant(
          agent TEXT NOT NULL, package_key TEXT NOT NULL, installation TEXT NOT NULL,
          digest TEXT NOT NULL, hook TEXT NOT NULL, token TEXT NOT NULL,
          PRIMARY KEY(agent, package_key, installation, digest, hook)
        ) WITHOUT ROWID
      ''');
      db.userVersion = 1;
      db.execute('INSERT INTO prompt_grant VALUES (?,?,?,?,?,?)', [
        'ink',
        installed.key,
        installed.installation,
        installed.sourceDigest,
        hookA,
        'original-token',
      ]);
    } finally {
      db.close();
    }
    final old = grants.forAgent('ink').single;
    expect(old.hook, (family: OxOperitPromptFamily.finalize, id: hookA));
    expect(grants.isCurrent(old), isTrue);
    for (final family in [
      OxOperitPromptFamily.compose,
      OxOperitPromptFamily.history,
      OxOperitPromptFamily.input,
      OxOperitPromptFamily.toolCompose,
      OxOperitPromptFamily.summary,
      OxOperitPromptFamily.estimateHistory,
      OxOperitPromptFamily.estimateFinalize,
    ]) {
      grants.setEnabled('ink', installed, hookA, family: family, enabled: true);
    }
    final reopened = OxOperitPromptGrants(path);
    final all = {
      for (final grant in reopened.forAgent('ink')) grant.family: grant,
    };
    expect(all.keys, unorderedEquals(OxOperitPromptFamily.values.where((family) => family.isPrompt)));
    expect(reopened.forEstimate('ink').map((grant) => grant.family), [
      OxOperitPromptFamily.estimateFinalize,
      OxOperitPromptFamily.estimateHistory,
    ]);
    expect(reopened.forChat('ink').every((grant) => grant.family.isChatPrompt), isTrue);
    expect(all[OxOperitPromptFamily.finalize]!.token, 'original-token');
    expect(reopened.isCurrent(old), isTrue);
    final historyGrant = all[OxOperitPromptFamily.history]!;
    reopened.setEnabled(
      'ink',
      installed,
      hookA,
      family: historyGrant.family,
      enabled: false,
      expectedToken: historyGrant.token,
    );
    expect(grants.isCurrent(historyGrant), isFalse);
    expect(grants.isCurrent(all[OxOperitPromptFamily.input]!), isTrue);
    expect(grants.isCurrent(all[OxOperitPromptFamily.compose]!), isTrue);
    expect(grants.isCurrent(old), isTrue);
    expect(grants.forAgent('tea'), isEmpty);
  });

  test('版本替换、卸载后重新导入同字节和另一份资料都需要新授权', () async {
    final v1 = archive('books', 1), v2 = archive('books', 2);
    final first = await install(v1);
    grants.setEnabled('ink', first, hookA, enabled: true);
    final old = grants.forAgent('ink').single;
    final next = await install(v2, previous: first);
    expect(next.sourceDigest, isNot(first.sourceDigest));
    expect(grants.isCurrent(old), isFalse);
    expect(grants.forAgent('ink'), isEmpty);
    expect(
      () => grants.setEnabled('ink', first, hookA, enabled: true),
      throwsFormatException,
    );
    grants.setEnabled('ink', next, hookA, enabled: true);
    grants.setEnabled('ink', first, hookA, enabled: false);
    final current = grants.forAgent('ink').single;
    expect(current.installation, next.installation);
    await store.remove(next);
    expect(grants.isCurrent(current), isFalse);
    final replay = await install(v2);
    expect(replay.sourceDigest, next.sourceDigest);
    expect(replay.installation, isNot(next.installation));
    expect(grants.forAgent('ink'), isEmpty);
    grants.setEnabled('ink', replay, hookA, enabled: true);
    final doc = (await app.backupService.exportDocument(OxBackupScope.all))
        .json;
    expect(doc, isNot(contains(grants.forAgent('ink').single.token)));
    final other = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${root.path}/other/state.json',
      ),
    );
    addTearDown(other.dispose);
    await other.importBackupJson(doc);
    await install(v2, target: other.operitChatTools!.store);
    final clean = OxOperitPromptGrants(other.persistence!.filePath);
    expect(clean.forAgent('ink'), isEmpty);
    expect(clean.isCurrent(current), isFalse);
  });

  Future<void> until(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 80 && !ready(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await tester.pump(const Duration(milliseconds: 32));
    }
    expect(ready(), isTrue);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder toggle(
    String hook, {
    OxOperitPromptFamily family = OxOperitPromptFamily.finalize,
  }) => find.byWidgetPredicate(
    (w) => w is OxSwitch && w.semanticLabel == '$hook · ${family.label}',
  );
  Future<void> showPackage(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: ToolExecutionChainPage(providers: app)),
    );
    await tap(tester, find.text('MCP 与技能'));
    await until(tester, () => find.text('书目整理').evaluate().isNotEmpty);
    await tap(tester, find.text('书目整理'));
    expect(find.text('在对话中启用'), findsNothing);
    expect(discoveries, 0);
    await tap(tester, find.text('对话预处理'));
  }

  testWidgets('已安装的纯预处理包从详情为所选 Agent 单独开启、重新打开再撤销', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    final saved = (await tester.runAsync(() => install(archive('books', 1))))!;
    composition = [hookA];
    toolComposition = [hookA];
    history = [hookA];
    input = [hookA];
    summary = [hookA];
    estimateHistory = [hookA];
    estimateFinalize = [hookA];
    await showPackage(tester);
    await until(tester, () => toggle(hookA).evaluate().isNotEmpty);
    expect(find.textContaining('所选 Agent 发给 API 的提示词、对话或工具声明'), findsOneWidget);
    expect(discoveries, 1);
    final composeToggle = toggle(hookA, family: OxOperitPromptFamily.compose);
    final toolComposeToggle = toggle(
      hookA,
      family: OxOperitPromptFamily.toolCompose,
    );
    final historyToggle = toggle(hookA, family: OxOperitPromptFamily.history);
    final inputToggle = toggle(hookA, family: OxOperitPromptFamily.input);
    final summaryToggle = toggle(hookA, family: OxOperitPromptFamily.summary);
    final estimateHistoryToggle = toggle(
      hookA,
      family: OxOperitPromptFamily.estimateHistory,
    );
    final estimateFinalizeToggle = toggle(
      hookA,
      family: OxOperitPromptFamily.estimateFinalize,
    );
    await tap(tester, summaryToggle);
    await tap(tester, estimateHistoryToggle);
    await tap(tester, estimateFinalizeToggle);
    expect(tester.widget<OxSwitch>(toggle(hookA)).value, isFalse);
    expect(find.text('试跑预处理'), findsNothing);
    await tap(tester, composeToggle);
    expect(grants.forAgent('ink', family: OxOperitPromptFamily.compose).single.hookId, hookA);
    expect(tester.widget<OxSwitch>(toggle(hookA)).value, isFalse);
    await tap(tester, toggle(hookA));
    await tap(tester, historyToggle);
    await tap(tester, inputToggle);
    await tap(tester, toolComposeToggle);
    expect(
      grants.forAgent('ink').map((grant) => grant.family),
      unorderedEquals(OxOperitPromptFamily.values.where((family) => family.isPrompt)),
    );
    await tap(tester, summaryToggle);
    await tap(tester, estimateHistoryToggle);
    await tap(tester, estimateFinalizeToggle);
    await tap(tester, inputToggle);
    await tap(tester, composeToggle);
    await tap(tester, toolComposeToggle);
    expect(grants.forAgent('ink').map((grant) => grant.family), [
      OxOperitPromptFamily.finalize,
      OxOperitPromptFamily.history,
    ]);
    expect(grants.forAgent('tea'), isEmpty);
    await tap(tester, find.text('茶室'));
    expect(tester.widget<OxSwitch>(toggle(hookA)).value, isFalse);
    expect(tester.widget<OxSwitch>(historyToggle).value, isFalse);
    await tap(tester, toggle(hookB));
    expect(grants.forInstallation('tea', saved).single.hookId, hookB);
    await tap(tester, find.text('书房'));
    expect(tester.widget<OxSwitch>(toggle(hookA)).value, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    declared = [hookB];
    await tap(tester, find.text('对话预处理'));
    await until(tester, () => find.text('本次未发现，仍可撤销授权。').evaluate().isNotEmpty);
    await tap(tester, toggle(hookA));
    expect(grants.forAgent('ink').single.family, OxOperitPromptFamily.history);
    await tap(tester, historyToggle);
    expect(grants.forAgent('ink'), isEmpty);
    expect(grants.forAgent('tea').single.hookId, hookB);
    expect(tester.takeException(), isNull);
  });

  testWidgets('发现期间原包被重新安装，迟到的结果无法给新安装授权', (tester) async {
    final file = archive('books', 1);
    final saved = (await tester.runAsync(() => install(file)))!;
    grants.setEnabled('ink', saved, hookA, enabled: true);
    gate = Completer<void>();
    await showPackage(tester);
    await until(tester, () => discoveries == 1);
    final newer = (await tester.runAsync(() async {
      await store.remove(saved);
      return install(file);
    }))!;
    gate!.complete();
    await until(tester, () => find.text('工具包已更改，请重新打开').evaluate().isNotEmpty);
    expect(grants.forAgent('ink'), isEmpty);
    expect(toggle(hookB), findsNothing);
    // 旧安装在本机的授权仍可撤销，另一个编辑器对新安装所作的决定保持独立。
    grants.setEnabled('ink', newer, hookA, enabled: true);
    await tap(tester, toggle(hookA));
    expect(grants.forInstallation('ink', saved), isEmpty);
    expect(grants.forAgent('ink').single.installation, newer.installation);
    expect(tester.takeException(), isNull);
  });

  testWidgets('离开详情后才返回的发现请求不改动任何授权', (tester) async {
    await tester.runAsync(() => install(archive('books', 1)));
    gate = Completer<void>();
    discoveryFails = true;
    await showPackage(tester);
    await until(tester, () => discoveries == 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    gate!.complete();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pumpAndSettle();
    expect(grants.forAgent('ink'), isEmpty);
    expect(find.text('主脚本未能加载'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('发现等待或失败仍可切换 Agent，撤销已保存项目并重试', (tester) async {
    final saved = (await tester.runAsync(() => install(archive('books', 1))))!;
    grants.setEnabled('ink', saved, hookA, enabled: true);
    grants.setEnabled('tea', saved, hookB, enabled: true);
    gate = Completer<void>();
    discoveryFails = true;
    await showPackage(tester);
    await until(tester, () => discoveries == 1);
    await tap(tester, find.text('茶室'));
    expect(tester.widget<OxSwitch>(toggle(hookB)).value, isTrue);
    await tap(tester, toggle(hookB));
    expect(grants.forAgent('tea'), isEmpty);
    gate!.complete();
    await until(tester, () => find.text('主脚本未能加载').evaluate().isNotEmpty);
    await tap(tester, find.text('书房'));
    await tap(tester, toggle(hookA));
    expect(grants.forAgent('ink'), isEmpty);
    discoveryFails = false;
    gate = null;
    await tap(tester, find.text('重新读取'));
    await until(tester, () => toggle(hookA).evaluate().isNotEmpty);
    await tap(tester, toggle(hookA));
    expect(grants.forAgent('ink').single.hookId, hookA);
    expect(tester.takeException(), isNull);
  });
}
