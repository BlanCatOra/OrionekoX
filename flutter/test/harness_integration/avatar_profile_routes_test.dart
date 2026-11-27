import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

class _ProfileStore extends OxPersistenceService {
  _ProfileStore({required super.filePath});
  bool refuse = false;

  @override
  Future<void> saveConfirmed(
    Map<String, dynamic> state, {
    Set<String> deletedSlots = const {},
  }) async {
    if (refuse) throw const FileSystemException('存储空间不足');
    await super.saveConfirmed(state, deletedSlots: deletedSlots);
  }
}

void main() {
  test('昵称取前 24 个完整字符，保存与冷启动保持组合表情', () async {
    final root = Directory.systemTemp.createTempSync('ox-profile-name-');
    final store = _ProfileStore(filePath: '${root.path}/state.json');
    final state = OxAppProviders(persistence: store);
    addTearDown(() {
      state.dispose();
      root.deleteSync(recursive: true);
    });
    final prefix = List.filled(23, '风').join();
    final expected = '$prefix👩🏽‍🚀';
    expect(await state.saveUserProfile(nickname: '$expected海'), isTrue);
    expect(state.userNickname, expected);
    final restored = OxAppProviders(persistence: store)..restoreFromDisk();
    addTearDown(restored.dispose);
    expect(restored.userNickname, expected);
    state.updateUserNickname('${prefix}e\u0301海');
    expect(state.userNickname, '${prefix}e\u0301');
  });

  test('资料保存失败保留原值，重试后可冷读，更新头像会保留其他编辑器改过的昵称', () async {
    final root = Directory.systemTemp.createTempSync('ox-user-avatar-');
    final store = _ProfileStore(filePath: '${root.path}/state.json');
    final state = OxAppProviders(persistence: store);
    addTearDown(() {
      state.dispose();
      root.deleteSync(recursive: true);
    });
    expect(
      await state.saveUserProfile(avatar: 'emoji:🌱', nickname: '原昵称'),
      isTrue,
    );
    final image = await OxAvatarPhoto.read(
      'test/fixtures/avatars/orientation-6.jpg',
    );
    addTearDown(image.dispose);
    final bytes = await OxAvatarPhoto.render(
      image,
      const ui.Rect.fromLTWH(0, 0, 40, 40),
    );
    final draft = OxAvatarChoice.photo(bytes);
    final files = Directory('${store.filePath}.avatars');
    store.refuse = true;
    expect(
      await draft.commit(
        store.filePath,
        (avatar) => state.saveUserProfile(avatar: avatar),
      ),
      isFalse,
    );
    expect(state.userAvatar, 'emoji:🌱');
    expect(files.listSync(), isEmpty);
    store.refuse = false;
    await Future.wait([
      state.saveUserProfile(nickname: '新昵称'),
      draft.commit(
        store.filePath,
        (avatar) => state.saveUserProfile(avatar: avatar),
      ),
    ]);
    final cold = OxAppProviders(persistence: store)..restoreFromDisk();
    addTearDown(cold.dispose);
    expect(cold.userNickname, '新昵称');
    expect(cold.userAvatar, state.userAvatar);
    expect(File(cold.userAvatar.substring(6)).readAsBytesSync(), bytes);
  });

  testWidgets('聊天头像分开朗读，更多和回复头像都打开消息会话的 Agent', (tester) async {
    final root = Directory.systemTemp.createTempSync('ox-profile-route-');
    final path = '${root.path}/state.json';
    File(path).writeAsStringSync(
      jsonEncode({
        'onboardingCompleted': true,
        'agentId': 'iris',
        'activeChatSessionId': 'garden',
        'sessionId': 'garden',
        'userNickname': '梧桐',
        'agents': [
          {'id': 'iris', 'name': '鸢尾'},
          {'id': 'cedar', 'name': '青杉'},
        ],
        'chatSessions': [
          {'id': 'garden', 'title': '花园', 'agentId': 'iris'},
        ],
        'chatMessages': {
          'garden': [
            {
              'id': 'q',
              'isUser': true,
              'text': '花园问题',
              'deliveryState': 'sent',
            },
            {
              'id': 'a',
              'isUser': false,
              'text': '花园回答',
              'deliveryState': 'sent',
            },
          ],
        },
      }),
    );
    final providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: path),
    )..restoreFromDisk();
    final router = OxRouter();
    addTearDown(() {
      providers.dispose();
      router.dispose();
      root.deleteSync(recursive: true);
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 860);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: OxShell(router: router, providers: providers),
      ),
    );
    await tester.pumpAndSettle();
    final input = find.descendant(
      of: find.byType(ChatWorkbenchPage),
      matching: find.byType(TextField),
    );
    await tester.enterText(input, '保留手里的草稿');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    Future<void> activate(String label) async {
      tester.semantics.performAction(
        find.semantics.byLabel(label),
        ui.SemanticsAction.tap,
      );
      await tester.pumpAndSettle();
    }

    await activate('编辑我的昵称与头像');
    expect(find.text('个人资料'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, '保留手里的草稿');

    final button = find.bySemanticsLabel('编辑我的昵称与头像');
    final trigger = tester.getCenter(button);
    await tester.tapAt(trigger);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.tapAt(trigger);
    await tester.pumpAndSettle();
    expect(find.text('个人资料'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tapAt(trigger);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.tapAt(const Offset(12, 56));
    await tester.pumpAndSettle();
    expect(find.text('个人资料'), findsNothing);

    await activate('查看鸢尾的资料');
    expect(router.activeSubEntry?.targetId, 'iris');
    expect(router.currentDepth, 1);
    expect(
      tester.widget<AgentDetailPage>(find.byType(AgentDetailPage)).agentId,
      'iris',
    );
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agent 资料'));
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.targetId, 'iris');
    expect(router.currentDepth, 1);
    router.pop();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, '保留手里的草稿');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
