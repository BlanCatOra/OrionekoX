import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_browser.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/cross_platform/desktop_gui_handoff_sheet.dart';
import 'package:orionekox/features/desktop/desktop_browser_page.dart';

class _TestBrowser extends OxDesktopBrowser {
  _TestBrowser() : super(Directory.systemTemp);

  final historyDeltas = <int>[];
  final forwardedKeys = <({String key, int code, int modifiers})>[];
  final _preview = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAIElEQVR4nGN0KW9kwAaYsIoSIXFwQhd2CfuCMmrZgQkAPbQETBr7MykAAAAASUVORK5CYII=',
  );
  ({String agentId, String sessionId})? _owner;
  Size _viewport = Size.zero;

  @override
  ({String agentId, String sessionId})? get scope => _owner;
  @override
  bool get ready => _owner != null;
  @override
  bool get inputFrameReady => ready && frames.value != null;
  @override
  Size get viewport => _viewport;
  @override
  OxBrowserTab get activeTab =>
      const (id: 'tab-1', title: '测试页', url: 'http://127.0.0.1/b');
  @override
  List<OxBrowserTab> get tabs => [activeTab];

  @override
  Future<void> open(({String agentId, String sessionId}) scope) async {
    _owner = scope;
    frames.value = _preview;
  }

  @override
  Future<void> setVisible(bool value) async {
    frames.value = value ? _preview : null;
  }

  @override
  Future<void> resize(Size size) async {
    _viewport = OxDesktopBrowser.fittedViewport(size);
    notifyListeners();
  }

  @override
  Future<void> userHistory(int delta) async {
    historyDeltas.add(delta);
  }

  @override
  Future<void> userKey(String key, int code, {int modifiers = 0}) async {
    forwardedKeys.add((key: key, code: code, modifiers: modifiers));
  }
}

class _Providers extends OxAppProviders {
  _Providers(this.desktopHarnessHost, {required super.harnessService});
  @override
  final OxDesktopHarnessHost desktopHarnessHost;
}

class _Host extends OxHarnessService {
  _Host(this.readPage);

  final OxHarnessContinuationPage Function() readPage;

  @override
  Future<OxGuiShareStatus?> readGuiShareStatus(
    OxHarnessConnectionConfig config,
    String owner, {
    required String expectedNative,
    required OxHarnessCall call,
  }) async => null;

  @override
  Future<OxHarnessContinuationPage> readContinuations(
    OxHarnessConnectionConfig config,
    String owner, {
    String? expectedNative,
    OxHarnessCall? call,
  }) async => readPage();

  @override
  Future<void> acknowledgeContinuations(
    OxHarnessConnectionConfig config,
    String owner, {
    required OxHarnessContinuationPage page,
    Map<String, String> rows = const {},
  }) async {}
}

void main() {
  testWidgets('网页获焦时 Alt+Left/Right 驱动浏览器历史，普通方向键留在网页，失焦保留应用返回', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final browser = _TestBrowser();
    await browser.open((agentId: 'ox', sessionId: 's_main'));
    final theme = OxThemeController(OxThemeVariant.paperInk);
    addTearDown(theme.dispose);

    var outerBackCount = 0;
    await tester.pumpWidget(
      OxThemeHost(
        controller: theme,
        child: MaterialApp(
          home: Scaffold(
            body: Focus(
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent &&
                    HardwareKeyboard.instance.isAltPressed &&
                    event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                  outerBackCount++;
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: SizedBox.expand(
                child: DesktopBrowserPage(
                  browser: browser,
                  owner: (agentId: 'ox', sessionId: 's_main'),
                  agentName: 'Ox 助手',
                  canHandOff: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();

    // 点击网页画面让 _webFocus 获取焦点
    await tester.tapAt(tester.getCenter(find.byType(DesktopBrowserPage)));
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();

    expect(browser.historyDeltas, [-1, 1]);
    expect(outerBackCount, 0);

    // 普通左方向键留在网页控件
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();

    expect(browser.forwardedKeys.single.key, 'ArrowLeft');
    expect(browser.forwardedKeys.single.modifiers, 0);

    // 焦点移到地址栏（非网页画布）后，Alt+Left 交还外层应用返回
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();

    expect(browser.historyDeltas, [-1, 1]);
    expect(outerBackCount, 1);
  });

  testWidgets('本机 GUI 接续区分电脑终端与手机来源标签，并可查看复制项目目录与续聊命令', (
    tester,
  ) async {
    final copied = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<dynamic, dynamic>;
        copied.add(args['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final root = Directory.systemTemp.createTempSync('ox-gui-handoff-');
    addTearDown(() => root.deleteSync(recursive: true));
    final projectDir = Directory('${root.path}/demo-proj')..createSync();
    final desktop = OxDesktopHarnessHost(dataDirectory: root);
    addTearDown(desktop.close);

    final bridgeId = 'oxs_0123456789abcdef';
    late OxHarnessContinuationPage page;
    final host = _Host(() => page);
    final providers = _Providers(desktop, harnessService: host)
      ..upsertAgent(
        OxAgentSummary(
          id: 'ox',
          name: 'Ox 助手',
          harness: 'claude',
          harnessEndpoint: oxDesktopHarnessEndpoint,
          harnessCwd: projectDir.path,
        ),
      );
    addTearDown(providers.dispose);

    final chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
      harnessService: host,
    );
    addTearDown(chat.dispose);
    chat.createSession('本机项目对话', agentId: 'ox');
    chat.messages.addAll([
      OxChatMessage(id: 'u0', isUser: true, text: '首轮提问'),
      OxChatMessage(
        id: 'a0',
        isUser: false,
        text: '首轮回复',
        turnId: 't0',
        backend: 'claude',
        nativeSession: 'native-uuid-1',
        deliveryState: 'sent',
      ),
    ]);

    final target = chat.localDesktopTarget!;
    page = OxHarnessContinuationPage.fromJson(
      {
        'ok': true,
        'session_id': bridgeId,
        'harness': 'claude',
        'native_session': 'native-uuid-1',
        'retained_after': 0,
        'next_after': 2,
        'has_more': false,
        'continuations': [
          {
            'seq': 1,
            'turn_id': '0123456789abcdef0123456789abcdef',
            'status': 'completed',
            'created_at': 1700000001,
            'finished_at': 1700000002,
            'user_text': '来自终端的问题',
            'assistant_text': '来自终端的回答',
            'source': 'cli',
          },
          {
            'seq': 2,
            'turn_id': 'fedcba9876543210fedcba9876543210',
            'status': 'completed',
            'created_at': 1700000003,
            'finished_at': 1700000004,
            'user_text': '来自手机的问题',
            'assistant_text': '来自手机的回答',
            'source': 'phone',
          },
        ],
      },
      owner: target.owner,
      binding: target.binding,
      bridge: bridgeId,
      nativeSession: 'native-uuid-1',
      harness: 'claude',
      after: 0,
    );
    final sharing = OxDesktopGuiSharing();
    addTearDown(sharing.dispose);

    await tester.pumpWidget(
      OxThemeHost(
        controller: providers.themeController,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => OxButton(
                label: '打开接续面板',
                onPressed: () => showDesktopGuiHandoff(
                  context,
                  chat,
                  target,
                  sharing,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开接续面板'));
    await tester.pumpAndSettle();

    expect(find.text('在电脑终端继续'), findsOneWidget);
    expect(find.text(projectDir.path), findsOneWidget);
    expect(find.text('ox chat --resume $bridgeId'), findsOneWidget);

    await tester.tap(find.text('复制项目目录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制续聊命令'));
    await tester.pumpAndSettle();
    expect(copied, [projectDir.path, 'ox chat --resume $bridgeId']);

    await tester.ensureVisible(find.text('接收手机问答'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('接收手机问答'));
    await tester.pumpAndSettle();

    expect(
      find.text('已接收 1 轮手机问答、1 轮电脑终端问答。'),
      findsOneWidget,
    );
    final importedUsers = chat.messages.where((m) => m.isUser && m.fromTranscript).toList();
    expect(importedUsers.map((m) => m.transcriptAuthor), ['电脑终端', '手机续聊']);
  });
}
