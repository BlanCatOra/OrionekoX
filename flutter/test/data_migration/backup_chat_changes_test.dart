import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/backup/backup_page.dart';

import 'synthetic_keyed_vault.dart';

Map<String, dynamic> _chat(
  String text, {
  String id = 'notes',
  String title = '读书笔记',
  String agent = 'reader',
}) => {
  'chatSessions': [
    {'id': id, 'title': title, 'agentId': agent},
  ],
  'chatMessages': {
    id: [
      {'id': 'line', 'text': text, 'isUser': true},
    ],
  },
};

String _archive(Map data) => jsonEncode({
  'format': 'orionekox.backup',
  'scope': 'all',
  'version': 1,
  'data': data,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('无记忆会话中同一条消息的修改计入覆盖，重复导入无变化', () async {
    var state = _chat('原稿');
    final service = OxBackupService(readState: () => state);
    final raw = _archive(_chat('定稿')).padRight(36 * 1024);
    final before = await service.preflightDocument(raw);
    expect(before.ok, isTrue);
    expect(before.conflicts, 1);
    expect(before.entries, 1);
    expect(before.needsConfirmation, isTrue);
    state = (await service.prepareDocument(raw)).state;
    expect(state['chatMessages']['notes'][0]['text'], '定稿');
    final again = service.preflight(raw);
    expect(again.entries, 0);
    expect(again.conflicts, 0);
  });

  test('新增会话、标题修改与正文替换按实际归属分别计数', () {
    final original = _chat('原稿');
    final service = OxBackupService(readState: () => original);
    final updated = _chat('定稿', title: '散文');
    (updated['chatSessions'] as List).add({
      'id': 'second',
      'agentId': 'reader',
      'title': '札记',
    });
    (updated['chatMessages'] as Map)['second'] = [
      {'id': 'line', 'isUser': true, 'text': '你好'},
    ];
    final raw = _archive(updated);
    final review = service.preflight(raw);
    expect(review.entries, 4);
    expect(review.conflicts, 2);
    expect(
      review.chatChanges.summary(),
      '将新增 1 个会话，将更新 1 个会话的资料，将新增 1 条消息，将覆盖 1 个会话中的 1 条消息',
    );
    expect(
      review.chatChanges.matches(service.prepareImport(raw).chatChanges),
      isTrue,
    );
    final foreign = service.preflight(_archive(_chat('外来文本', agent: 'other')));
    expect(foreign.chatChanges.entries, 0);
    expect(
      service.merge(_archive(_chat('外来文本', agent: 'other')))['chatMessages'],
      original['chatMessages'],
    );
  });

  test('预检后原稿再次修改且覆盖数不变时需重新确认', () async {
    final dir = Directory.systemTemp.createTempSync('ox-chat-revision-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/state.json')
      ..writeAsStringSync(jsonEncode(_chat('原稿')));
    final persistence = OxPersistenceService(
      filePath: file.path,
      vaultClient: SyntheticKeyedVault(),
    );
    final app = OxAppProviders(persistence: persistence)..restoreFromDisk();
    addTearDown(app.dispose);
    final raw = _archive(_chat('备份稿'));
    final review = app.backupService.preflight(raw);
    file.writeAsStringSync(jsonEncode(_chat('本机新稿')));
    final latest = app.backupService.preflight(raw);
    expect(latest.conflicts, review.conflicts);
    expect(latest.chatChanges.matches(review.chatChanges), isFalse);
    await expectLater(
      app.importBackupJson(raw, reviewedChatChanges: review.chatChanges),
      throwsA(isA<OxBackupChatChanged>()),
    );
    expect(
      jsonDecode(file.readAsStringSync())['chatMessages']['notes'][0]['text'],
      '本机新稿',
    );
    await app.importBackupJson(raw, reviewedChatChanges: latest.chatChanges);
    expect(
      jsonDecode(file.readAsStringSync())['chatMessages']['notes'][0]['text'],
      '备份稿',
    );
  });

  test('提交期间再次编辑会话时，保留最新聊天及其他本机资料', () async {
    final dir = Directory.systemTemp.createTempSync('ox-chat-commit-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/state.json')
      ..writeAsStringSync(jsonEncode(_chat('原稿')));
    final vault = SyntheticKeyedVault();
    final persistence = OxPersistenceService(
      filePath: file.path,
      vaultClient: vault,
    );
    final app = OxAppProviders(persistence: persistence)..restoreFromDisk();
    addTearDown(app.dispose);
    final raw = _archive({
      ..._chat('备份稿'),
      'providers': [
        {'id': 'reader', 'apiKey': 'test-value'},
      ],
    });
    final gate = vault.wrapGate = Completer<void>();
    final entered = vault.wrapStarted = Completer<void>();
    final rejected = expectLater(
      app.importBackupJson(
        raw,
        reviewedChatChanges: app.backupService.preflight(raw).chatChanges,
      ),
      throwsA(isA<OxBackupChatChanged>()),
    );
    try {
      await entered.future.timeout(const Duration(seconds: 5));
      file.writeAsStringSync(jsonEncode({..._chat('最新原稿'), 'fontScale': 1.25}));
    } finally {
      gate.complete();
    }
    await rejected;
    final saved = jsonDecode(file.readAsStringSync());
    expect(saved['chatMessages']['notes'][0]['text'], '最新原稿');
    expect(saved['fontScale'], 1.25);
    expect(saved['providers'], isNull);
  });

  test('仅设置导入期间不会回退后来写入的聊天', () {
    var original = _chat('原文');
    final plan = OxBackupService(readState: () => original)
        .prepareImport(_archive({'fontScale': 1.25}));
    final latest = _chat('新消息', id: 'second');
    plan.reconcilePreferences(plan.state, latest);
    expect(plan.state['chatMessages'], latest['chatMessages']);
    expect(plan.state['chatSessions'], latest['chatSessions']);
    expect(plan.state['fontScale'], 1.25);
  });

  testWidgets('备份页在预检、确认和完成时显示同一份聊天变更', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-chat-restore-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/state.json';
    File(path).writeAsStringSync(jsonEncode(_chat('原稿')));
    final persistence = OxPersistenceService(
      filePath: path,
      vaultClient: SyntheticKeyedVault(),
    );
    final app = OxAppProviders(persistence: persistence)..restoreFromDisk();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: BackupPage(providers: app),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, _archive(_chat('定稿')));
    await tester.pumpAndSettle();
    const summary = '将覆盖 1 个会话中的 1 条消息';
    expect(find.textContaining(summary), findsOneWidget);
    Future<void> confirm() async {
      final action = find.text('按预检方案导入');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.text('确认执行导入'), findsOneWidget);
      expect(find.textContaining(summary).hitTestable(), findsOneWidget);
    }

    await confirm();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(persistence.loadSync()['chatMessages']['notes'][0]['text'], '原稿');
    await confirm();
    await tester.tap(find.text('开始导入'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已覆盖 1 个会话中的 1 条消息'), findsWidgets);
    expect(persistence.loadSync()['chatMessages']['notes'][0]['text'], '定稿');
  });
}
