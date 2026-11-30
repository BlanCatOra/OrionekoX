import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/services/life/ox_life_store.dart';
import 'package:orionekox/core/services/migration/ox_legacy_android_migration.dart';
import 'package:orionekox/core/services/migration/ox_legacy_life.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/life/life_hub_page.dart';
import 'package:orionekox/features/life/ox_v4_apps_desk_page.dart';

import 'synthetic_keyed_vault.dart';

final _day = DateTime(2026, 11, 30, 14, 30);
final _target = DateTime(2026, 12, 6);

Map<String, Object?> _item(
  String id,
  String title, {
  String detail = '',
  DateTime? at,
  bool done = false,
}) => {
  'id': id,
  't': title,
  's': detail,
  'd': done,
  'at': at?.millisecondsSinceEpoch ?? 0,
  'c': 1700000000000,
  'e': 1700000000100,
  'col': 0,
  'p': false,
  'ar': false,
};

Map<String, Object> _slot(String id, String size, {bool hidden = false}) => {
  'id': id,
  'size': size,
  'hidden': hidden,
};

Map<String, Object?> _documents() => {
  'oxcards/todo.json': [_item('a', 'Check the river', at: _day, done: true)],
  'oxcards/notes.json': [
    {..._item('a', 'Filed note'), 'ar': true},
    {
      ..._item('b', 'Field notes', detail: 'Bring the map.'),
      'p': true,
      'tg': '已归档',
    },
  ],
  'oxcards/week.json': [_item('a', 'Plan the survey', at: _day)],
  'oxcards/anniversary.json': [
    {..._item('a', 'Winter visit', at: _target), 'rp': 'yearly'},
  ],
  'oxcards/diary.json': [_item('a', 'Notes from Monday', detail: 'Rain.')],
  'oxcards/record.json': [_item('a', 'Specimen #3')],
  'oxcards/letter.json': [
    {..._item('a', 'Letter to the group'), 'st': 'queued'},
  ],
};

Map<String, Object?> _prefs() => {
  'layout': jsonEncode([
    _slot('week', '2x1'),
    _slot('terminal', '1x2', hidden: true),
    _slot('todo@2c53a42c-204', '1x2'),
    _slot('notes', '2x2'),
    _slot('anniversary', '1x1'),
    _slot('together', '1x1'),
    _slot('files', '1x1'),
    _slot('terminal', '1x1'),
    _slot('calendar', '2x1'),
  ]),
  'start_date': '2026-10-21',
};

OxLifeStore _life(Map<String, dynamic> result) =>
    OxLifeStore()
      ..restore(Map<String, dynamic>.from(result['lifeStore'] as Map));

OxHomeAppsStore _home(Map<String, dynamic> result) =>
    OxHomeAppsStore()
      ..restore(Map<String, dynamic>.from(result['homeAppsStore'] as Map));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('转换旧版实存布局与生活列表，保留实际日期和状态', () {
    final first = oxPlanLegacyLife(
      current: const {},
      preferences: _prefs(),
      documents: {
        ..._documents(),
        'oxcards/calendar.json': [_item('a', 'fake')],
      },
    );
    final lives = _life(first.state);
    final layout = _home(first.state);
    expect(lives.entries, hasLength(8));
    expect(lives.entries.map((row) => row.id).toSet(), hasLength(8));
    final todo = lives.ofModule(OxLifeModule.todos).single;
    expect(
      (todo.done, todo.eventDate, todo.createdAtMs, todo.editedAtMs),
      (true, _day, 1700000000000, 1700000000100),
    );
    expect(todo.timestampLabel, '2026-11-30 14:30');
    expect(lives.ofModule(OxLifeModule.thisWeek).single.eventDate, _day);
    expect(lives.ofModule(OxLifeModule.letters).single.metaTag, '待寄');
    expect(lives.ofModule(OxLifeModule.anniversary).single.metaTag, '每年重复');
    expect(lives.ofModule(OxLifeModule.notes).first.metaTag, '已归档');
    expect(layout.apps.map((row) => row.type), [
      OxHomeAppType.calendar,
      OxHomeAppType.todo,
      OxHomeAppType.note,
      OxHomeAppType.countdown,
      OxHomeAppType.countdown,
    ]);
    expect(layout.apps.map((row) => row.span), [2, 1, 2, 1, 1]);
    expect(layout.apps[2].content, 'Field notes\nBring the map.');
    expect(layout.apps[3].mood, '2026-12-06|anniversary');
    expect(layout.apps[4].mood, '2026-10-21|anniversary');
    expect(first.completedFiles, oxLegacyLifeFiles);
    expect(first.layoutCompleted, true);
    expect(
      oxPlanLegacyLife(
        current: first.state,
        preferences: _prefs(),
        documents: _documents(),
      ).state,
      first.state,
    );
    final layoutOnly = oxPlanLegacyLife(
      current: const {},
      preferences: _prefs(),
    );
    expect(layoutOnly.state.containsKey('lifeStore'), false);
    expect(_home(layoutOnly.state).apps[3].mood, isEmpty);
    expect(_home(layoutOnly.state).apps[2].content, isEmpty);
  });

  test('同包升级独立重试损坏文件与桌面读取，保留本机修改和删除', () async {
    final dir = Directory.systemTemp.createTempSync('ox-life-upgrade-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final files = Directory('${dir.path}/files')..createSync();
    File write(String name, Object? value) => File('${files.path}/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(value is String ? value : jsonEncode(value));
    final docs = _documents();
    for (final path in [
      'oxcards/todo.json',
      'oxcards/notes.json',
      'oxcards/anniversary.json',
    ]) {
      write(path, docs[path]);
    }
    final broken = write('oxcards/week.json', '[broken');
    final persistence = OxPersistenceService(
      filePath: '${dir.path}/state.json',
      vaultClient: SyntheticKeyedVault(),
    );
    var homeReadable = false;
    final migrate = OxLegacyAndroidMigration(
      persistence,
      readPreferences: () async => const {},
      readDisplayPreferences: () async => const {},
      readGroupPreferences: () async => const {},
      readHomePreferences: () async {
        if (!homeReadable) throw PlatformException(code: 'UNAVAILABLE');
        return _prefs();
      },
    );
    const native = OxHomeApp(
      id: 'native',
      type: OxHomeAppType.note,
      title: 'Local note',
      span: 1,
      content: 'Keep the new text.',
    );
    await persistence.saveConfirmed({
      OxPersistenceService.legacyAndroidImportKey: {
        'version': 1,
        'completed': true,
        'groupsCompleted': true,
        'workspacesCompleted': true,
        'displayPreferencesCompleted': true,
      },
      'homeAppsStore': {
        'apps': [native.toJson()],
        'petEvents': [],
      },
    });
    await migrate.run(files);
    final partial = persistence.loadSync();
    expect(_home(partial).apps.map((row) => row.id), ['native']);
    final lives = _life(partial);
    expect(lives.ofModule(OxLifeModule.thisWeek), isEmpty);
    lives.remove(lives.ofModule(OxLifeModule.todos).single.id);
    final note = lives.ofModule(OxLifeModule.notes).last;
    lives.upsert(note.copyWith(title: 'Edited here'));
    await persistence.saveConfirmed({...partial, 'lifeStore': lives.toJson()});
    expect(broken.readAsStringSync(), '[broken');

    homeReadable = true;
    write('oxcards/week.json', docs['oxcards/week.json']);
    await migrate.run(files);
    final upgraded = persistence.loadSync();
    final mergedLife = _life(upgraded);
    final mergedHome = _home(upgraded);
    expect(mergedLife.ofModule(OxLifeModule.todos), isEmpty);
    expect(mergedLife.ofModule(OxLifeModule.notes).last.title, 'Edited here');
    expect(mergedLife.ofModule(OxLifeModule.thisWeek).single.eventDate, _day);
    expect(mergedHome.apps.first.toJson(), native.toJson());
    expect(mergedHome.apps[3].content, 'Field notes\nBring the map.');
    expect(mergedHome.apps[4].mood, '2026-12-06|anniversary');
    expect(
      upgraded[OxPersistenceService.legacyAndroidImportKey]['lifeCompleted'],
      true,
    );
    mergedHome.remove(mergedHome.apps[1].id);
    final editedState = {...upgraded, 'homeAppsStore': mergedHome.toJson()};
    await persistence.saveConfirmed(editedState);
    await migrate.run(files);
    expect(persistence.loadSync(), editedState);
  });

  testWidgets('桌面日历显示迁入计划，生活中心编辑和删除写回共享状态', (tester) async {
    final root = Directory.systemTemp.createTempSync('ox-life-surface-');
    addTearDown(() => root.deleteSync(recursive: true));
    final persistence = OxPersistenceService(
      filePath: '${root.path}/state.json',
      vaultClient: SyntheticKeyedVault(),
    );
    final converted = oxPlanLegacyLife(
      current: const {},
      documents: _documents(),
      preferences: {
        'layout': [_slot('week', '2x1')],
      },
    );
    persistence.saveSync(converted.state);
    final providers = OxAppProviders(persistence: persistence)
      ..restoreFromDisk();
    addTearDown(providers.dispose);
    tester.view.physicalSize = const Size(440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> open(Widget page) async {
      await tester.pumpWidget(
        MaterialApp(
        home: Scaffold(
          body: OxThemeHost(controller: providers.themeController, child: page),
        ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open(OxV4AppsDeskPage(providers: providers, initialDate: _day));
    expect(find.text('2 项安排'), findsOneWidget);
    await tester.tap(find.text('2 项安排'));
    await tester.pumpAndSettle();
    expect(find.text('11月30日的安排'), findsOneWidget);
    expect(find.text('Plan the survey'), findsOneWidget);
    expect(find.text('Check the river'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await open(LifeHubPage(providers: providers));
    await tester.tap(find.text('Check the river'));
    await tester.pumpAndSettle();
    final title = find.widgetWithText(TextField, 'Check the river');
    await tester.enterText(title, 'Verified river');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final saved = _life(persistence.loadSync())
        .ofModule(OxLifeModule.todos)
        .single;
    expect(saved.title, 'Verified river');
    expect(saved.eventDate, _day);
    expect(saved.done, isTrue);
    await tester.tap(find.text('Verified river'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除').hitTestable());
    await tester.pumpAndSettle();
    expect(_life(persistence.loadSync()).ofModule(OxLifeModule.todos), isEmpty);
  });
}
