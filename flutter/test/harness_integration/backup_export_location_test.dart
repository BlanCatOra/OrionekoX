import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/backup/ox_backup_history.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  testWidgets('两个同名备份可从最近导出辨认目录并查看完整位置', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-export-location-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final statePath = '${dir.path}/state.json';
    final persistence = OxPersistenceService(filePath: statePath);
    persistence.saveSync({'onboardingCompleted': true});
    final providers = OxAppProviders(persistence: persistence)
      ..restoreFromDisk();
    addTearDown(providers.dispose);
    const name = '散步.oxbak';
    final targets = [
      for (final place in ['山间', '海边']) File('${dir.path}/$place/归档/$name'),
    ];
    for (final file in targets) {
      file.parent.createSync(recursive: true);
    }
    var selected = 0;
    const channel = MethodChannel('orionekox/file_picker');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      switch (call.method) {
        case 'saveFile':
          return selected < targets.length ? targets[selected++].path : null;
        case 'commitPreparedFile':
          File(call.arguments['stagedPath'] as String)
              .renameSync(call.arguments['path'] as String);
          return null;
        default:
          throw MissingPluginException(call.method);
      }
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: providers.themeController,
            child: BackupPage(providers: providers),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> press(String label) async {
      final action = tester.widget<OxButton>(
        find.widgetWithText(OxButton, label),
      );
      await tester.runAsync(() async => await (action.onPressed! as dynamic)());
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    }

    await open();
    await press('导出为 .oxbak');
    for (var i = 0; i < 3; i++) {
      await press('保存 .oxbak 文件');
    }
    expect(targets.first.readAsBytesSync(), targets.last.readAsBytesSync());
    expect(OxBackupHistory(statePath).recent(), hasLength(2));
    await tester.pumpWidget(const SizedBox.shrink());
    await open();
    for (final (i, place) in ['山间', '海边'].indexed) {
      final row = find.byWidgetPredicate(
        (w) =>
            w is OxListTile &&
            w.title == name &&
            (w.subtitle ?? '').contains('$place/归档'),
      );
      expect(row, findsOneWidget);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('保存位置'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is SelectableText && w.data == targets[i].path,
        ),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  test('旧版导出记录可读，下一次写入保留原记录', () {
    final dir = Directory.systemTemp.createTempSync('ox-export-schema-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final state = '${dir.path}/state.json';
    final dbPath = '$state.backups.sqlite3';
    final db = sqlite3.open(dbPath);
    db.execute(
      'CREATE TABLE exports (id INTEGER PRIMARY KEY, name TEXT, scope TEXT, bytes INTEGER, saved_at INTEGER)',
    );
    db.execute('INSERT INTO exports VALUES (1, ?, ?, 18, 0)', [
      '旧.oxbak',
      '设置',
    ]);
    db.close();
    final bytes = File(dbPath).readAsBytesSync();
    final history = OxBackupHistory(state);
    expect(history.recent().single.name, '旧.oxbak');
    expect(File(dbPath).readAsBytesSync(), bytes);
    history.record(name: '新.oxbak', scope: '全部数据', bytes: 240);
    expect(history.recent().map((r) => r.name), ['新.oxbak', '旧.oxbak']);
  });
}
