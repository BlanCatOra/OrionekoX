import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/device_usage/ox_device_usage_platform.dart';
import 'package:orionekox/features/agent/device_usage_page.dart';

const _notes = 'org.example.notes';
const _reader = 'org.example.reader';

void main() {
  testWidgets('从系统设置返回后，仅统计明确保存的应用选择', (tester) async {
    final fixture = _Fixture();
    await fixture.launch(tester);

    expect(_label('未授权，点按打开系统设置'), findsOneWidget);
    expect(fixture.platform.catalogReads, 0);
    expect(fixture.platform.usageReads, isEmpty);
    await _tap(tester, _label('Android 使用情况访问权限'));
    expect(fixture.platform.settingsOpens, 1);
    expect(fixture.platform.catalogReads, 0);

    fixture.platform.permission = OxDeviceUsageStatus.available;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(_label('已授权，点按管理权限'), findsOneWidget);

    await _tap(tester, _label('选择分享应用'));
    await _tap(tester, _label('阅读器'));
    await _tap(tester, find.bySemanticsLabel('关闭面板'));
    expect(fixture.selectionWrites, isEmpty);
    expect(fixture.platform.usageReads, isEmpty);

    await _tap(tester, _label('选择分享应用'));
    await _tap(tester, _label('笔记'));
    await _tap(tester, _label('保存选择'));
    expect(fixture.selectionWrites, [
      <String>{_notes},
    ]);
    expect(fixture.platform.usageReads, [
      <String>{_notes},
    ]);
    expect(_label('今日前台使用'), findsOneWidget);
    expect(_label('2 分钟'), findsOneWidget);
    expect(_label('阅读器'), findsNothing);

    fixture.platform.usage = const {};
    await _tap(tester, find.bySemanticsLabel('刷新设备使用情况'));
    expect(_label('今日暂无前台使用记录'), findsOneWidget);
    expect(fixture.platform.usageReads, [
      <String>{_notes},
      <String>{_notes},
    ]);
  });

  testWidgets('权限关闭时仍可修改选择、停止分享和清除读取记录', (tester) async {
    final fixture = _Fixture()
      ..selected = {_notes, _reader}
      ..readAt = DateTime(2026, 4, 3, 10, 15)
      ..failNextSave = true;
    await fixture.launch(tester);
    expect(_label('已选择 2 个应用'), findsOneWidget);
    expect(_label('Agent 最近读取'), findsOneWidget);
    expect(_label('暂无读取记录'), findsNothing);

    await _tap(tester, _label('选择分享应用'));
    await _tap(tester, _label(_reader));
    await _tap(tester, _label('保存选择'));
    expect(_label('无法保存应用选择，请重试。'), findsOneWidget);
    expect(fixture.selected, {_notes, _reader});
    await _tap(tester, _label('保存选择'));
    expect(fixture.selected, {_notes});
    expect(_label('已选择 1 个应用'), findsOneWidget);

    await _tap(tester, _label('停止分享'));
    expect(fixture.selectionWrites, [
      <String>{_notes},
      <String>{},
    ]);
    expect(_label('尚未选择应用'), findsOneWidget);
    expect(_label('停止分享'), findsNothing);

    await _tap(tester, find.bySemanticsLabel('清除读取记录'));
    expect(fixture.historyClears, 1);
    expect(_label('暂无读取记录'), findsOneWidget);
    expect(fixture.platform.catalogReads, 0);
    expect(fixture.platform.usageReads, isEmpty);
  });

  testWidgets('停止分享后丢弃仍在读取的今日用量', (tester) async {
    final query = Completer<OxDeviceUsageToday>();
    final fixture = _Fixture()..selected = {_notes};
    fixture.platform
      ..permission = OxDeviceUsageStatus.available
      ..pendingUsage = query.future;
    await fixture.launch(tester);
    expect(_label('正在读取今日用量'), findsOneWidget);

    await _tap(tester, _label('停止分享'));
    expect(fixture.selected, isEmpty);
    query.complete(
      const OxDeviceUsageToday(
        status: OxDeviceUsageStatus.available,
        foregroundByPackage: {_notes: Duration(minutes: 8)},
      ),
    );
    await tester.pumpAndSettle();

    expect(fixture.platform.usageReads, [
      <String>{_notes},
    ]);
    expect(_label('今日前台使用'), findsNothing);
    expect(_label('8 分钟'), findsNothing);
  });

  testWidgets('深色主题、大字号和软键盘下仍可搜索并保存选择', (tester) async {
    tester.view.physicalSize = const Size(320, 580);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final fixture = _Fixture();
    fixture.platform.permission = OxDeviceUsageStatus.available;
    await fixture.launch(tester, dark: true);

    await _tap(tester, _label('选择分享应用'));
    await tester.enterText(find.byType(EditableText), '阅读');
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.pumpAndSettle();
    expect(_label('笔记'), findsNothing);
    await _tap(tester, _label('阅读器'));
    await _tap(tester, _label('保存选择'));
    expect(tester.takeException(), isNull);
    expect(fixture.selectionWrites, [
      <String>{_reader},
    ]);
  });
}

Finder _label(String text) => find.text(text, findRichText: true);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

class _Fixture {
  final platform = _Platform();
  final selectionWrites = <Set<String>>[];
  Set<String> selected = {};
  DateTime? readAt;
  int historyClears = 0;
  bool failNextSave = false;

  Future<void> launch(WidgetTester tester, {bool dark = false}) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => OxThemeScope(
          tokens: dark ? OxThemes.paperInkDark : OxThemes.paperInk,
          child: child!,
        ),
        home: DeviceUsagePage(
          agentName: '研究 Agent',
          platform: platform,
          loadSelection: () async => selected,
          saveSelection: (next) async {
            if (failNextSave) {
              failNextSave = false;
              throw StateError('storage unavailable');
            }
            selectionWrites.add(next);
            selected = next;
          },
          lastRead: () async => readAt,
          clearReadHistory: () async {
            historyClears++;
            readAt = null;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

class _Platform implements OxDeviceUsagePlatform {
  OxDeviceUsageStatus permission = OxDeviceUsageStatus.permissionRequired;
  int settingsOpens = 0;
  int catalogReads = 0;
  final usageReads = <Set<String>>[];
  Future<OxDeviceUsageToday>? pendingUsage;
  Map<String, Duration> usage = const {
    _notes: Duration(minutes: 2),
    _reader: Duration(minutes: 3),
  };

  @override
  Future<OxDeviceUsageStatus> status() async => permission;

  @override
  Future<bool> openSettings() async {
    settingsOpens++;
    return true;
  }

  @override
  Future<OxDeviceUsageApps> listApps() async {
    catalogReads++;
    return OxDeviceUsageApps(
      status: permission,
      apps: const [
        OxDeviceUsageApp(packageName: _notes, label: '笔记'),
        OxDeviceUsageApp(packageName: _reader, label: '阅读器'),
      ],
    );
  }

  @override
  Future<OxDeviceUsageToday> queryToday(Iterable<String> packages) async {
    usageReads.add(packages.toSet());
    if (pendingUsage case final pending?) return pending;
    return OxDeviceUsageToday(
      status: permission,
      windowStart: DateTime(2026, 4, 3),
      windowEnd: DateTime(2026, 4, 3, 10, 15),
      foregroundByPackage: {
        for (final package in packages) package: ?usage[package],
      },
    );
  }
}
