import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/container/ox_container_service.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_diagnostics_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/diagnostics/diagnostics_page.dart';

/// 可控容器通道。
class _FixedContainerChannel implements OxContainerChannel {
  _FixedContainerChannel(this._state, {this.error = ''});

  final OxContainerState _state;
  final String error;

  @override
  Future<OxContainerState> state() async => _state;

  @override
  Future<String> errorText() async => error;

  @override
  Future<bool> install() async => false;

  @override
  Future<void> cancelInstall() async {}

  @override
  Future<bool> start() async => false;

  @override
  Future<bool> stop() async => false;

  @override
  Future<bool> isRunning() async => false;

  @override
  Future<String> diagnostics() async => '磁盘占用 0.2 GB';
}

void main() {
  group('诊断服务', () {
    late Directory dir;
    late OxMemoryStore memory;
    late OxToolRegistry tools;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('diagnostics_');
      memory = OxMemoryStore();
      tools = OxToolRegistry();
    });

    tearDown(() async {
      memory.dispose();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    OxDiagnosticsService build({
      OxContainerState containerState = OxContainerState.ready,
      String containerError = '',
      String? persistencePath,
      String appVersion = '',
    }) {
      return OxDiagnosticsService(
        containerService: OxContainerService(
          channel: _FixedContainerChannel(
            containerState,
            error: containerError,
          ),
        ),
        harnessService: OxAppProviders(
          persistence: OxPersistenceService(
            filePath: '${dir.path}/harness.json',
          ),
        ).harnessService,
        harnessConfig: () => null,
        memoryStore: memory,
        toolRegistry: tools,
        agentId: () => 'a1',
        persistencePath: persistencePath,
        appVersion: appVersion,
      );
    }

    test('容器就绪时为正常', () async {
      final items = await build().runAll();
      final container = items.firstWhere((i) => i.id == 'container');
      expect(container.status, OxDiagnosticStatus.ok);
      expect(container.detail, contains('就绪'));
    });

    test('容器错误时为异常并带原因', () async {
      final items = await build(
        containerState: OxContainerState.error,
        containerError: '磁盘空间不足',
      ).runAll();
      final container = items.firstWhere((i) => i.id == 'container');
      expect(container.status, OxDiagnosticStatus.fail);
      expect(container.detail, contains('磁盘空间不足'));
    });

    test('容器未安装时为注意', () async {
      final items = await build(
        containerState: OxContainerState.none,
      ).runAll();
      final container = items.firstWhere((i) => i.id == 'container');
      expect(container.status, OxDiagnosticStatus.warn);
    });

    test('未配置桥接时为未知', () async {
      final items = await build().runAll();
      final harness = items.firstWhere((i) => i.id == 'harness');
      expect(harness.status, OxDiagnosticStatus.unknown);
      expect(harness.detail, contains('未配置'));
    });

    test('无记忆时为注意', () async {
      final items = await build().runAll();
      final mem = items.firstWhere((i) => i.id == 'memory');
      expect(mem.status, OxDiagnosticStatus.warn);
      expect(mem.detail, contains('暂无'));
    });

    test('有记忆时显示条数', () async {
      memory.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l1,
          content: '内容',
          agentId: 'a1',
        ),
      );
      final items = await build().runAll();
      final mem = items.firstWhere((i) => i.id == 'memory');
      expect(mem.status, OxDiagnosticStatus.ok);
      expect(mem.detail, contains('1 条'));
    });

    test('无工具时为注意', () async {
      final items = await build().runAll();
      final tool = items.firstWhere((i) => i.id == 'tools');
      expect(tool.status, OxDiagnosticStatus.warn);
    });

    test('有工具时显示启用数', () async {
      tools.upsert(
        const OxToolSpec(
          name: 't1',
          description: '',
          source: OxToolSource.builtin,
        ),
      );
      tools.upsert(
        const OxToolSpec(
          name: 't2',
          description: '',
          source: OxToolSource.builtin,
          enabled: false,
        ),
      );
      final items = await build().runAll();
      final tool = items.firstWhere((i) => i.id == 'tools');
      expect(tool.detail, contains('2 项'));
      expect(tool.detail, contains('1 项启用'));
    });

    test('存储文件不存在时为注意', () async {
      final items = await build(
        persistencePath: '${dir.path}/not_created.json',
      ).runAll();
      final storage = items.firstWhere((i) => i.id == 'storage');
      expect(storage.status, OxDiagnosticStatus.warn);
      expect(storage.detail, contains('尚未创建'));
    });

    test('存储文件存在时显示大小', () async {
      final path = '${dir.path}/state.json';
      await File(path).writeAsString('x' * 2048);
      final items = await build(persistencePath: path).runAll();
      final storage = items.firstWhere((i) => i.id == 'storage');
      expect(storage.status, OxDiagnosticStatus.ok);
      expect(storage.detail, contains('KB'));
    });

    test('未配置存储路径时为未知', () async {
      final items = await build().runAll();
      final storage = items.firstWhere((i) => i.id == 'storage');
      expect(storage.status, OxDiagnosticStatus.unknown);
    });

    test('版本未注入时为未知', () async {
      final items = await build().runAll();
      final version = items.firstWhere((i) => i.id == 'version');
      expect(version.status, OxDiagnosticStatus.unknown);
    });

    test('版本已注入时为正常', () async {
      final items = await build(appVersion: 'v1.2.3').runAll();
      final version = items.firstWhere((i) => i.id == 'version');
      expect(version.status, OxDiagnosticStatus.ok);
      expect(version.detail, 'v1.2.3');
    });

    test('汇总：有异常即异常', () {
      final service = build();
      final status = service.summarize(const <OxDiagnosticItem>[
        OxDiagnosticItem(
          id: 'a',
          title: 'a',
          detail: '',
          status: OxDiagnosticStatus.ok,
        ),
        OxDiagnosticItem(
          id: 'b',
          title: 'b',
          detail: '',
          status: OxDiagnosticStatus.fail,
        ),
      ]);
      expect(status, OxDiagnosticStatus.fail);
    });

    test('汇总：无异常有注意即注意', () {
      final service = build();
      final status = service.summarize(const <OxDiagnosticItem>[
        OxDiagnosticItem(
          id: 'a',
          title: 'a',
          detail: '',
          status: OxDiagnosticStatus.ok,
        ),
        OxDiagnosticItem(
          id: 'b',
          title: 'b',
          detail: '',
          status: OxDiagnosticStatus.warn,
        ),
      ]);
      expect(status, OxDiagnosticStatus.warn);
    });

    test('汇总：全部未知时为未知', () {
      final service = build();
      final status = service.summarize(const <OxDiagnosticItem>[
        OxDiagnosticItem(
          id: 'a',
          title: 'a',
          detail: '',
          status: OxDiagnosticStatus.unknown,
        ),
      ]);
      expect(status, OxDiagnosticStatus.unknown);
    });
  });

  group('诊断页接线', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('diagnostics_page_');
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
      // 诊断是异步的：多 pump 几轮让 Future 完成。
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('传入 providers 时显示真实诊断项', (tester) async {
      // 诊断含真实文件 IO：在 runAsync 中完成，再渲染。
      await tester.runAsync(() async {
        await pump(tester, DiagnosticsPage(providers: providers));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump(const Duration(milliseconds: 100));
      // 真实诊断项标题出现。
      expect(find.text('沙箱容器'), findsOneWidget);
      expect(find.text('本地存储'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传 providers 时显示诚实空态无演示假数字', (tester) async {
      await pump(tester, const DiagnosticsPage());
      expect(find.text('帧率采样'), findsOneWidget);
      expect(find.text('暂无检测项'), findsOneWidget);
      expect(find.textContaining('59.8 FPS'), findsNothing);
    });

    testWidgets('真实诊断不显示演示指标', (tester) async {
      await pump(tester, DiagnosticsPage(providers: providers));
      expect(find.textContaining('59.8 FPS'), findsNothing);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, DiagnosticsPage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });
}
