import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/container/ox_container_service.dart';
import 'package:orionekox/core/services/container/ox_platform_container_channel.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';

class _Providers extends Fake implements OxAppProviders {
  @override
  final containerService = OxContainerService(
    channel: OxPlatformContainerChannel(),
  );
}

void main() {
  const picker = MethodChannel('orionekox/file_picker');
  const runtime = MethodChannel(OxContainerRuntime.channelName);
  const archive = {
    'uri': 'content://example.documents/jammy',
    'name': 'My Ubuntu.tar.gz',
    'release': 'Ubuntu Base 22.04.5 · amd64',
  };
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<Object?> installs;
  late String state;
  late Completer<Object?> selection;

  setUp(() {
    installs = [];
    state = 'none';
    selection = Completer();
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'pickUbuntuArchive');
      return selection.future;
    });
    messenger.setMockMethodCallHandler(runtime, (call) async {
      switch (call.method) {
        case 'state':
          return state;
        case 'isRunning':
          return false;
        case 'diagnostics':
          return '';
        case 'install':
          installs.add(call.arguments);
          state = 'ready';
          return true;
        default:
          fail(call.method);
      }
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(runtime, null);
    messenger.setMockMethodCallHandler(picker, null);
  });

  testWidgets(
    'damaged, cancelled and confirmed selections use the same container page',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: ContainerManagePage(providers: _Providers())),
      );
      await tester.pumpAndSettle();
      Future<void> select(Object? reply) async {
        selection = Completer();
        await tester.tap(find.text('从文件安装'));
        await tester.pump();
        if (reply is PlatformException) {
          selection.completeError(reply);
        } else {
          selection.complete(reply);
        }
        await tester.pumpAndSettle();
      }

      await select(null);
      expect(find.text('安装 Ubuntu Base？'), findsNothing);
      await select(
        PlatformException(code: 'UBUNTU_ARCHIVE_READ', message: '归档校验失败，请重新选择'),
      );
      expect(find.text('归档校验失败，请重新选择'), findsOneWidget);
      await select(archive);
      expect(find.textContaining(archive['name']!), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(installs, isEmpty);
      await select(archive);
      await tester.tap(find.text('安装'));
      await tester.pumpAndSettle();
      expect(installs, [
        {'archiveUri': archive['uri']},
      ]);
      expect(find.text('打开 Ubuntu 终端'), findsOneWidget);
      expect(find.text('从文件安装'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('leaving while checking a document discards its result', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: ContainerManagePage(providers: _Providers())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('从文件安装'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    selection.complete(archive);
    await tester.pumpAndSettle();
    expect(installs, isEmpty);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('desktop omits the Android document action', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: ContainerManagePage(providers: _Providers())),
    );
    await tester.pumpAndSettle();
    expect(find.text('从文件安装'), findsNothing);
    expect(installs, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
