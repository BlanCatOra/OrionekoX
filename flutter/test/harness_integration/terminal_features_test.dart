import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/container/ox_container_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';
import 'package:orionekox/features/terminal/file_transfer_page.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';

/// 可控容器通道：可挂起安装、可注入失败。
class _FakeContainerChannel implements OxContainerChannel {
  OxContainerState _state = OxContainerState.none;
  bool _running = false;
  bool failInstall = false;
  bool cancelDuringInstall = false;
  int installCalls = 0;

  @override
  Future<OxContainerState> state() async => _state;

  @override
  Future<String> errorText() async =>
      _state == OxContainerState.error ? '安装失败：磁盘空间不足' : '';

  @override
  Future<bool> install() async {
    installCalls++;
    _state = OxContainerState.installing;
    if (cancelDuringInstall) {
      _state = OxContainerState.none;
      return false;
    }
    if (failInstall) {
      _state = OxContainerState.error;
      return false;
    }
    _state = OxContainerState.ready;
    return true;
  }

  @override
  Future<void> cancelInstall() async {
    _state = OxContainerState.none;
  }

  @override
  Future<bool> start() async {
    if (_state != OxContainerState.ready) return false;
    _running = true;
    return true;
  }

  @override
  Future<bool> stop() async {
    _running = false;
    return true;
  }

  @override
  Future<bool> isRunning() async => _running;

  @override
  Future<String> diagnostics() async => '磁盘占用 0.4 GB';
}

void main() {
  group('容器服务', () {
    test('未安装时不可启动', () async {
      final service = OxContainerService(channel: _FakeContainerChannel());
      await service.refresh();
      expect(service.state, OxContainerState.none);
      expect(service.state.usable, isFalse);
      expect(await service.start(), isFalse);
    });

    test('安装成功后进入就绪', () async {
      final channel = _FakeContainerChannel();
      final service = OxContainerService(channel: channel);
      final ok = await service.install();
      expect(ok, isTrue);
      expect(service.state, OxContainerState.ready);
      expect(channel.installCalls, 1);
    });

    test('安装失败进入错误并保留原因', () async {
      final channel = _FakeContainerChannel()..failInstall = true;
      final service = OxContainerService(channel: channel);
      final ok = await service.install();
      expect(ok, isFalse);
      expect(service.state, OxContainerState.error);
      expect(service.error, contains('磁盘空间不足'));
    });

    test('取消安装回到未安装', () async {
      final channel = _FakeContainerChannel()..cancelDuringInstall = true;
      final service = OxContainerService(channel: channel);
      await service.install();
      expect(service.state, OxContainerState.none);
      expect(service.error, isEmpty);
    });

    test('安装中不重复触发', () async {
      final channel = _FakeContainerChannel();
      final service = OxContainerService(channel: channel);
      // 手动把状态置为安装中。
      await service.refresh();
      final first = service.install();
      final second = await service.install();
      await first;
      expect(second, isFalse);
      expect(channel.installCalls, 1);
    });

    test('就绪后可启动与停止', () async {
      final channel = _FakeContainerChannel();
      final service = OxContainerService(channel: channel);
      await service.install();
      expect(await service.start(), isTrue);
      expect(service.isRunning, isTrue);
      expect(await service.stop(), isTrue);
      expect(service.isRunning, isFalse);
    });

    test('无平台通道时降级为不可用', () async {
      final service = OxContainerService();
      await service.refresh();
      expect(service.state, OxContainerState.none);
      expect(await service.install(), isFalse);
      expect(service.diagnostics, contains('不可用'));
    });

    test('状态枚举语义', () {
      expect(OxContainerState.ready.usable, isTrue);
      expect(OxContainerState.none.usable, isFalse);
      expect(OxContainerState.installing.busy, isTrue);
      expect(OxContainerState.ready.busy, isFalse);
    });
  });

  group('终端历史存储', () {
    test('追加后最新在前', () {
      final store = OxTerminalHistoryStore();
      store.add(
        const OxTerminalHistoryEntry(
          id: 'h1',
          command: 'ls',
          output: 'a',
          exitCode: 0,
          at: '10:00',
        ),
      );
      store.add(
        const OxTerminalHistoryEntry(
          id: 'h2',
          command: 'pwd',
          output: '/tmp',
          exitCode: 0,
          at: '10:01',
        ),
      );
      expect(store.entries.first.id, 'h2');
      expect(store.entries, hasLength(2));
    });

    test('超出上限丢弃最旧', () {
      final store = OxTerminalHistoryStore(maxEntries: 2);
      for (var i = 0; i < 4; i++) {
        store.add(
          OxTerminalHistoryEntry(
            id: 'h$i',
            command: 'cmd$i',
            output: '',
            exitCode: 0,
            at: '10:0$i',
          ),
        );
      }
      expect(store.entries, hasLength(2));
      expect(store.entries.map((e) => e.id), <String>['h3', 'h2']);
    });

    test('空 id 或空命令不写入', () {
      final store = OxTerminalHistoryStore();
      store.add(
        const OxTerminalHistoryEntry(
          id: '',
          command: 'ls',
          output: '',
          exitCode: 0,
          at: '',
        ),
      );
      store.add(
        const OxTerminalHistoryEntry(
          id: 'h1',
          command: '  ',
          output: '',
          exitCode: 0,
          at: '',
        ),
      );
      expect(store.entries, isEmpty);
    });

    test('删除与清空', () {
      final store = OxTerminalHistoryStore();
      store.add(
        const OxTerminalHistoryEntry(
          id: 'h1',
          command: 'ls',
          output: '',
          exitCode: 0,
          at: '',
        ),
      );
      store.remove('h1');
      expect(store.entries, isEmpty);

      store.add(
        const OxTerminalHistoryEntry(
          id: 'h2',
          command: 'pwd',
          output: '',
          exitCode: 0,
          at: '',
        ),
      );
      store.clear();
      expect(store.entries, isEmpty);
    });

    test('持久化往返', () {
      final store = OxTerminalHistoryStore();
      store.add(
        const OxTerminalHistoryEntry(
          id: 'h1',
          command: 'flutter test',
          output: 'All tests passed!',
          exitCode: 0,
          at: '19:01',
        ),
      );
      final json = store.toJson();

      final restored = OxTerminalHistoryStore();
      restored.restore(json);
      expect(restored.entries, hasLength(1));
      expect(restored.entries.single.command, 'flutter test');
      expect(restored.entries.single.ok, isTrue);
    });

    test('损坏条目跳过', () {
      final store = OxTerminalHistoryStore();
      store.restore(<String, dynamic>{
        'entries': <dynamic>[
          <String, dynamic>{'id': 'good', 'command': 'ls', 'exitCode': 0},
          'not a map',
          <String, dynamic>{'command': '缺 id'},
        ],
      });
      expect(store.entries, hasLength(1));
      expect(store.entries.single.id, 'good');
    });

    test('非零退出码标记失败', () {
      const entry = OxTerminalHistoryEntry(
        id: 'h1',
        command: 'false',
        output: '',
        exitCode: 1,
        at: '',
      );
      expect(entry.ok, isFalse);
    });
  });

  group('传输记录存储', () {
    test('写入与更新', () {
      final store = OxTransferStore();
      store.upsert(
        const OxTransferRecord(
          id: 't1',
          name: 'a.txt',
          direction: OxTransferDirection.upload,
          bytes: 100,
          done: false,
          progress: 0.5,
        ),
      );
      expect(store.active, hasLength(1));

      store.upsert(
        const OxTransferRecord(
          id: 't1',
          name: 'a.txt',
          direction: OxTransferDirection.upload,
          bytes: 100,
          done: true,
          progress: 1.0,
        ),
      );
      expect(store.records, hasLength(1));
      expect(store.active, isEmpty);
    });

    test('失败记录不计入进行中', () {
      final store = OxTransferStore();
      store.upsert(
        const OxTransferRecord(
          id: 't1',
          name: 'a.txt',
          direction: OxTransferDirection.upload,
          bytes: 100,
          done: false,
          error: '磁盘已满',
        ),
      );
      expect(store.active, isEmpty);
      expect(store.records.single.failed, isTrue);
    });

    test('大小格式化', () {
      expect(
        const OxTransferRecord(
          id: 't',
          name: 'a',
          direction: OxTransferDirection.upload,
          bytes: 500,
          done: true,
        ).sizeLabel,
        '500 B',
      );
      expect(
        const OxTransferRecord(
          id: 't',
          name: 'a',
          direction: OxTransferDirection.upload,
          bytes: 2048,
          done: true,
        ).sizeLabel,
        '2.0 KB',
      );
    });

    test('持久化往返', () {
      final store = OxTransferStore();
      store.upsert(
        const OxTransferRecord(
          id: 't1',
          name: 'report.json',
          direction: OxTransferDirection.download,
          bytes: 184000,
          done: true,
        ),
      );
      final restored = OxTransferStore();
      restored.restore(store.toJson());
      expect(restored.records.single.name, 'report.json');
      expect(restored.records.single.direction, OxTransferDirection.download);
    });
  });

  group('终端页面接线', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('terminal_pages_');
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
      await tester.pump(const Duration(milliseconds: 200));
    }

    testWidgets('容器页显示真实状态', (tester) async {
      await pump(tester, ContainerManagePage(providers: providers));
      // 无平台通道时状态为未安装。
      expect(find.text('未安装'), findsOneWidget);
      expect(find.text('安装容器'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('容器页未传 providers 时保持演示', (tester) async {
      await pump(tester, const ContainerManagePage());
      // 演示模式显示就绪状态与演示诊断文本。
      expect(find.text('就绪'), findsOneWidget);
      expect(find.textContaining('Python 3.12'), findsOneWidget);
    });

    testWidgets('终端历史页显示真实记录', (tester) async {
      providers.terminalHistory.add(
        const OxTerminalHistoryEntry(
          id: 'h1',
          command: 'flutter test',
          output: 'All tests passed!',
          exitCode: 0,
          at: '19:01',
        ),
      );
      await pump(tester, TerminalHistoryPage(providers: providers));
      expect(find.text('flutter test'), findsOneWidget);
      expect(find.textContaining('19:01 · 退出码 0'), findsOneWidget);
    });

    testWidgets('终端历史空态', (tester) async {
      await pump(tester, TerminalHistoryPage(providers: providers));
      expect(find.text('暂无终端历史'), findsOneWidget);
    });

    testWidgets('终端历史删除写回', (tester) async {
      providers.terminalHistory.add(
        const OxTerminalHistoryEntry(
          id: 'h1',
          command: 'ls',
          output: '',
          exitCode: 0,
          at: '10:00',
        ),
      );
      await pump(tester, TerminalHistoryPage(providers: providers));
      expect(providers.terminalHistory.entries, hasLength(1));

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump(const Duration(milliseconds: 100));
      expect(providers.terminalHistory.entries, isEmpty);
    });

    testWidgets('文件传输页显示真实记录', (tester) async {
      providers.transferStore.upsert(
        const OxTransferRecord(
          id: 't1',
          name: 'report.json',
          direction: OxTransferDirection.download,
          bytes: 184000,
          done: true,
        ),
      );
      await pump(tester, FileTransferPage(providers: providers));
      expect(find.textContaining('report.json'), findsOneWidget);
      expect(find.textContaining('179.7 KB'), findsOneWidget);
    });

    testWidgets('文件传输空态', (tester) async {
      await pump(tester, FileTransferPage(providers: providers));
      expect(find.text('暂无传输记录'), findsOneWidget);
    });

    testWidgets('文件传输失败记录显示原因', (tester) async {
      providers.transferStore.upsert(
        const OxTransferRecord(
          id: 't1',
          name: 'big.bin',
          direction: OxTransferDirection.upload,
          bytes: 999999,
          done: false,
          error: '磁盘已满',
        ),
      );
      await pump(tester, FileTransferPage(providers: providers));
      expect(find.textContaining('磁盘已满'), findsOneWidget);
      expect(find.text('失败'), findsOneWidget);
    });
  });

  group('终端数据持久化', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('terminal_persist_');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('重启后恢复历史与传输记录', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.terminalHistory.add(
        const OxTerminalHistoryEntry(
          id: 'h1',
          command: 'flutter analyze',
          output: 'No issues found!',
          exitCode: 0,
          at: '19:00',
        ),
      );
      first.transferStore.upsert(
        const OxTransferRecord(
          id: 't1',
          name: 'a.txt',
          direction: OxTransferDirection.upload,
          bytes: 10,
          done: true,
        ),
      );
      first.persistNow();
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();

      expect(second.terminalHistory.entries, hasLength(1));
      expect(second.terminalHistory.entries.single.command, 'flutter analyze');
      expect(second.transferStore.records, hasLength(1));
      expect(second.transferStore.records.single.name, 'a.txt');
    });
  });
}
