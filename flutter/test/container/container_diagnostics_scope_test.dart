import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/container/ox_container_service.dart';
import 'package:orionekox/core/services/container/ox_platform_container_channel.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';

class _Providers extends Fake implements OxAppProviders {
  _Providers(this.containerService);

  @override
  final OxContainerService containerService;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(OxContainerRuntime.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late OxContainerService service;
  late List<int?> owners;
  late List<int> cancelled;
  late Map<int?, List<Completer<String>>> pending;
  late List<String> calls;
  late Completer<bool> installing;

  setUp(() {
    service = OxContainerService(channel: OxPlatformContainerChannel());
    owners = [];
    cancelled = [];
    pending = {};
    calls = [];
    installing = Completer();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'state':
          return 'ready';
        case 'isRunning':
          return false;
        case 'start':
        case 'stop':
          return true;
        case 'install':
          return installing.future;
        case 'diagnostics':
          final owner = (call.arguments as Map?)?['owner'] as int?;
          owners.add(owner);
          final reply = Completer<String>();
          pending.putIfAbsent(owner, () => []).add(reply);
          return reply.future;
        case 'cancelDiagnostics':
          final owner = (call.arguments as Map)['owner'] as int;
          cancelled.add(owner);
          for (final reply in pending.remove(owner) ?? <Completer<String>>[]) {
            reply.complete('');
          }
          return null;
        default:
          throw StateError(call.method);
      }
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets(
    'opening and manual refresh scan, starting and stopping keep the result, leaving cancels',
    (tester) async {
      final providers = _Providers(service);
      await tester.pumpWidget(
        MaterialApp(home: ContainerManagePage(providers: providers)),
      );
      await tester.pump();
      expect(owners, hasLength(1));
      final owner = owners.single;
      expect(owner, isNotNull);
      pending.remove(owner)!.single.complete('size=81.0 MiB');
      await tester.pumpAndSettle();
      expect(find.text('磁盘占用 81.0 MiB'), findsOneWidget);
      await tester.tap(find.text('启动容器'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('停止容器'));
      await tester.pumpAndSettle();
      expect(owners, [owner]);
      await tester.tap(find.text('刷新状态'));
      await tester.pump();
      expect(owners, [owner, owner]);

      final general = service.refresh();
      await tester.pump();
      expect(owners.last, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(cancelled, [owner]);
      pending.remove(null)!.single.complete('size=92.0 MiB');
      await tester.pump();
      await general;
      expect(service.diagnostics, 'size=92.0 MiB');
    },
  );

  test('a slow disk measurement preserves a later successful start', () async {
    final refresh = service.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(owners, [null]);
    expect(await service.start(), isTrue);
    pending.remove(null)!.single.complete('size=82.0 MiB');
    await refresh;
    expect(service.isRunning, isTrue);
    expect(service.diagnostics, 'size=82.0 MiB');
  });

  test(
    'leaving before installation completes skips the later disk scan',
    () async {
      final scope = OxContainerRefreshScope();
      final job = service.install(scope: scope);
      await Future<void>.delayed(Duration.zero);
      scope.dispose();
      installing.complete(true);
      expect(await job, isTrue);
      expect(service.state, OxContainerState.ready);
      expect(calls, ['install']);
      expect(owners, isEmpty);
    },
  );
}
