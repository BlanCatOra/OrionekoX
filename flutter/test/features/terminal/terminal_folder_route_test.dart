import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';
import 'package:orionekox/main.dart';

void main() {
  testWidgets('本机终端菜单可选同名文件夹，取消、切页或目录消失时保留原会话', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-folders-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final storage = OxPersistenceService(filePath: '${dir.path}/state.json');
    storage.saveSync({
      'onboardingCompleted': true,
      'defaultStartupRoot': 'terminal',
    });
    final providers = OxAppProviders(persistence: storage)..restoreFromDisk();
    final router = OxRouter();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const picker = MethodChannel('orionekox/file_picker');
    const terminal = MethodChannel('orionekox/terminal');
    const events = MethodChannel('orionekox/terminal_events');
    var opens = 0;
    final requests = <Map>[];
    Completer<List<String>?>? choice;
    messenger.setMockMethodCallHandler(picker, (call) {
      expect(call.method, 'pickDirectory');
      opens++;
      return (choice = Completer<List<String>?>()).future;
    });
    messenger.setMockMethodCallHandler(events, (_) async => null);
    messenger.setMockMethodCallHandler(terminal, (call) async {
      switch (call.method) {
        case 'runningSessions':
          return [];
        case 'createSession':
          final args = call.arguments as Map;
          requests.add(args);
          expect(args['owner'], 'main');
          if (args['cwd'] == '/gone')
            throw PlatformException(code: 'PTY_DIRECTORY');
          return {
            'sessionId': args['sessionId'],
            'pid': 40 + requests.length,
            'shell': '/bin/sh',
            'cwd': args['cwd'] ?? '/home',
          };
        case 'closeSession':
          return true;
        case 'getFrame':
        case 'updateSession':
        case 'resize':
          return null;
        default:
          throw StateError(call.method);
      }
    });
    addTearDown(() {
      for (final channel in [picker, terminal, events]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
      router.dispose();
      providers.dispose();
    });
    await tester.pumpWidget(
      OxApp(persistence: storage, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
    final controller = tester
        .widget<TerminalSessionPage>(find.byType(TerminalSessionPage))
        .controller!;
    Future<void> menu(String item) async {
      await tester.tap(find.bySemanticsLabel('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    Future<void> choose(String? path) async {
      await menu('在本机文件夹中新建');
      choice!.complete(path == null ? null : [path]);
      await tester.pumpAndSettle();
    }

    await choose(null);
    expect(opens, 1);
    expect(requests, isEmpty);
    await menu('新终端会话');
    expect(requests.single.containsKey('cwd'), isFalse);
    const west = '/west/馆 A/手册';
    const east = '/east/馆 A/手册';
    await choose(west);
    await choose(east);
    expect(requests.map((r) => r['cwd']), [null, west, east]);
    expect(controller.sessions.map((e) => e.name), [
      'tty1',
      '馆 A/手册',
      'east/馆 A/手册',
    ]);
    expect(controller.activeSession?.cwd, east);
    expect(
      find.byWidgetPredicate((w) => w is Tooltip && w.message == west),
      findsOneWidget,
    );
    controller.switchSession(0);
    await tester.pumpAndSettle();
    final original = controller.activeSession;
    await choose('/gone');
    expect(controller.sessions.length, 3);
    expect(controller.activeSession, same(original));
    expect(find.text('无法进入所选文件夹，请检查目录是否存在及访问权限。'), findsOneWidget);
    await menu('在本机文件夹中新建');
    final previousRoute = router.activeSubEntry;
    router.pushSubRoute(OxSubRouteId.memoryTimeline);
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(previousRoute));
    choice!.complete(['/late']);
    await tester.pumpAndSettle();
    expect(requests.map((r) => r['cwd']), [null, west, east, '/gone']);

    router.popToRootOfTab();
    await tester.pumpAndSettle();
    final work = Directory('${dir.path}/项目 甲')..createSync();
    providers.upsertAgent(providers.currentAgent.copyWith(
      harness: 'claude', harnessEndpoint: 'ox-desktop://local', harnessCwd: work.path,
    ));
    await tester.pumpAndSettle();
    final editor = find.byType(TextField).first;
    await tester.enterText(editor, '未发送的工作笔记');
    await tester.pumpAndSettle();
    await menu('在项目中打开终端');
    await tester.runAsync(() async {
      final timer = Stopwatch()..start();
      while (router.activeSubEntry?.subRoute != OxSubRouteId.terminal &&
          timer.elapsed < const Duration(seconds: 4)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(controller.activeSession?.cwd, await tester.runAsync(work.resolveSymbolicLinks));
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.terminal);
    expect(requests.last['cwd'], controller.activeSession?.cwd);
    router.pop();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(editor).controller!.text, '未发送的工作笔记');
    await tester.pumpWidget(const SizedBox());
  }, variant: const TargetPlatformVariant({TargetPlatform.linux}));
}
