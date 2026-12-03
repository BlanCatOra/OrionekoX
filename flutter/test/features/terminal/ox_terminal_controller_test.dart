import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';
import 'package:orionekox/features/terminal/terminal_settings_page.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/ox_terminal_canvas.dart';

class _RecordedCall {
  _RecordedCall(this.method, this.args);
  final String method;
  final Map<String, dynamic> args;
}

class _FakeTerminalBridge implements OxTerminalBridge {
  _FakeTerminalBridge({this.supported = true});

  final bool supported;
  final StreamController<OxTerminalEvent> _events =
      StreamController<OxTerminalEvent>.broadcast();
  final List<_RecordedCall> calls = <_RecordedCall>[];
  final Set<String> aliveIds = <String>{};
  final grids = <String, ({int rows, int columns})>{};

  Completer<void>? createGate;
  Completer<void>? resizeGate;
  Completer<OxTerminalFrame?>? getFrameGate;
  bool useGridFrames = false;
  bool closeResult = true;
  int _nextPid = 3000;

  @override
  bool get isPlatformSupported => supported;

  @override
  String get unsupportedReason => 'desktop unsupported';

  @override
  Stream<OxTerminalEvent> get events => _events.stream;

  final Map<String, String> frameTextByKey = <String, String>{};
  final Map<String, Completer<OxTerminalFrame?>> frameGates = {};
  final Map<String, OxTerminalFrame> latestFrameMetadata =
      <String, OxTerminalFrame>{};

  void emitEvent(OxTerminalEvent event) {
    if (event is OxTerminalFrameEvent) {
      latestFrameMetadata[event.sessionId] = event.frame;
    }
    if (!_events.isClosed) {
      _events.add(event);
    }
  }

  OxTerminalFrame makeTextFrame(
    String text, {
    int history = 20,
    int? scrollTotal,
  }) {
    const cols = 32;
    final cells = Int32List(8 + cols * 10);
    cells[0] = 1;
    cells[1] = cols;
    cells[4] = 1;
    for (var i = 0; i < text.length && i < cols; i++) {
      final at = 8 + i * 10;
      cells[at] = text.codeUnitAt(i);
      cells[at + 6] = 0xFFFFFFFF;
      cells[at + 7] = 0xFF000000;
      cells[at + 9] = 1;
    }
    return OxTerminalFrame(
      rows: 1,
      columns: cols,
      cursorRow: 0,
      cursorColumn: text.length.clamp(0, cols - 1),
      cursorVisible: true,
      history: history,
      scrollTotal: scrollTotal ?? history,
      alternate: false,
      cells: cells,
    );
  }

  OxTerminalFrame _makeFrame({int history = 0}) =>
      makeTextFrame('', history: history, scrollTotal: history);

  @override
  Future<OxTerminalSpawnInfo> createSession({
    required String sessionId,
    String shell = '/system/bin/sh',
    String? cwd,
    String? ubuntuStartupCommand,
    int rows = 24,
    int columns = 80,
    int history = 5000,
  }) async {
    calls.add(
      _RecordedCall('createSession', <String, dynamic>{
        'sessionId': sessionId,
        'shell': shell,
        'cwd': cwd,
        'rows': rows,
        'columns': columns,
        'history': history,
      }),
    );
    if (createGate != null) {
      await createGate!.future;
    }
    aliveIds.add(sessionId);
    grids[sessionId] = (rows: rows, columns: columns);
    return OxTerminalSpawnInfo(
      sessionId: sessionId,
      pid: ++_nextPid,
      shell: shell,
      cwd: cwd ?? '/data/user/0/io.github.blancatora.orionekox/files',
    );
  }

  @override
  Future<void> writeText(String sessionId, String text) async {
    calls.add(
      _RecordedCall('writeText', <String, dynamic>{
        'sessionId': sessionId,
        'text': text,
      }),
    );
  }

  @override
  Future<void> sendKey(
    String sessionId, {
    required int key,
    int modifiers = 0,
    bool unicode = false,
  }) async {
    calls.add(
      _RecordedCall('sendKey', <String, dynamic>{
        'sessionId': sessionId,
        'key': key,
        'modifiers': modifiers,
        'unicode': unicode,
      }),
    );
  }

  @override
  Future<void> pasteText(String sessionId, String text) async {
    calls.add(
      _RecordedCall('pasteText', <String, dynamic>{
        'sessionId': sessionId,
        'text': text,
      }),
    );
  }

  @override
  Future<void> resize(
    String sessionId, {
    required int rows,
    required int columns,
  }) async {
    calls.add(
      _RecordedCall('resize', <String, dynamic>{
        'sessionId': sessionId,
        'rows': rows,
        'columns': columns,
      }),
    );
    if (resizeGate != null) {
      await resizeGate!.future;
    }
    grids[sessionId] = (rows: rows, columns: columns);
  }

  @override
  Future<OxTerminalFrame?> getFrame(String sessionId, {int scroll = 0}) async {
    calls.add(
      _RecordedCall('getFrame', <String, dynamic>{
        'sessionId': sessionId,
        'scroll': scroll,
      }),
    );
    final sessionGate = frameGates.remove(sessionId);
    if (sessionGate != null) return sessionGate.future;
    if (getFrameGate != null) {
      return getFrameGate!.future;
    }
    if (grids[sessionId] case final grid? when useGridFrames) {
      return OxTerminalFrame.fromMap({'rows': grid.rows, 'columns': grid.columns});
    }
    final custom =
        frameTextByKey['$sessionId:$scroll'] ?? frameTextByKey[sessionId];
    if (custom != null) {
      final metadata = latestFrameMetadata[sessionId];
      return makeTextFrame(
        custom,
        history: metadata?.history ?? 20,
        scrollTotal: metadata?.scrollTotal ?? 20,
      );
    }
    return _makeFrame(history: 20);
  }

  @override
  Future<bool> stopSession(String sessionId) async {
    calls.add(
      _RecordedCall('stopSession', <String, dynamic>{'sessionId': sessionId}),
    );
    aliveIds.remove(sessionId);
    return true;
  }

  @override
  Future<bool> closeSession(String sessionId) async {
    calls.add(
      _RecordedCall('closeSession', <String, dynamic>{'sessionId': sessionId}),
    );
    if (!closeResult) return false;
    aliveIds.remove(sessionId);
    return true;
  }

  @override
  Future<String?> getCwd(String sessionId) async => '/tmp';

  @override
  Future<bool> isAlive(String sessionId) async => aliveIds.contains(sessionId);

  Future<void> dispose() => _events.close();
}

void main() {
  group('OxTerminalController 终端桥协议与异步状态测试', () {
    testWidgets('缓冲区步进控制下一会话的原生历史行数，Ubuntu 使用已保存的设置', (tester) async {
      final bridge = _FakeTerminalBridge();
      final preferences = OxAppProviders();
      final controller = OxTerminalController(bridge: bridge);
      addTearDown(preferences.dispose);
      addTearDown(bridge.dispose);
      addTearDown(controller.dispose);
      Widget host(Widget child) => MaterialApp(
        home: OxThemeHost(controller: preferences.themeController, child: child),
      );
      await tester.pumpWidget(host(TerminalSettingsPage(
        providers: preferences, controller: controller,
      )));
      await controller.createNewSession();
      await tester.tap(find.bySemanticsLabel('增加'));
      await tester.pump();
      await controller.createNewSession();
      preferences.updateTerminalScrollback(100000);
      await tester.pumpWidget(host(TerminalSessionPage(
        providers: preferences, bridge: bridge, ubuntu: true,
      )));
      await tester.pump();
      final calls = bridge.calls.where((item) => item.method == 'createSession').toList();
      expect(calls.map((it) => it.args['history']), [5000, 6000, 50000]);
      expect(calls.last.args['shell'], 'ox-container');
      expect(bridge.calls.where((it) => it.method == 'stopSession'), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    test('未挂载平台能力时保持空会话且不调用创建接口', () async {
      final bridge = _FakeTerminalBridge(supported: false);
      final controller = OxTerminalController(bridge: bridge);
      expect(await controller.createNewSession(), isNull);
      expect(controller.sessions, isEmpty);
      expect(bridge.calls, isEmpty);
      controller.dispose();
      await bridge.dispose();
    });
    test('初始化无模拟会话，创建后记录真实 sessionId/rows/columns 及 Ctrl+C/Tab 键码', () async {
      final bridge = _FakeTerminalBridge();
      addTearDown(bridge.dispose);
      final ctrl = OxTerminalController(bridge: bridge);
      addTearDown(ctrl.dispose);

      expect(ctrl.sessions, isEmpty);
      expect(ctrl.activeSession, isNull);

      await ctrl.updateViewportGrid(36, 110);
      final s1 = await ctrl.createNewSession(name: 'main');
      expect(s1, isNotNull);
      expect(ctrl.sessions.length, 1);

      final createCall = bridge.calls.firstWhere(
        (c) => c.method == 'createSession',
      );
      expect(createCall.args['sessionId'], s1!.id);
      expect(createCall.args['rows'], 36);
      expect(createCall.args['columns'], 110);

      await ctrl.sendSpecialKey(
        0x63,
        extraModifiers: OxPtyKeyCode.modCtrl,
        unicode: true,
      );
      final ctrlCCall = bridge.calls.lastWhere((c) => c.method == 'sendKey');
      expect(ctrlCCall.args['sessionId'], s1.id);
      expect(ctrlCCall.args['key'], 99);
      expect(ctrlCCall.args['modifiers'], 4);
      expect(ctrlCCall.args['unicode'], isTrue);

      await ctrl.sendSpecialKey(OxPtyKeyCode.tab);
      final tabCall = bridge.calls.lastWhere((c) => c.method == 'sendKey');
      expect(tabCall.args['key'], 2);
      expect(tabCall.args['modifiers'], 0);
      expect(tabCall.args['unicode'], isFalse);
    });

    test('启动期间变化的终端网格应用到新 PTY', () async {
      final bridge = _FakeTerminalBridge()..createGate = Completer<void>();
      final ctrl = OxTerminalController(bridge: bridge);
      addTearDown(bridge.dispose);
      addTearDown(ctrl.dispose);

      await ctrl.updateViewportGrid(34, 82);
      final opening = ctrl.createNewSession();
      final pendingId = ctrl.activeSession!.id;
      await ctrl.updateViewportGrid(26, 82);
      await ctrl.updateViewportGrid(14, 71);
      expect(bridge.calls.map((call) => call.method), ['createSession']);

      bridge.createGate!.complete();
      expect(await opening, isNotNull);
      final resize = bridge.calls.singleWhere((call) => call.method == 'resize');
      expect(resize.args, {
        'sessionId': pendingId,
        'rows': 14,
        'columns': 71,
      });
    });

    test('旧会话的尺寸回执仅影响发起调整的终端', () async {
      final bridge = _FakeTerminalBridge();
      final ctrl = OxTerminalController(bridge: bridge);
      addTearDown(bridge.dispose);
      addTearDown(ctrl.dispose);
      final first = (await ctrl.createNewSession())!;
      final second = (await ctrl.createNewSession())!;
      final delayed = Completer<void>();
      bridge.resizeGate = delayed;
      final resizing = ctrl.updateViewportGrid(12, 48);
      expect(bridge.calls.last.args['sessionId'], second.id);

      bridge.resizeGate = null;
      ctrl.switchSession(0);
      await Future<void>.delayed(Duration.zero);
      expect(bridge.calls.last.method, 'getFrame');
      expect(bridge.calls.last.args['sessionId'], first.id);
      final completedCalls = bridge.calls.length;
      delayed.complete();
      await resizing;
      expect(bridge.calls.length, completedCalls);
    });

    test('同一尺寸共用在途调整，成功后只应用最新尺寸', () async {
      final bridge = _FakeTerminalBridge()..useGridFrames = true;
      final controller = OxTerminalController(bridge: bridge);
      addTearDown(bridge.dispose);
      addTearDown(controller.dispose);
      final session = (await controller.createNewSession())!;
      final first = Completer<void>();
      bridge.resizeGate = first;
      final applying = controller.updateViewportGrid(18, 56);
      final duplicate = controller.updateViewportGrid(18, 56);
      final superseded = controller.updateViewportGrid(18, 57);
      final newest = controller.updateViewportGrid(18, 59);
      List<int> columns() => [
        for (final call in bridge.calls.where((call) => call.method == 'resize'))
          call.args['columns'] as int,
      ];
      expect(columns(), [56]);
      expect(session.frame?.columns, 80);
      bridge.resizeGate = null;
      first.complete();
      await Future.wait([applying, duplicate, superseded, newest]);
      expect(columns(), [56, 59]);
      expect(session.frame?.columns, 59);
      await controller.updateViewportGrid(18, 59);
      expect(columns(), [56, 59]);
    });

    test('切换后旧终端失败与排队的尺寸请求不影响当前终端', () async {
      final bridge = _FakeTerminalBridge()..useGridFrames = true;
      final controller = OxTerminalController(bridge: bridge);
      addTearDown(bridge.dispose);
      addTearDown(controller.dispose);
      final first = (await controller.createNewSession())!;
      final second = (await controller.createNewSession())!;
      final old = Completer<void>();
      bridge.resizeGate = old;
      final oldResize = controller.updateViewportGrid(18, 56);
      final oldQueued = controller.updateViewportGrid(18, 57);
      bridge.resizeGate = null;
      controller.switchSession(0);
      await Future<void>.delayed(Duration.zero);
      old.completeError(PlatformException(code: 'PTY_UNAVAILABLE'));
      await Future.wait([oldResize, oldQueued]);
      expect(controller.activeSession, same(first));
      expect(controller.viewportResizeFailed, isFalse);
      expect(first.frame?.columns, 57);
      expect(second.frame?.columns, 80);
      expect(
        bridge.calls.where((call) => call.method == 'resize').map((call) => (
          call.args['sessionId'], call.args['columns'],
        )),
        [(second.id, 56), (first.id, 57)],
      );
    });

    test('PTY 调整成功后一帧暂不可读，同尺寸只补读画面', () async {
      final bridge = _FakeTerminalBridge()..useGridFrames = true;
      final controller = OxTerminalController(bridge: bridge);
      addTearDown(bridge.dispose);
      addTearDown(controller.dispose);
      final session = (await controller.createNewSession())!;
      final failed = Completer<OxTerminalFrame?>();
      bridge.getFrameGate = failed;
      final resize = controller.updateViewportGrid(18, 56);
      await Future<void>.delayed(Duration.zero);
      failed.completeError(PlatformException(code: 'PTY_UNAVAILABLE'));
      await resize;
      expect(controller.viewportResizeFailed, isTrue);
      expect(session.frame?.columns, 80);
      bridge.getFrameGate = null;
      await controller.updateViewportGrid(18, 56);
      expect(controller.viewportResizeFailed, isFalse);
      expect(session.frame?.columns, 56);
      expect(bridge.calls.where((call) => call.method == 'resize'), hasLength(1));
    });

    testWidgets('画布尺寸失败保留原帧，点击重试以同尺寸恢复', (tester) async {
      final bridge = _FakeTerminalBridge()..useGridFrames = true;
      final controller = OxTerminalController(bridge: bridge);
      final providers = OxAppProviders();
      addTearDown(bridge.dispose);
      addTearDown(controller.dispose);
      addTearDown(providers.dispose);
      final session = (await controller.createNewSession())!;
      final refused = Completer<void>();
      bridge.resizeGate = refused;
      await tester.pumpWidget(MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Center(child: SizedBox(
            width: 450,
            height: 310,
            child: OxTerminalCanvas(controller: controller),
          )),
        ),
      ));
      await tester.pumpAndSettle();
      final original = bridge.calls.singleWhere((call) => call.method == 'resize');
      refused.completeError(PlatformException(code: 'PTY_UNAVAILABLE'));
      await tester.pumpAndSettle();
      final retry = find.bySemanticsLabel('重试同步终端尺寸');
      expect(retry, findsOneWidget);
      expect(find.text('终端尺寸未同步'), findsOneWidget);
      expect((session.frame?.rows, session.frame?.columns), (24, 80));
      await tester.pump(const Duration(seconds: 1));
      expect(bridge.calls.where((call) => call.method == 'resize'), hasLength(1));

      bridge.resizeGate = null;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(retry, findsNothing);
      expect(find.text('终端尺寸未同步'), findsNothing);
      final resizes = bridge.calls.where((call) => call.method == 'resize');
      expect(resizes, hasLength(2));
      expect(resizes.last.args, original.args);
      expect(session.frame?.rows, original.args['rows']);
      expect(session.frame?.columns, original.args['columns']);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('离开历史屏幕时保留连续输入顺序，锁定修饰键可立即解除', () async {
      final bridge = _FakeTerminalBridge();
      final ctrl = OxTerminalController(bridge: bridge);
      addTearDown(bridge.dispose);
      addTearDown(ctrl.dispose);
      await ctrl.createNewSession(name: '稿纸');
      await ctrl.scrollByLines(4);
      final gate = Completer<OxTerminalFrame?>();
      bridge.getFrameGate = gate;
      ctrl.tapModifier('Ctrl');
      final first = ctrl.commitTextInput('a');
      final second = ctrl.sendSpecialKey(OxPtyKeyCode.arrowRight);
      await Future<void>.delayed(Duration.zero);
      expect(bridge.calls.where((c) => c.method == 'sendKey'), isEmpty);
      gate.complete(null);
      await Future.wait([first, second]);
      expect(
        bridge.calls
            .where((c) => c.method == 'sendKey')
            .map((c) => (c.args['key'], c.args['modifiers'])),
        [(97, OxPtyKeyCode.modCtrl), (OxPtyKeyCode.arrowRight, 0)],
      );
      ctrl.tapModifier('Alt');
      ctrl.tapModifier('Alt');
      expect(ctrl.altState, OxModifierState.locked);
      await ctrl.sendSpecialKey(OxPtyKeyCode.arrowLeft);
      await ctrl.sendSpecialKey(OxPtyKeyCode.arrowRight);
      expect(bridge.calls.last.args['modifiers'], OxPtyKeyCode.modAlt);
      ctrl.tapModifier('Alt');
      expect(ctrl.altState, OxModifierState.off);
    });

    test('旧 epoch 不写入，await scrollToBottom/getFrame 期间切会话不发送旧输入', () async {
      final bridge = _FakeTerminalBridge();
      addTearDown(bridge.dispose);
      final ctrl = OxTerminalController(bridge: bridge);
      addTearDown(ctrl.dispose);

      final s1 = (await ctrl.createNewSession(name: 's1'))!;
      final staleEpoch = ctrl.inputEpoch;
      final s2 = (await ctrl.createNewSession(name: 's2'))!;

      await ctrl.commitTextInput('stale-text', expectedEpoch: staleEpoch);
      expect(bridge.calls.where((c) => c.method == 'writeText'), isEmpty);

      await ctrl.scrollByLines(5);
      expect(ctrl.activeSession!.scrollOffset, 5);

      final frameGate = Completer<OxTerminalFrame?>();
      bridge.getFrameGate = frameGate;

      final pendingCommit = ctrl.commitTextInput(
        'echo hi',
        expectedSessionId: s2.id,
        expectedEpoch: ctrl.inputEpoch,
      );
      ctrl.switchSession(0);
      expect(ctrl.activeSession!.id, s1.id);

      frameGate.complete(null);
      await pendingCommit;
      expect(bridge.calls.where((c) => c.method == 'writeText'), isEmpty);
    });

    test(
      '关闭非当前会话保持当前选择，close=false 保留会话，dispose 后迟到 create 自动关闭 PTY',
      () async {
        final bridge = _FakeTerminalBridge();
        addTearDown(bridge.dispose);
        final ctrl = OxTerminalController(bridge: bridge);

        final s1 = (await ctrl.createNewSession(name: 's1'))!;
        final s2 = (await ctrl.createNewSession(name: 's2'))!;
        final s3 = (await ctrl.createNewSession(name: 's3'))!;
        expect(ctrl.activeSession!.id, s3.id);

        final closedOther = await ctrl.closeSession(0);
        expect(closedOther, isTrue);
        expect(
          bridge.calls
              .where((call) => call.method == 'closeSession')
              .last
              .args['sessionId'],
          s1.id,
        );
        expect(ctrl.sessions.map((e) => e.id).toList(), <String>[s2.id, s3.id]);
        expect(ctrl.activeSession!.id, s3.id);

        bridge.closeResult = false;
        final failedClose = await ctrl.closeSession(0);
        expect(failedClose, isFalse);
        expect(ctrl.sessions.length, 2);
        bridge.closeResult = true;

        final createGate = Completer<void>();
        bridge.createGate = createGate;
        var notifiedAfterDispose = false;
        ctrl.addListener(() {
          notifiedAfterDispose = true;
        });

        final lateFuture = ctrl.createNewSession(name: 'late');
        final lateId = ctrl.sessions.last.id;
        ctrl.dispose();
        notifiedAfterDispose = false;

        createGate.complete();
        final lateEntry = await lateFuture;
        expect(lateEntry, isNull);
        expect(notifiedAfterDispose, isFalse);
        expect(bridge.aliveIds.contains(lateId), isFalse);
      },
    );

    test('历史模式收到新输出保持历史内容并推进偏移，切会话/关闭/dispose 晚回帧不串台不通知', () async {
      final bridge = _FakeTerminalBridge();
      addTearDown(bridge.dispose);
      final ctrl = OxTerminalController(bridge: bridge);

      final s1 = (await ctrl.createNewSession(name: 's1'))!;
      final s2 = (await ctrl.createNewSession(name: 's2'))!;

      bridge.frameTextByKey['${s2.id}:0'] = 'BOTTOM_LATEST_LINE';
      bridge.frameTextByKey['${s2.id}:5'] = 'HISTORY_AT_5';
      bridge.frameTextByKey['${s2.id}:8'] = 'HISTORY_AT_8_KEEP';

      await ctrl.scrollToBottom();
      bridge.emitEvent(
        OxTerminalFrameEvent(
          s2.id,
          bridge.makeTextFrame('BOTTOM_INITIAL', history: 20, scrollTotal: 20),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(s2.frame!.extractPlainText().trim(), 'BOTTOM_INITIAL');

      await ctrl.scrollByLines(5);
      expect(s2.scrollOffset, 5);
      expect(s2.frame!.extractPlainText().trim(), 'HISTORY_AT_5');

      bridge.emitEvent(
        OxTerminalFrameEvent(
          s2.id,
          bridge.makeTextFrame(
            'BOTTOM_NEW_STREAM',
            history: 23,
            scrollTotal: 23,
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(s2.scrollOffset, 8);
      expect(s2.frame!.extractPlainText().trim(), 'HISTORY_AT_8_KEEP');

      final gate = Completer<OxTerminalFrame?>();
      bridge.frameGates[s2.id] = gate;
      var notifyCount = 0;
      ctrl.addListener(() => notifyCount += 1);

      unawaited(ctrl.scrollByLines(2));
      expect(s2.scrollOffset, 10);

      ctrl.switchSession(0);
      expect(ctrl.activeSession!.id, s1.id);
      await Future<void>.delayed(Duration.zero);
      final notifyAfterSwitch = notifyCount;

      gate.complete(
        bridge.makeTextFrame('LATE_S2_HISTORY', history: 23, scrollTotal: 23),
      );
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.activeSession!.id, s1.id);
      expect(s1.frame?.extractPlainText().trim(), isNot('LATE_S2_HISTORY'));
      expect(s2.frame!.extractPlainText().trim(), 'LATE_S2_HISTORY');
      expect(notifyCount, notifyAfterSwitch);

      ctrl.switchSession(1);
      await Future<void>.delayed(Duration.zero);
      final closeGate = Completer<OxTerminalFrame?>();
      bridge.frameGates[s2.id] = closeGate;
      final revealed = Completer<OxTerminalFrame?>();
      bridge.frameGates[s1.id] = revealed;
      unawaited(ctrl.scrollByLines(1));
      await ctrl.closeSession(1);
      final notifyAfterClose = notifyCount;
      closeGate.complete(bridge.makeTextFrame('AFTER_CLOSE'));
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.sessions.any((entry) => entry.id == s2.id), isFalse);
      expect(notifyCount, notifyAfterClose);
      revealed.complete(bridge.makeTextFrame('REVEALED_S1'));
      await Future<void>.delayed(Duration.zero);
      expect(s1.frame!.extractPlainText().trim(), 'REVEALED_S1');
      expect(notifyCount, notifyAfterClose + 1);

      final pauseGate = Completer<OxTerminalFrame?>();
      bridge.frameGates[s1.id] = pauseGate;
      bridge.frameTextByKey['${s1.id}:3'] = 'S1_HISTORY_3';
      unawaited(ctrl.scrollByLines(3));
      ctrl.toggleDisplayPaused();
      pauseGate.complete(bridge.makeTextFrame('SHOULD_IGNORE_WHEN_PAUSED'));
      await Future<void>.delayed(Duration.zero);
      expect(
        s1.frame?.extractPlainText().trim(),
        isNot('SHOULD_IGNORE_WHEN_PAUSED'),
      );

      ctrl.toggleDisplayPaused();
      await Future<void>.delayed(Duration.zero);
      expect(s1.frame!.extractPlainText().trim(), 'S1_HISTORY_3');

      final disposeGate = Completer<OxTerminalFrame?>();
      bridge.frameGates[s1.id] = disposeGate;
      unawaited(ctrl.scrollByLines(1));
      ctrl.dispose();
      final notifyAfterDispose = notifyCount;
      disposeGate.complete(bridge.makeTextFrame('AFTER_DISPOSE'));
      await Future<void>.delayed(Duration.zero);
      expect(notifyCount, notifyAfterDispose);
    });
  });
}
