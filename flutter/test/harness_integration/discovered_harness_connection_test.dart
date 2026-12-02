import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/container/ox_platform_container_channel.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/settings/ox_device_discovery.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/cross_platform/ox_v4_devices_page.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';
import 'package:orionekox/features/settings/harness_pairing_sheet.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';

class _Discovery extends OxDeviceDiscoveryService {
  @override
  Future<bool> isSupported() async => true;

  @override
  Future<List<OxDiscoveredHost>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async => const [
    OxDiscoveredHost(name: 'Sample Bridge', host: '2001:db8::31', port: 8765),
  ];
}

class _Transport extends OxHarnessTransport {
  final probes = <OxHarnessConnectionConfig>[];
  final probeResults = <String, OxHarnessHealthResult>{};
  final pendingProbes = <String, Completer<OxHarnessHealthResult>>{};
  final catalogs =
      <
        ({
          OxHarnessConnectionConfig config,
          OxHarnessCall call,
          Completer<Map<String, String>?> reply,
        })
      >[];

  @override
  Future<Map<String, String>?> modelCatalog(OxHarnessConnectionConfig config,
      {required OxHarnessCall call}) {
    final reply = Completer<Map<String, String>?>();
    catalogs.add((config: config, call: call, reply: reply));
    return reply.future;
  }

  final paths = <({OxHarnessCall call, Completer<List<String>?> reply})>[];

  @override
  Future<List<String>?> workspaces(
    OxHarnessConnectionConfig config, {required OxHarnessCall call}
  ) {
    final reply = Completer<List<String>?>();
    paths.add((call: call, reply: reply));
    return reply.future;
  }

  final inventories =
      <
        ({
          OxHarnessConnectionConfig config,
          OxHarnessCall? call,
          Completer<OxHarnessBackendDiscovery?> reply,
        })
      >[];

  @override
  Future<OxHarnessBackendDiscovery?> discoverBackends(
    OxHarnessConnectionConfig config, {
    OxHarnessCall? call,
  }) {
    final reply = Completer<OxHarnessBackendDiscovery?>();
    inventories.add((config: config, call: call, reply: reply));
    return reply.future;
  }

  @override
  Future<List<String>?> installedBackends(
    OxHarnessConnectionConfig config, {
    OxHarnessCall? call,
  }) async => (await discoverBackends(config, call: call))?.backends;

  @override
  Future<OxHarnessHealthResult> health(
    OxHarnessConnectionConfig config, {
    OxHarnessCall? call,
    void Function(String)? onConnection,
  }) async {
    probes.add(config);
    if (pendingProbes.remove(config.harness) case final pending?) {
      return pending.future;
    }
    if (probeResults[config.harness] case final result?) {
      return result;
    }
    return OxHarnessHealthResult(
      ok: true,
      message: '',
      capability: OxHarnessCapability.ready(config.harness, null),
    );
  }
}

class _PairingService extends OxHarnessService {
  _PairingService({required super.transport});

  final requests = <({String endpoint, String code, String name, OxHarnessCall call,
      Completer<OxHostPairingReceipt> reply})>[];

  @override
  Future<OxHostPairingReceipt> redeemPairing(String endpoint,
      {required String code, required String name, required OxHarnessCall call}) {
    final reply = Completer<OxHostPairingReceipt>();
    requests.add((endpoint: endpoint, code: code, name: name, call: call, reply: reply));
    return reply.future;
  }
}

const _agent = OxAgentSummary(
  id: 'workspace',
  name: 'Workspace',
  harness: 'codex',
  harnessEndpoint: 'https://previous.example',
  harnessToken: 'sample-previous-token',
  harnessAuthType: 'custom',
  harnessHeaderName: 'X-Sample',
  harnessCustomHeaders: '{"X-Sample":"previous"}',
  harnessKeyPool: 'first,second',
  harnessTransport: 'http',
  harnessCwd: '/workspace/previous',
  harnessModel: 'previous-model',
  harnessAgent: 'previous-agent',
  harnessCompactCommand: 'previous-compact',
);
const _endpoint = 'http://[2001:db8::31]:8765';

void main() {
  late OxAppProviders providers;
  late _Transport transport;
  late _PairingService pairing;

  setUp(() {
    transport = _Transport();
    pairing = _PairingService(transport: transport);
    providers =
        OxAppProviders(harnessService: pairing)
          ..upsertAgent(_agent)
          ..setAgent(_agent.id);
  });
  tearDown(() => providers.dispose());

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(600, 2100),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            OxThemeHost(controller: providers.themeController, child: child!),
        home: Scaffold(body: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).first;
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> openCliPicker(WidgetTester tester) async {
    final picker = find.bySemanticsLabel('CLI');
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
  }

  Future<void> chooseCli(WidgetTester tester, String name) async {
    await openCliPicker(tester);
    await tap(tester, name);
  }

  Future<void> discoverClis(
    WidgetTester tester,
    List<String> installed, {
    List<OxHarnessBackendIssue> diagnostics = const [],
  }) async {
    final button = find.text('读取已安装 CLI');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    transport.inventories.last.reply.complete(OxHarnessBackendDiscovery(
      backends: installed,
      diagnostics: diagnostics,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> leaveConfig(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('返回').first);
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.byWidgetPredicate(
    (widget) => widget is OxTextField && widget.label == label,
  );

  Future<void> enter(WidgetTester tester, String label, String text) async {
    final target = find.descendant(
      of: field(label),
      matching: find.byType(TextField),
    );
    await tester.ensureVisible(target);
    await tester.enterText(target, text);
    await tester.pumpAndSettle();
  }

  String textOf(WidgetTester tester, String label) =>
      tester.widget<OxTextField>(field(label)).controller!.text;

  Future<void> pair(WidgetTester tester) async {
    await tap(tester, '使用配对码');
    final sheet = find.byType(HarnessPairingSheet);
    final otp = find.descendant(of: sheet, matching: find.byType(OxOtpCapsuleInput));
    await enter(tester, '设备名称', '随身设备');
    await tester.enterText(find.descendant(of: otp, matching: find.byType(TextField)).first, '014926');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('配对'));
    await tester.tap(find.text('配对'));
    await tester.pump();
  }

  testWidgets('使用六位配对码后切换为设备令牌，保存时保留项目参数', (tester) async {
    await pump(tester, HarnessConnectionPage(providers: providers));
    await enter(tester, '桥接地址', _agent.harnessEndpoint);
    await pair(tester);
    final request = pairing.requests.single;
    expect((request.endpoint, request.name, request.code), (_agent.harnessEndpoint, '随身设备', '014926'));
    request.reply.complete((id: 'device', name: '随身设备', token: 'new-device-credential'));
    await tester.pumpAndSettle();
    final address = find.descendant(of: field('桥接地址'), matching: find.byType(EditableText));
    expect(tester.widget<EditableText>(address).focusNode.hasFocus, isFalse);
    expect(textOf(tester, '访问令牌 (token)'), 'new-device-credential');
    expect(textOf(tester, '工作目录'), _agent.harnessCwd);
    expect(providers.currentAgent.harnessToken, _agent.harnessToken);
    await tap(tester, '保存');
    expect(providers.currentAgent.harnessToken, 'new-device-credential');
    expect(providers.currentAgent.harnessAuthType, 'bearer');
    expect(providers.currentAgent.harnessKeyPool, isEmpty);
    expect(providers.currentAgent.harnessCustomHeaders, isEmpty);
    expect(providers.currentAgent.harnessModel, _agent.harnessModel);
  });

  testWidgets('同域名下的不同 Host 分别保存凭据，末尾斜杠沿用当前设备', (tester) async {
    const first = 'https://desk.example/first';
    providers.upsertAgent(_agent.copyWith(harnessEndpoint: first, harnessAuthType: 'bearer'));
    await pump(tester, HarnessConnectionPage(providers: providers));
    await enter(tester, '桥接地址', '$first/');
    expect(textOf(tester, '访问令牌 (token)'), _agent.harnessToken);
    await enter(tester, '桥接地址', 'https://desk.example/second');
    expect(textOf(tester, '访问令牌 (token)'), isEmpty);
    expect(textOf(tester, '多 Key 轮询池（可选）'), isEmpty);
    expect(providers.currentAgent.harnessToken, _agent.harnessToken);
    await tap(tester, '保存');
    expect(providers.currentAgent.harnessEndpoint, 'https://desk.example/second');
    expect(providers.currentAgent.harnessToken, isEmpty);
  });

  testWidgets('关闭正在兑换的配对页后迟到的设备凭据不替换原设置', (tester) async {
    await pump(tester, HarnessConnectionPage(providers: providers));
    await pair(tester);
    final request = pairing.requests.single;
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(request.call.isCancelled, isTrue);
    request.reply.complete((id: 'late', name: '随身设备', token: 'late-device-credential'));
    await tester.pumpAndSettle();
    expect(find.byType(HarnessPairingSheet), findsNothing);
    expect(textOf(tester, '自定义请求头 (JSON)'), _agent.harnessCustomHeaders);
    expect(providers.currentAgent.harnessToken, _agent.harnessToken);
  });

  testWidgets('配对码提交时锁定输入，失败后保留六位数字与错误提示', (tester) async {
    await pump(tester, HarnessConnectionPage(providers: providers));
    await pair(tester);
    final otp = find.byType(OxOtpCapsuleInput);
    final fields = find.descendant(of: otp, matching: find.byType(TextField));
    expect(fields, findsOneWidget);
    expect(tester.widgetList<TextField>(fields).map((field) => field.enabled),
        everyElement(false));
    pairing.requests.single.reply.completeError(OxHarnessException('配对码已失效。'));
    await tester.pumpAndSettle();
    expect(find.text('配对码已失效。'), findsOneWidget);
    expect(tester.widget<OxOtpCapsuleInput>(otp).hasError, isTrue);
    expect(tester.state<OxOtpCapsuleInputState>(otp).currentCode, '014926');
    expect(tester.widgetList<TextField>(fields).map((field) => field.enabled),
        everyElement(true));
    await tester.enterText(fields.first, '862410');
    await tester.pumpAndSettle();
    expect(find.text('配对码已失效。'), findsNothing);
    expect(tester.state<OxOtpCapsuleInputState>(otp).currentCode, '862410');
  });

  testWidgets('粘贴邀请时先核对地址和名称，确认后才替换连接草稿', (tester) async {
    const invite = (endpoint: 'https://office.example/bridge', code: '014926');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': encodeOxHarnessPairingInvite(invite)}
          : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pump(tester, HarnessConnectionPage(providers: providers));
    await tap(tester, '粘贴连接码');
    expect(find.text(invite.endpoint), findsOneWidget);
    expect(tester.state<OxOtpCapsuleInputState>(
      find.byType(OxOtpCapsuleInput),
    ).currentCode, invite.code);
    expect(pairing.requests, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(textOf(tester, '桥接地址'), _agent.harnessEndpoint);
    expect(textOf(tester, '自定义请求头 (JSON)'), _agent.harnessCustomHeaders);

    await tap(tester, '粘贴连接码');
    await enter(tester, '设备名称', '随身设备');
    await tester.tap(find.text('配对'));
    await tester.pump();
    final request = pairing.requests.single;
    expect((request.endpoint, request.code, request.name),
      (invite.endpoint, invite.code, '随身设备'));
    request.reply.complete((id: 'device', name: '随身设备', token: 'new-device-credential'));
    await tester.pumpAndSettle();
    expect(textOf(tester, '桥接地址'), invite.endpoint);
    expect(textOf(tester, '访问令牌 (token)'), 'new-device-credential');
    expect(providers.currentAgent.harnessEndpoint, _agent.harnessEndpoint);
    expect(providers.currentAgent.harnessToken, _agent.harnessToken);
  });

  Future<void> pickWorkspace(WidgetTester tester) async {
    final button = find.byTooltip('从主机选择工作目录');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
  }

  testWidgets('按名称选主机工作目录，模型读取草稿，保存后生效', (tester) async {
    await pump(tester, HarnessConnectionPage(providers: providers));
    await pickWorkspace(tester);
    transport.paths.single.reply.complete(['/projects/Alpha', '/projects/图册 Beta']);
    await tester.pumpAndSettle();
    final search = find.descendant(
      of: find.byWidgetPredicate((w) => w is OxTextField && w.hint == '搜索路径'),
      matching: find.byType(TextField),
    );
    await tester.enterText(search, 'bETA');
    await tester.pumpAndSettle();
    expect(find.text('/projects/Alpha'), findsNothing);
    await tap(tester, '/projects/图册 Beta');
    expect(textOf(tester, '工作目录'), '/projects/图册 Beta');
    expect(providers.currentAgent.harnessCwd, _agent.harnessCwd);
    await tap(tester, '从主机选择模型');
    expect(transport.catalogs.single.config.cwd, '/projects/图册 Beta');
    transport.catalogs.single.reply.complete({});
    await tester.pumpAndSettle();
    await tap(tester, '保存');
    expect(providers.currentAgent.harnessCwd, '/projects/图册 Beta');
  });

  testWidgets('手动输入取消迟到的目录结果，旧主机允许保留草稿', (tester) async {
    await pump(tester, HarnessConnectionPage(providers: providers));
    await pickWorkspace(tester);
    final first = transport.paths.single;
    await enter(tester, '工作目录', '/manual');
    expect(first.call.isCancelled, isTrue);
    first.reply.complete(['/stale']);
    await tester.pumpAndSettle();
    expect(find.text('主机工作目录'), findsNothing);
    for (final result in [null, <String>[]]) {
      await pickWorkspace(tester);
      transport.paths.last.reply.complete(result);
      await tester.pumpAndSettle();
      expect(find.textContaining('手动填写'), findsWidgets);
      expect(textOf(tester, '工作目录'), '/manual');
    }
    await pickWorkspace(tester);
    await enter(tester, '桥接地址', 'https://different.example');
    final request = transport.paths.last;
    expect(request.call.isCancelled, isTrue);
    request.reply.complete(['/old-host']);
    await tester.pumpAndSettle();
    expect(find.text('主机工作目录'), findsNothing);
    expect(textOf(tester, '工作目录'), isEmpty);
  });

  testWidgets('按当前主机与工作目录检索模型，选择后保存实际 ID', (tester) async {
    await pump(tester, HarnessConnectionPage(providers: providers));
    await tap(tester, '从主机选择模型');
    final old = transport.catalogs.single;
    await enter(tester, '工作目录', '/workspace/notes');
    expect(old.call.isCancelled, isTrue);
    old.reply.complete({'old': '旧目录模型'});
    await tester.pumpAndSettle();
    expect(find.text('主机模型'), findsNothing);
    await tap(tester, '从主机选择模型');
    final request = transport.catalogs.last;
    expect((request.config.harness, request.config.cwd), ('codex', '/workspace/notes'));
    request.reply.complete({'first': 'Small', 'second': 'Large'});
    await tester.pumpAndSettle();
    final search = find.descendant(
      of: find.byWidgetPredicate((widget) => widget is OxTextField && widget.hint == '搜索模型'),
      matching: find.byType(TextField),
    );
    await tester.enterText(search, 'eConD');
    await tester.pumpAndSettle();
    expect(find.text('Small'), findsNothing);
    await tap(tester, 'Large');
    expect(textOf(tester, '指定模型 (model)'), 'second');
    expect(providers.agents.firstWhere((a) => a.id == _agent.id).harnessModel, 'previous-model');
    await tap(tester, '保存');
    expect(providers.agents.firstWhere((a) => a.id == _agent.id).harnessModel, 'second');
  });

  for (final (backend, model, label) in [
    ('agy', 'sample-medium', 'Sample (Medium)'),
    ('grok', 'sample-fast', 'sample-fast'),
  ]) {
    testWidgets('$backend 从主机选择模型后保存 CLI 返回的 ID', (tester) async {
      providers.upsertAgent(_agent.copyWith(harness: backend));
      await pump(tester, HarnessConnectionPage(providers: providers));
      await tap(tester, '从主机选择模型');
      final request = transport.catalogs.single;
      expect(request.config.harness, backend);
      request.reply.complete({model: label});
      await tester.pumpAndSettle();
      await tap(tester, label);
      await tap(tester, '保存');
      expect(providers.currentAgent.harnessModel, model);
    });
  }

  testWidgets('旧主机与空清单保留已填模型并可重试', (tester) async {
    await pump(tester, HarnessConnectionPage(providers: providers));
    await tap(tester, '从主机选择模型');
    transport.catalogs.last.reply.complete(null);
    await tester.pumpAndSettle();
    expect(find.textContaining('手动填写模型'), findsOneWidget);
    await tap(tester, '从主机选择模型');
    transport.catalogs.last.reply.complete({});
    await tester.pumpAndSettle();
    expect(find.textContaining('清单为空'), findsOneWidget);
    expect(textOf(tester, '指定模型 (model)'), 'previous-model');
  });

  for (final legacy in [false, true]) {
    testWidgets('${legacy ? '跨端' : '设备'}页选择发现的 IPv6 主机后显式测试并保存', (
      tester,
    ) async {
      await pump(
        tester,
        legacy
            ? CrossPlatformPage(providers: providers, discovery: _Discovery())
            : OxV4DevicesPage(providers: providers, discovery: _Discovery()),
      );
      expect(find.text('Orion-Workstation'), findsNothing);
      expect(find.text('Sample Bridge'), findsNothing);
      await tap(tester, legacy ? '重新扫描' : '扫描局域网');
      expect(find.textContaining('[2001:db8::31]:8765'), findsOneWidget);
      await tap(tester, '配置连接');
      expect(find.byType(HarnessConnectionPage), findsOneWidget);
      expect(textOf(tester, '桥接地址'), _endpoint);
      expect(textOf(tester, '访问令牌 (token)'), isEmpty);
      expect(textOf(tester, '多 Key 轮询池（可选）'), isEmpty);
      expect(textOf(tester, '工作目录'), isEmpty);
      expect(providers.currentAgent.harnessEndpoint, _agent.harnessEndpoint);
      expect(providers.wirelessPairing.hasTarget, isFalse);
      expect(transport.probes, isEmpty);

      await tap(tester, '测试连接');
      final config = transport.probes.single;
      expect(config.endpoint, _endpoint);
      expect(config.harness, 'codex');
      expect(config.token, isEmpty);
      expect(config.authType, 'bearer');
      expect(config.headerName, isEmpty);
      expect(config.customHeaders, isEmpty);
      expect(config.keyPool, isEmpty);
      expect(config.cwd, isEmpty);
      expect(config.model, isEmpty);
      expect(config.agent, isEmpty);
      expect(config.compactCommand, isEmpty);
      expect(providers.currentAgent.harnessToken, _agent.harnessToken);
      await tap(tester, '保存');
      expect(find.byType(HarnessConnectionPage), findsNothing);
      expect(providers.currentAgent.harnessEndpoint, _endpoint);
      expect(providers.currentAgent.harnessTransport, isEmpty);
      expect(providers.currentAgent.harnessCustomHeaders, isEmpty);
      expect(providers.currentAgent.harnessToken, isEmpty);
      expect(providers.wirelessPairing.hasTarget, isFalse);
    });
  }

  for (final overview in [true, false]) {
    testWidgets('${overview ? '设备首页' : '局域网发现页'}可先输入地址和鉴权，手动选择后取消丢弃草稿', (
      tester,
    ) async {
      providers.upsertAgent(_agent.copyWith(harness: 'api'));
      await pump(
        tester,
        overview
            ? OxV4DevicesPage(providers: providers)
            : CrossPlatformPage(providers: providers),
      );
      expect(find.text('Orion-Workstation'), findsNothing);
      await tap(tester, overview ? '输入地址' : '手动输入主机地址');
      expect(find.byType(HarnessConnectionPage), findsOneWidget);
      final save = find.byWidgetPredicate(
        (w) => w is OxButton && w.label == '保存',
      );
      expect(tester.widget<OxButton>(save.first).onPressed, isNull);
      expect(textOf(tester, '桥接地址'), isEmpty);
      await enter(tester, '桥接地址', 'https://desk.example');
      await enter(tester, '访问令牌 (token)', 'new-sample-token');
      expect(tester.widget<OxButton>(save.first).onPressed, isNull);
      await tap(tester, '手动选择 CLI');
      await chooseCli(tester, 'Codex');
      expect(tester.widget<OxButton>(save.first).onPressed, isNotNull);
      await leaveConfig(tester);
      expect(find.byType(HarnessConnectionPage), findsNothing);
      expect(providers.currentAgent.harness, 'api');
      expect(providers.currentAgent.harnessToken, _agent.harnessToken);
      expect(providers.currentAgent.harnessEndpoint, _agent.harnessEndpoint);
      expect(transport.probes, isEmpty);
    });
  }

  testWidgets('相同来源保留配置，编辑为不同来源后清除旧主机参数', (tester) async {
    await pump(
      tester,
      HarnessConnectionPage(
        providers: providers,
        agentId: _agent.id,
        remoteEndpointDraft: 'https://previous.example:443/',
      ),
    );
    expect(textOf(tester, '自定义请求头 (JSON)'), _agent.harnessCustomHeaders);
    expect(textOf(tester, '工作目录'), _agent.harnessCwd);
    await enter(tester, '桥接地址', 'http://previous.example');
    expect(textOf(tester, '访问令牌 (token)'), isEmpty);
    expect(textOf(tester, '工作目录'), isEmpty);
    await tap(tester, '测试连接');
    expect(transport.probes.single.token, isEmpty);
    expect(transport.probes.single.customHeaders, isEmpty);
    expect(transport.probes.single.keyPool, isEmpty);
    expect(providers.currentAgent.harnessToken, _agent.harnessToken);
  });

  testWidgets('发现页的 API Agent 确认 CLI 后只写入打开时的 Agent', (tester) async {
    providers.upsertAgent(_agent.copyWith(harness: 'api'));
    final other = providers.resolveAgent('ox');
    await pump(
      tester,
      CrossPlatformPage(providers: providers, discovery: _Discovery()),
    );
    await tap(tester, '重新扫描');
    await tap(tester, '配置连接');
    expect(find.textContaining(_endpoint), findsOneWidget);
    expect(transport.probes, isEmpty);
    providers.setAgent(other.id);
    expect(textOf(tester, '桥接地址'), _endpoint);
    await enter(tester, '访问令牌 (token)', 'sample-new-token');
    await tester.tap(find.text('读取已安装 CLI'));
    await tester.pump();
    final inventory = transport.inventories.single;
    expect(inventory.config.endpoint, _endpoint);
    expect(inventory.config.token, 'sample-new-token');
    expect(inventory.config.harness, 'api');
    inventory.reply.complete(const OxHarnessBackendDiscovery(backends: ['codex', 'pi']));
    await tester.pumpAndSettle();
    expect(find.text('OpenCode'), findsNothing);
    await chooseCli(tester, 'Codex');
    expect(providers.resolveAgent(_agent.id).harness, 'api');
    await tap(tester, '保存');
    expect(providers.resolveAgent(_agent.id).harness, 'codex');
    expect(providers.resolveAgent(_agent.id).harnessToken, 'sample-new-token');
    expect(providers.currentAgent.harnessEndpoint, other.harnessEndpoint);
    expect(transport.probes, isEmpty);
  });

  testWidgets('清单迟到时只显示当前凭据的结果，旧主机可手选并重试', (tester) async {
    providers.upsertAgent(_agent.copyWith(harness: 'api'));
    await pump(
      tester,
      HarnessConnectionPage(
        providers: providers,
        agentId: _agent.id,
        remoteEndpointDraft: 'https://a.example',
      ),
    );
    Future<void> read() async {
      final button = find.text('读取已安装 CLI');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
    }

    await read();
    await enter(tester, '桥接地址', 'https://b.example');
    await read();
    await enter(tester, '访问令牌 (token)', 'updated-credential');
    await read();
    final pending = transport.inventories;
    expect(pending[0].call!.isCancelled, isTrue);
    expect(pending[1].call!.isCancelled, isTrue);
    expect(pending[2].config.token, 'updated-credential');
    pending[2].reply.complete(const OxHarnessBackendDiscovery(backends: ['pi']));
    pending[1].reply.complete(null);
    pending[0].reply.complete(const OxHarnessBackendDiscovery(
      backends: ['codex'],
      diagnostics: [OxHarnessBackendIssue(backend: 'codex', state: 'login_required')],
    ));
    await tester.pumpAndSettle();
    await openCliPicker(tester);
    expect(find.text('Pi'), findsOneWidget);
    expect(find.text('Codex'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('未提供 CLI 清单'), findsNothing);
    expect(find.textContaining('codex login'), findsNothing);
    await read();
    pending.last.reply.complete(null);
    await tester.pumpAndSettle();
    expect(find.textContaining('请手动选择'), findsOneWidget);
    await chooseCli(tester, 'Codex');
    expect(providers.currentAgent.harness, 'api');
    await read();
    await leaveConfig(tester);
    expect(pending.last.call!.isCancelled, isTrue);
    pending.last.reply.complete(const OxHarnessBackendDiscovery(backends: ['opencode']));
    await tester.pumpAndSettle();
    expect(find.text('OpenCode'), findsNothing);
    expect(providers.currentAgent.harness, 'api');
    expect(transport.probes, isEmpty);
  });

  testWidgets('Agent 设置先选本机 Ubuntu，清单为空时保留原接入方式', (tester) async {
    providers.upsertAgent(_agent.copyWith(harness: 'api'));
    await pump(
      tester,
      HarnessConnectionPage(providers: providers, agentId: _agent.id),
    );
    await tap(tester, '本机 Ubuntu');
    expect(find.text('桥接地址'), findsNothing);
    await tester.tap(find.text('读取已安装 CLI'));
    await tester.pump();
    final request = transport.inventories.single;
    expect(request.config.usesContainer, isTrue);
    expect(request.config.token, isEmpty);
    expect(request.config.harness, 'api');
    request.reply.complete(const OxHarnessBackendDiscovery(backends: []));
    await tester.pumpAndSettle();
    expect(find.text('主机上未找到支持的 CLI。'), findsOneWidget);
    expect(find.text('测试连接'), findsNothing);
    expect(providers.currentAgent.harnessEndpoint, _agent.harnessEndpoint);
    await leaveConfig(tester);
    expect(providers.currentAgent.harness, 'api');
    expect(transport.probes, isEmpty);
  });

  testWidgets('本机 OpenCode 审批只在保存后应用于选择的 Agent', (tester) async {
    final local = _agent.copyWith(harness: 'opencode', harnessEndpoint: oxContainerHarnessEndpoint);
    providers.upsertAgent(local);
    Future<void> open() => pump(tester, HarnessConnectionPage(providers: providers, agentId: local.id));
    final toggle = find.byWidgetPredicate(
      (widget) => widget is OxSwitch && widget.semanticLabel == '在 Ox 中审批工具',
    );
    await open();
    expect(tester.widget<OxSwitch>(toggle).value, isFalse);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await leaveConfig(tester);
    expect(providers.currentAgent.harnessPermissionMode, isEmpty);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tap(tester, '保存');
    expect(providers.currentAgent.harnessPermissionMode, oxOpenCodeApprovalMode);
    expect(tester.widget<OxSwitch>(toggle).value, isTrue);
    await tap(tester, '远端主机');
    expect(toggle, findsNothing);
    expect(providers.currentAgent.harnessPermissionMode, oxOpenCodeApprovalMode);
  });

  testWidgets('从 Ubuntu 选用现有 CLI 只编辑目标 Agent 的连接草稿', (tester) async {
    final container = MethodChannel(OxContainerRuntime.channelName);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(container, (call) async => switch (call.method) {
      'state' => 'ready',
      'isRunning' => false,
      'diagnostics' => '',
      _ => null,
    });
    addTearDown(() => messenger.setMockMethodCallHandler(container, null));
    const original = OxAgentSummary(
      id: 'reader',
      name: 'Reader',
      harness: 'codex',
      harnessEndpoint: oxContainerHarnessEndpoint,
      harnessCwd: '/root/workspace/Library',
      harnessModel: 'codex-model',
    );
    providers.upsertAgent(original);
    await pump(tester, HarnessConnectionPage(providers: providers, agentId: original.id));
    await enter(tester, '工作目录', '~/workspace/Field notes');
    final open = find.widgetWithText(OxListTile, 'Ubuntu 容器');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final manage = tester.widget<ContainerManagePage>(find.byType(ContainerManagePage));
    expect(manage.workingDirectory, '~/workspace/Field notes');
    expect(transport.inventories.single.config.usesContainer, isTrue);
    transport.inventories.single.reply.complete(const OxHarnessBackendDiscovery(
      backends: ['codex', 'opencode'],
    ));
    await tester.pumpAndSettle();
    final choice = find.byWidgetPredicate((w) => w is OxButton && w.semanticLabel == '选用 OpenCode');
    await tester.ensureVisible(choice);
    await tester.tap(choice);
    await tester.pumpAndSettle();
    expect(find.byType(ContainerManagePage), findsNothing);
    expect(find.text('在 Ox 中审批工具'), findsOneWidget);
    expect(providers.resolveAgent(original.id).harness, 'codex');
    expect(providers.resolveAgent(original.id).harnessModel, 'codex-model');
    await tap(tester, '保存');
    final saved = providers.resolveAgent(original.id);
    expect(saved.harness, 'opencode');
    expect(saved.harnessCwd, '~/workspace/Field notes');
    expect(saved.harnessModel, isEmpty);
    expect(providers.currentAgent.toJson(), _agent.toJson());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Linux 从 Agent 设置选本机目录、读取 CLI、保存后重开', (tester) async {
    const channel = MethodChannel('orionekox/file_picker');
    final messenger = tester.binding.defaultBinaryMessenger;
    final opens = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      opens.add(call.method);
      return ['/work/自然 手记'];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await pump(tester, HarnessConnectionPage(providers: providers));
    await tap(tester, '本机 Linux');
    expect(find.text('Ubuntu 容器'), findsNothing);
    expect(field('桥接地址'), findsNothing);
    expect(textOf(tester, '工作目录'), isEmpty);
    await tester.ensureVisible(find.byTooltip('选择本机工作目录'));
    await tester.tap(find.byTooltip('选择本机工作目录'));
    await tester.pumpAndSettle();
    expect(opens, ['pickDirectory']);
    expect(transport.paths, isEmpty);
    expect(textOf(tester, '工作目录'), '/work/自然 手记');
    await tester.ensureVisible(find.text('读取已安装 CLI'));
    await tester.tap(find.text('读取已安装 CLI'));
    await tester.pump();
    final request = transport.inventories.single;
    expect(request.config.endpoint, oxDesktopHarnessEndpoint);
    expect(request.config.cwd, '/work/自然 手记');
    expect(request.config.token, isEmpty);
    expect(request.config.customHeaders, isEmpty);
    expect(request.config.keyPool, isEmpty);
    request.reply.complete(const OxHarnessBackendDiscovery(backends: ['opencode']));
    await tester.pumpAndSettle();
    await chooseCli(tester, 'OpenCode');
    final toggle = find.byWidgetPredicate((w) =>
        w is OxSwitch && w.semanticLabel == '在 Ox 中审批工具');
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tap(tester, '保存');
    final saved = providers.currentAgent;
    expect(saved.harnessEndpoint, oxDesktopHarnessEndpoint);
    expect(saved.harnessCwd, '/work/自然 手记');
    expect(saved.harnessPermissionMode, oxOpenCodeApprovalMode);
    expect(saved.harnessToken, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, HarnessConnectionPage(providers: providers));
    expect(textOf(tester, '工作目录'), '/work/自然 手记');
    expect(tester.widget<OxSwitch>(toggle).value, isTrue);
    await tap(tester, '远端主机');
    expect(textOf(tester, '工作目录'), isEmpty);
    expect(textOf(tester, '访问令牌 (token)'), isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('桌面 CLI 清单提示实际版本和最低版本，并保留可用选项', (tester) async {
    const oldKiro = OxHarnessBackendIssue(
      backend: oxKiroHarnessBackend,
      state: 'unsupported_version',
      version: '2.35.0',
      minimumVersion: '2.36.0',
    );
    const signedOut = OxHarnessBackendIssue(
      backend: 'claude',
      state: 'login_required',
      version: '2.1.0',
    );
    const permissionIssue = OxHarnessBackendIssue(
      backend: 'codex',
      state: 'startup_failed',
      reason: 'not_executable',
    );
    await pump(tester, HarnessConnectionPage(providers: providers));
    await tap(tester, '本机 Linux');

    final versionNotice = find.textContaining('Kiro CLI 2.35.0 版本不受支持。');
    final minimumNotice = find.textContaining('请在主机更新至 2.36.0 或更高版本。');
    await discoverClis(tester, [], diagnostics: [oldKiro]);
    expect(versionNotice, findsOneWidget);
    expect(minimumNotice, findsOneWidget);
    expect(find.text('主机上未找到支持的 CLI。'), findsNothing);
    expect(find.bySemanticsLabel('CLI'), findsNothing);
    expect(providers.currentAgent.toJson(), _agent.toJson());

    await discoverClis(
      tester,
      ['opencode', 'claude'],
      diagnostics: [oldKiro, signedOut, permissionIssue],
    );
    expect(minimumNotice, findsOneWidget);
    expect(find.textContaining('claude auth login'), findsNothing);
    await openCliPicker(tester);
    expect(find.text('Kiro CLI'), findsNothing);
    expect(
      tester.widget<OxListTile>(find.widgetWithText(OxListTile, 'Codex').last).subtitle,
      '缺少执行权限',
    );
    final claudeOption = find.widgetWithText(OxListTile, 'Claude Code');
    expect(tester.widget<OxListTile>(claudeOption).subtitle, '待登录');
    await tap(tester, 'Claude Code');
    expect(find.textContaining('Claude Code 2.1.0 待登录。'), findsOneWidget);
    expect(find.textContaining('claude auth login'), findsOneWidget);
    transport.probeResults['claude'] = const OxHarnessHealthResult(
      ok: true,
      message: '',
      capability: OxHarnessCapability(
        harness: 'claude',
        state: OxHarnessCapabilityState.ready,
        authentication: OxHarnessAuthentication.apiKey,
      ),
    );
    await tap(tester, '测试连接');
    expect(find.text('主机 CLI 使用 API key'), findsOneWidget);
    expect(find.textContaining('claude auth login'), findsNothing);
    await chooseCli(tester, 'OpenCode');
    expect(minimumNotice, findsOneWidget);
    await tap(tester, '保存');
    expect(providers.currentAgent.harness, 'opencode');
    expect(providers.currentAgent.harnessEndpoint, oxDesktopHarnessEndpoint);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Windows CLI 扫描与连接测试提示补全启动入口', (tester) async {
    const issue = OxHarnessBackendIssue(
      backend: 'codex',
      state: 'startup_failed',
      reason: 'shell_launcher',
    );
    const message = 'Codex 仅找到 Windows 启动脚本（.cmd、.bat 或 .ps1）。'
        '请在主机修复 CLI 安装，补全程序文件后重试。';
    await pump(tester, HarnessConnectionPage(providers: providers));
    await tap(tester, '本机 Windows');
    await discoverClis(tester, ['opencode'], diagnostics: [issue]);

    final notice = find.text(message);
    expect(notice, findsOneWidget);
    expect(find.text('缺少启动入口'), findsOneWidget);
    expect(find.text('保存配置'), findsOneWidget);
    expect(transport.probes, isEmpty);

    await openCliPicker(tester);
    expect(find.text('OpenCode'), findsOneWidget);
    final codexOption = find.widgetWithText(OxListTile, 'Codex').last;
    expect(
      tester.widget<OxListTile>(codexOption).subtitle,
      '缺少启动入口',
    );
    await tester.ensureVisible(codexOption);
    await tester.tap(codexOption);
    await tester.pumpAndSettle();
    transport.probeResults['codex'] = OxHarnessHealthResult(
      ok: false,
      message: message,
      capability: OxHarnessCapability.failed('codex', message),
    );
    await tap(tester, '测试连接');
    expect(transport.probes.single.usesDesktop, isTrue);
    expect(notice, findsOneWidget);
    expect(find.text('连接失败'), findsOneWidget);
    expect(find.text('保存配置'), findsOneWidget);

    transport.probeResults.remove('codex');
    await discoverClis(tester, ['codex', 'opencode']);
    expect(transport.probes, hasLength(2));
    expect(notice, findsNothing);
    expect(find.text('就绪'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('桌面从 Host 清单选用 Kiro，未登录时显示登录入口', (tester) async {
    const issues = [
      OxHarnessBackendIssue(
        backend: oxKiroHarnessBackend,
        state: 'login_required',
        version: '2.36.0',
      ),
      OxHarnessBackendIssue(backend: 'opencode', state: 'startup_failed'),
    ];
    final login = find.textContaining('kiro-cli login');
    final startupFailed = find.textContaining('OpenCode 启动失败');
    transport.probeResults[oxKiroHarnessBackend] = const OxHarnessHealthResult(
      ok: false,
      message: '请在主机终端运行 kiro-cli login，完成登录后重试。',
      capability: OxHarnessCapability(
        harness: oxKiroHarnessBackend,
        state: OxHarnessCapabilityState.failed,
        authentication: OxHarnessAuthentication.signedOut,
        error: '请在主机终端运行 kiro-cli login，完成登录后重试。',
      ),
    );
    await pump(tester, HarnessConnectionPage(providers: providers));
    await tap(tester, '本机 Linux');
    await tap(tester, '手动选择 CLI');
    await openCliPicker(tester);
    expect(find.text('Kiro CLI'), findsNothing);
    Navigator.of(tester.element(find.text('Codex').last)).pop();
    await tester.pumpAndSettle();

    await discoverClis(tester, ['opencode', 'kiro'], diagnostics: issues);
    expect(login, findsNothing);
    await openCliPicker(tester);
    final openCodeOption = find.widgetWithText(OxListTile, 'OpenCode');
    expect(tester.widget<OxListTile>(openCodeOption).subtitle, '启动失败');
    await tap(tester, 'Kiro CLI');
    expect(transport.probes.single.endpoint, oxDesktopHarnessEndpoint);
    expect(find.text('待登录'), findsOneWidget);
    expect(login, findsOneWidget);
    expect(startupFailed, findsNothing);
    expect(find.textContaining('可在 Ox 中审批工具'), findsNothing);
    expect(find.text('安装 CLI'), findsNothing);
    expect(field('目标 Agent 名称'), findsNothing);
    expect(field('Compact 命令模板'), findsNothing);
    expect(field('指定模型 (model)'), findsOneWidget);

    await tap(tester, '保存配置');
    final saved = providers.currentAgent;
    expect(saved.harness, oxKiroHarnessBackend);
    expect(saved.harnessEndpoint, oxDesktopHarnessEndpoint);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, HarnessConnectionPage(providers: providers));
    expect(find.text('Kiro CLI'), findsOneWidget);
    expect(find.text('待登录'), findsOneWidget);

    await discoverClis(tester, ['opencode', 'kiro'], diagnostics: issues);
    transport.probeResults[oxKiroHarnessBackend] = const OxHarnessHealthResult(
      ok: true,
      message: '',
      capability: OxHarnessCapability(
        harness: oxKiroHarnessBackend,
        state: OxHarnessCapabilityState.ready,
        authentication: OxHarnessAuthentication.signedIn,
      ),
    );
    await tap(tester, '测试连接');
    expect(find.text('主机 CLI 账号已登录'), findsOneWidget);
    expect(login, findsNothing);
    await openCliPicker(tester);
    expect(
      tester
          .widget<OxListTile>(find.widgetWithText(OxListTile, 'OpenCode'))
          .subtitle,
      '启动失败',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, '远端主机');
    expect(startupFailed, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Android 使用远端 Host 的 Kiro，不经过 Ubuntu 安装入口', (tester) async {
    await pump(tester, HarnessConnectionPage(providers: providers));
    await discoverClis(tester, ['kiro']);
    await chooseCli(tester, 'Kiro CLI');
    expect(transport.probes.single.endpoint, _agent.harnessEndpoint);
    expect(find.text('安装 CLI'), findsNothing);
    await tap(tester, '保存');
    final saved = providers.currentAgent;
    expect(saved.harness, oxKiroHarnessBackend);
    expect(saved.harnessEndpoint, _agent.harnessEndpoint);
    expect(saved.harnessCustomHeaders, _agent.harnessCustomHeaders);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('窄窗中单处显示所选 CLI 的启动问题，手动选择仍可保存配置', (tester) async {
    const startupFailure = OxHarnessBackendIssue(
      backend: 'opencode',
      state: 'startup_failed',
      reason: 'exit',
      exitCode: 126,
    );
    providers.upsertAgent(
      _agent.copyWith(
        harness: 'opencode',
        harnessEndpoint: oxDesktopHarnessEndpoint,
      ),
    );
    final platform = tester.binding.platformDispatcher;
    platform.textScaleFactorTestValue = 1.4;
    addTearDown(platform.clearTextScaleFactorTestValue);
    await pump(
      tester,
      Builder(
        builder: (context) => OxButton(
          label: '打开 Harness',
          onPressed: () => Navigator.of(context).push<bool>(
            OxPageRoute<bool>(
              builder: (_) => HarnessConnectionPage(providers: providers),
            ),
          ),
        ),
      ),
      size: const Size(360, 780),
    );
    await tap(tester, '打开 Harness');
    await discoverClis(tester, ['opencode'], diagnostics: [startupFailure]);
    final diagnostic = find.textContaining('退出码 126');
    expect(diagnostic, findsOneWidget);
    expect(find.text('主机 CLI 登录状态未知'), findsNothing);
    expect(find.text('保存后仍需修复并测试连接。'), findsOneWidget);
    expect(find.text('保存'), findsNothing);
    expect(tester.takeException(), isNull);

    await tap(tester, '手动选择 CLI');
    expect(diagnostic, findsOneWidget);
    expect(transport.probes, isEmpty);
    await tap(tester, '保存配置');
    expect(find.byType(HarnessConnectionPage), findsNothing);
    expect(find.text('已保存连接配置。OpenCode 尚未就绪。'), findsOneWidget);
    expect(providers.currentAgent.harnessEndpoint, oxDesktopHarnessEndpoint);
    expect(providers.currentAgent.harnessModel, _agent.harnessModel);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('新探测覆盖旧扫描，重新扫描诊断优先于缓存的就绪结果', (tester) async {
    const discovery = OxHarnessBackendDiscovery(
      backends: ['codex'],
      diagnostics: [
        OxHarnessBackendIssue(backend: 'codex', state: 'startup_failed'),
      ],
    );
    final diagnostic = find.textContaining('Codex 启动失败。');
    await pump(tester, HarnessConnectionPage(providers: providers));
    final read = find.text('读取已安装 CLI');
    await tester.ensureVisible(read);
    await tester.tap(read);
    await tester.pump();
    final testConnection = find.text('测试连接');
    await tester.ensureVisible(testConnection);
    await tester.tap(testConnection);
    await tester.pump();
    transport.inventories.single.reply.complete(discovery);
    await tester.pumpAndSettle();
    expect(diagnostic, findsNothing);
    expect(find.text('就绪'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);

    await discoverClis(
      tester,
      discovery.backends,
      diagnostics: discovery.diagnostics,
    );
    expect(diagnostic, findsOneWidget);
    expect(find.text('就绪'), findsNothing);
    expect(find.text('保存配置'), findsOneWidget);
    transport.probeResults['codex'] = OxHarnessHealthResult(
      ok: false,
      message: '401 令牌被拒',
      capability: OxHarnessCapability.failed('codex', '401 令牌被拒'),
    );
    await tap(tester, '测试连接');
    expect(diagnostic, findsNothing);
    expect(find.text('401 令牌被拒'), findsOneWidget);
    expect(find.text('保存配置'), findsOneWidget);

    transport.probeResults['codex'] = OxHarnessHealthResult(
      ok: true,
      message: '',
      capability: OxHarnessCapability.ready('codex', null),
    );
    final previousProbes = transport.probes.length;
    await discoverClis(tester, ['codex']);
    expect(transport.probes, hasLength(previousProbes + 1));
    expect(find.text('401 令牌被拒'), findsNothing);
    expect(find.text('就绪'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
  });

  testWidgets('旧草稿的探测结果只影响该配置的启动诊断', (tester) async {
    const startupFailure = OxHarnessBackendIssue(
      backend: 'codex',
      state: 'startup_failed',
      reason: 'timeout',
    );
    await pump(tester, HarnessConnectionPage(providers: providers));
    await discoverClis(tester, ['codex'], diagnostics: [startupFailure]);
    final pending = transport.pendingProbes['codex'] =
        Completer<OxHarnessHealthResult>();
    final testConnection = find.text('测试连接');
    await tester.ensureVisible(testConnection);
    await tester.tap(testConnection);
    await tester.pump();
    expect(find.text('测试中'), findsOneWidget);
    await enter(tester, '指定模型 (model)', 'new-model');
    pending.complete(
      OxHarnessHealthResult(
        ok: true,
        message: '',
        capability: OxHarnessCapability.ready('codex', null),
      ),
    );
    await tester.pumpAndSettle();
    final timeout = find.text('版本检查超时');
    expect(timeout, findsOneWidget);
    expect(find.text('保存配置'), findsOneWidget);
    expect(transport.probes.single.model, _agent.harnessModel);
    await tap(tester, '测试连接');
    expect(transport.probes.last.model, 'new-model');
    expect(timeout, findsNothing);
    expect(find.text('就绪'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
  });

  testWidgets('本机目录面板迟到时保留手填值、所选连接与新 Agent', (tester) async {
    const channel = MethodChannel('orionekox/file_picker');
    final replies = <Completer<List<String>?>>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) {
      final reply = Completer<List<String>?>();
      replies.add(reply);
      return reply.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await pump(tester, HarnessConnectionPage(providers: providers));
    await tap(tester, '本机 Linux');
    Future<void> choose() async {
      final button = find.byTooltip('选择本机工作目录');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
    }
    await choose();
    await enter(tester, '工作目录', '/work/手填');
    replies.last.complete(['/wrong/manual']);
    await tester.pumpAndSettle();
    expect(textOf(tester, '工作目录'), '/work/手填');
    await choose();
    await tap(tester, '远端主机');
    replies.last.complete(['/wrong/source']);
    await tester.pumpAndSettle();
    expect(textOf(tester, '工作目录'), isEmpty);
    await tap(tester, '本机 Linux');
    await choose();
    providers.upsertAgent(OxAgentSummary.fromJson({..._agent.toJson(), 'id': 'sketch', 'name': '素描'}));
    providers.setAgent('sketch');
    replies.last.complete(['/wrong/owner']);
    await tester.pumpAndSettle();
    expect(textOf(tester, '工作目录'), _agent.harnessCwd);
    await tap(tester, '本机 Linux');
    await choose();
    final nav = Navigator.of(tester.element(field('工作目录')));
    unawaited(nav.push<void>(MaterialPageRoute(builder: (_) =>
        const Scaffold(body: Text('项目说明')))));
    await tester.pumpAndSettle();
    nav.pop();
    await tester.pumpAndSettle();
    replies.last.complete(['/wrong/closed']);
    await tester.pumpAndSettle();
    expect(textOf(tester, '工作目录'), isEmpty);
    await choose();
    await tester.pumpWidget(const SizedBox());
    replies.last.complete(['/wrong/page']);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(providers.currentAgent.harnessCwd, _agent.harnessCwd);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('导入另一平台的本机地址，明确选本机后启用连接', (tester) async {
    final desktop = oxAvailableLocalHarness == oxDesktopHarnessEndpoint;
    final foreign = desktop ? oxContainerHarnessEndpoint : oxDesktopHarnessEndpoint;
    providers.upsertAgent(_agent.copyWith(harnessEndpoint: foreign));
    await pump(tester, HarnessConnectionPage(providers: providers, preferLocal: true));
    expect(find.text(oxLocalHarnessLabel(foreign)), findsOneWidget);
    expect(find.text('读取已安装 CLI'), findsNothing);
    expect(providers.currentAgent.harnessEndpoint, foreign);
    expect(transport.inventories, isEmpty);
    await tap(tester, oxLocalHarnessLabel(oxAvailableLocalHarness!));
    expect(find.text('读取已安装 CLI'), findsOneWidget);
    expect(textOf(tester, '工作目录'), isEmpty);
    expect(providers.currentAgent.harnessEndpoint, foreign);
    await tap(tester, '保存');
    expect(providers.currentAgent.harnessEndpoint, oxAvailableLocalHarness);
    expect(providers.currentAgent.harnessToken, isEmpty);
  }, variant: TargetPlatformVariant({TargetPlatform.linux, TargetPlatform.android}));

  test('发现结果处理带网络接口的 IPv6 及无效端口', () {
    final scoped = OxDiscoveredHost.fromMap({
      'name': 'Bridge',
      'host': 'fe80::20%wlan0',
      'port': 8765,
    });
    expect(scoped!.endpoint, '[fe80::20%25wlan0]:8765');
    expect(
      OxDiscoveredHost.fromMap({
        'name': 'Bridge',
        'host': 'host.example',
        'port': 70000,
      }),
      isNull,
    );
  });
}
