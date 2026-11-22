import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_data_usage.dart';
import 'package:orionekox/features/data_security/data_overview_page.dart';

void main() {
  late Directory dir;
  late String statePath;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dataover_');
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
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('字节格式化', () {
    test('分级显示', () {
      expect(formatBytes(512), '512 B');
      expect(formatBytes(2048), '2.0 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
    });

    test('未知返回未知', () {
      expect(formatBytes(-1), '未知');
    });
  });

  group('状态文件读取', () {
    test('文件存在时返回真实大小', () async {
      final f = File(statePath);
      await f.writeAsString('x' * 1000);
      expect(await readStateFileBytes(statePath), 1000);
    });

    test('文件不存在返回 -1', () async {
      expect(await readStateFileBytes('${dir.path}/nope.json'), -1);
    });

    test('空路径返回 -1', () async {
      expect(await readStateFileBytes(''), -1);
    });
  });

  group('数据概览页', () {
    testWidgets('无数据时显示空态而非假数字', (tester) async {
      await pump(
        tester,
        DataOverviewPage(providers: providers, readBytes: (_) async => -1),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('还没有可统计的本地数据'), findsOneWidget);
      // 旧的假数字绝不能出现。
      expect(find.textContaining('18.4 MB'), findsNothing);
      expect(find.textContaining('4.8 MB'), findsNothing);
    });

    testWidgets('有状态文件时显示真实大小', (tester) async {
      await pump(
        tester,
        DataOverviewPage(
          providers: providers,
          readBytes: (_) async => 2048,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('2.0 KB'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('记忆条数来自真实存储', (tester) async {
      await pump(
        tester,
        DataOverviewPage(
          providers: providers,
          readBytes: (_) async => 1,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('0 条记忆'), findsOneWidget);
    });

    testWidgets('未传 providers 时正常渲染不崩溃', (tester) async {
      await pump(tester, const DataOverviewPage());
      expect(find.byType(DataOverviewPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
