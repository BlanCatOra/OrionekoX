import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/backup/ox_backup_chat_assets.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/data_security/credentials_page.dart';
import 'package:orionekox/features/onboarding/onboarding_variants_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';

import 'synthetic_keyed_vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late String statePath;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ox_vault_migration_');
    statePath = '${tempDir.path}${Platform.pathSeparator}state.json';
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> pumpThemed(
    WidgetTester tester,
    OxAppProviders providers,
    Widget child,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(builder: (_) => child),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  test('自定义凭据迁移、修改和删除都经过加密存储', () async {
    const original = 'synthetic-vault-original';
    const replacement = 'synthetic-vault-replacement';
    File(statePath).writeAsStringSync(jsonEncode({
      'customVaultEntries': [
        {'id': 'fixture', 'name': '测试条目', 'scope': '终端', 'secret': original},
      ],
    }));
    final vault = SyntheticKeyedVault(deviceKeyId: 'vault-entry');
    final persistence = await OxPersistenceService.create(
      overrideFilePath: statePath,
      vaultClient: vault,
    );
    final providers = OxAppProviders(persistence: persistence);
    addTearDown(providers.dispose);
    await providers.restoreFromDiskAsync();

    final entry = providers.customVaultEntries.single;
    expect(entry.secret, original);
    expect(File(statePath).readAsStringSync(), isNot(contains(original)));
    final backup = persistence.loadForBackupExportSync();
    expect(backup['customVaultEntries'].single['secret'], startsWith(oxVaultPrefix));

    expect(await providers.saveCustomVaultEntry(
      const OxCustomVaultEntry(id: 'fixture', name: '测试条目修改', scope: '终端',
          secret: replacement, updatedAt: '刚刚'),
      expected: entry,
    ), isTrue);
    expect(await providers.deleteCustomVaultEntry(entry), isFalse);
    expect(File(statePath).readAsStringSync(), isNot(contains(replacement)));
    expect(await providers.deleteCustomVaultEntry(providers.customVaultEntries.single), isTrue);
    expect(persistence.loadForBackupExportSync()['customVaultEntries'], isEmpty);
  });

  testWidgets('启动解封重试填充已打开的凭据详情和剪贴板', (tester) async {
    const secret = 'synthetic-vault-recovered';
    final vault = (await tester.runAsync(() async => _StartupVault()))!;
    final file = File(statePath);
    file.writeAsStringSync(jsonEncode({
      'customVaultEntries': [
        {'id': 'fixture', 'name': '接入凭据', 'secret': vault.encodeForCurrentDevice(secret)},
      ],
    }));
    final original = file.readAsStringSync();
    final persistence = (await tester.runAsync(() => OxPersistenceService.create(
      overrideFilePath: statePath,
      vaultClient: vault,
    )))!;
    final providers = OxAppProviders(persistence: persistence);
    addTearDown(providers.dispose);
    addTearDown(vault.releaseRetry);
    await tester.runAsync(() async {
      providers.restoreFromDisk();
      await vault.retryStarted.future;
    });
    final locked = providers.customVaultEntries.single;
    expect(locked.secret, isEmpty);
    await pumpThemed(tester, providers, CredentialsPage(providers: providers));
    await tester.tap(find.text('接入凭据'));
    await tester.pumpAndSettle();
    expect(find.text('待补填'), findsOneWidget);

    await tester.runAsync(() async {
      vault.releaseRetry();
      await providers.flushPersistence();
    });
    await tester.pumpAndSettle();
    final reveal = find.byWidgetPredicate(
      (widget) => widget is OxIconButton && widget.semanticLabel == '显示凭据',
    );
    final copy = find.byWidgetPredicate(
      (widget) => widget is OxIconButton && widget.semanticLabel == '复制凭据',
    );
    expect(find.text('待补填'), findsNothing);
    await tester.tap(reveal);
    await tester.pump();
    expect(find.text(secret), findsOneWidget);
    String? copied;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(copied, secret);
    expect(file.readAsStringSync(), original);
    final edited = OxCustomVaultEntry(
      id: locked.id, name: '接入凭据已改名', scope: locked.scope, secret: '', updatedAt: '刚刚',
    );
    expect(await tester.runAsync(() => providers.saveCustomVaultEntry(edited, expected: locked)), isTrue);
    expect(providers.customVaultEntries.single.secret, secret);
    expect(persistence.loadSync()['customVaultEntries'].single['name'], edited.name);
    expect(file.readAsStringSync(), isNot(contains(secret)));
  });

  test('解封期间排队的凭据更新和删除保持提交结果', () async {
    final vault = _StartupVault();
    addTearDown(vault.releaseRetry);
    File(statePath).writeAsStringSync(jsonEncode({
      'customVaultEntries': [
        for (final id in ['edit', 'delete'])
          {'id': id, 'name': id, 'secret': vault.encodeForCurrentDevice('stored-$id')},
      ],
    }));
    final persistence = await OxPersistenceService.create(overrideFilePath: statePath, vaultClient: vault);
    final providers = OxAppProviders(persistence: persistence);
    addTearDown(providers.dispose);
    providers.restoreFromDisk();
    final [edit, delete] = providers.customVaultEntries;
    final changed = providers.saveCustomVaultEntry(
      const OxCustomVaultEntry(id: 'edit', name: '新版', scope: '通用', secret: 'new-fixture', updatedAt: '刚刚'),
      expected: edit,
    );
    final removed = providers.deleteCustomVaultEntry(delete);
    vault.releaseRetry();
    expect(await changed, isTrue);
    expect(await removed, isTrue);
    await providers.flushPersistence(throwOnError: true);
    expect(providers.customVaultEntries.single.secret, 'new-fixture');
    final reopened = await OxPersistenceService.create(overrideFilePath: statePath, vaultClient: vault);
    expect(reopened.loadSync()['customVaultEntries'].single['id'], 'edit');
    expect(reopened.loadSync()['customVaultEntries'].single['secret'], 'new-fixture');
  });

  for (final (code, message) in [
    ('KEYRING_LOCKED', '系统钥匙环已锁定，请解锁后重试。'),
    ('KEYRING_NO_DEFAULT', '请在系统钥匙环中设置默认集合后重试。'),
    ('KEYRING_VOLATILE', '当前钥匙环会在注销时清空，请选择持久化集合后重试。'),
  ]) {
    testWidgets('凭据表单显示 $code 的操作指引并用原输入重试', (tester) async {
      final vault = _StartupVault()
        ..wrapError = OxVaultException(message, code: code);
      final persistence = OxPersistenceService(filePath: statePath, vaultClient: vault);
      final providers = OxAppProviders(persistence: persistence);
      addTearDown(providers.dispose);
      await pumpThemed(tester, providers, CredentialsPage(providers: providers));
      await tester.tap(find.text('添加凭据'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '测试凭据');
      await tester.enterText(fields.at(1), '工作区');
      await tester.enterText(fields.at(2), 'synthetic-retry');
      await tester.ensureVisible(find.text('保存'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text(message).hitTestable(), findsOneWidget);
      expect(tester.widget<TextField>(fields.at(2)).controller?.text, 'synthetic-retry');
      expect(providers.customVaultEntries, isEmpty);
      expect(File(statePath).existsSync(), isFalse);
      vault.wrapError = null;
      await tester.ensureVisible(find.text('保存'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(providers.customVaultEntries.single.secret, 'synthetic-retry');
      expect(File(statePath).readAsStringSync(), isNot(contains('synthetic-retry')));
    });
  }

  testWidgets('备份导入在系统钥匙环解锁后可用原文重试', (tester) async {
    final vault = _BackupRetryVault();
    final file = File(statePath)..writeAsStringSync('{"fontScale":1.1}');
    final persistence = OxPersistenceService(filePath: statePath, vaultClient: vault);
    final providers = OxAppProviders(persistence: persistence);
    addTearDown(providers.dispose);
    final raw = jsonEncode({
      'format': 'orionekox.backup',
      'version': 1,
      'scope': 'all',
      'data': {
        'providers': [
          {
            'id': 'backup-provider',
            'name': '备份里的服务商',
            'endpoint': 'https://backup-fixture.example.invalid/v1',
            'models': ['fixture'],
            'selectedModel': 'fixture',
            'apiKey': vault.encodeForCurrentDevice('synthetic-restored'),
          },
        ],
      },
    });
    await pumpThemed(tester, providers, BackupPage(providers: providers));
    final input = find.byType(TextField).first;
    await tester.ensureVisible(input);
    await tester.enterText(input, raw);
    await tester.pumpAndSettle();

    Future<void> importBy(String label) async {
      final button = find.widgetWithText(OxButton, label);
      expect(tester.widget<OxButton>(button).onPressed, isNotNull);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始导入'));
      await tester.pumpAndSettle();
    }

    final before = file.readAsStringSync();
    vault.locked = true;
    await importBy('按预检方案导入');
    expect(find.text(_BackupRetryVault.lockedMessage), findsOneWidget);
    expect(file.readAsStringSync(), before);
    expect(tester.widget<TextField>(input).controller?.text, raw);

    vault.locked = false;
    await importBy('重试导入');
    expect(find.text(_BackupRetryVault.lockedMessage), findsNothing);
    expect(find.textContaining('导入完成：'), findsOneWidget);
    expect(tester.widget<TextField>(input).controller?.text, raw);
    expect(providers.providers.singleWhere((p) => p.id == 'backup-provider').apiKey, 'synthetic-restored');
    expect(file.readAsStringSync(), isNot(contains('synthetic-restored')));
  });

  test('备份提交使用等待期间最新的未导入偏好', () async {
    final vault = _BackupRetryVault();
    final waiting = Completer<void>();
    final started = Completer<void>();
    final persistence = OxPersistenceService(filePath: statePath, vaultClient: vault);
    final providers = OxAppProviders(persistence: persistence);
    addTearDown(providers.dispose);
    addTearDown(() { if (!waiting.isCompleted) waiting.complete(); });
    providers.updateFontScale(1.08);
    vault
      ..unwrapGate = waiting
      ..unwrapStarted = started;
    final request = providers.importBackupJson(_settingsBackup(vault, {'highContrast': true}));
    await started.future.timeout(const Duration(seconds: 8));
    providers.updateFontScale(1.22);
    providers.updateNotificationPrefs(quietHours: true);
    expect(persistence.loadSync()['fontScale'], 1.22);
    waiting.complete();
    await request;
    final reopened = await OxPersistenceService.create(overrideFilePath: statePath, vaultClient: vault);
    expect(reopened.loadSync()['fontScale'], 1.22);
    expect(reopened.loadSync()['highContrast'], true);
    expect(reopened.loadSync()['notifyQuietHours'], true);
  });

  const paper = OxThemeVariant.paperInk;
  const glass = OxThemeVariant.obsidianGlass;
  const parkedKey = OxPersistenceService.parkedCustomSkinKey;

  void saveCustomPaper(OxAppProviders app) {
    final saved = app.themeSkinService.saveCommitted(
      variant: paper,
      config: OxAppearanceConfig.forVariant(paper, fontScale: 1.15),
      controller: app.themeController,
    );
    expect(saved.ok, isTrue);
    expect(app.themeController.hasCommittedSkin, isTrue);
  }

  for (final (action, initiallyParked) in [
    ('切到同基色的内置主题', false),
    ('切回原自定义皮肤', true),
  ]) {
    test('导入未携带主题的旧备份时保留本机$action', () async {
      final vault = _BackupRetryVault();
      final disk = OxPersistenceService(filePath: statePath, vaultClient: vault);
      final app = OxAppProviders(persistence: disk);
      addTearDown(app.dispose);
      saveCustomPaper(app);
      final fingerprint = app.themeSkinService.savedFingerprint!;
      if (initiallyParked) expect(app.applyThemePreset(paper), isTrue);

      final waiting = Completer<void>();
      final started = Completer<void>();
      addTearDown(() {
        if (!waiting.isCompleted) waiting.complete();
      });
      vault
        ..unwrapGate = waiting
        ..unwrapStarted = started;
      final request = app.importBackupJson(
        _settingsBackup(vault, {'highContrast': true}),
      );
      await started.future.timeout(const Duration(seconds: 8));
      expect(app.applyThemePreset(initiallyParked ? null : paper), isTrue);
      final expectedMarker = initiallyParked ? null : fingerprint;
      expect(disk.loadSync()['theme'], paper.name);
      expect(disk.loadSync()[parkedKey], expectedMarker);
      waiting.complete();
      await request;

      expect(app.themeController.hasCommittedSkin, initiallyParked);
      expect(app.highContrast, isTrue);
      expect(disk.loadSync()[parkedKey], expectedMarker);
      final cold = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath, vaultClient: vault),
      );
      addTearDown(cold.dispose);
      await cold.restoreFromDiskAsync();
      expect(cold.themeController.value, paper);
      expect(cold.themeController.hasCommittedSkin, initiallyParked);
      expect(cold.themeSkinService.savedFingerprint, fingerprint);
      expect(cold.themeSkinService.savedSnapshot?.config.fontScale, 1.15);
      expect(cold.highContrast, isTrue);
    });
  }

  test('明确导入主题时若本机同基色切换须重新确认', () async {
    final vault = _BackupRetryVault();
    final disk = OxPersistenceService(filePath: statePath, vaultClient: vault);
    final app = OxAppProviders(persistence: disk);
    addTearDown(app.dispose);
    saveCustomPaper(app);

    final waiting = Completer<void>();
    final started = Completer<void>();
    addTearDown(() {
      if (!waiting.isCompleted) waiting.complete();
    });
    vault
      ..unwrapGate = waiting
      ..unwrapStarted = started;
    final raw = _settingsBackup(vault, {'theme': glass.name});
    final rejected = expectLater(
      app.importBackupJson(raw),
      throwsA(
        isA<OxBackupPreferencesChanged>().having(
          (error) => error.message,
          '提示',
          contains('本机主题已更新'),
        ),
      ),
    );
    await started.future.timeout(const Duration(seconds: 8));
    expect(app.applyThemePreset(paper), isTrue);
    final before = File(statePath).readAsBytesSync();
    waiting.complete();
    await rejected;
    expect(File(statePath).readAsBytesSync(), before);
    expect(app.themeController.value, paper);
    expect(app.themeController.hasCommittedSkin, isFalse);

    await app.importBackupJson(raw);
    expect(app.themeController.value, glass);
    expect(app.themeController.hasCommittedSkin, isFalse);
    expect(disk.loadSync()['theme'], glass.name);
    expect(disk.loadSync()[parkedKey], app.themeSkinService.savedFingerprint);
  });

  testWidgets('备份中的设置已经改动时刷新预检并重新确认', (tester) async {
    final vault = _BackupRetryVault();
    final waiting = Completer<void>();
    final started = Completer<void>();
    final persistence = OxPersistenceService(filePath: statePath, vaultClient: vault);
    final providers = OxAppProviders(persistence: persistence);
    addTearDown(providers.dispose);
    addTearDown(() { if (!waiting.isCompleted) waiting.complete(); });
    providers.updateFontScale(1.08);
    final raw = _settingsBackup(vault, {'fontScale': 1.08, 'highContrast': true});
    await pumpThemed(tester, providers, BackupPage(providers: providers));
    final input = find.byType(TextField).first;
    await tester.ensureVisible(input);
    await tester.enterText(input, raw);
    await tester.pumpAndSettle();

    Future<void> confirmImport() async {
      final button = find.widgetWithText(OxButton, '按预检方案导入');
      expect(tester.widget<OxButton>(button).onPressed, isNotNull);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始导入'));
      await tester.pump(const Duration(milliseconds: 350));
    }

    vault
      ..unwrapGate = waiting
      ..unwrapStarted = started;
    await confirmImport();
    expect(started.isCompleted, isTrue);
    providers.updateFontScale(1.22);
    final before = File(statePath).readAsStringSync();
    waiting.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('本机字号已更新'), findsOneWidget);
    expect(File(statePath).readAsStringSync(), before);
    expect(tester.widget<TextField>(input).controller?.text, raw);
    expect(providers.providers.any((p) => p.id == 'concurrent-settings-fixture'), isFalse);

    await confirmImport();
    await tester.pumpAndSettle();
    expect(find.textContaining('导入完成：'), findsOneWidget);
    final loaded = persistence.loadSync();
    expect(loaded['fontScale'], 1.08);
    expect(loaded['highContrast'], true);
  });

  for (final (description, preexisting, useDuringImport) in [
    ('回收新建素材并允许原样重试', false, false),
    ('保留已存在的同摘要图片', true, false),
    ('保留导入等待时由新设置采用的图片', false, true),
  ]) {
    test('备份提交失败后$description', () async {
      const png = 'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAIElEQVR4nGN0KW9kwAaYsIoSIXFwQhd2CfuCMmrZgQkAPbQETBr7MykAAAAASUVORK5CYII=';
      final bytes = base64Decode(png);
      final imageDigest = sha256.convert(bytes).toString();
      final attachment = utf8.encode('附录');
      final attachmentDigest = sha256.convert(attachment).toString();
      final vault = _BackupRetryVault();
      final persistence = OxPersistenceService(filePath: statePath, vaultClient: vault);
      final app = OxAppProviders(persistence: persistence);
      addTearDown(app.dispose);
      app.updateFontScale(1.08);
      final wallpaper = File('$statePath.wallpapers/$imageDigest.img');
      final companion = File('$statePath.companions/$imageDigest.img');
      final attachments = Directory('$statePath.chat-attachments');
      if (preexisting) {
        wallpaper.parent.createSync(recursive: true);
        wallpaper.writeAsBytesSync(bytes);
      }
      final raw = jsonEncode({
        'format': 'orionekox.backup', 'version': 1, 'scope': 'all',
        'data': {
          'providers': [
            {
              'id': 'restore-fixture', 'name': '服务商',
              'endpoint': 'https://backup-fixture.example.invalid/v1',
              'models': ['fixture'], 'selectedModel': 'fixture',
              'apiKey': vault.encodeForCurrentDevice('synthetic-import-key'),
            },
          ],
          'wallpaperImage': {'sha256': imageDigest, 'data': png},
          'homeAppsStore': {
            'apps': [
              {'id': 'desk', 'type': 'desktopPet', 'title': '松树',
                'content': 'companion-asset:$imageDigest'},
            ],
          },
          'companionImages': {imageDigest: png},
          'chatSessions': [
            {'id': 'conversation', 'agentId': 'ox', 'title': '附件'},
          ],
          'chatMessages': {
            'conversation': [
              {'id': 'message', 'isUser': true, 'text': '请看附录',
                'attachments': [
                  {'backupFile': attachmentDigest, 'sha256': attachmentDigest, 'bytes': attachment.length},
                ],
              },
            ],
          },
          OxBackupChatAssets.key: {attachmentDigest: base64Encode(attachment)},
        },
      });
      final preview = await app.backupService.preflightDocument(raw);
      expect(preview.ok, isTrue, reason: preview.message);
      final blocked = Completer<void>();
      final started = Completer<void>();
      vault
        ..locked = true
        ..unwrapGate = blocked
        ..unwrapStarted = started;
      final failed = expectLater(app.importBackupJson(raw), throwsA(isA<OxVaultException>()));
      late final List<int> before;
      try {
        await started.future.timeout(const Duration(seconds: 8));
        expect(wallpaper.readAsBytesSync(), bytes);
        expect(companion.readAsBytesSync(), bytes);
        expect(attachments.listSync(), isNotEmpty);
        if (useDuringImport) app.updateCustomWallpaperPath(wallpaper.path);
        before = File(statePath).readAsBytesSync();
      } finally {
        blocked.complete();
      }
      await failed;
      expect(File(statePath).readAsBytesSync(), before);
      expect(companion.existsSync(), isFalse);
      expect(attachments.listSync(), isEmpty);
      expect(wallpaper.existsSync(), preexisting || useDuringImport);
      if (wallpaper.existsSync()) expect(wallpaper.readAsBytesSync(), bytes);

      vault.locked = false;
      await app.importBackupJson(raw);
      expect(persistence.loadSync()['customWallpaperPath'], wallpaper.path);
      expect(app.homeAppsStore.apps.singleWhere((app) => app.id == 'desk').content,
          'image:${companion.path}');
      expect(companion.readAsBytesSync(), bytes);
      expect(attachments.listSync(), isNotEmpty);
    });
  }

  group('Platform vault channel and non-Android status reporting', () {
    const channel = MethodChannel(OxVaultClient.channelName);

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('reports accurate unsupportedPlatform state when channel is absent on desktop', () async {
      final client = OxPlatformVaultClient(
        channel: channel,
        isAndroidOverride: false,
      );
      final availability = await client.checkAvailability();
      expect(availability.isAvailable, isFalse);
      expect(availability.state, OxVaultPlatformState.unsupportedPlatform);
      expect(availability.code, 'UNSUPPORTED_PLATFORM');

      await expectLater(
        client.wrapBatch(const <String, String>{
          'provider:p:apiKey': 'synthetic-key',
        }),
        throwsA(
          isA<OxVaultException>().having(
            (e) => e.code,
            'code',
            'UNSUPPORTED_PLATFORM',
          ),
        ),
      );
    });

    test(
      'reports channelMissing when running on Android without native handler',
      () async {
        final client = OxPlatformVaultClient(
          channel: channel,
          isAndroidOverride: true,
        );
        final availability = await client.checkAvailability();
        expect(availability.isAvailable, isFalse);
        expect(availability.state, OxVaultPlatformState.channelMissing);
        expect(availability.code, 'CHANNEL_MISSING');

        await expectLater(
          client.wrapBatch(const <String, String>{
            'provider:p:apiKey': 'synthetic-key',
          }),
          throwsA(
            isA<OxVaultException>().having(
              (e) => e.code,
              'code',
              'CHANNEL_MISSING',
            ),
          ),
        );
      },
    );

    test('invokes orionekox/vault wrapBatch and unwrapBatch protocol and rejects non-ox1 output', () async {
      var returnMalformed = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            if (call.method == 'isAvailable') {
              return <String, dynamic>{'ok': true};
            }
            if (call.method == 'wrapBatch') {
              final entries =
                  (call.arguments as Map)['entries'] as Map<dynamic, dynamic>;
              if (returnMalformed) {
                return <String, dynamic>{
                  'ok': true,
                  'entries': <String, String>{
                    for (final k in entries.keys)
                      k.toString(): 'plaintext-leak',
                  },
                };
              }
              return <String, dynamic>{
                'ok': true,
                'entries': <String, String>{
                  for (final e in entries.entries)
                    e.key.toString():
                        'ox1:${base64Encode(utf8.encode(e.value.toString()))}',
                },
              };
            }
            if (call.method == 'unwrapBatch') {
              final entries =
                  (call.arguments as Map)['entries'] as Map<dynamic, dynamic>;
              return <String, dynamic>{
                'ok': true,
                'entries': <String, dynamic>{
                  for (final e in entries.entries)
                    e.key.toString(): <String, dynamic>{
                      'status': 'ok',
                      'value': utf8.decode(
                        base64Decode(e.value.toString().substring(4)),
                      ),
                    },
                },
              };
            }
            return null;
          });

      final client = OxPlatformVaultClient(channel: channel);
      final availability = await client.checkAvailability();
      expect(availability.isAvailable, isTrue);

      final wrapped = await client.wrapBatch(const <String, String>{
        'provider:p1:apiKey': 'synthetic-secret-1',
      });
      expect(wrapped['provider:p1:apiKey'], startsWith('ox1:'));

      final unwrapped = await client.unwrapBatch(wrapped);
      expect(unwrapped['provider:p1:apiKey']?.status, OxUnwrapStatus.ok);
      expect(unwrapped['provider:p1:apiKey']?.value, 'synthetic-secret-1');

      returnMalformed = true;
      await expectLater(
        client.wrapBatch(const <String, String>{
          'provider:p1:apiKey': 'synthetic-secret-1',
        }),
        throwsA(
          isA<OxVaultException>().having(
            (e) => e.code,
            'code',
            'INVALID_CIPHERTEXT',
          ),
        ),
      );
    });
  });

  group('Provider, Agent, Harness, and MCP credential encryption and restart recovery', () {
    test('凭据加密期间关闭连接请求会撤销本次保存', () async {
      final vault = SyntheticKeyedVault();
      final persistence = await OxPersistenceService.create(
        overrideFilePath: statePath,
        vaultClient: vault,
      );
      final providers = OxAppProviders(persistence: persistence);
      addTearDown(providers.dispose);
      final entered = Completer<void>(), release = Completer<void>();
      vault.wrapStarted = entered;
      vault.wrapGate = release;
      var current = true;
      final saving = providers.saveMcpServer(
        OxMcpServerConfig(
          id: 'remote-source',
          name: 'Reference',
          command: '',
          transport: OxMcpTransport.streamableHttp,
          endpoint: 'https://mcp.example.test/reference',
          headers: const {'Authorization': 'Bearer synthetic-pending'},
          agentIds: {providers.currentAgentId},
        ),
        approveLaunch: true,
        stillCurrent: () => current,
      );
      try {
        await entered.future.timeout(const Duration(seconds: 2));
        current = false;
      } finally {
        release.complete();
      }
      expect(await saving, isFalse);
      expect(providers.mcpServers, isEmpty);
      expect(persistence.loadSync()['mcpServers'], isNull);
      await persistence.flush(throwOnError: true);
    });

    test('备份恢复只向相同地址保留 MCP 凭据', () async {
      final persistence = await OxPersistenceService.create(
        overrideFilePath: statePath,
        vaultClient: SyntheticKeyedVault(),
      );
      const original = OxMcpServerConfig(
        id: 'remote-mcp',
        name: 'Documents',
        command: '',
        transport: OxMcpTransport.streamableHttp,
        endpoint: 'https://mcp.example.test/documents',
        headers: {'Authorization': 'Bearer synthetic-remote-mcp'},
      );
      await persistence.saveConfirmed({'mcpServers': [original.toJson()]});
      expect(await File(statePath).readAsString(), isNot(contains('synthetic-remote-mcp')));
      final backup = OxBackupService(readState: persistence.loadSync);
      Future<void> restore(OxMcpServerConfig incoming) async {
        final source = OxBackupService(readState: () => {
          'mcpServers': [incoming.toJson()],
        });
        final archive = source.exportJson(OxBackupScope.all);
        await persistence.importMergedState(backup.merge(archive));
      }

      OxMcpServerConfig saved() => OxMcpServerConfig.fromJson(
        (persistence.loadSync()['mcpServers'] as List).single as Map<String, dynamic>,
      );
      final imported = original.copyWith(name: 'Reference', headers: const {});
      await restore(imported);
      expect(saved().headers, original.headers);
      final replacement = imported.copyWith(endpoint: 'https://mcp.example.test/calendar');
      await restore(replacement);
      expect(saved().remoteUri, Uri.parse(replacement.endpoint));
      expect(saved().headers, isEmpty);
    });

    test('encrypts all credential fields on disk with zero plaintext in state or tmp files and recovers on restart', () async {
      final vault = SyntheticKeyedVault();
      final persistence1 = await OxPersistenceService.create(
        overrideFilePath: statePath,
        vaultClient: vault,
      );
      final providers1 = OxAppProviders(persistence: persistence1);

      expect(
        await providers1.saveProvider(
          const OxProviderConfig(
            id: 'openai_compatible',
            name: 'Synthetic Provider',
            endpoint: 'https://api.example.test/v1',
            models: <String>['model-a'],
            selectedModel: 'model-a',
            apiKey: 'synthetic-provider-secret-alpha',
          ),
        ),
        isTrue,
      );

      expect(
        await providers1.saveAgent(
          const OxAgentSummary(
            id: 'ox',
            name: 'Synthetic Agent',
            harness: 'claude',
            harnessEndpoint: 'http://127.0.0.1:8787',
            harnessToken: 'synthetic-harness-token-beta',
            harnessAuthType: 'custom',
            harnessCustomHeaders: '{"X-Auth":"synthetic-header-secret"}',
            harnessKeyPool: 'synthetic-pool-1,synthetic-pool-2',
          ),
        ),
        isTrue,
      );

      expect(
        await providers1.saveMcpServer(
          const OxMcpServerConfig(
            id: 'mcp_1',
            name: 'Synthetic MCP',
            command: 'uvx',
            arguments: <String>['mcp-fetch'],
            headers: <String, String>{
              'Authorization': 'Bearer synthetic-mcp-hdr',
            },
            env: <String, String>{'MCP_API_TOKEN': 'synthetic-mcp-env'},
          ),
        ),
        isTrue,
      );

      providers1.updateFontScale(1.25);
      await providers1.flushPersistence(throwOnError: true);

      final rawDisk = await File(statePath).readAsString();
      expect(rawDisk, isNot(contains('synthetic-provider-secret-alpha')));
      expect(rawDisk, isNot(contains('synthetic-harness-token-beta')));
      expect(rawDisk, isNot(contains('synthetic-header-secret')));
      expect(rawDisk, isNot(contains('synthetic-pool-1')));
      expect(rawDisk, isNot(contains('synthetic-mcp-hdr')));
      expect(rawDisk, isNot(contains('synthetic-mcp-env')));
      expect(rawDisk, contains('ox1:'));

      // 核对目录内无残留 .tmp 临时文件。
      final leftoverTmp = tempDir
          .listSync()
          .where((e) => e.path.endsWith('.tmp'))
          .toList();
      expect(leftoverTmp, isEmpty);

      providers1.dispose();

      // 模拟 Android 进程冷启动恢复。
      final persistence2 = await OxPersistenceService.create(
        overrideFilePath: statePath,
        vaultClient: vault,
      );
      final providers2 = OxAppProviders(persistence: persistence2)
        ..restoreFromDisk();
      addTearDown(providers2.dispose);

      expect(providers2.fontScale, closeTo(1.25, 0.01));
      expect(
        providers2.activeProvider?.apiKey,
        'synthetic-provider-secret-alpha',
      );
      final restoredAgent = providers2.resolveAgent('ox');
      expect(restoredAgent.harnessToken, 'synthetic-harness-token-beta');
      expect(
        restoredAgent.harnessCustomHeaders,
        '{"X-Auth":"synthetic-header-secret"}',
      );
      expect(restoredAgent.harnessKeyPool, 'synthetic-pool-1,synthetic-pool-2');
      final restoredMcp = providers2.mcpServers.single;
      expect(restoredMcp.headers, <String, String>{
        'Authorization': 'Bearer synthetic-mcp-hdr',
      });
      expect(restoredMcp.env, <String, String>{
        'MCP_API_TOKEN': 'synthetic-mcp-env',
      });
    });

    test('migrates legacy plaintext fields on disk and recovers cleanly after interrupted migration', () async {
      final legacyState = <String, dynamic>{
        'theme': 'terminalMono',
        'providers': <dynamic>[
          <String, dynamic>{
            'id': 'openai_compatible',
            'name': 'Legacy Provider',
            'endpoint': 'https://api.example.test/v1',
            'models': <String>['m1'],
            'selectedModel': 'm1',
            'apiKey': 'legacy-plain-provider-key',
          },
        ],
        'agents': <dynamic>[
          <String, dynamic>{
            'id': 'ox',
            'name': 'Legacy Agent',
            'harness': 'claude',
            'harnessEndpoint': 'http://127.0.0.1:8787',
            'harness_token': 'legacy-plain-harness-token',
            'api_key': 'legacy-agent-api-key',
          },
        ],
        'mcpServers': <dynamic>[
          <String, dynamic>{
            'id': 'm1',
            'name': 'Legacy MCP',
            'command': 'node',
            'env': <String, String>{'SECRET_ENV': 'legacy-plain-mcp-env'},
          },
        ],
      };
      await File(statePath).writeAsString(jsonEncode(legacyState));

      final vault = SyntheticKeyedVault()..failWrap = true;

      // 首次启动迁移失败：保持原文件有效明文不丢失，且暴露明确错误。
      final interrupted = await OxPersistenceService.create(
        overrideFilePath: statePath,
        vaultClient: vault,
      );
      expect(interrupted.lastVaultError, isNotNull);
      final diskAfterFailure =
          jsonDecode(await File(statePath).readAsString()) as Map;
      expect(
        (diskAfterFailure['providers'] as List).single['apiKey'],
        'legacy-plain-provider-key',
      );

      // Keystore 恢复正常后重新读取：完成加密迁移并清理旧键名。
      vault.failWrap = false;
      final recovered = await OxPersistenceService.create(
        overrideFilePath: statePath,
        vaultClient: vault,
      );
      final rawMigrated = await File(statePath).readAsString();
      expect(rawMigrated, isNot(contains('legacy-plain-provider-key')));
      expect(rawMigrated, isNot(contains('legacy-plain-harness-token')));
      expect(rawMigrated, isNot(contains('legacy-agent-api-key')));
      expect(rawMigrated, isNot(contains('legacy-plain-mcp-env')));
      expect(rawMigrated, isNot(contains('harness_token')));
      expect(rawMigrated, contains('ox1:'));

      final hydrated = recovered.loadSync();
      expect(
        (hydrated['providers'] as List).single['apiKey'],
        'legacy-plain-provider-key',
      );
      expect(
        (hydrated['agents'] as List).single['harnessToken'],
        'legacy-plain-harness-token',
      );
      expect((hydrated['mcpServers'] as List).single['env'], <String, String>{
        'SECRET_ENV': 'legacy-plain-mcp-env',
      });
      expect(recovered.lastVaultError, isNull);
    });
  });

  group('Concurrent runtime draft saves, explicit deletion, and corrupted ciphertext handling', () {
    test('chat runtime draft save during in-flight saveProvider preserves both new provider and draft', () async {
      final gate = Completer<void>();
      final started = Completer<void>();
      final vault = SyntheticKeyedVault()
        ..wrapGate = gate
        ..wrapStarted = started;

      final persistence = OxPersistenceService(
        filePath: statePath,
        vaultClient: vault,
      );
      final providers = OxAppProviders(persistence: persistence);
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        persistence: persistence,
        seedInitialDemo: false,
      );
      addTearDown(() async {
        if (!gate.isCompleted) gate.complete();
        await providers.flushPersistence();
        runtime.dispose();
        providers.dispose();
      });

      final saveFuture = providers.saveProvider(
        const OxProviderConfig(
          id: 'custom_concurrent',
          name: 'Concurrent Provider',
          endpoint: 'https://api.example.test/v1',
          models: <String>['m1'],
          selectedModel: 'm1',
          apiKey: 'synthetic-concurrent-key',
        ),
      );
      await started.future.timeout(const Duration(seconds: 5));

      // 加密挂起期间，聊天运行时同步落盘新草稿。
      runtime.saveDraft('draft written while keystore busy');
      runtime.flushDraftNow();

      vault.wrapGate = null;
      gate.complete();
      expect(await saveFuture, isTrue);
      await providers.flushPersistence(throwOnError: true);

      final raw = await File(statePath).readAsString();
      expect(raw, isNot(contains('synthetic-concurrent-key')));
      final disk = jsonDecode(raw) as Map<String, dynamic>;
      expect(
        (disk['providers'] as List).map((e) => (e as Map)['id']),
        contains('custom_concurrent'),
      );
      expect(
        (disk['chatDrafts'] as Map).values,
        contains('draft written while keystore busy'),
      );
    });

    test('explicit credential deletion removes ciphertext from disk while failed save preserves prior credential', () async {
      final vault = SyntheticKeyedVault();
      final persistence = await OxPersistenceService.create(
        overrideFilePath: statePath,
        vaultClient: vault,
      );
      final providers = OxAppProviders(persistence: persistence);
      addTearDown(providers.dispose);

      expect(
        await providers.saveProvider(
          const OxProviderConfig(
            id: 'openai_compatible',
            name: 'Primary',
            endpoint: 'https://api.example.test/v1',
            models: <String>['m1'],
            selectedModel: 'm1',
            apiKey: 'synthetic-valid-key-v1',
          ),
        ),
        isTrue,
      );

      // 后续修改时原生加密失败：保留 v1 有效凭据，不覆盖为空或错误值。
      vault.failWrap = true;
      expect(
        await providers.saveProvider(
          const OxProviderConfig(
            id: 'openai_compatible',
            name: 'Primary',
            endpoint: 'https://api.example.test/v1',
            models: <String>['m1'],
            selectedModel: 'm1',
            apiKey: 'synthetic-unencrypted-key-v2',
          ),
        ),
        isFalse,
      );
      expect(providers.lastCredentialError, isNotNull);
      expect(providers.activeProvider?.apiKey, 'synthetic-valid-key-v1');

      final diskAfterFailedUpdate =
          jsonDecode(await File(statePath).readAsString()) as Map;
      final savedProviderDisk = (diskAfterFailedUpdate['providers'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((p) => p['id'] == 'openai_compatible');
      expect(savedProviderDisk['apiKey'], startsWith('ox1:'));

      // 恢复正常后显式清空凭据：密文从磁盘移除。
      vault.failWrap = false;
      expect(
        await providers.deleteProviderCredential('openai_compatible'),
        isTrue,
      );
      expect(providers.activeProvider?.apiKey, isEmpty);
      final diskAfterDelete =
          jsonDecode(await File(statePath).readAsString()) as Map;
      final deletedProviderDisk = (diskAfterDelete['providers'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((p) => p['id'] == 'openai_compatible');
      expect(deletedProviderDisk['apiKey'], isEmpty);
    });

    testWidgets(
      'corrupted ciphertext surfaces visible error, preserves disk record during preference save, and never leaks ox1 prefix',
      (tester) async {
        final corruptedDisk = <String, dynamic>{
          'providers': <dynamic>[
            <String, dynamic>{
              'id': 'openai_compatible',
              'name': 'Corrupted Provider',
              'endpoint': 'https://api.example.test/v1',
              'models': <String>['m1'],
              'selectedModel': 'm1',
              'apiKey': 'ox1:corrupted_not_valid_gcm',
            },
          ],
        };
        File(statePath).writeAsStringSync(jsonEncode(corruptedDisk));

        final vault = SyntheticKeyedVault();
        final persistence = (await tester.runAsync(
          () => OxPersistenceService.create(
            overrideFilePath: statePath,
            vaultClient: vault,
          ),
        ))!;
        final providers = OxAppProviders(persistence: persistence)
          ..restoreFromDisk();
        addTearDown(providers.dispose);

        // 内存态绝不把损坏的 ox1:... 当成明文密钥使用。
        expect(providers.activeProvider?.apiKey, isEmpty);
        expect(
          providers.corruptedCredentialSlots,
          contains('provider:openai_compatible:apiKey'),
        );
        expect(providers.lastCredentialError, isNotNull);

        // 普通偏好修改不抹除磁盘上的原密文记录。
        providers.updateHighContrast(true);
        final diskAfterPref =
            jsonDecode(File(statePath).readAsStringSync()) as Map;
        expect(
          (diskAfterPref['providers'] as List).single['apiKey'],
          'ox1:corrupted_not_valid_gcm',
        );

        // 凭据管理页可见展示错误提示。
        await pumpThemed(
          tester,
          providers,
          CredentialsPage(providers: providers),
        );
        expect(find.textContaining('损坏或与当前设备密钥不匹配'), findsOneWidget);
      },
    );
  });

  group('UI controls await encryption confirmation before confirming save', () {
    testWidgets(
      'ProvidersPage does not confirm save when encryption fails and confirms after success',
      (tester) async {
        final vault = SyntheticKeyedVault()..failWrap = true;
        final persistence = OxPersistenceService(
          filePath: statePath,
          vaultClient: vault,
        );
        final providers = OxAppProviders(persistence: persistence);
        providers.upsertProvider(
          providers.providers.first.copyWith(userAdded: true),
        );
        addTearDown(providers.dispose);

        await pumpThemed(
          tester,
          providers,
          ProvidersPage(providersState: providers),
        );

        final fields = find.byType(TextField);
        await tester.enterText(fields.at(1), 'synthetic-ui-provider-key');
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(find.text('保存'));
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('凭据已加密保存'), findsNothing);
        expect(
          find.textContaining('Synthetic keystore wrap failure'),
          findsOneWidget,
        );
        expect(providers.activeProvider?.apiKey, isEmpty);

        vault.failWrap = false;
        await tester.tap(find.text('保存'));
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('凭据已加密保存'), findsOneWidget);
        expect(
          find.textContaining('Synthetic keystore wrap failure'),
          findsNothing,
        );
        expect(providers.activeProvider?.apiKey, 'synthetic-ui-provider-key');
      },
    );

    testWidgets(
      'HarnessConnectionPage blocks route pop and shows error when token encryption fails',
      (tester) async {
        final vault = SyntheticKeyedVault()..failWrap = true;
        final persistence = OxPersistenceService(
          filePath: statePath,
          vaultClient: vault,
        );
        final providers = OxAppProviders(
          persistence: persistence,
          harnessService: OxHarnessService.fromStatePath(statePath),
        );
        addTearDown(providers.dispose);

        await tester.runAsync(
          () => providers.saveAgent(
            const OxAgentSummary(
              id: 'h_agent',
              name: 'Bridge Agent',
              harness: 'claude',
              harnessEndpoint: 'http://127.0.0.1:8787',
            ),
          ),
        );

        var popped = false;
        await tester.pumpWidget(
          MaterialApp(
            home: OxThemeHost(
              controller: providers.themeController,
              child: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () async {
                    await Navigator.of(ctx).push<bool>(
                      MaterialPageRoute<bool>(
                        builder: (_) => HarnessConnectionPage(
                          providers: providers,
                          agentId: 'h_agent',
                        ),
                      ),
                    );
                    popped = true;
                  },
                  child: const Text('OPEN_HARNESS'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('OPEN_HARNESS'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        // 填写桥接令牌并尝试保存。
        final textFields = find.byType(TextField);
        await tester.enterText(textFields.at(1), 'synthetic-bridge-token');
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(find.text('保存').first);
        await tester.pump(const Duration(milliseconds: 200));

        expect(popped, isFalse);
        expect(find.byType(HarnessConnectionPage), findsOneWidget);
        expect(providers.resolveAgent('h_agent').harnessToken, isEmpty);

        vault.failWrap = false;
        await tester.tap(find.text('保存').first);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(popped, isTrue);
        expect(
          providers.resolveAgent('h_agent').harnessToken,
          'synthetic-bridge-token',
        );
      },
    );

    testWidgets(
      'OnboardingVariantsPage does not mark onboarding completed if credential encryption fails',
      (tester) async {
        final vault = SyntheticKeyedVault()..failWrap = true;
        final persistence = OxPersistenceService(
          filePath: statePath,
          vaultClient: vault,
        );
        final providers = OxAppProviders(persistence: persistence);
        providers.upsertProvider(
          providers.providers.first.copyWith(userAdded: true),
        );
        addTearDown(providers.dispose);

        Future<void> scrollDown() async {
          final scrollable = find.byType(Scrollable);
          if (scrollable.evaluate().isNotEmpty) {
            await tester.drag(scrollable.last, const Offset(0, -800));
            await tester.pump(const Duration(milliseconds: 150));
          }
        }

        await pumpThemed(
          tester,
          providers,
          OnboardingVariantsPage(providers: providers),
        );
        await tester.tap(find.text('浅色纸墨'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        await scrollDown();
        await tester.tap(find.text('我已阅读并理解开源协议与 AI 编码说明'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text('继续'));
        await tester.pump(const Duration(milliseconds: 300));

        await scrollDown();
        await tester.tap(find.text('我了解本地留存机制并自行承担工具调用风险'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text('继续'));
        await tester.pump(const Duration(milliseconds: 300));

        // 默认 API Key 直连模式，进入填写步骤。
        await scrollDown();
        await tester.tap(find.text('继续'));
        await tester.pump(const Duration(milliseconds: 300));

        await scrollDown();
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(1), 'synthetic-onboarding-api-key');
        await tester.pump(const Duration(milliseconds: 100));
        await scrollDown();
        await tester.tap(find.text('继续'));
        await tester.pump(const Duration(milliseconds: 300));

        await scrollDown();
        await tester.tap(find.text('继续'));
        await tester.pump(const Duration(milliseconds: 300));

        await scrollDown();
        await tester.tap(find.text('完成并进入首页'));
        await tester.pump(const Duration(milliseconds: 300));

        // 原生加密失败：不能标记引导完成，且弹出错误对话框。
        expect(providers.onboardingCompleted, isFalse);
        expect(find.text('凭据加密保存失败'), findsOneWidget);
      },
    );
  });

  test('Provider custom authentication headers stay encrypted on disk and in export', () async {
    final vault = SyntheticKeyedVault();
    final persistence = OxPersistenceService(
      filePath: statePath,
      vaultClient: vault,
    );
    final providers = OxAppProviders(persistence: persistence);
    addTearDown(providers.dispose);
    const secret = 'synthetic-provider-auth-header';
    final provider = providers.providers.first.copyWith(
      authType: 'custom',
      customHeaders: const {'X-Auth-Token': secret},
    );

    expect(await providers.saveProvider(provider), isTrue);
    final raw = File(statePath).readAsStringSync();
    expect(raw, isNot(contains(secret)));
    final disk = jsonDecode(raw) as Map;
    expect(
      (disk['providers'] as List).first['customHeaders'],
      startsWith('ox1:'),
    );
    expect(
      providers.backupService.exportJson(OxBackupScope.all),
      isNot(contains(secret)),
    );

    final restarted = OxAppProviders(
      persistence: await OxPersistenceService.create(
        overrideFilePath: statePath,
        vaultClient: vault,
      ),
    )..restoreFromDisk();
    addTearDown(restarted.dispose);
    expect(restarted.providers.first.customHeaders, {'X-Auth-Token': secret});
    expect(
      await restarted.saveProvider(provider.copyWith(customHeaders: const {})),
      isTrue,
    );
    expect(
      (jsonDecode(File(statePath).readAsStringSync())['providers'] as List)
          .first,
      isNot(contains('customHeaders')),
    );
  });

  group('Backup export and import credential compatibility', () {
    test('backup export keeps device-bound ox1 ciphertext without decrypting and preserves local credentials on cross-device import', () async {
      final deviceAVault = SyntheticKeyedVault(deviceKeyId: 'device_a');
      final pathA = '${tempDir.path}${Platform.pathSeparator}device_a.json';
      final persistenceA = await OxPersistenceService.create(
        overrideFilePath: pathA,
        vaultClient: deviceAVault,
      );
      final providersA = OxAppProviders(persistence: persistenceA);
      addTearDown(providersA.dispose);

      await providersA.saveProvider(
        const OxProviderConfig(
          id: 'openai_compatible',
          name: 'Exported OpenAI',
          endpoint: 'https://exported.example.test/v1',
          models: <String>['gpt-4.1'],
          selectedModel: 'gpt-4.1',
          apiKey: 'synthetic-device-a-secret',
        ),
      );
      await providersA.saveProvider(
        const OxProviderConfig(
          id: 'remote_extra',
          name: 'Remote Extra',
          endpoint: 'https://extra.example.test/v1',
          models: <String>['m-extra'],
          selectedModel: 'm-extra',
          apiKey: 'synthetic-device-a-extra',
        ),
      );

      final exportedJson = providersA.backupService.exportJson(
        OxBackupScope.all,
      );
      // 导出快照绝不包含明文凭据，保留设备绑定 ox1 密文。
      expect(exportedJson, isNot(contains('synthetic-device-a-secret')));
      expect(exportedJson, isNot(contains('synthetic-device-a-extra')));
      expect(exportedJson, contains('ox1:'));

      // 同设备恢复：密文正常解封还原。
      final pathASame =
          '${tempDir.path}${Platform.pathSeparator}device_a_restored.json';
      final persistenceASame = await OxPersistenceService.create(
        overrideFilePath: pathASame,
        vaultClient: SyntheticKeyedVault(deviceKeyId: 'device_a'),
      );
      final providersASame = OxAppProviders(persistence: persistenceASame);
      addTearDown(providersASame.dispose);

      final sameRes = await providersASame.importBackupJson(exportedJson);
      expect(sameRes.skippedUnreadableSecrets, 0);
      expect(sameRes.warningMessage, isNull);
      expect(
        providersASame.providers
            .firstWhere((p) => p.id == 'openai_compatible')
            .apiKey,
        'synthetic-device-a-secret',
      );

      // 跨设备导入（device_b）：保留本机已有有效密钥，跳过不可解封的他机密文并给出明确提示。
      final deviceBVault = SyntheticKeyedVault(deviceKeyId: 'device_b');
      final pathB = '${tempDir.path}${Platform.pathSeparator}device_b.json';
      final persistenceB = await OxPersistenceService.create(
        overrideFilePath: pathB,
        vaultClient: deviceBVault,
      );
      final providersB = OxAppProviders(persistence: persistenceB);
      addTearDown(providersB.dispose);

      await providersB.saveProvider(
        const OxProviderConfig(
          id: 'openai_compatible',
          name: 'Local OpenAI',
          endpoint: 'https://local.example.test/v1',
          models: <String>['gpt-4.1'],
          selectedModel: 'gpt-4.1',
          apiKey: 'synthetic-device-b-local-secret',
        ),
      );

      final crossRes = await providersB.importBackupJson(exportedJson);
      expect(crossRes.skippedUnreadableSecrets, 2);
      expect(crossRes.warningMessage, contains('已保留本机凭据'));
      expect(providersB.lastCredentialError, contains('已保留本机凭据'));

      final mergedPrimary = providersB.providers.firstWhere(
        (p) => p.id == 'openai_compatible',
      );
      expect(mergedPrimary.endpoint, 'https://exported.example.test/v1');
      expect(mergedPrimary.apiKey, 'synthetic-device-b-local-secret');

      final mergedExtra = providersB.providers.firstWhere(
        (p) => p.id == 'remote_extra',
      );
      expect(mergedExtra.apiKey, isEmpty);
    });

    test('importing legacy backup with plaintext credentials wraps them via vault before writing disk', () async {
      final vault = SyntheticKeyedVault(deviceKeyId: 'device_legacy_import');
      final persistence = await OxPersistenceService.create(
        overrideFilePath: statePath,
        vaultClient: vault,
      );
      final providers = OxAppProviders(persistence: persistence);
      addTearDown(providers.dispose);

      final legacyBackup = jsonEncode(<String, dynamic>{
        'format': 'orionekox.backup',
        'version': 1,
        'scope': 'all',
        'data': <String, dynamic>{
          'providers': <dynamic>[
            <String, dynamic>{
              'id': 'openai_compatible',
              'name': 'Legacy Backup Provider',
              'endpoint': 'https://legacy.example.test/v1',
              'models': <String>['m1'],
              'selectedModel': 'm1',
              'apiKey': 'synthetic-legacy-backup-plain',
            },
          ],
        },
      });

      final res = await providers.importBackupJson(legacyBackup);
      expect(res.skippedUnreadableSecrets, 0);
      expect(
        providers.providers
            .firstWhere((p) => p.id == 'openai_compatible')
            .apiKey,
        'synthetic-legacy-backup-plain',
      );

      final rawDisk = await File(statePath).readAsString();
      expect(rawDisk, isNot(contains('synthetic-legacy-backup-plain')));
      expect(rawDisk, contains('ox1:'));
    });

    testWidgets(
      'BackupPage displays cross-device unreadable credential warning after import',
      (tester) async {
        final vaultA = SyntheticKeyedVault(deviceKeyId: 'dev_1');
        final vaultB = SyntheticKeyedVault(deviceKeyId: 'dev_2');
        final backupJson = jsonEncode(<String, dynamic>{
          'format': 'orionekox.backup',
          'version': 1,
          'scope': 'all',
          'data': <String, dynamic>{
            'providers': <dynamic>[
              <String, dynamic>{
                'id': 'p_cross',
                'name': 'Cross Provider',
                'endpoint': 'https://cross.example.test/v1',
                'models': <String>['m1'],
                'selectedModel': 'm1',
                'apiKey': vaultA.encodeForCurrentDevice(
                  'synthetic-dev1-secret',
                ),
              },
            ],
          },
        });

        final persistence = (await tester.runAsync(
          () => OxPersistenceService.create(
            overrideFilePath: statePath,
            vaultClient: vaultB,
          ),
        ))!;
        final providers = OxAppProviders(persistence: persistence);
        providers.upsertProvider(
          providers.providers.first.copyWith(userAdded: true),
        );
        addTearDown(providers.dispose);

        await pumpThemed(tester, providers, BackupPage(providers: providers));

        await tester.enterText(find.byType(TextField).first, backupJson);
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.text('按预检方案导入'));
        await tester.pump(const Duration(milliseconds: 200));

        await tester.tap(find.text('开始导入'));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.textContaining('已保留本机凭据'), findsOneWidget);
      },
    );
  });
}

class _StartupVault extends SyntheticKeyedVault {
  final _retry = Completer<void>();
  final retryStarted = Completer<void>();
  var _attempts = 0;
  OxVaultException? wrapError;

  void releaseRetry() {
    if (!_retry.isCompleted) _retry.complete();
  }

  @override
  Future<Map<String, OxUnwrapItem>> unwrapBatch(Map<String, String> entries) async {
    if (++_attempts == 1) {
      throw const OxVaultException('系统钥匙环已锁定，请解锁后重试。', code: 'KEYRING_LOCKED');
    }
    if (!retryStarted.isCompleted) retryStarted.complete();
    await _retry.future;
    return super.unwrapBatch(entries);
  }

  @override
  Future<Map<String, String>> wrapBatch(Map<String, String> entries) async {
    if (wrapError case final error?) throw error;
    return super.wrapBatch(entries);
  }
}

class _BackupRetryVault extends SyntheticKeyedVault {
  static const lockedMessage = '系统钥匙环已锁定，请解锁后重试。';
  bool locked = false;
  Completer<void>? unwrapGate;
  Completer<void>? unwrapStarted;

  @override
  Future<Map<String, OxUnwrapItem>> unwrapBatch(Map<String, String> entries) async {
    unwrapStarted?.complete();
    unwrapStarted = null;
    if (unwrapGate case final gate?) await gate.future;
    if (locked) throw const OxVaultException(lockedMessage, code: 'KEYRING_LOCKED');
    return super.unwrapBatch(entries);
  }
}

String _settingsBackup(_BackupRetryVault vault, Map<String, dynamic> preferences) => jsonEncode({
  'format': 'orionekox.backup', 'version': 1, 'scope': 'all',
  'data': {
    ...preferences,
    'providers': [
      {'id': 'concurrent-settings-fixture', 'name': '备份里的服务商',
        'endpoint': 'https://backup-fixture.example.invalid/v1',
        'models': ['fixture'], 'selectedModel': 'fixture',
        'apiKey': vault.encodeForCurrentDevice('synthetic-settings-import')},
    ],
  },
});
