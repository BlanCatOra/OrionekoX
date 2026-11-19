import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/data_security/permissions_page.dart';

void main() {
  late Directory dir;
  late String statePath;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('perm_');
    statePath = '${dir.path}/state.json';
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: statePath),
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
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('权限默认值', () {
    test('默认：不写文件、允许网络、不执行命令', () {
      expect(providers.permFsWrite, isFalse);
      expect(providers.permNetAccess, isTrue);
      expect(providers.permExecCmd, isFalse);
    });
  });

  group('权限持久化', () {
    test('三项写入后可回读', () async {
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      first.updatePermFsWrite(true);
      first.updatePermNetAccess(false);
      first.updatePermExecCmd(true);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();
      expect(second.permFsWrite, isTrue);
      expect(second.permNetAccess, isFalse);
      expect(second.permExecCmd, isTrue);
    });

    test('非法值回退默认', () async {
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      first.updatePermFsWrite(true);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      first.dispose();

      final f = File(statePath);
      final raw = await f.readAsString();
      await f.writeAsString(
        raw.replaceAll('"permFsWrite":true', '"permFsWrite":"是"'),
      );

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();
      expect(second.permFsWrite, isFalse, reason: '非 bool 不采纳');
    });
  });

  group('权限页', () {
    testWidgets('显示真实开关状态', (tester) async {
      providers.updatePermFsWrite(true);
      providers.updatePermExecCmd(true);
      await pump(tester, PermissionsPage(providers: providers));
      final switches =
          tester.widgetList<OxSwitch>(find.byType(OxSwitch)).toList();
      expect(switches.length, 3);
      expect(switches[0].value, isTrue, reason: '写文件已开');
      expect(switches[1].value, isTrue, reason: '网络默认开');
      expect(switches[2].value, isTrue, reason: '执行命令已开');
    });

    testWidgets('切换开关写回真实状态', (tester) async {
      await pump(tester, PermissionsPage(providers: providers));
      expect(providers.permFsWrite, isFalse);
      await tester.tap(find.byType(OxSwitch).first);
      await tester.pump(const Duration(milliseconds: 200));
      expect(providers.permFsWrite, isTrue);
    });

    testWidgets('未传 providers 时保留本地演示行为', (tester) async {
      await pump(tester, const PermissionsPage());
      await tester.tap(find.byType(OxSwitch).first);
      await tester.pump(const Duration(milliseconds: 200));
      final switches =
          tester.widgetList<OxSwitch>(find.byType(OxSwitch)).toList();
      expect(switches[0].value, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
