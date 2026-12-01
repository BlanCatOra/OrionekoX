import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  late Directory directory;
  late HttpServer server;
  late OxAppProviders app;
  late OxChatRuntimeController chat;
  late OxPersistenceService disk;
  final posts = <({String path, Map<String, dynamic> body})>[];
  late Future<void> Function(HttpRequest, int) answer;
  late String viewer;
  const svg = '<svg viewBox="0 0 10 10"><circle r="3"/></svg>';
  const nextSvg = '<svg viewBox="0 0 10 10"><circle r="4"/></svg>';
  Future<void> output(
    HttpRequest request,
    Map<String, dynamic> delta, [
    String stop = 'stop',
  ]) async {
    request.response.headers.contentType = ContentType(
      'text',
      'event-stream',
      charset: 'utf-8',
    );
    request.response.write(
      'data: ${jsonEncode({
        'choices': [
          {'delta': delta, 'finish_reason': stop},
        ],
      })}\n\ndata: [DONE]\n\n',
    );
    await request.response.close();
  }

  Future<void> call(
    HttpRequest request,
    String name,
    Map<String, dynamic> args,
  ) => output(request, {
    'tool_calls': [
      {
        'index': 0,
        'id': 'call-pet',
        'type': 'function',
        'function': {'name': name, 'arguments': jsonEncode(args)},
      },
    ],
  }, 'tool_calls');
  Future<void> until(bool Function() check) async {
    final end = DateTime.now().add(const Duration(seconds: 4));
    while (!check()) {
      if (DateTime.now().isAfter(end)) fail('等待本地请求超时');
      await Future<void>.delayed(const Duration(milliseconds: 8));
    }
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('desk_pet_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    posts.clear();
    answer = (r, _) => output(r, {'content': '听到了'});
    server.listen((r) async {
      final map =
          jsonDecode(await utf8.decoder.bind(r).join()) as Map<String, dynamic>;
      posts.add((path: r.uri.path, body: map));
      try {
        await answer(r, posts.length);
      } on SocketException {
        // 用户可以在发送途中关闭同步。
      }
    });
    disk = OxPersistenceService(filePath: '${directory.path}/state.json');
    app = OxAppProviders(persistence: disk)..ensureBuiltinTools();
    for (final id in ['a', 'b']) {
      app.upsertProvider(
        OxProviderConfig(
          id: 'p$id',
          name: '本地 $id',
          endpoint: 'http://127.0.0.1:${server.port}/$id/v1',
          models: const ['local'],
          selectedModel: 'local',
        ),
      );
      app.upsertAgent(
        OxAgentSummary(
          id: id,
          name: '编辑 $id',
          providerId: 'p$id',
          model: 'local',
        ),
      );
    }
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false)
      ..createSession('私聊', agentId: 'a');
    viewer = chat.activeSessionId;
    chat.saveDraft('保留这段草稿');
    chat.flushDraftNow();
    for (final id in ['first', 'second']) {
      app.homeAppsStore.add(
        OxHomeApp(
          id: id,
          type: OxHomeAppType.desktopPet,
          title: id,
          content: svg,
        ),
      );
    }
  });
  tearDown(() async {
    chat.dispose();
    app.dispose();
    await server.close(force: true);
    await directory.delete(recursive: true);
  });
  void bind(String id, String agent, [bool enabled = true]) => app.homeAppsStore
      .linkPetAgent(appId: id, agentId: agent, deliver: enabled);
  OxPetEvent gesture(
    String id, [
    OxPetPart part = OxPetPart.head,
    bool drag = false,
  ]) => app.homeAppsStore.recordPetEvent(
    appId: id,
    type: drag ? OxPetEventType.dragEnd : OxPetEventType.tap,
    part: part,
    fromX: 12,
    fromY: 23,
    toX: 64,
    toY: 82,
  );
  OxPetEvent latest(String id) => app.homeAppsStore.eventsFor(id).first;
  String artwork(String id) =>
      app.homeAppsStore.apps.singleWhere((a) => a.id == id).content;
  Set<String> names(int i) => {
    for (final t in posts[i].body['tools'] as List? ?? [])
      t['function']['name'] as String,
  };

  test('仅新手势送往绑定服务商，各只的会话、前台草稿和冷开的历史独立', () async {
    await chat.sendDesktopPetEvent(gesture('first'));
    expect(latest('first').deliveryStatus, OxPetDeliveryStatus.pendingNoAgent);
    bind('first', 'a', false);
    await chat.sendDesktopPetEvent(gesture('first'));
    expect(latest('first').deliveryStatus, OxPetDeliveryStatus.localOnly);
    bind('second', 'b');
    for (final part in OxPetPart.values) {
      final event = gesture('second', part, part == OxPetPart.body);
      await chat.sendDesktopPetEvent(event);
      await chat.sendDesktopPetEvent(event);
      expect(latest('second').deliveryStatus, OxPetDeliveryStatus.delivered);
    }
    expect(posts, hasLength(4));
    for (final (i, part) in OxPetPart.values.indexed) {
      expect(posts[i].path, '/b/v1/chat/completions');
      final rows = posts[i].body['messages'] as List;
      expect(rows.where((v) => v['role'] == 'user'), hasLength(1));
      final data = jsonDecode(rows.last['content'] as String);
      expect(data['appId'], 'second');
      expect(data['part'], part.wireName);
      final system = rows
          .where((r) => r['role'] == 'system')
          .map((r) => r['content'])
          .join();
      expect(names(i), {'desk_pet_set_svg'});
      expect(system, contains('# OX.md'));
      expect(system, isNot(contains('`desk_list`')));
      expect(system, isNot(contains('`memory_search`')));
    }
    expect(jsonDecode(posts.last.body['messages'].last['content'])['from'], [
      12,
      23,
    ]);
    final target = chat.desktopPetSession('second', 'b')!.id;
    expect(
      chat
          .messagesOf(target)
          .map((m) => m.isUser ? m.inputSource.name : m.text),
      [
        'desktopPet',
        '听到了',
        'desktopPet',
        '听到了',
        'desktopPet',
        '听到了',
        'desktopPet',
        '听到了',
      ],
    );
    expect(chat.activeSessionId, viewer);
    expect(app.currentAgentId, 'a');
    expect(chat.currentDraft, '保留这段草稿');
    expect(chat.messages, isEmpty);
    bind('first', 'a');
    await chat.sendDesktopPetEvent(gesture('first'));
    expect(chat.desktopPetSession('first', 'a')!.id, isNot(target));
    expect(posts.last.path, '/a/v1/chat/completions');
    chat.dispose();
    app.dispose();
    app = OxAppProviders(persistence: disk)
      ..restoreFromDisk()
      ..ensureBuiltinTools();
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false);
    for (final historic in app.homeAppsStore.petEvents) {
      await chat.sendDesktopPetEvent(historic);
    }
    expect(posts, hasLength(5));
    expect(latest('second').deliveryStatus, OxPetDeliveryStatus.delivered);
    expect(chat.activeSessionId, viewer);
    expect(chat.desktopPetSession('second', 'b')!.id, target);
    expect(chat.messagesOf(target), hasLength(8));
  });

  test('在用聊天和失败回执不冒充送达，忙时的手势不排队', () async {
    bind('second', 'b');
    final release = Completer<void>();
    answer = (r, _) async {
      await release.future;
      await output(r, {'content': '前台完成'});
    };
    final foreground = chat.sendMessageWithActiveConfig('继续校对');
    await until(() => posts.isNotEmpty);
    await chat.sendDesktopPetEvent(gesture('second'));
    expect(latest('second').deliveryStatus, OxPetDeliveryStatus.recorded);
    expect(latest('second').deliveryNote, contains('正忙'));
    expect(chat.desktopPetSession('second', 'b'), isNull);
    release.complete();
    await foreground;
    expect(posts, hasLength(1));
    answer = (r, _) async {
      r.response.statusCode = 503;
      await r.response.close();
    };
    await chat.sendDesktopPetEvent(gesture('second'));
    expect(posts, hasLength(2));
    expect(latest('second').deliveryStatus, OxPetDeliveryStatus.failed);
    expect(chat.activeSessionId, viewer);
    expect(chat.messages.last.text, '前台完成');
    expect(chat.lastErrorMessage, isNull);
  });

  test('真实绘制工具只改发起桌宠，错误目标和未声明工具没有副作用', () async {
    bind('second', 'b');
    var target = <String, dynamic>{'svg': nextSvg, 'mood': '高兴'};
    var tool = 'desk_pet_set_svg';
    answer = (r, n) =>
        n.isOdd ? call(r, tool, target) : output(r, {'content': '完成'});
    await chat.sendDesktopPetEvent(gesture('second'));
    expect(artwork('first'), svg);
    expect(artwork('second'), nextSvg);
    expect(app.homeAppsStore.apps.last.mood, '高兴');
    expect(posts[1].body['messages'].last['content'], contains('已更新陪伴'));
    target = {'id': 'first', 'svg': nextSvg};
    await chat.sendDesktopPetEvent(gesture('second'));
    expect(artwork('first'), svg);
    expect(posts[3].body['messages'].last['content'], contains('当前绑定'));
    tool = 'desk_list';
    target = {};
    await chat.sendDesktopPetEvent(gesture('second'));
    expect(posts[5].body['messages'].last['content'], isNot(contains('first')));
    expect(names(4), {'desk_pet_set_svg'});
    app.upsertAgent(app.activeAgentById('b')!.copyWith(toolPolicy: 'never'));
    await chat.sendDesktopPetEvent(gesture('second'));
    expect(names(6), isEmpty);
    expect(
      (posts[6].body['messages'] as List).first.toString(),
      isNot(contains('desk_pet_set_svg')),
    );
  });

  test('重新启用绑定不会恢复等待审批的旧绘制，重复批准只执行一轮', () async {
    bind('second', 'b');
    app.toolRegistry.setPolicy('desk_pet_set_svg', OxToolPolicy.ask);
    answer = (r, n) => n < 3
        ? call(r, 'desk_pet_set_svg', {'svg': nextSvg})
        : output(r, {'content': '完成'});
    await chat.sendDesktopPetEvent(gesture('second'));
    final target = chat.desktopPetSession('second', 'b')!;
    expect(chat.activeSessionId, viewer);
    expect(chat.hasPendingApproval(target.id), isTrue);
    expect(latest('second').deliveryStatus, OxPetDeliveryStatus.awaitingApproval);
    chat.switchSession(target.id);
    final old = chat.approvalFor(chat.messages.last.id)!;
    bind('second', 'b', false);
    bind('second', 'b');
    old.decide(OxApprovalStatus.approved);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(posts, hasLength(1));
    expect(artwork('second'), svg);
    expect(chat.messages.last.approvalStatus, OxApprovalStatus.timeout);
    await chat.sendDesktopPetEvent(gesture('second'));
    final fresh = chat.approvalFor(chat.messages.last.id)!;
    fresh.decide(OxApprovalStatus.approved);
    fresh.decide(OxApprovalStatus.approved);
    await until(() => chat.messages.last.deliveryState == 'sent');
    expect(posts, hasLength(3));
    expect(latest('second').deliveryStatus, OxPetDeliveryStatus.delivered);
    expect(artwork('second'), nextSvg);
    expect(artwork('first'), svg);
  });

  test('移除角色的指定服务商后不向活动服务商发送手势', () async {
    bind('first', 'a');
    app.removeProvider('pa');
    await chat.sendDesktopPetEvent(gesture('first'));
    expect(posts, isEmpty);
    expect(latest('first').deliveryStatus, OxPetDeliveryStatus.failed);
    expect(chat.desktopPetSession('first', 'a'), isNull);
  });

  test('形象可以更新命名区域和心情，轻抚保留画面内坐标', () async {
    bind('second', 'b');
    answer = (request, n) => n == 1 ? call(request, 'desk_pet_set_svg', {
      'mood': '喜欢这朵花',
      'regions': [{'name': '花瓣', 'x': 0.2, 'y': 0.1, 'width': 0.4, 'height': 0.3}],
    }) : output(request, {'content': '看到了'});
    await chat.sendDesktopPetEvent(gesture('second'));
    final card = app.homeAppsStore.apps.singleWhere((a) => a.id == 'second');
    expect(card.content, svg);
    expect(card.regions.single.contains(.3, .2), isTrue);
    final touch = app.homeAppsStore.recordPetEvent(appId: card.id,
      type: OxPetEventType.dragEnd, part: OxPetPart.head, relative: true,
      region: card.regions.single.name, fromX: 300, fromY: 200, toX: 330, toY: 210);
    await chat.sendDesktopPetEvent(touch);
    final payload = jsonDecode(posts.last.body['messages'].last['content'] as String);
    expect(payload['region'], '花瓣');
    expect(payload['coordinateSpace'], 'artwork_1000');
    expect(payload['to'], [330, 210]);
    expect(app.homeAppsStore.eventsFor(card.id).first.action, '轻抚了花瓣');
  });

  test('迟到的旧绑定不会绘制、续发或打断普通会话', () async {
    bind('second', 'b');
    final old = Completer<void>();
    final current = Completer<void>();
    answer = (r, n) async {
      if (n == 1) {
        await old.future;
        await call(r, 'desk_pet_set_svg', {'svg': nextSvg});
      } else {
        await current.future;
        await output(r, {'content': '继续校对'});
      }
    };
    final event = gesture('second');
    final first = chat.sendDesktopPetEvent(event);
    await until(() => posts.length == 1);
    expect(latest('second').deliveryStatus, OxPetDeliveryStatus.sending);
    bind('second', 'a');
    final next = chat.sendMessageWithActiveConfig('现在发送');
    await until(() => posts.length == 2);
    final token = chat.activeOperationToken;
    old.complete();
    await first;
    expect(latest('second').deliveryStatus, OxPetDeliveryStatus.unconfirmed);
    expect(chat.activeOperationToken, same(token));
    expect(artwork('second'), svg);
    await chat.sendDesktopPetEvent(event);
    current.complete();
    await next;
    expect(posts, hasLength(2));
    expect(chat.messages.last.text, '继续校对');
    expect(chat.activeSessionId, viewer);
    expect(chat.desktopPetSession('second', 'a'), isNull);
  });

  test('旧日志只恢复可查证的数量，其他桌宠的满队列不会减少各自计数', () async {
    bind('second', 'b');
    final history = app.homeAppsStore.toJson();
    for (final a in history['apps']) {
      a.remove('petInteractionCount');
    }
    history['petEvents'] = [
      for (var i = 0; i < 20; i++)
        {
          'eventId': 'old-$i',
          'appId': i == 0 ? 'first' : 'second',
          'agentId': 'b',
          'type': 'tap',
          'part': 'head',
          'deliveryStatus': 'delivered',
        },
    ];
    history['apps'][1]['mood'] = '摸了摸头 · 已投递给 Agent';
    app.homeAppsStore.restore(history);
    expect(latest('second').deliveryStatus, OxPetDeliveryStatus.unconfirmed);
    expect(app.homeAppsStore.apps.last.petInteractionCount, 19);
    expect(app.homeAppsStore.apps.last.petCountPartial, isTrue);
    expect(app.homeAppsStore.apps.last.mood, '摸了摸头');
    for (final e in app.homeAppsStore.petEvents) {
      await chat.sendDesktopPetEvent(e);
    }
    expect(posts, isEmpty);
    for (var i = 0; i < 22; i++) {
      gesture('first');
    }
    expect(app.homeAppsStore.eventsFor('second'), isEmpty);
    expect(app.homeAppsStore.apps.last.petInteractionCount, 19);
    expect(app.homeAppsStore.apps.first.petInteractionCount, 23);
    app.homeAppsStore.restore(app.homeAppsStore.toJson());
    expect(app.homeAppsStore.apps.last.petInteractionCount, 19);
    expect(app.homeAppsStore.apps.first.petInteractionCount, 23);
  });

  test('归档后恢复、会话改绑与不支持的 Harness 不延续旧授权', () async {
    bind('second', 'b');
    app.toolRegistry.setPolicy('desk_pet_set_svg', OxToolPolicy.ask);
    answer = (r, _) => call(r, 'desk_pet_set_svg', {'svg': nextSvg});
    await chat.sendDesktopPetEvent(gesture('second'));
    final original = chat.desktopPetSession('second', 'b')!;
    chat.switchSession(original.id);
    final first = chat.approvalFor(chat.messages.last.id)!;
    final agent = app.activeAgentById('b')!;
    app.upsertAgent(agent.copyWith(archived: true));
    app.upsertAgent(agent);
    first.decide(OxApprovalStatus.approved);
    expect(chat.approvalFor(chat.messages.last.id), isNull);
    expect(artwork('second'), svg);
    await chat.sendDesktopPetEvent(gesture('second'));
    final second = chat.approvalFor(chat.messages.last.id)!;
    chat.updateActiveSessionBinding(agentId: 'a');
    second.decide(OxApprovalStatus.approved);
    expect(chat.desktopPetSession('second', 'b'), isNull);
    expect(artwork('second'), svg);
    app.upsertAgent(
      agent.copyWith(
        harness: 'codex',
        harnessEndpoint: 'http://127.0.0.1:${server.port}',
      ),
    );
    await chat.sendDesktopPetEvent(gesture('second'));
    expect(posts, hasLength(2));
    expect(latest('second').deliveryNote, contains('API 服务商'));
    expect(chat.desktopPetSession('second', 'b'), isNull);
    expect(chat.activeSessionId, original.id);
  });

  test('进程重启后，等待审批的历史无需调用服务商；未获回执的事件保留未确认', () async {
    bind('second', 'b');
    app.toolRegistry.setPolicy('desk_pet_set_svg', OxToolPolicy.ask);
    answer = (r, _) => call(r, 'desk_pet_set_svg', {'svg': nextSvg});
    await chat.sendDesktopPetEvent(gesture('second'));
    final target = chat.desktopPetSession('second', 'b')!.id;
    final reply = chat.messagesOf(target).last.id;
    final next = gesture('second');
    expect(app.homeAppsStore.beginPetDelivery(next), isNotNull);
    app.persistNow();
    chat.dispose();
    app.dispose();
    app = OxAppProviders(persistence: disk)
      ..restoreFromDisk()
      ..ensureBuiltinTools();
    chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false);
    expect(chat.hasPendingApproval(target), isFalse);
    chat.switchSession(target);
    chat.resolveApproval(reply, OxApprovalStatus.approved);
    expect(latest('second').deliveryStatus, OxPetDeliveryStatus.unconfirmed);
    await chat.sendDesktopPetEvent(latest('second'));
    expect(posts, hasLength(1));
    expect(artwork('second'), svg);
  });
}
