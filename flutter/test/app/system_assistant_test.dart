import 'dart:async';
import 'dart:io';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/rendering.dart' show RenderParagraph, RenderSliver;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/core/services/tools/ox_phone_system_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_model_picker.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/voice_call_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/features/settings/searchable_settings.dart';
import 'package:orionekox/features/settings/system_assistant_page.dart';
import 'package:orionekox/main.dart';

class _LoopbackHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late OxPersistenceService storage;
  late OxAppProviders providers;
  late OxRouter router;
  late _AssistantChannel native;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('ox-assistant-test-');
    storage = OxPersistenceService(filePath: '${directory.path}/state.json');
    storage.saveSync({
      'onboardingCompleted': true,
      'activeChatSessionId': 'notes',
      'agentId': 'writer',
      'agents': [
        const OxAgentSummary(id: 'writer', name: '写作 Agent').toJson(),
        const OxAgentSummary(id: 'research', name: '研究 Agent').toJson(),
      ],
      'chatSessions': [
        OxChatSessionMeta(
          id: 'notes',
          agentId: 'writer',
          title: '草稿笔记',
          updatedAt: '',
        ).toJson(),
        OxChatSessionMeta(
          id: 'reading',
          agentId: 'research',
          title: '检索对话',
          updatedAt: '',
        ).toJson(),
        OxChatSessionMeta(
          id: 'review',
          agentId: 'research',
          title: '复核对话',
          updatedAt: '',
        ).toJson(),
      ],
      'chatDrafts': {'notes': '笔记旧稿', 'review': '复核旧稿'},
      'chatPendingAttachments': {
        'notes': [
          const OxChatAttachment(
            id: 'att',
            name: 'sample.txt',
            kind: OxAttachmentKind.file,
            sizeLabel: '1 B',
          ).toJson(),
        ],
      },
    });
    providers = OxAppProviders(persistence: storage);
    router = OxRouter();
    native = _AssistantChannel()..attach();
  });

  tearDown(() {
    native.dispose();
    router.dispose();
    providers.dispose();
    directory.deleteSync(recursive: true);
  });

  Future<void> launch(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      OxApp(persistence: storage, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
  }

  Finder label(String text) => find.text(text, findRichText: true);

  Future<void> tapVisible(WidgetTester tester, Finder control) async {
    await tester.ensureVisible(control);
    await tester.pumpAndSettle();
    await tester.tap(control);
    await tester.pumpAndSettle();
  }

  Future<void> tapExposed(WidgetTester tester, Finder control) async {
    final hit = control.hitTestable();
    expect(hit, findsOneWidget);
    await tester.tap(hit);
    await tester.pumpAndSettle();
  }

  void largePhone(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Finder field(String name) => find.byWidgetPredicate(
    (widget) => widget is OxSelectField && widget.label == name,
  );
  Finder choice(String name) => find.byWidgetPredicate(
    (widget) => widget is OxListTile && widget.title == name,
  );
  void expectValue(WidgetTester tester, Finder control, String value) {
    expect(control.hitTestable(), findsOneWidget);
    expect(tester.getSize(control).height, greaterThanOrEqualTo(44));
    final label = tester.widget<OxSelectField>(control).label;
    final fieldSemantics = find.descendant(
      of: control,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == label,
      ),
    );
    final semantics = tester.getSemantics(fieldSemantics).getSemanticsData();
    expect(semantics.value, value);
    expect(semantics.hasAction(SemanticsAction.tap), isTrue);
    final text = find.descendant(
      of: control,
      matching: find.byWidgetPredicate(
        (widget) => widget is RichText && widget.text.toPlainText() == value,
      ),
    );
    expect(
      tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
      isFalse,
    );
  }

  testWidgets('会话选择明确联动 Agent，支持跟随、固定和自动选择', (tester) async {
    largePhone(tester);
    await launch(tester);
    router.pushSubRoute(OxSubRouteId.systemAssistant);
    await tester.pumpAndSettle();
    final chat = tester
        .widget<SystemAssistantPage>(find.byType(SystemAssistantPage))
        .chat;
    final second = chat.createSession(
      '第一季度外景笔记与晚间检查记录',
      agentId: 'writer',
      select: false,
    );
    final agentField = field('绑定 Agent');
    final sessionField = field('绑定会话');
    Future<void> select(Finder option) async {
      if (option.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
      }
      await tapExposed(tester, option);
    }

    await tester.pumpAndSettle();
    expectValue(tester, agentField, '跟随当前 · 写作 Agent');
    expectValue(tester, sessionField, '跟随当前 · 草稿笔记');

    await tapExposed(tester, sessionField);
    final follow = choice('跟随当前 · 草稿笔记');
    expect(tester.widget<OxListTile>(follow).selected, isTrue);
    expect(tester.widget<OxListTile>(choice('固定 · 草稿笔记')).selected, isFalse);
    final next = choice('固定 · ${second.title}');
    expect(tester.widget<OxListTile>(next).subtitle, '固定 Agent · 写作 Agent');
    await tapExposed(tester, find.bySemanticsLabel('关闭面板'));
    expect(providers.systemAssistantBinding, isNull);
    expect(storage.loadSync().containsKey('systemAssistantBinding'), isFalse);

    await tapExposed(tester, sessionField);
    await select(next);
    expectValue(tester, agentField, '固定 · 写作 Agent');
    expectValue(tester, sessionField, '固定 · ${second.title}');
    expect(chat.activeSessionId, 'notes');
    expect(storage.loadSync()['systemAssistantBinding'], {
      'agent': 'writer',
      'session': second.id,
    });
    final cold = OxAppProviders(persistence: storage)..restoreFromDisk();
    addTearDown(cold.dispose);
    expect(cold.systemAssistantBinding, (agent: 'writer', session: second.id));

    chat.switchSession('review');
    await tester.pumpAndSettle();
    expectValue(tester, agentField, '固定 · 写作 Agent');
    expectValue(tester, sessionField, '固定 · ${second.title}');
    expect(chat.systemAssistantDestination()?.session?.id, second.id);
    expect(chat.savedDraftOf('notes'), '笔记旧稿');
    expect(chat.savedDraftOf('review'), '复核旧稿');

    await tapExposed(tester, sessionField);
    final auto = find.byWidgetPredicate(
      (widget) => widget is OxListTile && widget.title.startsWith('自动选择 · '),
    );
    final automaticLabel = tester.widget<OxListTile>(auto).title;
    expect(tester.widget<OxListTile>(next).selected, isTrue);
    await select(auto);
    expectValue(tester, agentField, '固定 · 写作 Agent');
    expectValue(tester, sessionField, automaticLabel);
    expect(providers.systemAssistantBinding, (agent: 'writer', session: null));
    expect(chat.systemAssistantDestination()?.saveSession, isTrue);

    await tapExposed(tester, sessionField);
    await select(choice('跟随当前 · 复核对话'));
    expectValue(tester, agentField, '跟随当前 · 研究 Agent');
    expectValue(tester, sessionField, '跟随当前 · 复核对话');
    expect(storage.loadSync().containsKey('systemAssistantBinding'), isFalse);
    expect(chat.systemAssistantDestination()?.session?.id, 'review');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('从设置查找助手控件，打开后可直接操作并返回原查询', (tester) async {
    largePhone(tester);
    native.presentation = 'floating';
    native.listenOnOpen = false;
    native.volumeShortcut = 'off';
    native.wakeState = 'stopped';
    await launch(tester);
    router.switchTab(OxMainTab.settings);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.bySemanticsLabel('全局搜索'));
    final search = find.byType(SearchPage);
    final input = find.descendant(
      of: search,
      matching: find.byType(EditableText),
    );
    final scopes = find.descendant(
      of: search,
      matching: find.byType(OxChoiceChipGroup<SearchScope>),
    );
    final settingsScope = find.descendant(of: scopes, matching: label('设置'));
    final scopeScroll = Scrollable.of(tester.element(settingsScope)).position;
    scopeScroll.jumpTo(scopeScroll.maxScrollExtent);
    await tester.pumpAndSettle();
    await tapVisible(tester, settingsScope);

    Finder resultTitle(String title) => find.descendant(
      of: search,
      matching: find.byWidgetPredicate(
        (widget) => widget is OxSearchHighlight && widget.text == title,
      ),
    );
    Future<void> type(String query) async {
      await tester.enterText(input, query);
      await tester.pumpAndSettle();
    }

    Future<void> open(String query, OxSearchSetting setting) async {
      await type(query);
      final title = resultTitle(setting.title);
      expect(title.hitTestable(), findsOneWidget);
      final paragraph = find.descendant(
        of: title,
        matching: find.byType(RichText),
      );
      expect(
        tester.renderObject<RenderParagraph>(paragraph).didExceedMaxLines,
        isFalse,
      );
      final row = find
          .ancestor(of: title, matching: find.byType(InkWell))
          .first;
      expect(
        find.descendant(of: row, matching: find.byWidgetPredicate(
          (w) => w is Text && w.data == 'Android 助手' && w.semanticsLabel == '设置 · Android 助手',
        )),
        findsOneWidget,
      );
      await tapVisible(tester, row);
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.systemAssistant);
      expect(router.activeSubEntry?.params, setting.routeParams);
      expect(
        tester
            .widget<SystemAssistantPage>(find.byType(SystemAssistantPage))
            .initialSection,
        setting,
      );
    }

    Future<void> back(String query) async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
      expect(tester.widget<EditableText>(input).controller.text, query);
      expect(
        tester.widget<OxChoiceChipGroup<SearchScope>>(scopes).selectedValue,
        SearchScope.settings,
      );
    }

    await open('绑定会话', OxSearchSetting.assistantSession);
    final session = field('绑定会话');
    expectValue(tester, session, '跟随当前 · 草稿笔记');
    await tapExposed(tester, session);
    expect(tester.widget<OxListTile>(choice('跟随当前 · 草稿笔记')).selected, isTrue);
    await tapVisible(tester, find.bySemanticsLabel('关闭面板'));
    await back('绑定会话');

    await open('音量键', OxSearchSetting.assistantVolume);
    final volume = field('音量键快捷方式');
    expectValue(tester, volume, '关闭');
    await tapExposed(tester, volume);
    await tapVisible(tester, choice('长按音量加键'));
    expect(native.volumeShortcut, 'up');
    expectValue(tester, volume, '长按音量加键');
    await back('音量键');

    await open('音量键快捷方式', OxSearchSetting.assistantVolume);
    expectValue(tester, volume, '长按音量加键');
    await back('音量键快捷方式');

    await open('呼名唤醒', OxSearchSetting.assistantWake);
    expect(label('呼名唤醒').hitTestable(), findsOneWidget);
    expect(label('「测试词」 · 已关闭').hitTestable(), findsOneWidget);
    await tapExposed(tester, find.widgetWithText(OxButton, '编辑称呼'));
    expect(label('编辑唤醒词').hitTestable(), findsOneWidget);
    await tapVisible(tester, find.bySemanticsLabel('关闭面板'));
    expect(native.wakeActions, isEmpty);
    await back('呼名唤醒');

    native.wakeState = null;
    await open('唤醒词', OxSearchSetting.assistantWake);
    expect(label('呼名唤醒').hitTestable(), findsOneWidget);
    expect(label('当前不可用').hitTestable(), findsOneWidget);
    expect(find.widgetWithText(OxButton, '开启监听'), findsNothing);
    await back('唤醒词');

    for (final query in ['Android 助手', '语音助手', '默认数字助理', '系统操作审批']) {
      await type(query);
      expect(resultTitle('Android 助手').hitTestable(), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('助手搜索定位首帧显示目标，迟到或不可用的值在原位更新', (tester) async {
    largePhone(tester);
    native.presentation = 'floating';
    native.listenOnOpen = false;
    native.wakeState = 'stopped';
    await launch(tester);
    expect(
      providers.updateMotion(const OxMotionConfig(reduceMotion: true)),
      isTrue,
    );
    router.pushSubRoute(OxSubRouteId.search, onTab: OxMainTab.settings);
    await tester.pumpAndSettle();

    final volume = field('音量键快捷方式');
    double quarterOfBody() {
      final header = find.descendant(
        of: find.byType(SystemAssistantPage),
        matching: find.byType(PinnedHeaderSliver),
      );
      final pinned = tester
          .renderObject<RenderSliver>(header)
          .geometry!
          .maxScrollObstructionExtent;
      return pinned + (tester.view.physicalSize.height - pinned) * 0.25;
    }

    for (final status in ['off', null]) {
      if (status == null) {
        tester.view.physicalSize = const Size(320, 1000);
        await tester.pumpAndSettle();
      }
      final gate = Completer<void>();
      native.volumeStatusGate = gate;
      native.volumeShortcut = status;
      native.volumeStatusError = status == null;
      router.pushSubRoute(
        OxSubRouteId.systemAssistant,
        params: OxSearchSetting.assistantVolume.routeParams,
        returnToResults: true,
      );
      await tester.pump();
      expect(volume.hitTestable(), findsOneWidget);
      var top = tester.getTopLeft(volume).dy;
      expect(
        top,
        inInclusiveRange(
          54,
          tester.view.physicalSize.height - tester.getSize(volume).height,
        ),
      );
      expect(tester.widget<OxSelectField>(volume).placeholder, '正在读取');
      expect(tester.widget<OxSelectField>(volume).onChanged, isNull);
      await tester.pump(const Duration(milliseconds: 160));
      expect(tester.getTopLeft(volume).dy, closeTo(top, 0.5));
      expect(tester.widget<OxSelectField>(volume).onChanged, isNull);

      if (status == null) {
        expect(top, greaterThan(quarterOfBody() + 1));
        tester.view.physicalSize = const Size(320, 560);
        await tester.pump();
        expect(volume.hitTestable(), findsOneWidget);
        final resizedTop = tester.getTopLeft(volume).dy;
        expect(resizedTop, closeTo(quarterOfBody(), 0.5));
        top = resizedTop;
      }

      gate.complete();
      await tester.pumpAndSettle();
      expect(volume.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(volume).dy, closeTo(top, 0.5));
      if (status == null) {
        expect(tester.widget<OxSelectField>(volume).placeholder, '当前不可用');
        expect(tester.widget<OxSelectField>(volume).onChanged, isNull);
      } else {
        expectValue(tester, volume, '关闭');
      }
      native.volumeStatusGate = null;
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
      tester.view.physicalSize = const Size(320, 760);
      await tester.pumpAndSettle();
    }

    final gate = Completer<void>();
    native.volumeStatusGate = gate;
    native.volumeShortcut = 'off';
    native.volumeStatusError = false;
    router.pushSubRoute(
      OxSubRouteId.systemAssistant,
      params: OxSearchSetting.assistantVolume.routeParams,
      returnToResults: true,
    );
    await tester.pump();
    final anchored = tester.getTopLeft(volume).dy;
    final scroll = find.descendant(
      of: find.byType(SystemAssistantPage),
      matching: find.byType(CustomScrollView),
    );
    await tester.drag(scroll, const Offset(0, 160));
    await tester.pumpAndSettle();
    expect((tester.getTopLeft(volume).dy - anchored).abs(), greaterThan(40));
    gate.complete();
    await tester.pumpAndSettle();
    expect((tester.getTopLeft(volume).dy - anchored).abs(), greaterThan(40));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('系统录音启动方式可开启并在重新打开后读取', (tester) async {
    native.presentation = 'floating';
    native.listenOnOpen = false;
    await launch(tester);
    router.pushSubRoute(OxSubRouteId.systemAssistant);
    await tester.pumpAndSettle();
    final toggle = find.byWidgetPredicate(
      (widget) => widget is OxSwitch && widget.semanticLabel == '唤起时开始录音',
    );
    expect(tester.widget<OxSwitch>(toggle).value, isFalse);
    await tapVisible(tester, toggle);
    expect(native.listenOnOpen, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    router.pushSubRoute(OxSubRouteId.systemAssistant);
    await tester.pumpAndSettle();
    expect(tester.widget<OxSwitch>(toggle).value, isTrue);
    await tapVisible(tester, toggle);
    expect(native.listenOnOpen, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('呼名唤醒随本机模型能力呈现，并响应系统暂停', (tester) async {
    await launch(tester);
    router.pushSubRoute(OxSubRouteId.systemAssistant);
    await tester.pumpAndSettle();
    expect(label('呼名唤醒'), findsOneWidget);
    expect(label('当前不可用'), findsOneWidget);
    expect(
      label('当前构建未包含本机唤醒实验组件，需安装包含唤醒模型与原生引擎的构建。'),
      findsOneWidget,
    );
    expect(label('编辑称呼'), findsNothing);

    native.wakeState = 'stopped';
    await native.notifyWakeStatus();
    await tester.pumpAndSettle();
    expect(label('呼名唤醒'), findsOneWidget);
    expect(native.wakeActions, isEmpty);
    await tester.ensureVisible(label('开启监听'));
    await tester.pumpAndSettle();
    await tester.tap(label('开启监听'));
    await tester.pumpAndSettle();
    expect(label('暂停监听'), findsOneWidget);

    native.wakeState = 'paused';
    native.wakeReason = 'locked';
    await native.notifyWakeStatus();
    await tester.pumpAndSettle();
    expect(label('「测试词」 · 已暂停 · 手机已锁屏'), findsOneWidget);
    expect(label('继续监听'), findsOneWidget);
    await tester.tap(label('关闭'));
    await tester.pumpAndSettle();
    expect(label('开启监听'), findsOneWidget);
    expect(native.wakeActions, ['startWakeListening', 'stopWakeListening']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('从设置搜索进入 Android 助手并保存绑定 Agent 的审批规则', (tester) async {
    await launch(tester);
    providers.setSystemAssistantBinding((
      agent: 'research',
      session: 'reading',
    ));
    router.pushSubRoute(OxSubRouteId.search);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '审批');
    await tester.pumpAndSettle();
    await tapVisible(tester, label('Android 助手'));
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.systemAssistant);
    await tapVisible(tester, label('系统操作审批'));
    expect(label('研究 Agent · 系统操作审批'), findsOneWidget);
    await tapVisible(tester, label('媒体音量'));
    await tapVisible(tester, label('自动执行'));

    final restored = OxAppProviders(persistence: storage)..restoreFromDisk();
    addTearDown(restored.dispose);
    expect(
      restored.phoneSystemApprovalFor(
        'research',
        OxPhoneSystemApproval.mediaVolume,
      ),
      OxToolPolicy.auto,
    );
    expect(
      restored.phoneSystemApprovalFor(
        'research',
        OxPhoneSystemApproval.flashlight,
      ),
      OxToolPolicy.ask,
    );
    expect(
      restored.phoneSystemApprovalFor(
        'writer',
        OxPhoneSystemApproval.mediaVolume,
      ),
      OxToolPolicy.ask,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('从 Agent 的本机工具预设操作审批，助手设置显示同一规则', (tester) async {
    await launch(tester);
    providers.setSystemAssistantBinding((
      agent: 'research',
      session: 'reading',
    ));
    router.pushSubRoute(OxSubRouteId.agentWorkspace);
    await tester.pumpAndSettle();
    await tapVisible(tester, label('配置').last);
    await tapVisible(tester, label('本机工具'));
    await tapVisible(tester, label('系统操作审批'));
    expect(label('研究 Agent · 系统操作审批'), findsOneWidget);
    await tapVisible(tester, label('媒体音量'));
    await tapVisible(tester, label('自动执行'));

    expect(providers.currentAgentId, 'writer');
    expect(storage.loadSync()['phoneSystemApprovals'], {
      'research': {'mediaVolume': 'auto'},
    });
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    router.pushSubRoute(OxSubRouteId.systemAssistant);
    await tester.pumpAndSettle();
    await tapVisible(tester, label('系统操作审批'));
    expect(label('研究 Agent · 系统操作审批'), findsOneWidget);
    expect(label('自动执行'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final agent = providers.activeAgentById('research')!;
    providers.upsertAgent(agent.copyWith(harness: 'claude'));
    await tester.pumpAndSettle();
    expect(label('系统操作审批'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('系统操作按发起 Agent 取授权，撤销后结束尚未执行的操作', () async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(OxSystemAssistant.replyChannel, (
      call,
    ) async {
      calls.add(call);
      return {'status': 'applied'};
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        OxSystemAssistant.replyChannel,
        null,
      ),
    );
    providers
      ..restoreFromDisk()
      ..ensureBuiltinTools();
    const volume = OxPhoneSystemApproval.mediaVolume;
    const invocation = OxChatToolInvocation(
      turnId: 'turn',
      messageId: 'reply',
      callId: 'adjust',
      sourceMessageDigest: '',
      replayId: null,
      previousWrites: [],
      workflow: false,
      assistantRequestId: 'voice-turn',
    );
    Future<OxToolExecutionResult> adjust({
      String agent = 'research',
      bool confirmed = false,
      VoidCallback? onStarted,
    }) => providers.toolExecutor.execute(
      callId: 'adjust',
      toolName: OxPhoneSystemTool.name,
      arguments: const {'action': 'set_media_volume', 'value': 40},
      context: (
        agentId: agent,
        sessionId: agent == 'research' ? 'reading' : 'notes',
      ),
      chatInvocation: invocation,
      confirmed: confirmed,
      onStarted: onStarted,
    );

    expect((await adjust()).needsConfirmation, isTrue);
    providers.setPhoneSystemApproval('research', volume, OxToolPolicy.auto);
    expect((await adjust(agent: 'writer')).needsConfirmation, isTrue);
    expect(calls, isEmpty);
    expect((await adjust()).ok, isTrue);
    expect(calls.single.method, 'phoneSystem');
    expect(calls.single.arguments, {
      'id': 'voice-turn',
      'action': 'set_media_volume',
      'value': 40,
    });

    final revoked = await adjust(
      onStarted: () => providers.setPhoneSystemApproval(
        'research',
        volume,
        OxToolPolicy.ask,
      ),
    );
    expect(revoked.denied, isTrue);
    expect(calls, hasLength(1));

    providers.setPhoneSystemApproval('research', volume, OxToolPolicy.deny);
    expect((await adjust(confirmed: true)).denied, isTrue);
    providers.setPhoneSystemApproval('research', volume, OxToolPolicy.auto);
    providers.toolRegistry.setEnabled(OxPhoneSystemTool.name, false);
    expect((await adjust()).denied, isTrue);
    expect(calls, hasLength(1));
  });

  test('按名称打开应用沿用打开权限，同时保留独立的查询权限', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(OxSystemAssistant.channel, (call) async {
      calls.add(call);
      return {'status': 'opened'};
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(OxSystemAssistant.channel, null),
    );
    providers
      ..restoreFromDisk()
      ..ensureBuiltinTools()
      ..setPhoneSystemApproval(
        'research',
        OxPhoneSystemApproval.appLaunch,
        OxToolPolicy.auto,
      )
      ..setPhoneSystemApproval(
        'research',
        OxPhoneSystemApproval.lookup,
        OxToolPolicy.deny,
      );
    Future<OxToolExecutionResult> run(Map<String, dynamic> args) =>
        providers.toolExecutor.execute(
          callId: 'open-notes',
          toolName: OxPhoneSystemTool.name,
          arguments: args,
          context: (agentId: 'research', sessionId: 'reading'),
        );

    expect((await run({'action': 'open_app', 'query': 'Notes'})).ok, isTrue);
    expect(calls.single.arguments, {'action': 'open_app', 'query': 'Notes'});
    expect(
      (await run({'action': 'find_app', 'query': 'Notes'})).denied,
      isTrue,
    );
    expect((await run({'action': 'open_app'})).ok, isFalse);
    expect(
      (await run({
        'action': 'open_app',
        'query': 'Notes',
        'package_name': 'com.example.notes',
      })).ok,
      isFalse,
    );
    expect(calls, hasLength(1));
  });

  Future<void> openWakeEditor(WidgetTester tester) =>
      tapVisible(tester, label('编辑称呼'));

  OxButton saveWakeButton(WidgetTester tester) => tester.widget<OxButton>(
    find.ancestor(of: label('保存唤醒词'), matching: find.byType(OxButton)),
  );

  testWidgets('唤醒词自动预览读音，晚到的自动结果不覆盖手填，保存后需重新开启监听', (tester) async {
    native.wakeState = 'listening';
    final lateAuto = Completer<Map<String, Object>>();
    native.wakePreview = (phrase, pinyin) async =>
        phrase == '重庆' && pinyin == null
        ? lateAuto.future
        : {'ok': true, 'phrase': phrase, 'pronunciation': pinyin ?? 'cháng ān'};
    await launch(tester);
    router.pushSubRoute(OxSubRouteId.systemAssistant);
    await tester.pumpAndSettle();
    await openWakeEditor(tester);

    final phrase = find.byType(EditableText).first;
    final pronunciation = find.byType(EditableText).last;
    String reading() =>
        tester.widget<EditableText>(pronunciation).controller.text;
    expect(reading(), 'cè shì cí');
    expect(tester.widget<EditableText>(phrase).focusNode.hasFocus, isTrue);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'changan',
        selection: TextSelection.collapsed(offset: 7),
        composing: TextRange(start: 0, end: 7),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(native.wakePreviews, isEmpty);
    await tester.enterText(phrase, '长安');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(reading(), 'cháng ān');
    expect(saveWakeButton(tester).onPressed, isNotNull);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(
      tester.widget<EditableText>(pronunciation).focusNode.hasFocus,
      isTrue,
    );

    await tester.enterText(phrase, '重庆');
    await tester.pump(const Duration(milliseconds: 250));
    expect(saveWakeButton(tester).onPressed, isNull);
    await tester.enterText(pronunciation, 'zhòng qìng');
    await tester.pump(const Duration(milliseconds: 250));
    lateAuto.complete({
      'ok': true,
      'phrase': '重庆',
      'pronunciation': 'chóng qìng',
    });
    await tester.pumpAndSettle();
    expect(reading(), 'zhòng qìng');
    expect(native.wakePreviews, [
      {'phrase': '长安'},
      {'phrase': '重庆'},
      {'phrase': '重庆', 'pinyin': 'zhòng qìng'},
    ]);
    expect(native.wakePhraseWrites, isEmpty);
    await tapVisible(tester, label('保存唤醒词'));
    expect(native.wakePhraseWrites.single.method, 'setWakePhrase');
    expect(native.wakePhraseWrites.single.arguments, {
      'phrase': '重庆',
      'pinyin': 'zhòng qìng',
    });
    expect(label('「重庆」 · 已关闭'), findsOneWidget);
    expect(label('唤醒词已保存，请重新开启监听。'), findsOneWidget);
    expect(native.wakeActions, isEmpty);
    await tapVisible(tester, label('开启监听'));
    expect(label('唤醒词已保存，请重新开启监听。'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('退出编辑保留原唤醒词，确认恢复默认后等待重新开启监听', (tester) async {
    native.wakeState = 'listening';
    native.wakePhrase = '重庆';
    native.wakePronunciation = 'zhòng qìng';
    native.wakePreview = (_, _) async => {'ok': false, 'message': '请检查拼音的声调。'};
    await launch(tester);
    router.pushSubRoute(OxSubRouteId.systemAssistant);
    await tester.pumpAndSettle();

    await openWakeEditor(tester);
    await tester.enterText(find.byType(EditableText).first, '草稿');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(label('请检查拼音的声调。'), findsOneWidget);
    expect(saveWakeButton(tester).onPressed, isNull);
    await tapVisible(tester, label('取消'));
    expect(label('「重庆」 · 正在等待唤醒'), findsOneWidget);

    await openWakeEditor(tester);
    await tester.enterText(find.byType(EditableText).first, '关闭前的草稿');
    await tapVisible(tester, find.bySemanticsLabel('关闭面板'));
    expect(native.wakePhraseWrites, isEmpty);
    expect(label('「重庆」 · 正在等待唤醒'), findsOneWidget);

    await openWakeEditor(tester);
    await tapVisible(tester, label('恢复默认'));
    Finder dialogButton(String text) =>
        find.descendant(of: find.byType(Dialog), matching: label(text));
    await tapVisible(tester, dialogButton('取消'));
    expect(native.wakePhraseWrites, isEmpty);
    await tapVisible(tester, label('恢复默认'));
    await tapVisible(tester, dialogButton('恢复默认'));
    expect(native.wakePhraseWrites.single.method, 'resetWakePhrase');
    expect(label('「测试词」 · 已关闭'), findsOneWidget);
    expect(label('唤醒词已保存，请重新开启监听。'), findsOneWidget);
    expect(native.wakeActions, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('从搜索打开助手设置，系统返回后刷新角色并保存明确绑定', (tester) async {
    native.settingsEntry = 'assistant';
    native.roleRequestAvailable = true;
    await launch(tester);
    router.pushSubRoute(OxSubRouteId.search);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, '默认数字助理');
    await tester.pumpAndSettle();
    await tester.tap(label('Android 助手'));
    await tester.pumpAndSettle();
    expect(label('尚未设为默认助手'), findsOneWidget);
    expect(label('申请默认助手角色'), findsNothing);
    await tester.tap(label('打开语音与助理设置'));
    await tester.pumpAndSettle();
    expect(native.settingsOpens, 1);
    expect(native.requests, 0);
    expect(label('尚未设为默认助手'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    native.isDefault = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(label('已设为默认助手'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('绑定 Agent'));
    await tester.pumpAndSettle();
    await tester.tap(label('固定 · 研究 Agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('绑定会话'));
    await tester.pumpAndSettle();
    await tester.tap(label('固定 · 复核对话'));
    await tester.pumpAndSettle();
    expect(storage.loadSync()['systemAssistantBinding'], {
      'agent': 'research',
      'session': 'review',
    });
    expect(storage.loadSync()['activeChatSessionId'], 'notes');
    expect(native.displayName, '研究 Agent');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('按当前设备展示默认应用入口并兼容旧的角色状态', (tester) async {
    native.settingsEntry = 'defaultApps';
    native.roleRequestAvailable = false;
    await launch(tester);
    router.pushSubRoute(OxSubRouteId.systemAssistant);
    await tester.pumpAndSettle();
    expect(label('打开语音与助理设置'), findsNothing);
    expect(label('在列表中查找「数字助理」'), findsOneWidget);
    await tester.tap(label('打开默认应用设置'));
    await tester.pumpAndSettle();
    expect(native.settingsOpens, 1);
    expect(native.requests, 0);

    Future<void> refresh() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    native.settingsEntry = null;
    await refresh();
    expect(label('当前无法打开系统助手设置'), findsOneWidget);
    expect(label('打开默认应用设置'), findsNothing);
    expect(label('申请默认助手角色'), findsNothing);

    native.roleRequestAvailable = null;
    await refresh();
    await tester.tap(label('申请默认助手角色'));
    await tester.pumpAndSettle();
    expect(native.requests, 1);
    expect(native.settingsOpens, 1);
    expect(label('尚未设为默认助手'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  const shares = MethodChannel('orionekox/incoming_share');

  List<String> assistantDraft(
    String? sessionId,
    String body, {
    bool repeat = false,
    Duration age = Duration.zero,
  }) {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    var pending = true;
    var deferred = false;
    var review = false;
    final created = DateTime.now().subtract(age).millisecondsSinceEpoch;
    messenger.setMockMethodCallHandler(shares, (call) async {
      final args = call.arguments as Map?;
      switch (call.method) {
        case 'next':
          if (deferred && args?['resumeAssistantDraft'] == true) {
            pending = true;
            deferred = false;
            review = true;
          }
          if (!pending) return deferred ? {'deferredAssistantDrafts': 1} : null;
          return {
            'id': 'assistant-text',
            'source': 'assistantDraft',
            'sessionId': ?sessionId,
            'createdAt': created,
            'reviewDraft': review,
            'text': body,
          };
        case 'deferAssistantDraft':
          expect(args?['id'], 'assistant-text');
          calls.add('defer');
          pending = false;
          deferred = true;
          return true;
        case 'finish':
          expect(args?['id'], 'assistant-text');
          calls.add('finish');
          pending = repeat;
          repeat = false;
          return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(shares, null));
    return calls;
  }

  Future<Object?> panel(String method, [Map<String, Object?>? args]) async {
    const codec = StandardMethodCodec();
    Object? response;
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          OxSystemAssistant.replyChannel.name,
          codec.encodeMethodCall(MethodCall(method, args)),
          (data) => response = codec.decodeEnvelope(data!),
        );
    return response;
  }

  test('助手提交只写入面板展示的会话，不动当前会话和旧稿', () async {
    final previous = HttpOverrides.current;
    HttpOverrides.global = _LoopbackHttp();
    addTearDown(() => HttpOverrides.global = previous);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var calls = 0;
    server.listen((request) async {
      calls++;
      await request.drain<void>();
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"ok"},"finish_reason":"stop"}]}\n\n'
        'data: [DONE]\n\n',
      );
      await request.response.close();
    });
    providers.restoreFromDisk();
    providers.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本机测试',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['chat'],
        selectedModel: 'chat',
        isCustom: true,
      ),
    );
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'research',
        name: '研究 Agent',
        providerId: 'local',
        model: 'chat',
      ),
    );
    providers.setSystemAssistantBinding((agent: 'research', session: 'review'));
    final chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    final complete = Completer<Map>();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(OxSystemAssistant.replyChannel, (
      call,
    ) async {
      if (call.method == 'update' &&
          (call.arguments as Map)['terminal'] == true) {
        complete.complete(call.arguments as Map);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        OxSystemAssistant.replyChannel,
        null,
      ),
    );
    chat.attachAssistantReply();
    final shown = await panel('destination') as Map;
    expect(shown['sessionId'], 'review');
    expect(
      await panel('send', {
        'id': 'panel-turn',
        'text': '复核天气',
        'destination': shown,
      }),
      isTrue,
    );
    final result = await complete.future.timeout(const Duration(seconds: 10));
    expect(result['state'], 'sent', reason: result.toString());
    expect(result['sessionId'], shown['sessionId']);
    expect(calls, 1);
    expect(chat.messagesOf('review').map((message) => message.text), [
      '复核天气',
      'ok',
    ]);
    expect(chat.activeSessionId, 'notes');
    expect(chat.messages, isEmpty);
    expect(chat.savedDraftOf('review'), '复核旧稿');
  });

  testWidgets('打开助手显示当前目标，改绑后拒绝旧面板的文字和录音', (tester) async {
    native.presentation = 'floating';
    final replies = <Map>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(OxSystemAssistant.replyChannel, (
      call,
    ) async {
      if (call.method == 'update') replies.add(call.arguments as Map);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        OxSystemAssistant.replyChannel,
        null,
      ),
    );
    await launch(tester);
    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    router.pushSubRoute(OxSubRouteId.systemAssistant);
    await tester.pumpAndSettle();
    await tapVisible(tester, label('打开助手'));
    expect(native.panelOpens, 1);
    final first = await panel('destination');
    expect(first, {
      'agentId': 'writer',
      'agentName': '写作 Agent',
      'sessionId': 'notes',
      'sessionTitle': '草稿笔记',
    });
    providers.setSystemAssistantBinding((agent: 'research', session: 'review'));
    final current = await panel('destination');
    expect(current, {
      'agentId': 'research',
      'agentName': '研究 Agent',
      'sessionId': 'review',
      'sessionTitle': '复核对话',
    });
    for (final method in ['send', 'speak']) {
      expect(
        await panel(method, {
          'id': method,
          'text': '不要转发',
          'destination': first,
        }),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(replies.last['state'], 'failed');
      expect(replies.last['terminal'], isTrue);
      expect(replies.last['destination'], current);
    }
    expect(chat.activeSessionId, 'notes');
    expect(chat.messages, isEmpty);
    expect(chat.currentDraft, '笔记旧稿');
    expect(chat.draftAttachmentCount('notes'), 1);
    expect(chat.savedDraftOf('review'), '复核旧稿');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('预览助手草稿首次打字跟随当前会话，保留附件与完整原文', (tester) async {
    final state = storage.loadSync();
    (state['chatDrafts'] as Map).remove('notes');
    storage.saveSync(state);
    const body = '  首次输入  ';
    final calls = assistantDraft(null, body);
    await launch(tester);
    final chat = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;
    expect(chat.activeSessionId, 'notes');
    expect(chat.currentDraft, body);
    expect(chat.draftAttachmentCount('notes'), 1);
    expect(chat.messages, isEmpty);
    expect(tester.widget<EditableText>(find.byType(EditableText).last).controller.text, body);
    expect(calls, ['finish']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('迟到的助手草稿不自动写入当前会话', (tester) async {
    final calls = assistantDraft(null, '稍早的文字', age: const Duration(minutes: 3));
    await launch(tester);
    expect(label('选择会话'), findsOneWidget);
    expect(calls, isEmpty);
    await tapVisible(tester, label('稍后处理'));
    expect(calls, ['defer']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('助手草稿打开空会话继续编辑，重复交付不重复追加', (tester) async {
    const body = '  下次讨论\n第二段  ';
    final calls = assistantDraft('reading', body, repeat: true);
    await launch(tester);
    final chat = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;
    expect(chat.activeSessionId, 'reading');
    final input = tester.widget<EditableText>(find.byType(EditableText).last);
    expect(input.controller.text, body);
    expect(input.focusNode.hasFocus, isTrue);
    expect(chat.messages, isEmpty);
    expect(chat.savedDraftOf('notes'), '笔记旧稿');
    expect(chat.draftAttachmentCount('notes'), 1);
    expect((storage.loadSync()['chatDrafts'] as Map)['reading'], body);
    expect(calls, ['finish', 'finish']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('助手草稿冲突可暂缓，后台返回不弹窗，从助手设置恢复后保留附件', (tester) async {
    final calls = assistantDraft('notes', '随身记录');
    await launch(tester);
    expect(label('助手草稿'), findsOneWidget);
    expect(label('已有草稿 · 1 个附件'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(label('助手草稿'), findsNothing);
    expect(calls, ['defer']);
    final chat = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;
    expect(chat.currentDraft, '笔记旧稿');
    router.switchTab(OxMainTab.settings);
    router.pushSubRoute(OxSubRouteId.systemAssistant);
    await tester.pumpAndSettle();
    await tapVisible(tester, label('继续助手草稿'));
    expect(label('助手草稿'), findsOneWidget);
    await tapVisible(tester, label('追加到草稿'));
    expect(chat.currentDraft, '笔记旧稿\n\n随身记录');
    expect(chat.draftAttachmentCount('notes'), 1);
    expect(chat.messages, isEmpty);
    expect(calls, ['defer', 'finish']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('助手草稿超过合并上限时可改选会话，原稿保持不变', (tester) async {
    final body = '文' * OxChatRuntimeController.maxDraftChars;
    final calls = assistantDraft('notes', body);
    await launch(tester);
    await tapVisible(tester, label('追加到草稿'));
    expect(find.textContaining('字符上限'), findsOneWidget);
    expect(calls, isEmpty);
    await tapVisible(tester, choice('草稿笔记').last);
    await tapVisible(tester, choice('检索对话').last);
    await tapVisible(tester, label('加入草稿'));
    final chat = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;
    expect(chat.activeSessionId, 'reading');
    expect(chat.currentDraft, body);
    expect(chat.savedDraftOf('notes'), '笔记旧稿');
    expect(chat.draftAttachmentCount('notes'), 1);
    expect(chat.messages, isEmpty);
    expect(calls, ['finish']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('助手草稿目标不存在时需重新选择，放弃需要确认', (tester) async {
    final calls = assistantDraft('removed', '尚未发送');
    await launch(tester);
    expect(label('选择会话'), findsOneWidget);
    await tapVisible(tester, label('放弃助手草稿'));
    await tapVisible(tester, label('取消').last);
    expect(calls, isEmpty);
    await tapVisible(tester, label('放弃助手草稿'));
    await tapVisible(tester, label('放弃').last);
    final chat = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;
    expect(chat.currentDraft, '笔记旧稿');
    expect(chat.messages, isEmpty);
    expect(calls, ['finish']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('冷启动聚焦绑定会话，热调用区分外部语音和可收起的系统语音', (tester) async {
    storage.saveSync(
      storage.loadSync()
        ..['systemAssistantBinding'] = {
          'agent': 'research',
          'session': 'review',
        },
    );
    native.enqueue(id: 'cold-text', mode: 'text');
    await launch(tester);
    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final composer = find.byType(EditableText).last;
    expect(chat.activeSessionId, 'review');
    expect(tester.widget<EditableText>(composer).focusNode.hasFocus, isTrue);
    expect(tester.widget<EditableText>(composer).controller.text, '复核旧稿');
    expect(chat.savedDraftOf('notes'), '笔记旧稿');
    expect(chat.draftAttachmentCount('notes'), 1);

    native.enqueue(
      id: 'external-voice',
      mode: 'voice',
      source: 'externalShortcut',
      canReturn: true,
    );
    await native.wake();
    await tester.pumpAndSettle();
    final voice = find.byType(VoiceCallPage);
    expect(tester.widget<VoiceCallPage>(voice).startOnFocus, isFalse);
    expect(tester.widget<VoiceCallPage>(voice).onReturnToCaller, isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    native.enqueue(id: 'panel-voice', mode: 'voice', canReturn: true);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await native.wake();
    await tester.pump();
    expect(voice, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(tester.widget<VoiceCallPage>(voice).startOnFocus, isTrue);
    expect(label('收起助手'), findsOneWidget);
    await tester.tap(label('收起助手'));
    await tester.pumpAndSettle();
    expect(voice, findsNothing);
    expect(native.returned, ['panel-voice']);
    expect(chat.currentDraft, '复核旧稿');
    expect(chat.draftAttachmentCount('notes'), 1);
    expect(chat.messages, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('绑定尚无会话的 Agent 后只建立一个实际会话，已有草稿保留', (tester) async {
    final state = storage.loadSync();
    state['agents'] = [
      ...state['agents'] as List,
      const OxAgentSummary(id: 'assistant', name: '助手 Agent').toJson(),
    ];
    state['systemAssistantBinding'] = {'agent': 'assistant', 'session': null};
    storage.saveSync(state);
    await launch(tester);
    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    expect(await panel('destination'), {
      'agentId': 'assistant', 'agentName': '助手 Agent',
      'sessionId': null, 'sessionTitle': null,
    });
    expect(chat.sessions, hasLength(3));
    native.enqueue(id: 'create', mode: 'text');
    await native.wake();
    await tester.pumpAndSettle();
    final created = chat.activeSession;
    expect(created.title, '助手对话');
    expect(created.agentId, 'assistant');
    native.enqueue(id: 'reopen', mode: 'text');
    await native.wake();
    await tester.pumpAndSettle();
    expect(chat.activeSession, same(created));
    expect(chat.sessions, hasLength(4));
    expect(chat.savedDraftOf('review'), '复核旧稿');
    expect(storage.loadSync()['systemAssistantBinding'], {
      'agent': 'assistant',
      'session': created.id,
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('无凭据时从助手设置保存语音档案，重开后磁贴和聊天沿用同一 Agent 的档案', (tester) async {
    storage.saveSync(
      storage.loadSync()
        ..['systemAssistantBinding'] = {
          'agent': 'research',
          'session': 'review',
        }
        ..['providers'] = [
          const OxProviderConfig(
            id: 'speech',
            name: '语音服务',
            endpoint: 'https://speech.example.test/v1',
            models: ['chat'],
            selectedModel: 'chat',
            protocol: 'openai',
          ).toJson(),
        ],
    );
    await launch(tester);
    router.pushSubRoute(
      OxSubRouteId.systemAssistant,
      onTab: OxMainTab.settings,
    );
    await tester.pumpAndSettle();

    Future<void> openProfile() async {
      final row = label('语音档案');
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    List<String> profileFields() => tester
        .widgetList<EditableText>(find.byType(EditableText))
        .map((field) => field.controller.text)
        .toList();

    await openProfile();
    expect(profileFields(), ['', '', '']);
    const values = ['transcribe-custom', 'speak-custom', 'studio'];
    for (final (index, value) in values.indexed) {
      await tester.enterText(find.byType(EditableText).at(index), value);
    }
    final save = find.text('保存语音档案');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(save, findsNothing);
    expect(providers.activeAgentById('writer')?.voiceProfile, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    providers.dispose();
    storage = OxPersistenceService(filePath: storage.filePath);
    providers = OxAppProviders(persistence: storage);
    router = OxRouter();
    native.enqueue(id: 'profile-tile', mode: 'voice', source: 'quickSettings');
    await launch(tester);
    expect(find.byType(VoiceCallPage), findsOneWidget);
    expect(find.text('等待配置'), findsOneWidget);
    await openProfile();
    expect(profileFields(), values);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    chat.switchSession('reading');
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(label('语音对话'));
    await tester.pumpAndSettle();
    expect(find.text('检索对话'), findsOneWidget);
    await openProfile();
    expect(profileFields(), values);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _AssistantChannel {
  final _messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final _pending = <Map<String, Object>>[];
  final returned = <String>[];
  final wakeActions = <String>[];
  final wakePreviews = <Map<Object?, Object?>>[];
  final wakePhraseWrites = <MethodCall>[];
  Future<Map<String, Object>> Function(String, String?)? wakePreview;
  String? wakeState;
  String? wakeReason;
  String wakePhrase = '测试词';
  String wakePronunciation = 'cè shì cí';
  bool isDefault = false;
  String? settingsEntry;
  bool? roleRequestAvailable;
  String? presentation;
  bool? listenOnOpen;
  String? volumeShortcut;
  Completer<void>? volumeStatusGate;
  bool volumeStatusError = false;
  int requests = 0;
  int settingsOpens = 0;
  String? displayName;
  int panelOpens = 0;

  void attach() {
    _messenger.setMockMethodCallHandler(OxSystemAssistant.channel, (
      call,
    ) async {
      switch (call.method) {
        case 'getStatus':
          return {
            'available': true,
            'isDefault': isDefault,
            'canRequestRole': true,
            if (settingsEntry != null) 'settingsEntry': settingsEntry,
            if (roleRequestAvailable != null)
              'roleRequestAvailable': roleRequestAvailable,
          };
        case 'openSettings':
          settingsOpens++;
          return true;
        case 'requestDefault':
          requests++;
          return true;
        case 'setDisplayName':
          displayName = call.arguments as String;
          return null;
        case 'previewPresentation':
          panelOpens++;
          return true;
        case 'getPresentation':
          return presentation;
        case 'getListenOnOpen':
          return listenOnOpen;
        case 'setListenOnOpen':
          listenOnOpen = call.arguments as bool;
          return true;
        case 'getVolumeShortcut':
          if (volumeStatusGate case final gate?) await gate.future;
          if (volumeStatusError) throw PlatformException(code: 'unavailable');
          return volumeShortcut == null
              ? null
              : {'key': volumeShortcut, 'enabled': true};
        case 'setVolumeShortcut':
          volumeShortcut = call.arguments as String;
          return true;
        case 'takePendingActivation':
          return _pending.isEmpty ? null : _pending.removeAt(0);
        case 'returnToCaller':
          returned.add(call.arguments as String);
          return true;
        case 'getWakeStatus':
          return {
            'available': wakeState != null,
            'state': wakeState,
            'wakePhrase': wakePhrase,
            'wakePronunciation': wakePronunciation,
            'reason': wakeReason,
          };
        case 'previewWakePhrase':
          final args = Map<Object?, Object?>.from(call.arguments as Map);
          wakePreviews.add(args);
          return await wakePreview?.call(
            args['phrase'] as String,
            args['pinyin'] as String?,
          );
        case 'setWakePhrase':
        case 'resetWakePhrase':
          wakePhraseWrites.add(call);
          final args = call.arguments as Map?;
          wakePhrase = args?['phrase'] as String? ?? '测试词';
          wakePronunciation = args?['pinyin'] as String? ?? 'cè shì cí';
          wakeState = 'stopped';
          wakeReason = null;
          return {
            'ok': true,
            'phrase': wakePhrase,
            'pronunciation': wakePronunciation,
          };
        case 'startWakeListening':
        case 'stopWakeListening':
          wakeActions.add(call.method);
          wakeState = call.method == 'startWakeListening'
              ? 'listening'
              : 'stopped';
          wakeReason = null;
          return true;
        default:
          return null;
      }
    });
  }

  void dispose() =>
      _messenger.setMockMethodCallHandler(OxSystemAssistant.channel, null);

  void enqueue({
    required String id,
    required String mode,
    String source = 'voiceInteraction',
    bool canReturn = false,
  }) {
    _pending.add({
      'id': id,
      'mode': mode,
      'source': source,
      'canReturnToCaller': canReturn,
    });
  }

  Future<void> wake() => _messenger.handlePlatformMessage(
    OxSystemAssistant.channel.name,
    const StandardMethodCodec().encodeMethodCall(
      const MethodCall('activationAvailable'),
    ),
    (_) {},
  );

  Future<void> notifyWakeStatus() => _messenger.handlePlatformMessage(
    OxSystemAssistant.channel.name,
    const StandardMethodCodec().encodeMethodCall(
      const MethodCall('wakeStatusChanged'),
    ),
    (_) {},
  );
}
