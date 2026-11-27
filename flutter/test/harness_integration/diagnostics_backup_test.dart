import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/diagnostics/diagnostics_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('diagbackup_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
  });

  tearDown(() async {
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(builder: (context) => page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('诊断页版本', () {
    testWidgets('真实诊断分支显示真实版本且无假版本号', (tester) async {
      await tester.runAsync(() async {
        await pump(tester, DiagnosticsPage(providers: providers));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump(const Duration(milliseconds: 100));
      await tester.scrollUntilVisible(
        find.textContaining(oxAppVersion),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining(oxAppVersion), findsWidgets);
      expect(find.textContaining('v0.9.4'), findsNothing);
    });
  });

  group('备份页历史', () {
    testWidgets('有 providers 时不列假备份文件', (tester) async {
      await pump(tester, BackupPage(providers: providers));
      expect(find.textContaining('没有历史备份记录'), findsOneWidget);
      // 假文件名与假大小不能出现。
      expect(find.textContaining('orionekox_20261113.oxbak'), findsNothing);
      expect(find.textContaining('4.2 MB'), findsNothing);
    });

    testWidgets('导入按钮随输入的预检结果启用，清空后恢复初态', (tester) async {
      await pump(tester, BackupPage(providers: providers));
      final action = find.widgetWithText(OxButton, '按预检方案导入');
      bool enabled() => tester.widget<OxButton>(action).onPressed != null;
      expect(enabled(), isFalse);
      final field = find.byType(TextField).first;
      await tester.enterText(field, '{');
      await tester.pump();
      expect(enabled(), isFalse);
      final raw = (await providers.backupService.exportDocument(
        OxBackupScope.settingsOnly, agentId: '',
      )).json;
      await tester.enterText(field, raw);
      await tester.pump();
      expect(enabled(), isTrue);
      await tester.enterText(field, '');
      await tester.pump();
      expect(enabled(), isFalse);
      expect(find.text('选择文件或粘贴备份内容后自动核对。'), findsOneWidget);
    });

    testWidgets('无 providers 时演示条目标注演示数据', (tester) async {
      await pump(tester, const BackupPage());
      expect(find.textContaining('orionekox_20261113.oxbak'), findsOneWidget);
      expect(find.textContaining('演示数据'), findsWidgets);
    });
  });
}
