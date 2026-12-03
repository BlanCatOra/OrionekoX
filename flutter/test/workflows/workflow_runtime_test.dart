import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_agent_reading_store.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_agent_diary_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_accounts_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_contact_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_activity_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_reading_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/services/tools/ox_workspace_publish.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';
import 'package:sqlite3/sqlite3.dart';

Future<void> waitFor(bool Function() condition) async {
  final clock = Stopwatch()..start();
  while (!condition()) {
    if (clock.elapsed > const Duration(seconds: 8)) fail('等待实际运行状态超时');
    await Future<void>.delayed(const Duration(milliseconds: 8));
  }
}

Future<void> response(
  HttpRequest request,
  Map<String, Object?> delta, {
  String finish = 'stop',
}) async {
  request.response.headers.contentType = ContentType(
    'text',
    'event-stream',
    charset: 'utf-8',
  );
  request.response.write(
    'data: ${jsonEncode({
      'choices': [
        {'delta': delta, 'finish_reason': finish},
      ],
    })}\n\ndata: [DONE]\n\n',
  );
  await request.response.close();
}

Future<void> readingCall(
  HttpRequest request,
  String id,
  Map<String, Object> args,
) => response(request, {
  'tool_calls': [
    {
      'index': 0,
      'id': id,
      'type': 'function',
      'function': {
        'name': OxAgentReadingTool.name,
        'arguments': jsonEncode(args),
      },
    },
  ],
}, finish: 'tool_calls');

void main() {
  late Directory dir;
  late HttpServer server;
  late OxAppProviders app;
  late OxChatRuntimeController chat;
  late OxWorkflowStore store;
  late OxWorkflowRuntime runtime;
  late String owner;
  final requests = <Map<String, dynamic>>[];
  late Future<void> Function(HttpRequest, int) answer;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wf_local_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests.clear();
    server.listen((r) async {
      requests.add(
        jsonDecode(await utf8.decoder.bind(r).join()) as Map<String, dynamic>,
      );
      await answer(r, requests.length);
    });
    final persistence = OxPersistenceService(
      filePath: '${dir.path}/state.json',
    );
    app = OxAppProviders(persistence: persistence)..ensureBuiltinTools();
    app.upsertProvider(
      OxProviderConfig(
        id: 'catalog',
        name: '书目',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['local'],
        selectedModel: 'local',
      ),
    );
    final lib = OxPromptProfiles.fromJson({
      'enabled': true,
      'profiles': [
        for (final source in ['chat', 'workflow', 'tool'])
          {
            'id': source,
            'name': source,
            'blocks': [
              {'key': 'persona', 'content': '书目来源-$source'},
            ],
          },
      ],
      'rules': [
        for (final s in ['chat', 'workflow', 'tool'])
          {'profile_id': s, 'source': s},
      ],
    });
    app.upsertAgent(
      OxAgentSummary(
        id: 'desk',
        name: '编目员',
        providerId: 'catalog',
        model: 'local',
        promptProfiles: lib,
      ),
    );
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false)
      ..createSession('编目', agentId: 'desk');
    owner = chat.activeSessionId;
    store = OxWorkflowStore.open(persistence.filePath);
    runtime = OxWorkflowRuntime(store, chat);
    await runtime.initialize();
  });
  tearDown(() async {
    runtime.dispose();
    chat.dispose();
    app.dispose();
    await server.close(force: true);
    await dir.delete(recursive: true);
  });
  OxWorkflowRule rule([String name = '索引']) => runtime.save(
    name: name,
    agent: 'desk',
    session: owner,
    prompt: '核对本地样书。',
    trigger: OxWorkflowTrigger.manual,
  );
  String instructions(int index) => (requests[index]['messages'] as List)
      .where((m) => m['role'] == 'system')
      .map((m) => m['content'])
      .join();

  OxWorkflowRule willingness(OxContactMode mode, {int? limit}) {
    store.savePolicy(const OxWorkflowPolicy(
      quietStart: 0, quietEnd: 0, intervalHours: 0,
    ));
    return runtime.save(
      name: '主动联系', agent: 'desk', session: owner, prompt: '续聊书目',
      trigger: OxWorkflowTrigger.idle, minutes: 1, grantContact: true, mode: mode, maxContacts: limit,
    );
  }

  test('情绪事件通过正常工具轮次建计划，另一会话和过期的计划无法改期', () async {
    final agent = app.activeAgentById('desk')!;
    bool offered(String id) => app.toolsForAgent(agent,sessionId:id).any((t)=>t.name=='agent_contact');
    expect(offered(owner),isFalse);
    final rule = willingness(OxContactMode.mood);
    expect(store.nextDue(),isNull);
    expect(offered(owner),isTrue);
    expect(offered('other'),isFalse);
    await runtime.automation.attach(foreground:true);
    answer=(req,n){
      if(n>2) return response(req,{'content':'我还想听后来的故事。'});
      final args = n==1 ? {'action':'view'} : {
        'action':'plan','version':store.contactVersion(rule),
        'feeling':'好奇','topic':'后来的故事','delay_minutes':73,
      };
      return response(req,{'tool_calls':[{'index':0,'id':'contact$n','type':'function',
        'function':{'name':'agent_contact','arguments':jsonEncode(args)}}]},finish:'tool_calls');
    };
    expect(await chat.sendMessageWithActiveConfig('今天读到一个有意思的故事。'),isTrue);
    await waitFor(()=>requests.length==3);
    expect(jsonEncode(requests[1]['messages']),contains('earliest'));
    expect(store.contactPlan(rule.id)['feeling'],'好奇');
    final version=store.contactVersion(rule);
    expect(store.rule(rule.id)!.nextMs,greaterThan(DateTime.now().millisecondsSinceEpoch+72*60000));
    expect(()=>store.changeContact('desk','other',version,'cancel'),throwsStateError);
    runtime.skipContact(rule,version);
    expect(store.nextDue(),isNull);
    expect(()=>runtime.skipContact(rule,version),throwsStateError);
    store.humanTurn('desk');
    expect(store.contactPlan(rule.id),isEmpty);
    store.changeContact('desk',owner,store.contactVersion(rule),'cancel');
    expect(offered(owner),isFalse);
  });

  // Move only the scheduler clock forward. Reopening the runtime exercises
  // the persisted appointment, provider request and chat delivery receipt.
  Future<OxWorkflowStatus> checkNextContact() async {
    final due = DateTime.fromMillisecondsSinceEpoch(store.nextDue()!);
    final id = store.collectDue(due).single;
    runtime.dispose();
    store = OxWorkflowStore.open('${dir.path}/state.json');
    runtime = OxWorkflowRuntime(store, chat);
    await runtime.initialize();
    await runtime.automation.attach(foreground: true);
    await waitFor(() => !store.run(id)!.status.active);
    return store.run(id)!.status;
  }

  test('角色连续两次自主预约，选择下次话题，达到全局次数后停止', () async {
    store.savePolicy(const OxWorkflowPolicy(quietStart: 0, quietEnd: 0, intervalHours: 0));
    final rule = runtime.save(
      name: '联系', agent: 'desk', session: owner, prompt: '书目',
      trigger: OxWorkflowTrigger.idle, minutes: 240,
      grantContact: true, mode: OxContactMode.both,
    );
    expect(store.contactLimitChoice(rule.id), 0);
    store.savePolicy(const OxWorkflowPolicy(
      quietStart: 0, quietEnd: 0, intervalHours: 0, unansweredLimit: 2,
    ));
    expect(store.contactLimit(rule.id), 2);
    final plan = store.changeContact(
      'desk', owner, store.contactVersion(rule), 'feel',
      feeling: '兴奋', topic: '新书', intent: 'ready',
    );
    expect(plan.containsKey('early_contact'), isFalse);
    expect(store.nextDue(), lessThan(rule.nextMs!));
    answer = (req, n) => response(req, {'content': jsonEncode({
      'send': true, 'feeling': '期待', 'topic': '续聊',
      'message': n == 1 ? '这本书封面画着什么？' : '读到小猫的故事了吗？',
      'next_minutes': 2, 'next_topic': '会说话的小猫',
    })});
    expect(await checkNextContact(), OxWorkflowStatus.succeeded);
    expect(store.contactCount(rule.id), 1);
    expect(store.nextDue(), lessThan(rule.nextMs!));
    expect(store.nextDue()! - DateTime.now().millisecondsSinceEpoch, inInclusiveRange(110000, 120000));
    expect(await checkNextContact(), OxWorkflowStatus.succeeded);
    expect(jsonEncode(requests.last['messages']), contains('会说话的小猫'));
    expect(chat.messages.last.text, '读到小猫的故事了吗？');
    expect(store.contactCount(rule.id), 2);
    expect(store.nextDue(), isNull);
    expect(store.pendingContactNotices(), hasLength(2));
  });

  test('无明确续聊时间按空闲间隔检查，第二条仍可主动改期', () async {
    store.savePolicy(const OxWorkflowPolicy(quietStart: 0, quietEnd: 0, intervalHours: 0));
    final rule = runtime.save(
      name: '联系', agent: 'desk', session: owner, prompt: '书目',
      trigger: OxWorkflowTrigger.idle, minutes: 240, grantContact: true, mode: OxContactMode.both,
    );
    answer = (req, _) => response(req, {'content':
      '{"send":true,"feeling":"好奇","topic":"书","message":"你喜欢这本吗？"}',
    });
    expect(await checkNextContact(), OxWorkflowStatus.succeeded);
    expect(store.nextDue(), store.history(rule.id).single.endedMs! + 240 * 60000);
    final later = store.nextDue()!;
    store.changeContact('desk', owner, store.contactVersion(rule), 'feel',
      feeling: '好奇', topic: '插图', intent: 'ready');
    expect(store.nextDue(), lessThan(later));
    final at = DateTime.now().millisecondsSinceEpoch + 3 * 60000;
    store.changeContact('desk', owner, store.contactVersion(rule), 'plan',
      at: at, feeling: '好奇', topic: '封面');
    expect(store.nextDue(), at);
    expect(store.contactCount(rule.id), 1);
  });

  test('全局不限允许角色持续续聊，独立次数和每日上限仍有效', () async {
    final rule = willingness(OxContactMode.both);
    store.savePolicy(const OxWorkflowPolicy(
      quietStart: 0, quietEnd: 0, intervalHours: 0, unansweredLimit: 0, dailyCap: 4,
    ));
    answer = (req, n) => response(req, {'content': jsonEncode({
      'send': true, 'feeling': '期待', 'topic': '续聊',
      'message': '要看看第 $n 章吗？', 'next_minutes': 1,
    })});
    for (var n = 1; n <= 4; n++) {
      expect(await checkNextContact(), OxWorkflowStatus.succeeded);
      expect(store.contactCount(rule.id), n);
      expect(store.contactLimit(rule.id), 0);
    }
    final now = DateTime.now();
    expect(store.nextDue(), greaterThanOrEqualTo(
      DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch,
    ));
    runtime.save(original: store.rule(rule.id), name: rule.name, agent: rule.agent,
      session: rule.session, prompt: rule.prompt, trigger: rule.trigger,
      minutes: rule.minutes, mode: OxContactMode.both, maxContacts: 2, grantContact: true);
    expect(store.contactLimit(rule.id), 2);
    expect(store.nextDue(), isNull);
  });

  test('连续暂缓遵守用户间隔，没有明确话题或时间就停止', () async {
    store.savePolicy(const OxWorkflowPolicy(quietStart: 0, quietEnd: 0, intervalHours: 0));
    final rule = runtime.save(
      name: '联系', agent: 'desk', session: owner, prompt: '书目',
      trigger: OxWorkflowTrigger.idle, minutes: 40, grantContact: true, mode: OxContactMode.both,
    );
    answer = (req, n) => response(req, {'content': jsonEncode({
      'send': false, 'feeling': '再等等', 'next_minutes': 3,
      if (n <= 3) 'next_topic': '游记',
    })});
    for (var n = 1; n <= 3; n++) {
      final before = DateTime.now().millisecondsSinceEpoch;
      expect(await checkNextContact(), OxWorkflowStatus.skipped);
      expect(store.nextDue(), greaterThanOrEqualTo(before + 40 * 60000));
    }
    expect(await checkNextContact(), OxWorkflowStatus.skipped);
    expect(jsonEncode(requests.last['messages']), contains('游记'));
    expect(store.nextDue(), isNull);
    expect(chat.messages, isEmpty);
    expect(store.contactCount(rule.id), 0);
    expect(store.pendingContactNotices(), isEmpty);
  });

  test('续聊和再次改期都遵守全局最短间隔，用户跳过可撤回', () async {
    final rule = willingness(OxContactMode.both, limit: 3);
    store.savePolicy(const OxWorkflowPolicy(quietStart: 0, quietEnd: 0, intervalHours: 2));
    answer = (req, _) => response(req, {'content':
      '{"send":true,"feeling":"好奇","topic":"书","message":"故事怎样？","next_minutes":1}',
    });
    expect(await checkNextContact(), OxWorkflowStatus.succeeded);
    final earliest = store.history(rule.id).single.endedMs! + 7200000;
    expect(store.nextDue(), greaterThanOrEqualTo(earliest));
    store.changeContact('desk', owner, store.contactVersion(rule), 'plan',
      at: DateTime.now().millisecondsSinceEpoch + 60000, feeling: '好奇', topic: '后续');
    expect(store.nextDue(), greaterThanOrEqualTo(earliest));
    runtime.skipContact(store.rule(rule.id)!, store.contactVersion(rule));
    expect(store.nextDue(), isNull);
  });

  test('同轮仅能使用刚查看的计划，外部改期和过期版本优先', () async {
    final rule = willingness(OxContactMode.mood);
    answer = (req, _) => response(req, {'content': '好。'});
    await chat.sendMessageWithActiveConfig('聊聊那本书');
    final turn = chat.messagesOf(owner).lastWhere((m) => m.isUser).id;
    final api = app.agentContact!;
    String call(Map<String, dynamic> args) =>
        api.execute('desk', owner, turn, args);
    const view = {'action': 'view'};
    const feel = {'action': 'feel', 'intent': 'ready', 'feeling': '好奇', 'topic': '那本书'};
    expect(() => call(feel), throwsFormatException);
    call(view);
    expect(() => call({...feel, 'version': 'old'}), throwsStateError);
    call(feel);
    expect(store.contactPlan(rule.id)['intent'], 'ready');
    expect(() => call(feel), throwsFormatException);
    call(view);
    store.changeContact('desk', owner, store.contactVersion(rule), 'skip');
    expect(() => call(feel), throwsStateError);
    expect(store.contactPlan(rule.id)['action'], 'skip');
  });

  test('聊天后可选绝对时间，改期会重查版本、最短间隔和未回复上限', () async {
    final rule=willingness(OxContactMode.both, limit: 1);
    final now=DateTime.now();
    final args=<String,dynamic>{
      'action':'plan','version':store.contactVersion(rule),'feeling':'牵挂',
      'topic':'面试结果','at':now.add(const Duration(seconds:30)).toUtc().toIso8601String(),
    };
    final request=OxAgentContactTool.parse(args);
    final plan=store.changeContact('desk',owner,request.version,'plan',
      at:request.at,feeling:request.feeling,topic:request.topic);
    expect(DateTime.parse(plan['next'] as String).difference(now).inSeconds, greaterThanOrEqualTo(59));
    final scheduled = store.rule(rule.id)!.nextMs!;
    final local = DateTime.fromMillisecondsSinceEpoch(scheduled);
    expect(plan['next'], startsWith(local.toIso8601String()));
    expect(plan['next'], matches(RegExp(r'[+-]\d{2}:\d{2}$')));
    expect(DateTime.parse(plan['next'] as String).millisecondsSinceEpoch, scheduled);
    final otherStore=OxWorkflowStore.open('${dir.path}/state.json');
    final restored = otherStore.viewContact(otherStore.ownedContact('desk',owner)!);
    expect(restored['next'], plan['next']);
    expect(restored['version'], plan['version']);
    otherStore.close();
    expect(()=>OxAgentContactTool.parse({...args,'session':'other'}),throwsFormatException);
    expect(()=>OxAgentContactTool.parse({...args,'at':'2030-11-31T09:00:00Z'}),throwsFormatException);
    expect(()=>store.changeContact('desk',owner,request.version,'skip'),throwsStateError);
    final later=DateTime.now().add(const Duration(hours:3)).millisecondsSinceEpoch;
    store.changeContact('desk',owner,plan['version'] as String,'plan',
      at:later,feeling:'期待',topic:'好消息');
    store.contactFeedback('desk',owner);
    expect(store.nextDue(),later);
    answer=(req,_)=>response(req,{'content':'{"send":true,"feeling":"期待","topic":"面试结果","message":"今天聊得顺利吗？"}'});
    store.collectDue(DateTime.fromMillisecondsSinceEpoch(later));
    await runtime.automation.attach(foreground:true);
    await waitFor(()=>store.history(rule.id).firstOrNull?.status.active==false);
    expect(store.history(rule.id).single.status,OxWorkflowStatus.succeeded);
    expect(jsonEncode(requests.single['messages']),contains('好消息'));
    expect(()=>store.changeContact('desk',owner,store.contactVersion(rule),'plan',
      at:later,feeling:'牵挂',topic:'想再聊一次'),throwsStateError);
    store.contactFeedback('desk',owner);
    expect(store.nextDue(),isNull);
    store.humanTurn('desk');
    expect(store.contactCount(rule.id),0);
    expect(store.nextDue(),isNotNull);
  });

  test('意愿决定时机，聊天保留角色状态，手动跳过后旧回调不得再建计划',()async{
    final rule=willingness(OxContactMode.mood);
    await runtime.automation.attach(foreground:true);
    answer=(req,n){
      if(n>2) return response(req,{'content':'祝你今天顺利。'});
      final last=(requests.last['messages'] as List).last;
      final args=n==1 ? {'action':'view'} : {
        'action':'feel','version':jsonDecode(last['content'] as String)['version'],
        'intent':'later','feeling':'好奇','topic':'那幅画',
      };
      return response(req,{'tool_calls':[{'index':0,'id':'call$n','type':'function',
        'function':{'name':'agent_contact','arguments':jsonEncode(args)}}]},finish:'tool_calls');
    };
    await chat.sendMessageWithActiveConfig('今天要把这张画画好。');
    await waitFor(()=>requests.length==3);
    final id=rule.id;
    expect(store.contactPlan(id)['intent'],'later');
    final later=store.nextDue()!;
    final fresh=store.contactVersion(rule);
    store.changeContact('desk',owner,fresh,'feel',intent:'ready',feeling:'期待',topic:'画');
    expect(later-store.nextDue()!,greaterThan(50000));
    store.humanTurn('desk');
    expect(store.nextDue(),isNull);
    expect(store.contactHistory(id).map((e)=>e['feeling']),['期待','好奇']);
    for(var i=0;i<10;i++){
      store.changeContact('desk',owner,store.contactVersion(rule),'feel',
          intent:'none',feeling:'现在安静一点 $i');
    }
    expect(store.contactHistory(id),hasLength(8));
    expect(store.contactHistory(id,time:DateTime.now().add(const Duration(days:8))),isEmpty);
    final version=store.contactVersion(rule);
    runtime.skipContact(rule,version,forget:true);
    expect(store.contactHistory(id),isEmpty);
    for(final token in [version,store.contactVersion(rule)]){
      expect(()=>store.changeContact('desk',owner,token,'feel',
          intent:'ready',feeling:'期待',topic:'画'),throwsStateError);
    }
  });

  test('撤回表情会移除互动，并保留原空闲时间和已选时间',()async{
    final rule=willingness(OxContactMode.both);
    final id=rule.id;
    answer=(req,_)=>response(req,{'content':'好。'});
    await chat.sendMessageWithActiveConfig('明天去看展。');
    final reply=chat.messages.last;
    final timer=store.nextDue();
    expect(chat.toggleMessageReaction(reply,'💡'),isNull);
    expect(store.contactHistory(id).first['interactions'],['💡']);
    expect(chat.toggleMessageReaction(reply,'💡'),isNull);
    expect(store.contactHistory(id),isEmpty);
    expect(store.nextDue(),timer);
    store.changeContact('desk',owner,store.contactVersion(rule),'feel',
        intent:'ready',feeling:'期待',topic:'那个展');
    final scheduled=store.nextDue();
    chat.toggleMessageReaction(reply,'💡');
    chat.toggleMessageReaction(reply,'💡');
    expect(store.nextDue(),scheduled);
    expect(store.contactHistory(id).single['topic'],'那个展');
    store.savePolicy(const OxWorkflowPolicy(allowChat:false));
    expect(store.contactHistory(id),isEmpty);
  });

  test('下一轮参考过去的意愿，复述上一条时不通知也不计数',()async{
    final rule=willingness(OxContactMode.both);
    answer=(req,n)=>response(req,{'content':n==1?'想知道结局。':jsonEncode({
      'send':true,'feeling':'好奇','topic':'绘本','message':'想知道结局！',
    })});
    await chat.sendMessageWithActiveConfig('看完一本新绘本。');
    store.changeContact('desk',owner,store.contactVersion(rule),'feel',
        intent:'none',feeling:'有点惆怅');
    store.humanTurn('desk',time:DateTime.now().subtract(const Duration(minutes:2)));
    await runtime.automation.attach(foreground:true);
    await waitFor(()=>store.history(rule.id).firstOrNull?.status.active==false);
    expect(store.history(rule.id).single.status,OxWorkflowStatus.skipped);
    expect(jsonEncode(requests.last['messages']),contains('有点惆怅'));
    final recent = store.viewContact(store.rule(rule.id)!)['recent'] as List;
    expect(recent.first['minutes_ago'], 0);
    expect(store.contactHistory(rule.id).first.containsKey('minutes_ago'), isFalse);
    expect(store.contactHistory(rule.id).first['repeated'],isTrue);
    expect(chat.messages.last.text,'想知道结局。');
    expect(store.contactCount(rule.id),0);
    expect(store.pendingContactNotices(),isEmpty);
  });

  test('模型可选择本条消息的自然间隔，切句计划和正文有真实回执',()async{
    final rule=willingness(OxContactMode.both);
    app.updateReplyMode(OxReplyMode.auto);
    const answerText='还记得昨天读到一半的那本书吗？后来遇见谁了？';
    final decision = jsonEncode({
      'send': true, 'feeling': '好奇', 'topic': '书', 'message': answerText, 'pace': 'brisk',
    });
    answer = (req, _) => response(req, {'content': '```json\n$decision\n```'});
    store.humanTurn('desk',time:DateTime.now().subtract(const Duration(minutes:2)));
    await runtime.automation.attach(foreground:true);
    await waitFor(()=>store.history(rule.id).firstOrNull?.status.active==false);
    expect(store.history(rule.id).single.status,OxWorkflowStatus.succeeded);
    expect(store.contactHistory(rule.id).first['pace'],'brisk');
    expect(chat.messages.last.text,answerText);
    expect(chat.messages.last.replySegments,hasLength(2));
  });

  test('真实表情和拍一拍合并为一次判断，收到自主消息才计数', () async {
    final rule = willingness(OxContactMode.mood);
    answer=(req,n)=>response(req,{'content':n==1?'晚点聊结局。':jsonEncode({
      'send':true,'feeling':'期待','topic':'书的结局','message':'那个结尾你喜欢吗？',
    })});
    await chat.sendMessageWithActiveConfig('刚读完一本书。');
    final target=chat.messages.last;
    expect(chat.toggleMessageReaction(target,'💡'),isNull);
    expect(chat.recordChatPat(target),isNull);
    expect(store.contactPlan(rule.id)['action'],'feedback');
    store.collectDue(DateTime.now().add(const Duration(minutes:2)));
    await runtime.automation.attach(foreground:true);
    await waitFor(()=>store.history(rule.id).firstOrNull?.status.active==false);
    final run=store.history(rule.id).single;
    expect(run.status,OxWorkflowStatus.succeeded,reason:run.detail);
    expect(requests,hasLength(2));
    expect(requests.last['tools'],isNull);
    final payload=jsonEncode(requests.last['messages']);
    for(final value in ['💡','pat','刚读完一本书。','晚点聊结局。']) {
      expect(payload,contains(value));
    }
    expect(store.contactCount(rule.id),1);
    expect(store.pendingContactNotices().single.id,run.id);
    expect(chat.messages.last.text,'那个结尾你喜欢吗？');
    expect(store.contactPlan(rule.id)['feeling'],'期待');
    expect(store.nextDue(),isNull);
  });

  test('仅保存相同设置时正在准备的消息仍会送达', () async {
    final rule = willingness(OxContactMode.both);
    answer = (req, _) {
      final saved = runtime.save(
        original: rule, name: rule.name, agent: rule.agent, session: owner,
        prompt: rule.prompt, trigger: rule.trigger, minutes: rule.minutes,
        grantContact: true, mode: OxContactMode.both,
      );
      expect(saved.revision, rule.revision);
      return response(req, {
        'content': '{"send":true,"feeling":"好奇","topic":"书","message":"小说读完了吗？"}',
      });
    };
    store.humanTurn('desk', time: DateTime.now().subtract(const Duration(minutes: 2)));
    await runtime.automation.attach(foreground: true);
    await waitFor(() => store.history(rule.id).firstOrNull?.status.active == false);
    expect(store.history(rule.id).single.status, OxWorkflowStatus.succeeded);
    expect(chat.messages.last.text, '小说读完了吗？');
    expect(store.contactCount(rule.id), 1);
  });

  for(final (body,status) in [
    ('{"send":false,"feeling":"想让故事沉淀一下"}',OxWorkflowStatus.skipped),
    ('{"send":true,"topic":"缺少感受和正文"}',OxWorkflowStatus.failed),
  ]){
    test('空闲时由会话模型决定，$status 不写消息也不重试',()async {
      final rule=willingness(OxContactMode.both);
      answer=(req,_)=>response(req,{'content':body});
      store.humanTurn('desk',time:DateTime.now().subtract(const Duration(minutes:2)));
      await runtime.automation.attach(foreground:true);
      await waitFor(()=>store.history(rule.id).firstOrNull?.status.active==false);
      expect(requests,hasLength(1));
      final run=store.history(rule.id).single;
      expect(run.status,status,reason:run.detail);
      expect(chat.messages, isEmpty);
      expect(store.contactCount(rule.id),0);
      expect(store.pendingContactNotices(),isEmpty);
      expect(store.nextDue(),isNull);
    });
  }

  test('模型判断期间撤回自动写入，不保存或通知', () async {
    final rule=willingness(OxContactMode.both);
    final finish=Completer<void>();
    answer=(req,_)async{
      await finish.future;
      await response(req,{'content':'{"send":true,"feeling":"好奇","topic":"书","message":"读完了吗？"}'});
    };
    store.humanTurn('desk',time:DateTime.now().subtract(const Duration(minutes:2)));
    await runtime.automation.attach(foreground:true);
    await waitFor(()=>requests.isNotEmpty);
    store.savePolicy(const OxWorkflowPolicy(allowChat:false));
    finish.complete();
    await waitFor(()=>store.history(rule.id).firstOrNull?.status.active==false);
    expect(chat.messages,isEmpty);
    expect(store.pendingContactNotices(),isEmpty);
    expect(store.ownedContact('desk',owner),isNull);
  });

  test('主动消息实际到达指定会话，保留另一会话的草稿与焦点，回执可追溯', () async {
    answer = (request, _) => response(request, {'content': '昨天那本书读得怎么样？'});
    store.savePolicy(const OxWorkflowPolicy(
      enabled: false, quietStart: 0, quietEnd: 0, intervalHours: 0,
    ));
    final contact = runtime.save(
      name: '主动联系', agent: 'desk', session: owner, prompt: '问问我的阅读进度',
      trigger: OxWorkflowTrigger.idle, minutes: 60, grantContact: true, maxContacts: 1,
    );
    chat.createSession('笔记', agentId: 'ox');
    final other = chat.activeSessionId;
    chat.saveDraft('正在写的书评');
    store.humanTurn('desk', time: DateTime.now().subtract(const Duration(hours: 2)));
    await runtime.automation.attach(foreground: true);
    await waitFor(() => store.history(contact.id).firstOrNull?.status.active == false);
    final run = store.history(contact.id).single;
    expect(run.status, OxWorkflowStatus.succeeded, reason: run.detail);
    expect(requests, hasLength(1));
    expect(runtime.chatTarget(run)?.session, owner);
    expect(chat.messagesOf(owner).last.text, '昨天那本书读得怎么样？');
    expect(chat.activeSessionId, other);
    expect(chat.currentDraft, '正在写的书评');
    expect(store.nextDue(), isNull);
    expect(store.collectDue(DateTime.now().add(const Duration(days: 2))), isEmpty);
    expect(store.pendingContactNotices().single.id, run.id);
  });

  test('今日显示归属有效的未完运行，已开始的运行排在队列前', () {
    final waiting = store.enqueue(rule('待核对书目').id);
    chat.createSession('馆藏会话', agentId: 'desk');
    final activeSession = chat.activeSessionId;
    final activeRule = runtime.save(
      name: '核对馆藏',
      agent: 'desk',
      session: activeSession,
      prompt: '核对馆藏记录。',
      trigger: OxWorkflowTrigger.manual,
    );
    final active = store.enqueue(activeRule.id);
    final now = DateTime.fromMillisecondsSinceEpoch(active.createdMs! + 500);
    expect(store.claim(active.id, time: now), isTrue);
    chat.createSession('图书室', agentId: 'ox');
    final otherSession = chat.activeSessionId;
    final otherRule = runtime.save(
      name: '归还图书',
      agent: 'ox',
      session: otherSession,
      prompt: '检查归还记录。',
      trigger: OxWorkflowTrigger.manual,
    );
    final other = store.enqueue(otherRule.id);
    final mismatchedRule = store.save(
      name: '待重新绑定',
      agent: 'desk',
      session: otherSession,
      prompt: '检查移交目录。',
      trigger: OxWorkflowTrigger.manual,
    );
    final mismatched = store.enqueue(mismatchedRule.id);
    final automaticRule = store.save(
      name: '定时核对',
      agent: 'desk',
      session: owner,
      prompt: '整理书目编号。',
      trigger: OxWorkflowTrigger.interval,
      minutes: 15,
    );
    final automatic = store.enqueue(
      automaticRule.id,
      trigger: OxWorkflowTrigger.interval.name,
    );

    final overview = runtime.todayOverview('desk', now: now);
    expect(overview.active.map((run) => run.id), [active.id, waiting.id]);
    expect(overview.active.map((run) => run.sessionId), [activeSession, owner]);
    final current = overview.current!;
    expect(current, same(overview.active.first));
    expect(current.id, active.id);
    expect(current.name, '核对馆藏');
    expect(current.status, OxWorkflowStatus.running);
    expect(current.startedAt, now);
    expect(overview.active[1].status, OxWorkflowStatus.queued);
    expect(
      overview.active[1].startedAt?.millisecondsSinceEpoch,
      waiting.createdMs,
    );
    store.awaitingApproval(active.id, true);
    final approval = runtime.todayOverview('desk', now: now).active.first;
    expect(approval.status, OxWorkflowStatus.approval);
    expect(approval.startedAt, now);
    store.awaitingApproval(active.id, false);
    expect(
      runtime.todayOverview('desk', now: now).active.first.status,
      OxWorkflowStatus.running,
    );
    store.finish(active.id, OxWorkflowStatus.succeeded);
    expect(runtime.todayOverview('desk', now: now).current?.id, waiting.id);
    store.finish(waiting.id, OxWorkflowStatus.cancelled);
    final completed = runtime.todayOverview('desk', now: now);
    expect(completed.active, isEmpty);
    expect(completed.current, isNull);
    expect(store.run(mismatched.id)?.status, OxWorkflowStatus.queued);
    expect(store.run(automatic.id)?.status, OxWorkflowStatus.queued);
    expect(runtime.todayOverview('ox', now: now).active.single.id, other.id);
    expect(runtime.todayOverview('unknown', now: now).active, isEmpty);
    expect(requests, isEmpty);
  });

  test('今日仅采用授权与归属有效的已登记时间，保留调度器实际顺延', () {
    const policy = OxWorkflowPolicy(enabled: true, intervalHours: 0);
    store.savePolicy(policy);
    final wall = DateTime.now();
    final quiet = DateTime(wall.year, wall.month, wall.day + 1, 23, 10);
    final review = quiet.subtract(const Duration(hours: 1));
    final morning = DateTime(quiet.year, quiet.month, quiet.day + 1, 8);
    OxWorkflowRule periodic(
      String name, {
      String agent = 'desk',
      String? session,
      bool enabled = true,
    }) => store.save(
      name: name,
      agent: agent,
      session: session ?? owner,
      prompt: '整理书目编号。',
      trigger: OxWorkflowTrigger.interval,
      minutes: 15,
      enabled: enabled,
    );

    final deferred = periodic('整理书目');
    expect(store.collectDue(quiet), isEmpty);
    expect(store.history(deferred.id).single.status, OxWorkflowStatus.skipped);
    expect(store.rule(deferred.id)!.nextMs, morning.millisecondsSinceEpoch);

    chat.createSession('图书室', agentId: 'ox');
    final otherSession = chat.activeSessionId;
    final other = periodic('归还图书', agent: 'ox', session: otherSession);
    final detached = periodic('待重新绑定', session: otherSession);
    final paused = periodic('待恢复', enabled: false);
    final missed = periodic('到期书目');
    final blocked = periodic('夜间检查');
    final db = sqlite3.open('${app.persistence!.filePath}.workflows.sqlite3');
    try {
      for (final (rule, due) in [
        (other, review),
        (detached, review),
        (paused, review),
        (missed, review.subtract(const Duration(minutes: 15))),
        (blocked, quiet),
      ]) {
        db.execute('UPDATE workflow_rule SET next_ms=? WHERE id=?', [
          due.millisecondsSinceEpoch,
          rule.id,
        ]);
      }
    } finally {
      db.close();
    }

    final next = runtime.todayOverview('desk', now: review.toUtc()).next!;
    expect(next.id, deferred.id);
    expect(next.name, '整理书目');
    expect(next.scheduledAt, morning);
    expect(runtime.todayOverview('ox', now: review).next?.id, other.id);
    expect(runtime.todayOverview('desk', now: morning).next?.id, deferred.id);
    expect(store.history(null), hasLength(1));
    expect(store.rule(blocked.id)!.nextMs, quiet.millisecondsSinceEpoch);
    store.savePolicy(const OxWorkflowPolicy(enabled: true, allowChat: false));
    expect(runtime.todayOverview('desk', now: review).next, isNull);
    store.savePolicy(policy);
    final profile = app.activeAgentById('desk')!;
    app.upsertAgent(profile.copyWith(archived: true));
    expect(runtime.todayOverview('desk', now: review).next, isNull);
    expect(requests, isEmpty);
  });

  test('今日检查日期范围末端的排程时仍适用免打扰', () {
    final now = DateTime.now();
    const latestMs = 8640000000000000;
    final timed = store.save(
      name: '长期书目',
      agent: 'desk',
      session: owner,
      prompt: '复核图书目录。',
      trigger: OxWorkflowTrigger.interval,
      minutes: (latestMs - now.millisecondsSinceEpoch) ~/ 60000 - 1,
    );
    final due = DateTime.fromMillisecondsSinceEpoch(timed.nextMs!);
    store.savePolicy(
      OxWorkflowPolicy(
        enabled: true,
        quietStart: due.hour,
        quietEnd: (due.hour + 2) % 24,
      ),
    );
    expect(runtime.todayOverview('desk', now: now).next, isNull);
    store.savePolicy(
      const OxWorkflowPolicy(enabled: true, quietStart: 0, quietEnd: 0),
    );
    expect(runtime.todayOverview('desk', now: now).next?.scheduledAt, due);
  });

  test('运行归入原会话，保留两边草稿、历史来源和长结果', () async {
    final body = List.filled(350, '索引条目。\n').join();
    answer = (r, _) => response(r, {'content': body});
    final r = rule();
    chat.saveDraft('原会话草稿');
    chat.createSession('另一本', agentId: 'ox');
    final viewer = chat.activeSessionId;
    chat.saveDraft('正在输入');
    final job = runtime.start(r.id);
    expect(runtime.start(r.id).id, job.id);
    await waitFor(
      () => store.run(job.id)?.status == OxWorkflowStatus.succeeded,
    );
    expect(requests, hasLength(1));
    expect(instructions(0), contains('书目来源-workflow'));
    expect(instructions(0), isNot(contains('书目来源-chat')));
    expect(chat.activeSessionId, viewer);
    expect(chat.currentDraft, '正在输入');
    expect(chat.messages, isEmpty);
    expect(store.run(job.id)!.result, body);
    chat.switchSession(owner);
    expect(chat.currentDraft, '原会话草稿');
    final q = chat.messages.first;
    expect(q.inputSource, OxChatInputSource.workflow);
    expect(OxChatMessage.fromJson(q.toJson()).inputSource, q.inputSource);
    expect(chat.messages.last.turnId, job.questionId);
    expect(chat.messages.last.id, job.replyId);
    expect(await chat.regenerateMessage(job.replyId), isTrue);
    expect(instructions(1), contains('书目来源-workflow'));
    expect(store.history(r.id), hasLength(1));
  });

  test('等待中的普通聊天保留所有权，取消一轮隔离迟到数据', () async {
    final gates = [Completer<void>(), Completer<void>()];
    answer = (r, i) async {
      if (i <= 2) await gates[i - 1].future;
      await response(r, {'content': '回执 $i'});
    };
    final user = chat.sendMessageWithActiveConfig('手工编辑');
    await waitFor(() => requests.length == 1);
    final a = runtime.start(rule('第一份').id);
    final b = runtime.start(rule('第二份').id);
    final c = runtime.start(rule('第三份').id);
    runtime.cancel(c.id);
    expect(store.run(c.id)!.status, OxWorkflowStatus.cancelled);
    expect(chat.activeOperationToken, isNotNull);
    gates.first.complete();
    await user;
    await waitFor(() => requests.length == 2);
    runtime.cancel(a.id);
    await waitFor(() => store.run(b.id)!.status == OxWorkflowStatus.succeeded);
    gates.last.complete();
    await Future<void>.delayed(const Duration(milliseconds: 25));
    expect(requests, hasLength(3));
    expect(store.run(a.id)!.status, OxWorkflowStatus.cancelled);
    expect(store.run(b.id)!.result, '回执 3');
    expect(
      chat.messages.where((r) => r.id == a.replyId).single.deliveryState,
      'interrupted',
    );
    expect(chat.messages.where((r) => r.id == c.questionId), isEmpty);
  });

  Future<void> restartForSchedule() async {
    final disk = app.persistence!;
    runtime.dispose();
    chat.dispose();
    app.dispose();
    app = OxAppProviders(persistence: disk)
      ..restoreFromDisk()
      ..ensureBuiltinTools();
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false);
    store = OxWorkflowStore.open(app.persistence!.filePath);
    runtime = OxWorkflowRuntime(store, chat);
    await runtime.initialize();
    await runtime.automation.attach(foreground: true);
    await Future<void>.delayed(const Duration(milliseconds: 80));
  }

  OxWorkflowRule startupRule() {
    store.savePolicy(
      const OxWorkflowPolicy(
        enabled: true,
        quietStart: 0,
        quietEnd: 0,
        intervalHours: 0,
      ),
    );
    return runtime.save(
      name: '到期书目',
      agent: 'desk',
      session: owner,
      prompt: '核对到期书目。',
      trigger: OxWorkflowTrigger.startup,
    );
  }

  OxWorkflowRule publicationRule(String name, {String? session}) =>
      runtime.save(
        name: name,
        agent: 'desk',
        session: session ?? owner,
        prompt: '核对作品登记。',
        trigger: OxWorkflowTrigger.artifactPublished,
        enabled: true,
      );

  Future<OxChatMessage> startPublication(
    Completer<void> sourceDone, {
    bool sourceFails = false,
  }) async {
    answer = (request, i) async {
      if (i == 1) {
        await response(request, {
          'tool_calls': [
            {
              'index': 0,
              'id': 'publish-catalog',
              'type': 'function',
              'function': {
                'name': OxWorkspacePublish.name,
                'arguments': jsonEncode({
                  'name': 'Catalog.md',
                  'content': '# Catalog\n\nReference copy.',
                }),
              },
            },
          ],
        }, finish: 'tool_calls');
      } else if (i == 2) {
        await sourceDone.future;
        if (sourceFails) {
          request.response.statusCode = HttpStatus.badRequest;
          await request.response.close();
        } else {
          await response(request, {'content': '已发布目录。'});
        }
      } else {
        await response(request, {'content': '已核对作品登记。'});
      }
    };
    expect(await chat.sendMessageWithActiveConfig('发布这份目录。'), isTrue);
    final source = chat.messagesOf(owner).last;
    chat.approvalFor(source.id)!.decide(OxApprovalStatus.approved);
    await waitFor(() => requests.length == 2);
    return source;
  }

  const publicationsAllowed = OxWorkflowPolicy(
    enabled: true,
    quietStart: 0,
    quietEnd: 0,
    intervalHours: 0,
  );

  test('真实发布等待来源回执，按同会话唯一运行且重开后不重复', () async {
    await runtime.automation.attach(foreground: true);
    await runtime.automation.updatePolicy(publicationsAllowed);
    final first = publicationRule('作品登记');
    final duplicate = publicationRule('第二条登记规则');
    chat.createSession('检查另一份目录', agentId: 'desk');
    final viewer = chat.activeSessionId;
    final other = publicationRule('其他会话', session: viewer);
    chat.switchSession(owner);

    final sourceDone = Completer<void>();
    try {
      final source = await startPublication(sourceDone);
      final saved = app.workspaceStore.files.singleWhere((f) => f.isArtifact);
      final event = store.history(first.id).single;
      expect(event.status, OxWorkflowStatus.queued);
      expect(event.publication?.id, saved.publication!.id);
      expect(event.publication?.messageId, source.id);
      expect(
        event.publication?.versionDigest,
        saved.publication!.versionDigest,
      );
      expect(source.deliveryState, 'streaming');
      expect(requests, hasLength(2));
      expect(store.history(duplicate.id), isEmpty);
      expect(store.history(other.id), isEmpty);

      chat.switchSession(viewer);
      sourceDone.complete();
      await waitFor(
        () => store.run(event.id)?.status == OxWorkflowStatus.succeeded,
      );
      expect(requests, hasLength(3));
      expect(chat.activeSessionId, viewer);
      expect(chat.messages, isEmpty);
      final state = app.persistence!.loadSync();
      final rows = (state['chatMessages'] as Map)[owner] as List;
      final question = rows.singleWhere((row) => row['id'] == event.questionId);
      expect(question['inputSource'], 'workflow');
      expect(question['text'], contains('Catalog.md'));
      expect(question['text'], contains(saved.publication!.id));
      expect(question['text'], isNot(contains('Reference copy.')));
      final reply = rows.singleWhere((row) => row['id'] == event.replyId);
      expect(reply['deliveryState'], 'sent');

      await restartForSchedule();
      expect(requests, hasLength(3));
      expect(store.history(first.id).single.id, event.id);
      expect(store.history(duplicate.id), isEmpty);
    } finally {
      if (!sourceDone.isCompleted) sourceDone.complete();
    }
  });

  for (final sourceFails in [true, false]) {
    test(sourceFails ? '来源轮次失败后保留作品，跳过自动运行' : '发送前作品改稿，跳过旧版本的自动运行', () async {
      await runtime.automation.attach(foreground: true);
      await runtime.automation.updatePolicy(publicationsAllowed);
      final rule = publicationRule('作品索引');
      final sourceDone = Completer<void>();
      try {
        final source = await startPublication(
          sourceDone,
          sourceFails: sourceFails,
        );
        final saved = app.workspaceStore.files.singleWhere((f) => f.isArtifact);
        final run = store.history(rule.id).single;
        expect(run.status, OxWorkflowStatus.queued);
        if (!sourceFails) {
          await app.saveWorkspaceFile(
            saved.copyWith(content: '# Revised catalog'),
            expected: saved,
          );
        }
        sourceDone.complete();
        await waitFor(
          () => store.run(run.id)?.status == OxWorkflowStatus.skipped,
        );
        expect(
          source.deliveryState,
          sourceFails ? anyOf('failed', 'interrupted') : 'sent',
        );
        expect(
          store.run(run.id)!.detail,
          sourceFails ? '作品来源回复未完成。' : '作品正文已更新。',
        );
        expect(
          app.workspaceStore.byPath(saved.path)?.publication?.id,
          run.publication?.id,
        );
        expect(requests, hasLength(2));
      } finally {
        if (!sourceDone.isCompleted) sourceDone.complete();
      }
    });
  }

  test('删除绑定聊天并恢复同名会话，定时规则保持暂停', () async {
    answer = (r, _) => response(r, {'content': '真实回执'});
    final original = startupRule();
    final archive = (await app.backupService.exportDocument(OxBackupScope.all))
        .json;
    chat.createSession('编目', agentId: 'desk');
    final replacement = chat.activeSessionId;
    chat.deleteSession(owner);
    await runtime.automation.attach(foreground: true);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final afterDelete = store.rule(original.id)!;
    final deleteRequests = requests.length;
    expect(store.history(original.id), isEmpty);
    expect(
      () => runtime.save(
        original: original,
        name: original.name,
        agent: 'desk',
        session: replacement,
        prompt: original.prompt,
        trigger: original.trigger,
      ),
      throwsStateError,
    );
    await app.importBackupJson(archive);
    await restartForSchedule();
    final afterImport = store.rule(original.id)!;
    expect(deleteRequests, 0);
    expect(afterDelete.session, isNull);
    expect(afterDelete.enabled, isFalse);
    expect(afterImport.enabled, isFalse);
    expect(requests, isEmpty);
    expect(chat.sessions.any((s) => s.id == replacement), isTrue);
    final selected = runtime.save(
      original: afterImport,
      name: original.name,
      agent: 'desk',
      session: replacement,
      prompt: original.prompt,
      trigger: original.trigger,
    );
    await restartForSchedule();
    await waitFor(
      () =>
          store.history(selected.id).firstOrNull?.status ==
          OxWorkflowStatus.succeeded,
    );
    expect(requests, hasLength(1));
    final run = store.history(selected.id).single;
    expect(run.session, replacement);
    expect(chat.messagesOf(replacement).last.id, run.replyId);
    expect(chat.messagesOf(owner), isEmpty);
  });

  test('归档 Agent 后暂停仍存在的绑定，恢复 Agent 后需再次启用自动触发', () async {
    answer = (r, _) => response(r, {'content': '实际自动请求'});
    final original = startupRule();
    final profile = app.activeAgentById('desk')!;
    app.upsertAgent(profile.copyWith(archived: true));
    await runtime.automation.attach(foreground: true);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final afterArchive = store.rule(original.id)!;
    final archivedRequests = requests.length;
    expect(store.history(original.id), isEmpty);
    expect(() => runtime.start(original.id), throwsStateError);
    await app.saveAgent(profile);
    await restartForSchedule();
    expect(archivedRequests, 0);
    expect(afterArchive.session, owner);
    expect(afterArchive.enabled, isFalse);
    expect(requests, isEmpty);
    final job = runtime.start(original.id);
    await waitFor(
      () => store.run(job.id)?.status == OxWorkflowStatus.succeeded,
    );
    expect(requests, hasLength(1));
  });

  test('单独导入同名聊天不会补回失去的会话绑定', () async {
    answer = (r, _) => response(r, {'content': '回执'});
    final original = startupRule();
    chat.createSession('保留的聊天', agentId: 'desk');
    chat.deleteSession(owner);
    final disk = OxPersistenceService(
      filePath: '${dir.path}/import/state.json',
    );
    disk.saveSync({
      'agents': [
        {'id': 'desk', 'name': '编目员'},
      ],
      'chatSessions': [
        {'id': 'imported', 'agentId': 'desk', 'title': '编目'},
      ],
    });
    final source = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(source.dispose);
    final archive = await source.backupService.exportDocument(
      OxBackupScope.all,
    );
    await app.importBackupJson(archive.json);
    await restartForSchedule();
    expect(
      chat.sessions.any((s) => s.id == 'imported' && s.title == '编目'),
      isTrue,
    );
    expect(store.rule(original.id)!.session, isNull);
    expect(store.rule(original.id)!.enabled, isFalse);
    expect(store.history(original.id), isEmpty);
    expect(requests, isEmpty);
  });

  test('改绑撤回原会话的排队轮次，手工聊天和另一会话的规则继续', () async {
    final gate = Completer<void>();
    answer = (r, i) async {
      if (i == 1) await gate.future;
      await response(r, {'content': '回执 $i'});
    };
    final original = startupRule();
    chat.createSession('编目', agentId: 'desk');
    final other = chat.activeSessionId;
    final kept = runtime.save(
      name: '仍可运行',
      agent: 'desk',
      session: other,
      prompt: '另一项核对',
      trigger: OxWorkflowTrigger.startup,
    );
    final user = chat.sendMessageWithActiveConfig('手工核对');
    await waitFor(() => requests.length == 1);
    await runtime.automation.attach(foreground: true);
    final queued = store.history(original.id).single;
    expect(queued.status, OxWorkflowStatus.queued);
    chat.switchSession(owner);
    chat.updateActiveSessionBinding(agentId: 'ox');
    chat.updateActiveSessionBinding(agentId: 'desk');
    expect(store.rule(original.id)!.session, isNull);
    expect(store.run(queued.id)!.status, OxWorkflowStatus.cancelled);
    expect(store.run(queued.id)!.session, owner);
    expect(store.rule(kept.id)!.enabled, isTrue);
    expect(chat.activeOperationToken, isNotNull);
    gate.complete();
    expect(await user, isTrue);
    await waitFor(
      () => store.history(kept.id).single.status == OxWorkflowStatus.succeeded,
    );
    expect(requests, hasLength(2));
    expect((requests.last['messages'] as List).last['content'], '另一项核对');
    expect(chat.messagesOf(other).last.text, '回执 2');
    expect(chat.messagesOf(owner), isEmpty);
  });

  test('升级后的首次启动在调度前处理旧库中的无效目标', () async {
    answer = (r, _) => response(r, {'content': '回执'});
    final orphan = startupRule();
    final disk = app.persistence!;
    final profile = app.activeAgentById('desk')!;
    chat.createSession('同一 Agent 另一会话', agentId: 'desk');
    final remaining = chat.activeSessionId;
    final paused = runtime.save(
      name: '保留绑定',
      agent: 'desk',
      session: remaining,
      prompt: '另一项核对',
      trigger: OxWorkflowTrigger.startup,
    );
    runtime.dispose();
    chat.deleteSession(owner);
    app.upsertAgent(profile.copyWith(archived: true));
    chat.dispose();
    app.dispose();
    app = OxAppProviders(persistence: disk)..restoreFromDisk();
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false);
    store = OxWorkflowStore.open(disk.filePath);
    final queued = store.enqueue(orphan.id);
    runtime = OxWorkflowRuntime(store, chat);
    await runtime.initialize();
    await runtime.automation.attach(foreground: true);
    expect(store.rule(orphan.id)!.session, isNull);
    expect(store.rule(paused.id)!.session, remaining);
    expect(store.rule(paused.id)!.enabled, isFalse);
    expect(store.run(queued.id)!.status, OxWorkflowStatus.cancelled);
    await app.saveAgent(profile);
    await restartForSchedule();
    expect(requests, isEmpty);
  });

  test('SQLite 暂被其他写入者占用，恢复 Agent 后仍重试暂停原规则', () async {
    answer = (r, _) => response(r, {'content': '回执'});
    final original = startupRule();
    final agent = app.activeAgentById('desk')!;
    final other = sqlite3.open(
      '${app.persistence!.filePath}.workflows.sqlite3',
    );
    try {
      other.execute('BEGIN IMMEDIATE');
      app.upsertAgent(agent.copyWith(archived: true));
      expect(runtime.storageError, contains('无法更新工作流归属'));
      expect(store.rule(original.id)!.enabled, isTrue);
    } finally {
      other.close();
    }
    app.upsertAgent(agent);
    await waitFor(() => !store.rule(original.id)!.enabled);
    expect(runtime.storageError, isNull);
    expect(store.rule(original.id)!.session, owner);
    await restartForSchedule();
    expect(requests, isEmpty);
  });

  test('传输中导入其他资料，新会话草稿和附件可用，原请求按原归属结束', () async {
    final gate = Completer<void>();
    answer = (r, _) async {
      await gate.future;
      await response(r, {'content': '目的端回执'});
    };
    final sourceDisk = OxPersistenceService(
      filePath: '${dir.path}/source/state.json',
    );
    sourceDisk.saveSync({
      'agents': [
        {'id': 'book', 'name': '读书'},
      ],
      'chatSessions': [
        {'id': 'notes', 'agentId': 'book', 'title': '阅读笔记'},
      ],
      'chatDrafts': {'notes': '迁移过来的段落'},
      'chatPendingAttachments': {
        'notes': [
          {'id': 'p1', 'name': '书目.txt', 'kind': 'file', 'sizeLabel': '28 B'},
        ],
      },
    });
    final source = OxAppProviders(persistence: sourceDisk)..restoreFromDisk();
    final db = OxWorkflowStore.open(sourceDisk.filePath);
    addTearDown(() {
      db.close();
      source.dispose();
    });
    db.save(
      name: '整理书目',
      agent: 'book',
      session: 'notes',
      prompt: '整理书目',
      trigger: OxWorkflowTrigger.manual,
    );
    final archive = await source.backupService.exportDocument(
      OxBackupScope.all,
    );
    final active = chat.sendMessageWithActiveConfig('等待中的问题');
    await waitFor(() => requests.length == 1);
    final token = chat.activeOperationToken;
    await app.importBackupJson(archive.json);
    expect(chat.activeOperationToken, token);
    expect(chat.activeSessionId, owner);
    gate.complete();
    expect(await active, isTrue);
    expect(requests, hasLength(1));
    expect(chat.messages.last.text, '目的端回执');
    chat.switchSession('notes');
    expect(chat.currentDraft, '迁移过来的段落');
    expect(chat.pendingAttachments.single.name, '书目.txt');
    expect(chat.messages, isEmpty);
    chat.flushDraftNow();
    expect(
      app.persistence!.loadSync()['chatPendingAttachments']['notes'],
      hasLength(1),
    );
  });

  test('要求审批的工具只在所属会话获准执行，并按 tool 来源续轮', () async {
    var calls = 0;
    app.toolRegistry.upsert(
      const OxToolSpec(
        name: 'memory_search',
        description: '查阅索引',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.ask,
      ),
    );
    app.toolExecutor.registerHandler('memory_search', (args) async {
      calls++;
      return '核准的书目';
    });
    answer = (r, i) => i == 1
        ? response(r, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'read',
                'type': 'function',
                'function': {'name': 'memory_search', 'arguments': '{}'},
              },
            ],
          }, finish: 'tool_calls')
        : response(r, {'content': '已编目'});
    final run = runtime.start(rule().id);
    await waitFor(() => store.run(run.id)!.status == OxWorkflowStatus.approval);
    expect(calls, 0);
    chat.createSession('其他会话', agentId: 'desk');
    chat.resolveApproval(run.replyId, OxApprovalStatus.approved);
    expect(calls, 0);
    chat.switchSession(owner);
    chat.resolveApproval(run.replyId, OxApprovalStatus.approved);
    await waitFor(
      () => store.run(run.id)!.status == OxWorkflowStatus.succeeded,
    );
    expect(calls, 1);
    expect(instructions(0), contains('书目来源-workflow'));
    expect(instructions(1), contains('书目来源-tool'));
    expect(store.run(run.id)!.result, '已编目');
  });

  test('进程恢复只核对原会话终态，已有请求不再发送', () async {
    answer = (r, _) => response(r, {'content': '完整的校对结果'});
    final sent = store.enqueue(rule('已发出').id);
    store.claim(sent.id);
    await chat.sendWorkflowMessage(sent.prompt!, (
      agent: sent.agent,
      session: owner,
      turn: sent.questionId,
      message: sent.replyId,
    ));
    final lost = store.enqueue(rule('缺回执').id);
    store.claim(lost.id);
    runtime.dispose();
    chat.dispose();
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false);
    store = OxWorkflowStore.open(app.persistence!.filePath);
    runtime = OxWorkflowRuntime(store, chat);
    await runtime.initialize();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(requests, hasLength(1));
    expect(store.run(sent.id)!.status, OxWorkflowStatus.succeeded);
    expect(store.run(sent.id)!.result, '完整的校对结果');
    expect(store.run(lost.id)!.status, OxWorkflowStatus.interrupted);
    expect(store.run(lost.id)!.result, isNull);
    expect(runtime.todayOverview('desk', now: DateTime.now()).active, isEmpty);
  });
  test('另一个运行器打开相同数据库，不会把仍在进行的请求认定为进程中断', () async {
    final gate = Completer<void>();
    answer = (request, i) async {
      await gate.future;
      await response(request, {'content': '正常收尾'});
    };
    final a = runtime.start(rule().id);
    await waitFor(() => requests.length == 1);
    final monitor = OxWorkflowRuntime(
      OxWorkflowStore.open(app.persistence!.filePath),
      chat,
    );
    try {
      await monitor.initialize();
      expect(monitor.store.run(a.id)!.status, OxWorkflowStatus.running);
      final observed = monitor
          .todayOverview('desk', now: DateTime.now())
          .active
          .single;
      expect(observed.id, a.id);
      expect(observed.status, OxWorkflowStatus.running);
      expect(monitor.start(a.rule).id, a.id);
      gate.complete();
      await waitFor(
        () => monitor.store.run(a.id)!.status == OxWorkflowStatus.succeeded,
      );
      expect(
        monitor.todayOverview('desk', now: DateTime.now()).active,
        isEmpty,
      );
      expect(requests, hasLength(1));
    } finally {
      monitor.dispose();
    }
  });

  test('用户取消审批后，旧消息上的按钮无法执行该工具', () async {
    var calls = 0;
    app.toolRegistry.upsert(
      const OxToolSpec(
        name: 'memory_search',
        description: '确认目录',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.ask,
      ),
    );
    app.toolExecutor.registerHandler('memory_search', (args) async {
      calls++;
      return '目录';
    });
    answer = (r, i) => response(r, {
      'tool_calls': [
        {
          'index': 0,
          'id': 'c1',
          'type': 'function',
          'function': {'name': 'memory_search', 'arguments': '{}'},
        },
      ],
    }, finish: 'tool_calls');
    final a = runtime.start(rule().id);
    await waitFor(() => store.run(a.id)!.status == OxWorkflowStatus.approval);
    runtime.cancel(a.id);
    chat.resolveApproval(a.replyId, OxApprovalStatus.approved);
    expect(chat.messages.last.approvalStatus, OxApprovalStatus.timeout);
    expect(store.run(a.id)!.status, OxWorkflowStatus.cancelled);
    expect(calls, 0);
    expect(requests, hasLength(1));
  });

  test('Agent 归档时取消原有审批，恢复后点击旧卡也不会续发', () async {
    var calls = 0;
    app.toolRegistry.upsert(
      const OxToolSpec(
        name: 'memory_search',
        description: '查阅书目',
        source: OxToolSource.builtin,
        policy: OxToolPolicy.ask,
      ),
    );
    app.toolExecutor.registerHandler('memory_search', (_) async {
      calls++;
      return '原有书目';
    });
    answer = (r, i) => i == 1
        ? response(r, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'read',
                'type': 'function',
                'function': {'name': 'memory_search', 'arguments': '{}'},
              },
            ],
          }, finish: 'tool_calls')
        : response(r, {'content': '已查阅'});
    final original = startupRule();
    await runtime.automation.attach(foreground: true);
    await waitFor(
      () =>
          store.history(original.id).firstOrNull?.status ==
          OxWorkflowStatus.approval,
    );
    final run = store.history(original.id).single;
    final profile = app.activeAgentById('desk')!;
    app.upsertAgent(profile.copyWith(archived: true));
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await app.saveAgent(profile);
    chat.resolveApproval(run.replyId, OxApprovalStatus.approved);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(store.run(run.id)!.status, OxWorkflowStatus.interrupted);
    expect(chat.messages.last.approvalStatus, OxApprovalStatus.timeout);
    expect(calls, 0);
    expect(requests, hasLength(1));
  });

  test('已发出的工作流在归档时中断，恢复后迟到的回复不覆盖下一轮', () async {
    final gate = Completer<void>();
    answer = (r, i) async {
      if (i == 1) await gate.future;
      await response(r, {'content': i == 1 ? '以前的回执' : '用户本轮'});
    };
    final original = startupRule();
    await runtime.automation.attach(foreground: true);
    await waitFor(() => requests.length == 1);
    final run = store.history(original.id).single;
    final agent = app.activeAgentById('desk')!;
    app.upsertAgent(agent.copyWith(archived: true));
    app.upsertAgent(agent);
    expect(store.run(run.id)!.status, OxWorkflowStatus.interrupted);
    expect(chat.activeOperationToken, isNull);
    expect(await chat.sendMessageWithActiveConfig('手工再查一次'), isTrue);
    gate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(requests, hasLength(2));
    expect(
      chat
          .messagesOf(owner)
          .where((m) => m.id == run.replyId)
          .single
          .deliveryState,
      'interrupted',
    );
    expect(chat.messagesOf(owner).last.text, '用户本轮');
    expect(store.history(original.id), hasLength(1));
    expect(store.rule(original.id)!.enabled, isFalse);
  });
  test('已授权的 stdio 在普通聊天按需启动，手动工作流只使用本地工具', () async {
    final marker = File('${dir.path}/calendar-events.jsonl');
    final file = File('test/fixtures/mcp/calendar_server.py').absolute;
    expect(
      await app.saveMcpServer(
        OxMcpServerConfig(
          id: 'calendar',
          name: '日历',
          command: 'python3',
          arguments: [file.path, 'modern', marker.path],
          agentIds: {'desk'},
        ),
        approveLaunch: true,
      ),
      isTrue,
    );
    answer = (r, i) => response(r, {'content': '整理完成'});
    final task = runtime.start(rule().id);
    await waitFor(
      () => store.run(task.id)!.status == OxWorkflowStatus.succeeded,
    );
    expect(marker.existsSync(), isFalse);
    expect(
      (requests.single['tools'] as List).every(
        (t) => !(t['function']['name'] as String).startsWith('mcp_'),
      ),
      isTrue,
    );
    expect(await chat.sendMessageWithActiveConfig('明天是星期几'), isTrue);
    expect(marker.readAsStringSync(), contains('tools/list'));
    expect(
      (requests.last['tools'] as List).any(
        (t) => (t['function']['name'] as String).startsWith('mcp_weekday_'),
      ),
      isTrue,
    );
  });

  test('工作流执行层拒绝模型返回的未声明工具，允许的正常聊天配置仍保留', () async {
    var executions = 0;
    app.toolExecutor.registerHandler('shell_exec', (args) async {
      executions++;
      return '越权';
    });
    answer = (r, i) => i == 1
        ? response(r, {
            'tool_calls': [
              {
                'index': 0,
                'id': 'blocked',
                'type': 'function',
                'function': {'name': 'shell_exec', 'arguments': '{}'},
              },
            ],
          }, finish: 'tool_calls')
        : response(r, {'content': '已跳过这项操作。'});
    final run = runtime.start(rule().id);
    await waitFor(
      () => store.run(run.id)!.status == OxWorkflowStatus.succeeded,
    );
    expect(executions, 0);
    final tools = (requests.first['tools'] as List)
        .map((m) => m['function']['name'])
        .toSet();
    expect(tools, {
      'memory_search',
      'memory_add',
      OxAgentDiaryTool.name,
      OxAgentAccountsTool.name,
      OxAgentActivityTool.name,
      OxAgentActivityTool.shareName,
      OxAgentReadingTool.name,
    });
    expect(
      (requests.last['messages'] as List)
          .where((m) => m['role'] == 'tool')
          .single['content'],
      contains('不在工作流允许'),
    );
    expect(app.toolRegistry.byName('shell_exec')!.enabled, isTrue);
  });

  test('闲暇阅读的实际工作流按页读完，在原 Agent 记录感想并保留精简回执', () async {
    const reflection = '相邻小节分别描述水位与标尺，适合一起对照查阅。';
    final text = "${'取样按岸边标尺记录。' * 450}\n## 日落后\n河面归于平静。";
    app.workspaceStore.upsert(OxWorkspaceFile(
      path: '巡查手记.md', content: text,
    ));
    app.workspaceStore.upsert(const OxWorkspaceFile(
      path: '其他馆藏.md', content: '另一个 Agent 的独立记录。',
    ));
    final reading = app.agentReading;
    final item = await reading.enqueue('desk', '巡查手记.md');
    await reading.enqueue('ox', '其他馆藏.md');
    chat.createSession('同时打开的聊天', agentId: 'ox');
    final other = chat.activeSessionId;
    final pages = <String>[];
    final results = <Map<String, dynamic>>[];
    answer = (request, number) async {
      if (number == 1) {
        await readingCall(request, 'read-next', {'action': 'read'});
        return;
      }
      final last = (requests.last['messages'] as List).last as Map;
      final result = jsonDecode(last['content'] as String) as Map<String, dynamic>;
      results.add(result);
      if (result['status'] == 'reading') {
        expect(app.agentPresence.readingFor('desk')?.id, item.id);
        expect(app.agentPresence.readingFor('ox'), isNull);
        pages.add(result['text'] as String);
        final id = result['reading_id'] as String;
        final token = result['page_token'] as String;
        await readingCall(request, 'read-part-$number', result['has_more'] == true
            ? {'action': 'read', 'reading_id': id, 'previous_page': token}
            : {
                'action': 'finish',
                'reading_id': id,
                'page_token': token,
                'reflection': reflection,
              });
        return;
      }
      expect(app.agentPresence.readingFor('desk'), isNull);
      await response(request, {'content': '阅读已完成，感想已保存。'});
    };
    final run = runtime.start(rule('闲暇阅读').id);
    await waitFor(() => store.run(run.id)?.status == OxWorkflowStatus.succeeded);
    expect(app.agentPresence.readingFor('desk'), isNull);
    expect(pages.length, greaterThan(1));
    expect(pages.join(), text);
    expect(results.last['status'], 'finished');
    expect(results.last['reading_id'], item.id);
    expect(chat.messagesOf(other), isEmpty);
    expect(chat.messagesOf(owner).last.text, '阅读已完成，感想已保存。');
    final disk = app.persistence!;
    await waitFor(() => jsonEncode(disk.loadSync()['chatMessages']).contains('已保存读后感'));
    final history = jsonEncode(disk.loadSync()['chatMessages']);
    expect(history, isNot(contains('取样按岸边标尺记录')));
    expect(history, isNot(contains(reflection)));
    expect(jsonEncode(requests), isNot(contains('另一个 Agent 的独立记录。')));
    final restored = OxAgentReadingStore(disk.filePath, app.workspaceStore);
    addTearDown(restored.dispose);
    final saved = (await restored.find('desk', item.id))!;
    expect(saved.progress, 100);
    expect(saved.reflection, reflection);
    expect(await restored.find('ox', item.id), isNull);
    final day = DateTime.now();
    final activity = jsonDecode(await OxAgentActivityTool.read(
      app.workspaceStore,
      app.agentAccounts,
      {'kind': 'reading'},
      agentId: 'desk',
      checkCurrent: () {},
      now: day,
      reading: restored,
    )) as Map;
    expect((activity['events'] as List).whereType<Map>(), contains(
      containsPair('state', 'finished'),
    ));
    expect(jsonEncode(activity), isNot(contains('河面归于平静')));
  });

  test('阅读资料在模型续轮前改版会阻止正文发出', () async {
    const original = '水岸观察样记。';
    app.workspaceStore.upsert(const OxWorkspaceFile(
      path: '水岸.md', content: original,
    ));
    final item = await app.agentReading.enqueue('desk', '水岸.md');
    answer = (request, number) => number == 1
        ? readingCall(request, 'read-page', {'action': 'read'})
        : response(request, {'content': '阅读完成。'});
    var changed = false;
    chat.addListener(() {
      final trace = chat.messagesOf(owner).lastOrNull?.toolChain.lastOrNull;
      if (changed || trace?.outputSummary != '已打开阅读资料') return;
      changed = true;
      app.workspaceStore.updateContent('水岸.md', '雨后水位观察样记。');
    });
    final run = runtime.start(rule('继续读手记').id);
    await waitFor(() => store.run(run.id)?.status == OxWorkflowStatus.failed);
    expect(changed, isTrue);
    expect(requests, hasLength(1));
    expect(jsonEncode(requests.single), isNot(contains(original)));
    final saved = (await app.agentReading.find('desk', item.id))!;
    expect(saved.progress, 0);
    expect(app.agentReading.sourceAvailable(saved), isFalse);
  });

  test('无法限定本轮工具权限的 Harness 在发送前返回原因，不自动切换 Agent 或 Provider', () async {
    app.upsertAgent(
      app
          .activeAgentById('desk')!
          .copyWith(
            harness: 'codex',
            harnessEndpoint: 'http://127.0.0.1:${server.port}',
          ),
    );
    final run = runtime.start(rule().id);
    await waitFor(() => store.run(run.id)!.status == OxWorkflowStatus.failed);
    expect(store.run(run.id)!.detail, contains('Harness'));
    expect(requests, isEmpty);
    expect(chat.messages, isEmpty);
    expect(app.activeAgentById('desk')!.harness, 'codex');
  });
}
