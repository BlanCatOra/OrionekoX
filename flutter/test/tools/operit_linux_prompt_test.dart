import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_family.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_pipeline.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_preview.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_receipt.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _source = '''
ToolPkg.registerPromptFinalizeHook({id: 'outside', function: () => null});

function assertSandbox() {
  if (typeof Tools !== 'undefined' || typeof complete !== 'undefined' ||
      typeof fail !== 'undefined' || typeof process !== 'undefined' ||
      getEnv('PATH') || getEnv('constructor') || getEnv('PRIVATE') || getEnv('DEFAULT')) {
    throw new Error('Unexpected script capability');
  }
}

exports.registerToolPkg = async () => {
  assertSandbox();
  console.debug('register');
  ToolPkg.registerInputMenuTogglePlugin(null);
  await Promise.resolve();
  ToolPkg.registerPromptInputHook({id: 'z-context', function(event) {
    const p = event.eventPayload;
    if (p.rawInput !== 'caption snapshot' || p.systemPrompt !== 'temporary system' ||
        p.toolPrompt !== 'temporary tools' || p.availableTools[0]?.name !== 'sample' ||
        p.chatHistory.length !== 1 || p.chatHistory[0].kind !== 'USER' ||
        p.preparedHistory[0]?.kind !== 'SUMMARY' || !p.metadata.fromFirst) {
      throw new Error('Input hook context was not retained');
    }
    if (p.stage === 'before_process') return {metadata: {fromSecond: true}};
    return {processedInput: '', rawInput: null};
  }});
  ToolPkg.registerPromptInputHook({id: 'a-caption', async function(event) {
    assertSandbox();
    const p = event.eventPayload;
    await Promise.resolve();
    if (p.stage === 'before_process') {
      if (p.rawInput !== p.processedInput || p.chatHistory.length ||
          p.preparedHistory.length || p.availableTools.length ||
          p.modelParameters.length || p.chatId !== 'ox-preview') {
        throw new Error('Invalid input preview context');
      }
      return {
        rawInput: 'caption snapshot',
        processedInput: p.rawInput + ' / first',
        systemPrompt: 'temporary system',
        toolPrompt: 'temporary tools',
        availableTools: [false, {name: 'sample'}],
        chatHistory: [null, {kind: 'USER', content: 'temporary dialogue'}, {kind: 'unknown'}],
        preparedHistory: [{kind: 'summary'}],
        metadata: {fromFirst: true}
      };
    }
    if (p.stage !== 'after_process' || !p.metadata.fromFirst || !p.metadata.fromSecond) {
      throw new Error('Input hooks ran out of order');
    }
    if (p.processedInput === 'clear caption / first') return '';
    return p.processedInput + ' / second';
  }});
  ToolPkg.registerSystemPromptComposeHook({id: 'blank-base', function(event) {
    const {stage, systemPrompt} = event.eventPayload;
    if (stage === 'before_compose_system_prompt') return '';
    if (systemPrompt !== '') throw new Error('Blank base was lost');
    return null;
  }});
  ToolPkg.registerPromptFinalizeHook({id: 'unused', function: () => {
    throw new Error('Unapproved hook');
  }});
  ToolPkg.registerPromptFinalizeHook({id: ' rewrite ', async function(event) {
    assertSandbox();
    const {stage, chatId, rawInput, preparedHistory, metadata, processedInput,
      availableTools, modelParameters} = event.eventPayload;
    if (event.eventName !== stage || event.hookId !== 'rewrite' ||
        event.toolPkgId !== 'promptfixture' ||
        !['session', 'ox-preview'].includes(chatId) || rawInput === 'stale') {
      throw new Error('Invalid event');
    }
    if (chatId === 'ox-preview' && (modelParameters.model !== 'sample-model' ||
        availableTools[0]?.function?.name !== 'catalog')) {
      throw new Error('Invalid sample context');
    }
    if (stage === 'before_finalize_prompt') {
      const {suffix} = require('../lib/fixture');
      return {
        preparedHistory: preparedHistory.slice(-1),
        processedInput: rawInput + suffix + getEnv(' LABEL '),
        metadata: {processed: true}
      };
    }
    if (stage !== 'before_send_to_model' || metadata.processed !== true) {
      throw new Error('Invalid stage');
    }
    return processedInput + '|send';
  }});
  ToolPkg.registerPromptFinalizeHook({id: 'rewrite', function: () => {
    throw new Error('Duplicate hook');
  }});
};
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final arch = Abi.current() == Abi.linuxArm64 ? 'arm64' : 'x64';
  final worker = File(
    Platform.environment['OX_TEST_OPERIT_WORKER'] ??
        'build/linux/$arch/release/bundle/libexec/ox-operit-worker',
  ).absolute;
  final hasWorker = Platform.isLinux && worker.existsSync();
  late Directory dir;
  late OxOperitPackageStore store;
  late OxOperitPromptGrants grants;
  late OxOperitPromptRunner runner;
  late OxInstalledOperitPackage installed;

  Future<OxInstalledOperitPackage> install(
    String id, {
    String source = _source,
  }) async {
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'manifest.json',
          jsonEncode({
            'toolpkg_id': id,
            'version': '1',
            'main': 'src/main.js',
            'subpackages': [],
            'env': [
              'LABEL',
              'PRIVATE',
              {
                'name': 'DEFAULT',
                'required': false,
                'defaultValue': 'fallback',
              },
            ],
          }),
        ),
      )
      ..addFile(ArchiveFile.string('src/main.js', source))
      ..addFile(
        ArchiveFile.string('lib/fixture.json', '{"suffix":"|finalize|"}'),
      );
    final bytes = ZipEncoder().encode(archive);
    final file = File('${dir.path}/$id.toolpkg')..writeAsBytesSync(bytes);
    final draft = await store.prepare(
      OxPickedFile(
        path: file.path,
        name: '$id.toolpkg',
        sizeBytes: bytes.length,
      ),
    );
    await store.install(draft);
    return store.find(store.keyFor(draft))!;
  }

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    dir = await Directory.systemTemp.createTemp('ox-operit-prompt-');
    final statePath = '${dir.path}/state';
    store = OxOperitPackageStore(
      statePath: statePath,
      vault: SyntheticKeyedVault(),
    );
    grants = OxOperitPromptGrants(statePath);
    runner = OxOperitPromptRunner.forLinuxWorker(
      store,
      () => OxOperitLinuxTrial.forExecutable(worker.path),
    );
    installed = await install('promptfixture');
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await dir.delete(recursive: true);
  });

  Future<OxOperitPreparedMessages>? prepare(
    OxOperitPromptRunner runner,
    List<Map<String, dynamic>> history, {
    String agent = 'one',
    bool Function()? ownsTurn,
    bool recordReceipt = false,
  }) => OxOperitPromptPipeline(grants, runner).prepare(
    agentId: agent,
    sessionId: 'session',
    model: 'fixture-model',
    messages: history,
    tools: const [],
    ownsTurn: ownsTurn ?? () => true,
    recordReceipt: recordReceipt,
  );

  test('Linux 对话预处理发现并执行获准回调，保留原历史', () async {
    final fields = installed.package.mainEnvironment;
    final label = fields['LABEL']!.slot;
    await store.saveEnvironment(
      installed,
      {label: 'chat-allowed', fields['PRIVATE']!.slot: 'local-only'},
      chatReadable: {label},
    );
    final current = store.currentInstallation(installed);
    expect(current.package.tools, isEmpty);
    expect(await runner.discover(current), [
      for (final id in ['a-caption', 'z-context'])
        (family: OxOperitPromptFamily.input, id: id),
      (family: OxOperitPromptFamily.compose, id: 'blank-base'),
      for (final id in ['rewrite', 'unused'])
        (family: OxOperitPromptFamily.finalize, id: id),
    ]);
    grants.setEnabled('one', current, 'rewrite', enabled: true);

    final message = 'x' * (32 * 1024);
    final history = [
      {'role': 'user', 'content': 'earlier'},
      {'role': 'assistant', 'content': 'earlier answer'},
      {'role': 'user', 'content': message},
    ];
    expect(prepare(runner, history, agent: 'two'), isNull);
    final reply = await prepare(runner, history, recordReceipt: true)!;
    expect(reply.messages, [
      {'role': 'user', 'content': '$message|finalize|chat-allowed|send'},
    ]);
    expect(history, hasLength(3));
    expect(history.last['content'], message);
    final receipt = reply.receipt!;
    expect(receipt.hooks.single.packageId, 'promptfixture');
    expect(receipt.hooks.single.hookId, 'rewrite');
    expect(receipt.changes, (kept: 0, rewritten: 1, removed: 2, added: 0, reordered: false));
    final stored = receipt.toJson();
    expect(OxOperitPromptReceipt.read(stored)?.changes, receipt.changes);
    (stored['hooks'] as List).single.remove('family');
    expect(
      OxOperitPromptReceipt.read(stored)?.hooks.single.family,
      OxOperitPromptFamily.finalize,
    );
    expect(jsonEncode(stored), isNot(contains('chat-allowed')));

    await store.saveEnvironment(current, {}, chatReadable: {});
    expect(reply.checkCurrent, throwsFormatException);
    expect(
      (await prepare(runner, history)!).messages.single['content'],
      '$message|finalize||send',
    );
  }, skip: !hasWorker);

  test('Linux 系统提示词组合的字符串可以在首个阶段替换基础提示词', () async {
    grants.setEnabled(
      'one',
      installed,
      'blank-base',
      family: OxOperitPromptFamily.compose,
      enabled: true,
    );
    final user = {'role': 'user', 'content': 'catalogue'};
    final result = await prepare(runner, [
      {'role': 'system', 'content': 'default system text'},
      user,
    ], recordReceipt: true)!;
    expect(result.messages, [user]);
    expect(identical(result.messages.single, user), isTrue);
    expect(result.receipt!.hooks.single.family, OxOperitPromptFamily.compose);
    expect(result.receipt!.changes.removed, 1);
  }, skip: !hasWorker);

  test('Linux 试跑和实际预处理为各阶段提供同一份应用语言', () async {
    var setting = 'en_US';
    final localizedRunner = OxOperitPromptRunner.forLinuxWorker(
      store,
      () => OxOperitLinuxTrial.forExecutable(worker.path),
      readAppLanguage: () => setting,
    );
    final localized = await install('localized', source: '''
      const languageAtLoad = getLang();
      function checkLanguage(event) {
        const payload = event.eventPayload;
        if (getLang() !== languageAtLoad ||
            payload.useEnglish !== !languageAtLoad.startsWith('zh')) {
          throw new Error('Inconsistent application language');
        }
        if (payload.stage === 'before_send_to_model') {
          return payload.processedInput + ' / ' + languageAtLoad;
        }
        return null;
      }
      exports.registerToolPkg = () => {
        for (const register of [
          'registerPromptInputHook', 'registerPromptHistoryHook',
          'registerSystemPromptComposeHook', 'registerToolPromptComposeHook',
          'registerPromptFinalizeHook', 'registerSummaryGenerateHook',
          'registerPromptEstimateHistoryHook', 'registerPromptEstimateFinalizeHook',
        ]) {
          ToolPkg[register]({id: 'localized', function: checkLanguage});
        }
      };
      ''');
    final hooks = await localizedRunner.discover(localized);
    expect(
      hooks.map((hook) => hook.family),
      OxOperitPromptFamily.values.where((family) => family.isPrompt),
    );
    for (final hook in hooks) {
      grants.setEnabled(
        'one',
        localized,
        hook.id,
        family: hook.family,
        enabled: true,
      );
    }
    final pipeline = OxOperitPromptPipeline(grants, localizedRunner);
    final sample = OxOperitPromptSample.parse('''
      {"messages":[{"role":"user","content":"catalog"}],
       "tools":[{"type":"function","function":{"name":"catalog"}}]}
      ''', json: true);
    for (final (configured, expected) in [
      ('en_US', 'en-US'),
      ('zh_CN', 'zh-CN'),
      ('ja_JP', 'ja-JP'),
      ('system', PlatformDispatcher.instance.locale.toLanguageTag()),
    ]) {
      setting = configured;
      final trial = await pipeline.preview(
        agentId: 'one',
        installed: localized,
        sample: sample,
        defaultModel: 'fixture-model',
        ownsPreview: () => true,
        cancellation: OxOperitPromptCancellation(),
      );
      final prepared = await pipeline.prepare(
        agentId: 'one',
        sessionId: 'session',
        model: 'fixture-model',
        messages: sample.messages,
        tools: sample.tools,
        ownsTurn: () => true,
        separateCurrentInput: true,
      )!;
      expect(trial.messages.single.message['content'], 'catalog / $expected');
      expect(prepared.messages.single, trial.messages.single.message);
      expect(trial.tools!.changes.failed, 0);
      expect(prepared.tools!.changes.failed, 0);
    }
  }, skip: !hasWorker);

  test('Linux 对话失效后子进程不会收到本轮请求', () async {
    grants.setEnabled('one', installed, 'rewrite', enabled: true);
    var ownsTurn = true;
    final interrupted = OxOperitPromptRunner.forLinuxWorker(store, () {
      ownsTurn = false;
      return OxOperitLinuxTrial.forExecutable(worker.path);
    });
    await expectLater(
      prepare(interrupted, [
        {'role': 'user', 'content': 'stale'},
      ], ownsTurn: () => ownsTurn),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          '原因',
          '本轮对话已结束',
        ),
      ),
    );
  }, skip: !hasWorker);

  test('Linux 试跑仅调用当前 Agent 与包授权，复用两阶段和附件语义', () async {
    final other = await install('other-package');
    final fields = installed.package.mainEnvironment;
    final label = fields['LABEL']!.slot;
    await store.saveEnvironment(
      installed,
      {label: 'sample-suffix', fields['PRIVATE']!.slot: 'local-only'},
      chatReadable: {label},
    );
    grants.setEnabled('one', installed, 'rewrite', enabled: true);
    grants.setEnabled('one', other, 'rewrite', enabled: true);
    grants.setEnabled('two', installed, 'unused', enabled: true);
    final before = grants.forAgent('one').map((grant) => grant.token).toList();
    const json = '''
      {"model":"sample-model",
       "tools":[{"type":"function","function":{"name":"catalog"}}],
       "messages":[
         {"role":"assistant","tool_calls":[{"id":"call-1","type":"function","function":{"name":"catalog","arguments":"{}"}}]},
         {"role":"tool","tool_call_id":"call-1","content":"sample tool result"},
         {"role":"user","content":[{"type":"text","text":"sample question"},{"type":"image_url","image_url":{"url":"data:image/png;base64,AA=="}}]}
      ]}
      ''';
    final sample = OxOperitPromptSample.parse(json, json: true);
    final pipeline = OxOperitPromptPipeline(grants, runner);
    Future<OxOperitPromptPreview> trial(String agent) => pipeline.preview(
      agentId: agent,
      installed: installed,
      sample: sample,
      defaultModel: 'configured-model',
      ownsPreview: () => true,
      cancellation: OxOperitPromptCancellation(),
    );
    await expectLater(trial('ungranted'), throwsFormatException);
    final result = await trial('one');
    expect(result.messages.single.change, OxOperitPromptChange.rewritten);
    expect(result.messages.single.message['content'], [
      {'type': 'text', 'text': 'sample question|finalize|sample-suffix|send'},
      {
        'type': 'image_url',
        'image_url': {'url': 'data:image/png;base64,AA=='},
      },
    ]);
    expect(result.removed, sample.messages.take(2));
    expect(sample.messages.last['content'][0]['text'], 'sample question');
    expect(grants.forAgent('one').map((grant) => grant.token), before);
  }, skip: !hasWorker);

  test('Linux 输入处理试跑按钩子 ID 与阶段串行推进，元数据在两阶段间传递', () async {
    for (final hook in ['z-context', 'a-caption']) {
      grants.setEnabled(
        'one',
        installed,
        hook,
        family: OxOperitPromptFamily.input,
        enabled: true,
      );
    }
    final pipeline = OxOperitPromptPipeline(grants, runner);
    Future<OxOperitPromptPreview> preview(OxOperitPromptSample sample) =>
        pipeline.preview(
          agentId: 'one',
          installed: installed,
          sample: sample,
          defaultModel: 'catalogue',
          ownsPreview: () => true,
          cancellation: OxOperitPromptCancellation(),
        );
    final sample = OxOperitPromptSample.parse('''
      [{"role":"user","content":[{"type":"text","text":"new caption"},
        {"type":"image_url","image_url":{"url":"data:image/png;base64,AA=="}}]}]
      ''', json: true);
    final out = await preview(sample);
    expect(out.messages.single.change, OxOperitPromptChange.rewritten);
    expect(out.messages.single.message['content'], [
      {'type': 'text', 'text': 'new caption / first / second'},
      same((sample.messages.single['content'] as List).last),
    ]);
    expect(out.changes, (kept: 0, rewritten: 1, removed: 0, added: 0, reordered: false));
    final cleared = await preview(OxOperitPromptSample.parse('clear caption', json: false));
    expect(cleared.messages.single.message['content'], '');
  }, skip: !hasWorker);
}
