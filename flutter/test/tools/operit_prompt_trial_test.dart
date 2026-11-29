import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_family.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/features/tools/operit_prompt_sheet.dart';

typedef _Json = Map<String, dynamic>;

void main() {
  testWidgets('窄屏大字可核对样本、修复失败，并取消或关闭试跑', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(280, 660);
    addTearDown(tester.view.reset);
    final root = Directory.systemTemp.createTempSync('ox-prompt-trial-');
    final persistence = OxPersistenceService(filePath: '${root.path}/state');
    final app = OxAppProviders(persistence: persistence);
    app.updateAppLanguage('en');
    addTearDown(() {
      app.dispose();
      root.deleteSync(recursive: true);
    });
    final grants = OxOperitPromptGrants(persistence.filePath);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const picker = MethodChannel('orionekox/file_picker');
    const scripts = MethodChannel('orionekox/operit_script');
    addTearDown(() {
      messenger.setMockMethodCallHandler(picker, null);
      messenger.setMockMethodCallHandler(scripts, null);
    });
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'readOperitToolPackage');
      final args = call.arguments as Map;
      final bytes =
          args['archive'] as Uint8List? ??
          await File(args['path'] as String).readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      return <String, Uint8List>{
        for (final name in (args['entries'] as List).cast<String>())
          if (archive.findFile(name) case final entry?) name: entry.content,
      };
    });
    final seen = <_Json>[];
    Completer<Object?>? hookGate;
    bool reject = true;
    messenger.setMockMethodCallHandler(scripts, (call) async {
      final args = call.arguments as Map;
      expect(args['languageTag'], 'en');
      if (call.method == 'discoverCompose' ||
          call.method == 'discoverHistory' ||
          call.method == 'discoverEstimateHistory' ||
          call.method == 'discoverEstimateFinalize' ||
          call.method == 'discoverInput') {
        return '[]';
      }
      if (call.method == 'discoverFinalize') return '["recent"]';
      if (call.method == 'discoverSummary') return '[]';
      if (call.method == 'discoverToolCompose') return '["catalog"]';
      final event = jsonDecode(args['arguments'] as String) as _Json;
      expect(event['toolPkgId'], 'trialfixture');
      final payload = event['eventPayload'] as _Json;
      expect(payload['chatId'], 'ox-preview');
      expect(payload['useEnglish'], isTrue);
      if (call.method == 'runToolCompose') {
        expect(event['hookId'], 'catalog');
        expect(payload['stage'], 'filter_tool_call_tools');
        final tools = payload['availableTools'] as List;
        return jsonEncode({
          'availableTools': [
            {...tools.first as Map, 'description': '查看工具目录。'},
          ],
        });
      }
      expect(call.method, 'runFinalize');
      expect(event['hookId'], 'recent');
      seen.add(payload);
      if (hookGate case final gate?) return jsonEncode(await gate.future);
      if (reject) return '{"preparedHistory":[]}';
      if (payload['stage'] == 'before_finalize_prompt') {
        final history = payload['preparedHistory'] as List;
        return jsonEncode({
          'preparedHistory': [history.last],
        });
      }
      return '"${payload['processedInput']} 已整理"';
    });
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'manifest.json',
          jsonEncode({
            'toolpkg_id': 'trialfixture',
            'version': '1',
            'main': 'main.js',
            'subpackages': [],
          }),
        ),
      )
      ..addFile(
        ArchiveFile.string('main.js', """
          exports.registerToolPkg = () => {
            ToolPkg.registerPromptFinalizeHook({id:'recent', function: () => null});
            ToolPkg.registerToolPromptComposeHook({id:'catalog', function: () => null});
          };
          """),
      );
    final bytes = ZipEncoder().encode(archive);
    final file = File('${root.path}/trial.toolpkg')..writeAsBytesSync(bytes);
    final store = app.operitChatTools!.store;
    final installed = (await tester.runAsync(() async {
      app.upsertAgent(
        const OxAgentSummary(
          id: 'allowed',
          name: '图书助手',
          model: 'fixture-model',
        ),
      );
      app.upsertAgent(const OxAgentSummary(id: 'blocked', name: '未授权助手'));
      final draft = await store.prepare(
        OxPickedFile(
          path: file.path,
          name: 'trial.toolpkg',
          sizeBytes: bytes.length,
        ),
      );
      await app.installOperitPackage(draft);
      return store.find(store.keyFor(draft))!;
    }))!;
    grants.setEnabled('allowed', installed, 'recent', enabled: true);
    grants.setEnabled(
      'allowed',
      installed,
      'catalog',
      enabled: true,
      family: OxOperitPromptFamily.toolCompose,
    );
    final tokens = grants
        .forInstallation('allowed', installed)
        .map((grant) => grant.token)
        .toList();

    Future<void> waitFor(bool Function() ready) async {
      for (var i = 0; i < 100 && !ready(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)),
        );
        await tester.pump(const Duration(milliseconds: 24));
      }
      expect(ready(), isTrue);
    }

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> tapText(String label) => tap(find.text(label).last);
    final sample = find.byWidgetPredicate(
      (widget) => widget is EditableText && !widget.readOnly,
    );
    final run = find.text('运行预处理');
    final expand = find.text('试跑预处理');
    final output = find.text('处理后消息');
    Future<void> enter(String text) async {
      await tester.ensureVisible(sample);
      await tester.enterText(sample, text);
      await tester.pump();
    }

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showOperitPromptSettings(
                context,
                app,
                installed,
                isCurrentPage: () => true,
              ),
              child: const Text('打开预处理面板'),
            ),
          ),
        ),
      ),
    );
    await tapText('打开预处理面板');
    await waitFor(() => find.text('recent').evaluate().isNotEmpty);
    await tapText('未授权助手');
    expect(expand, findsNothing);
    await tapText('图书助手');
    await tap(expand);

    await enter('仅有输入\n仅有回答');
    await tap(run);
    expect(find.text('请按用户、助手交替填写，最后一行是用户消息。'), findsOneWidget);
    expect(seen, isEmpty);

    const text = '旧问题\n旧回答\n新问题';
    await enter(text);
    await tap(run);
    final failed = find.text('对话预处理移除了全部消息');
    await waitFor(() => failed.evaluate().isNotEmpty);
    expect(tester.widget<EditableText>(sample).controller.text, text);
    expect(seen.single['rawInput'], '新问题');
    expect(seen.single['modelParameters'], {'model': 'fixture-model'});

    seen.clear();
    reject = false;
    await tap(run);
    await waitFor(() => output.evaluate().isNotEmpty);
    expect(seen.map((e) => e['stage']), [
      'before_finalize_prompt',
      'before_send_to_model',
    ]);
    expect(find.text('保留 0 · 改写 1 · 移除 2 · 新增 0'), findsOneWidget);
    expect(find.text('新问题 已整理'), findsOneWidget);
    expect(find.text('旧回答'), findsOneWidget);

    await tapText('消息 JSON');
    await enter(
      jsonEncode({
        'messages': [
          {'role': 'user', 'content': '目录'},
        ],
        'tools': [
          for (final name in ['catalog_lookup', 'catalog_edit'])
            {
              'type': 'function',
              'function': {'name': name, 'description': name},
            },
        ],
      }),
    );
    await tap(run);
    final toolsOutput = find.text('处理后工具');
    await waitFor(() => toolsOutput.evaluate().isNotEmpty);
    expect(find.text('保留 0 · 改写说明 1 · 移除 1'), findsOneWidget);
    expect(find.text('查看工具目录。'), findsOneWidget);
    expect(find.text('已移除的工具'), findsOneWidget);
    expect(find.text('catalog_edit'), findsOneWidget);

    await enter('[{"role":"user","content":"不要发送样本"}]');
    expect(output, findsNothing);
    seen.clear();
    hookGate = Completer<Object?>();
    await tap(run);
    await waitFor(() => seen.isNotEmpty);
    await tapText('取消试跑');
    expect(find.text('已取消试跑。'), findsOneWidget);
    hookGate.complete('已取消的结果');
    await waitFor(() => run.evaluate().isNotEmpty);
    expect(seen, hasLength(1));
    expect(output, findsNothing);

    seen.clear();
    hookGate = Completer<Object?>();
    await tap(run);
    await waitFor(() => seen.isNotEmpty);
    await tap(find.bySemanticsLabel('关闭面板'));
    hookGate.complete('已关闭的结果');
    await tester.pumpAndSettle();
    expect(seen, hasLength(1));
    expect(find.text('已关闭的结果'), findsNothing);
    expect(
      grants.forInstallation('allowed', installed).map((grant) => grant.token),
      tokens,
    );
    expect(grants.forInstallation('blocked', installed), isEmpty);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
