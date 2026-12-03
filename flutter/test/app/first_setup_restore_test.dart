import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/onboarding/first_setup_page.dart';
import 'package:orionekox/main.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _frame = ValueKey('first-setup-frame');
const _restoreLabel = '从备份恢复';
const _filePicker = MethodChannel('orionekox/file_picker');
const _fileName = '河岸观测.md';
const _workspaceContent = '# 河岸观测\r\n记录当日河面水位。\n';

Finder _action(String label) => find.widgetWithText(OxButton, label);

Future<OxAppProviders> _launch(
  WidgetTester tester, {
  required Size size,
  required double textScale,
  SyntheticKeyedVault? vault,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final root = Directory.systemTemp.createTempSync('ox-first-restore-');
  addTearDown(() => root.deleteSync(recursive: true));
  final persistence = OxPersistenceService(filePath: '${root.path}/state.json', vaultClient: vault);
  final providers = OxAppProviders(persistence: persistence);
  addTearDown(providers.dispose);
  await tester.runAsync(() async {
    final decoded = Completer<void>();
    final stream = const AssetImage('assets/orionekox.png')
        .resolve(const ImageConfiguration(devicePixelRatio: 1));
    final listener = ImageStreamListener((info, _) {
      info.dispose();
      if (!decoded.isCompleted) decoded.complete();
    }, onError: decoded.completeError);
    stream.addListener(listener);
    try {
      await decoded.future.timeout(const Duration(seconds: 5));
    } finally {
      stream.removeListener(listener);
    }
  });
  await tester.pumpWidget(
    RepaintBoundary(
      key: _frame,
      child: OxApp(persistence: persistence, providers: providers),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(FirstSetupPage), findsOneWidget);
  expect(find.byType(OxShell), findsNothing);
  expect(providers.firstSetupPending, isTrue);
  expect(providers.firstSetupProgress, isNull);
  final brand = find.descendant(of: find.byType(OxBrandIcon), matching: find.byType(RawImage));
  expect(tester.widget<RawImage>(brand).image, isNotNull);
  return providers;
}

Future<void> _press(WidgetTester tester, Finder target, {bool startsIo = false}) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  if (startsIo) {
    await tester.runAsync(() => tester.tap(target.hitTestable()));
  } else {
    await tester.tap(target.hitTestable());
  }
  await tester.pumpAndSettle();
}

Future<void> _awaitVisible(WidgetTester tester, Finder target) async {
  for (var attempt = 0; attempt < 80 && target.evaluate().isEmpty; attempt++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pumpAndSettle();
  }
  expect(target, findsOneWidget);
}

void _picker(FutureOr<List<String>?> Function() answer) {
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_filePicker, (call) async {
    expect(call.method, 'pickFiles');
    expect(call.arguments['extensions'], ['oxbak', 'json']);
    expect(call.arguments['allowMultiple'], isFalse);
    return answer();
  });
  addTearDown(() => messenger.setMockMethodCallHandler(_filePicker, null));
}

List<int>? _diskBytes(OxAppProviders providers) {
  final file = File(providers.persistence!.filePath);
  return file.existsSync() ? file.readAsBytesSync() : null;
}

void _expectWelcomeUnchanged(WidgetTester tester, OxAppProviders providers, List<int>? before) {
  expect(find.byType(FirstSetupPage), findsOneWidget);
  expect(find.byType(OxShell), findsNothing);
  expect(providers.firstSetupPending, isTrue);
  expect(providers.onboardingCompleted, isFalse);
  expect(providers.firstSetupProgress, isNull);
  expect(providers.workspaceStore.files, isEmpty);
  expect(_diskBytes(providers), before);
  expect(tester.widget<OxButton>(_action(_restoreLabel)).onPressed, isNotNull);
}

Future<File> _exportBackup(Directory root) async {
  final vault = SyntheticKeyedVault(deviceKeyId: 'origin');
  final source = OxAppProviders(
    persistence: OxPersistenceService(
      filePath: '${root.path}/source/state.json',
      vaultClient: vault,
    ),
  );
  try {
    source.beginFirstSetup();
    expect(
      await source.saveProvider(
        const OxProviderConfig(
          id: 'river-model',
          name: '河岸模型服务',
          endpoint: 'https://example.invalid/v1',
          models: ['fixture'],
          selectedModel: 'fixture',
          apiKey: 'synthetic-unavailable-provider-key',
          userAdded: true,
        ),
      ),
      isTrue,
    );
    expect(
      await source.saveProvider(
        const OxProviderConfig(
          id: 'local-model',
          name: '本地样例',
          endpoint: 'http://127.0.0.1:8765/v1',
          models: ['fixture'],
          selectedModel: 'fixture',
          authType: 'none',
          userAdded: true,
        ),
      ),
      isTrue,
    );
    expect(
      await source.saveCustomVaultEntry(
        const OxCustomVaultEntry(
          id: 'reading-key',
          name: '观测资料凭据',
          scope: '本地资料',
          secret: 'synthetic-unavailable-vault-value',
          updatedAt: '刚刚',
        ),
      ),
      isTrue,
    );
    final file = await source.saveWorkspaceFile(
      const OxWorkspaceFile(path: _fileName, content: _workspaceContent, utf8Bom: true),
      newCopy: true,
    );
    final archive = await source.backupService.exportDocument(
      OxBackupScope.all,
      workspaceFiles: [file],
    );
    expect(archive.json, isNot(contains('synthetic-unavailable-provider-key')));
    expect(archive.json, isNot(contains('synthetic-unavailable-vault-value')));
    final fixture = File('${root.path}/river.oxbak');
    await fixture.writeAsString(archive.json, flush: true);
    return fixture;
  } finally {
    source.dispose();
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, asset) in const [
      ('Noto Serif SC', 'assets/fonts/NotoSerifSC-Variable.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final changed = Completer<void>();
      void fontChanged() {
        if (!changed.isCompleted) changed.complete();
      }

      binding.systemFonts.addListener(fontChanged);
      try {
        final loader = FontLoader(family)..addFont(rootBundle.load(asset));
        await loader.load();
        await changed.future.timeout(const Duration(seconds: 10));
      } finally {
        binding.systemFonts.removeListener(fontChanged);
      }
    }
  });

  for (final (label, platform, size, textScale) in const [
    ('手机窄屏大字', TargetPlatform.android, Size(320, 480), 1.8),
    ('桌面短窗', TargetPlatform.linux, Size(640, 480), 1.0),
  ]) {
    testWidgets('全新欢迎页显示从备份恢复入口（$label）', (tester) async {
      await _launch(tester, size: size, textScale: textScale);
      final allActions = find.descendant(
        of: find.byType(FirstSetupPage),
        matching: find.byType(OxButton),
      );
      expect(
        tester
            .widgetList<OxButton>(allActions)
            .where((action) => action.tone == OxButtonTone.primary)
            .map((action) => action.label),
        ['现在配置'],
      );
      final restore = _action(_restoreLabel);
      expect(restore.hitTestable(), findsOneWidget);
      for (final label in ['现在配置', _restoreLabel, '稍后']) {
        final action = _action(label);
        expect(action.hitTestable(), findsOneWidget);
        final bounds = tester.getRect(action);
        expect(bounds.height, greaterThanOrEqualTo(44));
        expect(bounds.top, greaterThanOrEqualTo(0));
        expect(bounds.bottom, lessThanOrEqualTo(size.height));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('文件取消、读取失败和预检失败都可回到原欢迎页', (tester) async {
    final providers = await _launch(tester, size: const Size(320, 480), textScale: 1.8);
    final root = File(providers.persistence!.filePath).parent;
    final before = _diskBytes(providers);
    List<String>? selection;
    var requests = 0;
    _picker(() {
      requests++;
      return selection;
    });
    await _press(tester, _action(_restoreLabel), startsIo: true);
    expect(requests, 1);
    expect(tester.widget<OxButton>(_action(_restoreLabel)).onPressed, isNotNull);
    _expectWelcomeUnchanged(tester, providers, before);

    selection = ['${root.path}/unavailable.oxbak'];
    await _press(tester, _action(_restoreLabel), startsIo: true);
    final readError = find.text('无法读取备份文件，请检查文件和读取权限。');
    await _awaitVisible(tester, readError);
    expect(readError.hitTestable(), findsOneWidget);
    _expectWelcomeUnchanged(tester, providers, before);

    final invalid = File('${root.path}/invalid.oxbak')..writeAsStringSync('invalid fixture');
    selection = [invalid.path];
    await _press(tester, _action(_restoreLabel), startsIo: true);
    await _awaitVisible(tester, find.text('备份不是合法 JSON'));
    expect(find.byType(BackupPage), findsOneWidget);
    expect(tester.widget<OxButton>(_action('按预检方案导入')).onPressed, isNull);
    expect(_diskBytes(providers), before);
    await _press(tester, find.byType(OxTopBarBackAction));
    _expectWelcomeUnchanged(tester, providers, before);
    expect(requests, 3);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('首次恢复经预检和确认保存资料，说明缺失凭据并进入应用', (tester) async {
    const terminalEvents = MethodChannel('orionekox/terminal_events');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(terminalEvents, (call) async {
      expect(call.method, anyOf('listen', 'cancel'));
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(terminalEvents, null));
    final targetVault = SyntheticKeyedVault(deviceKeyId: 'destination');
    final providers = await _launch(
      tester,
      size: const Size(640, 480),
      textScale: 1,
      vault: targetVault,
    );
    final storage = providers.persistence!;
    final stateFile = File(storage.filePath);
    final before = _diskBytes(providers);
    final archive = (await tester.runAsync(() => _exportBackup(stateFile.parent)))!;
    _picker(() => [archive.path]);
    final preview = find.textContaining('工作区将新增 1 份文件');

    Future<void> review() async {
      await _press(tester, _action(_restoreLabel), startsIo: true);
      await _awaitVisible(tester, preview);
      expect(find.text('导出为 .oxbak'), findsNothing);
      expect(find.text('导入其他格式'), findsNothing);
      expect(find.text('粘贴快照'), findsNothing);
      expect(_diskBytes(providers), before);
      await _press(tester, _action('按预检方案导入'));
      await _awaitVisible(tester, find.text('确认执行导入'));
    }

    await review();
    await _press(tester, _action('取消'));
    expect(preview, findsOneWidget);
    expect(_diskBytes(providers), before);
    await _press(tester, find.byType(OxTopBarBackAction));
    _expectWelcomeUnchanged(tester, providers, before);

    await review();
    await _press(tester, _action('开始导入'), startsIo: true);
    await _awaitVisible(tester, find.text('备份已恢复'));
    expect(find.text('在设置中补齐凭据'), findsOneWidget);
    expect(find.text('模型服务「河岸模型服务」的 API Key'), findsOneWidget);
    expect(find.text('保险箱「观测资料凭据」'), findsOneWidget);
    expect(find.textContaining('本地样例'), findsNothing);
    expect(providers.firstSetupPending, isFalse);
    expect(providers.onboardingCompleted, isTrue);
    expect(providers.workspaceStore.files, hasLength(1));
    expect(providers.workspaceStore.byPath(_fileName)?.content, _workspaceContent);
    expect(providers.workspaceStore.byPath(_fileName)?.utf8Bom, isTrue);
    final disk = jsonDecode(stateFile.readAsStringSync()) as Map;
    expect(disk['onboardingCompleted'], isTrue);
    expect(disk['firstSetupPending'], isFalse);
    expect(disk.containsKey('firstSetupProgress'), isFalse);
    expect(stateFile.readAsStringSync(), isNot(contains('synthetic-unavailable')));
    await _press(tester, _action('进入应用'));
    expect(find.byType(FirstSetupPage), findsNothing);
    expect(find.byType(BackupPage), findsNothing);
    expect(find.byType(OxShell), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    final reopened = OxPersistenceService(filePath: stateFile.path, vaultClient: targetVault);
    final cold = OxAppProviders(persistence: reopened);
    addTearDown(cold.dispose);
    await tester.pumpWidget(OxApp(persistence: reopened, providers: cold));
    await tester.pumpAndSettle();
    expect(find.byType(OxShell), findsOneWidget);
    expect(find.byType(FirstSetupPage), findsNothing);
    expect(cold.onboardingCompleted, isTrue);
    expect(cold.workspaceStore.byPath(_fileName)?.content, _workspaceContent);
    expect(cold.workspaceStore.byPath(_fileName)?.utf8Bom, isTrue);
    expect(cold.providers.singleWhere((entry) => entry.id == 'river-model').apiKey, isEmpty);
    expect(
      cold.customVaultEntries.singleWhere((entry) => entry.id == 'reading-key').secret,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
