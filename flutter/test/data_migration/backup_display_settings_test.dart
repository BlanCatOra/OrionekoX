import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/backup/backup_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('仅设置备份在另一资料目录恢复语言和各项通知偏好', () async {
    final root = Directory.systemTemp.createTempSync('ox-display-backup-');
    addTearDown(() => root.deleteSync(recursive: true));
    OxAppProviders open(String profile) {
      final app = OxAppProviders(
        persistence: OxPersistenceService(
          filePath: '${root.path}/$profile/state.json',
        ),
      );
      app.restoreFromDisk();
      addTearDown(app.dispose);
      return app;
    }

    final source = open('source')
      ..updateAppLanguage('en')
      ..updateNotificationPrefs(
        enabled: false,
        taskComplete: false,
        toolApproval: true,
        quietHours: true,
      );
    final document = await source.backupService.exportDocument(
      OxBackupScope.settingsOnly,
    );
    final fields = jsonDecode(document.json)['data'] as Map;
    expect(fields['appLanguage'], 'en');
    for (final excluded in [
      'chatSessions',
      'providers',
      'permExecCmd',
      'apiKey',
      'agents',
    ]) {
      expect(fields.containsKey(excluded), isFalse, reason: excluded);
    }
    final target = open('target')..updateNotificationPrefs(toolApproval: false);
    expect(
      (await target.backupService.preflightDocument(document.json)).ok,
      isTrue,
    );
    await target.importBackupJson(document.json);
    final restored = open('target');
    expect(
      [
        restored.appLanguage,
        restored.notificationsEnabled,
        restored.notifyTaskComplete,
        restored.notifyToolApproval,
        restored.notifyQuietHours,
      ],
      ['en', false, false, true, true],
    );
    final legacy = jsonEncode({
      'format': 'orionekox.backup',
      'scope': 'settingsOnly',
      'data': {'fontScale': 1.2},
    });
    await restored.importBackupJson(legacy);
    expect(restored.appLanguage, 'en');
    expect(restored.notifyQuietHours, isTrue);
  });

  testWidgets('切换到仅设置后，在导出前列出该范围', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = OxAppProviders();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: BackupPage(providers: app),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final summary = find.text('外观、动效、启动页、语言与通知偏好');
    expect(summary, findsNothing);
    await tester.tap(find.text('仅设置'));
    await tester.pumpAndSettle();
    expect(summary, findsOneWidget);
    expect(
      tester.getTopLeft(summary).dy,
      lessThan(tester.getTopLeft(find.text('导出为 .oxbak')).dy),
    );
    expect(tester.takeException(), isNull);
  });
}
