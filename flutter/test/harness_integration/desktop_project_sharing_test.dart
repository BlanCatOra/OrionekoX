import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/cross_platform/desktop_project_sharing.dart';

const _path = '/ox-0123456789abcdef';
const _https = 'https://desk.example.ts.net:8443$_path';
const _lan = 'http://127.0.0.2:18765';

class _DesktopProviders extends OxAppProviders {
  _DesktopProviders(this.desktopHarnessHost);

  @override
  final OxDesktopHarnessHost desktopHarnessHost;
}

void main() {
  late Directory root, project, other;
  late File requests, endpointReply;
  late OxDesktopHarnessHost host;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox-sharing-test-');
    project = await Directory('${root.path}/project').create();
    other = await Directory('${root.path}/other').create();
    requests = File('${root.path}/requests.jsonl');
    endpointReply = File('${root.path}/endpoint.txt');
    final script = File('${root.path}/bridge.py');
    await script.writeAsString('''
import json, sys
from pathlib import Path

root = Path(__file__).parent
target = root / 'endpoint.txt'
Path(sys.argv[sys.argv.index('--token-file') + 1]).write_text('fixture-owner-token')
print(json.dumps({'port': 12345}), flush=True)
device = {'id': 'oxd_0000000000000001', 'name': '阅读设备'}
if Path(sys.argv[sys.argv.index('--workdir') + 1]).name == 'other':
    device['name'] = '绘图设备'
devices = [device]
active = last = lan = None
for line in sys.stdin:
    req = json.loads(line)
    action = req['action']
    with (root / 'requests.jsonl').open('a') as log:
        log.write(line)
    result = {'ok': True}
    if action == 'share_start_tailscale':
        if set(req) != {'id', 'action', 'port'} or type(req['port']) is not int:
            result = {'ok': False, 'code': 'invalid_request'}
        elif target.exists():
            active = last = target.read_text()
        else:
            result = {'ok': False, 'code': 'tailscale_not_connected'}
    elif action == 'share_start':
        lan = f"http://{req['address']}:{req['port']}"
    elif action in {'share_stop', 'share_stop_tailscale'}:
        active = None
        if action == 'share_stop':
            lan = None
    elif action == 'pair_issue_tailscale' and active:
        result.update(code='483176', expiresInSeconds=300)
    elif action == 'pair_issue_lan' and lan:
        result.update(code='512546', expiresInSeconds=300)
    elif action == 'devices_list':
        result.update(devices=[None] if (root / 'list-unavailable').exists() else devices)
    elif action == 'device_revoke' and req['deviceId'] == device['id']:
        devices = []
    elif action != 'share_status':
        result = {'ok': False, 'code': 'invalid_request'}
    if result['ok'] and action in {'share_start', 'share_start_tailscale', 'share_stop', 'share_stop_tailscale', 'share_status'}:
        result.update(endpoint=lan or active, lastEndpoint='$_lan', lastTailscaleEndpoint=last)
        if lan and active:
            result['tailscaleEndpoint'] = active
    print(json.dumps(dict(result, id=req['id'])), flush=True)
''');
    host = OxDesktopHarnessHost(
      dataDirectory: Directory('${root.path}/state'),
      bridgePath: script.path,
      python: '/usr/bin/python3',
    );
    // 在 widget 测试的虚拟时钟启动前建立进程管道。
    await host.resolve(project.path);
    await host.shareStatus(project.path);
    await host.resolve(other.path);
    await host.shareStatus(other.path);
  });

  tearDown(() async {
    await host.close();
    await root.delete(recursive: true);
  });

  testWidgets(
    '项目同时显示两条共享地址，按选中路线生成邀请和停止共享',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final providers = _DesktopProviders(host);
      addTearDown(providers.dispose);
      providers.upsertAgent(
        OxAgentSummary(
          id: 'project',
          name: '本机项目',
          harness: 'claude',
          harnessEndpoint: oxDesktopHarnessEndpoint,
          harnessCwd: project.path,
        ),
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      void bindOther(Directory directory) => providers.upsertAgent(
        OxAgentSummary(
          id: 'other',
          name: '另一项目',
          harness: 'claude',
          harnessEndpoint: oxDesktopHarnessEndpoint,
          harnessCwd: directory.path,
        ),
      );
      bindOther(other);
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      Future<void> waitFor(Finder target) async {
        for (var i = 0; target.evaluate().isEmpty && i < 200; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(target, findsOneWidget);
      }

      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pump();
      }

      Finder enabledButton(String label) => find.byWidgetPredicate(
        (widget) =>
            widget is OxButton &&
            widget.label == label &&
            widget.onPressed != null,
      );

      List<Map<String, dynamic>> sent() => requests
          .readAsLinesSync()
          .map((line) => jsonDecode(line) as Map<String, dynamic>)
          .toList();

      await tester.pumpWidget(
        OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => OxButton(
                  label: '打开共享',
                  onPressed: () =>
                      showOxDesktopProjectSharing(context, providers, host),
                ),
              ),
            ),
          ),
        ),
      );
      await tap('打开共享');
      await waitFor(find.text(project.path));
      await waitFor(enabledButton('刷新'));
      await tester.pumpAndSettle();
      expect(find.text('网络地址'), findsOneWidget);
      await tap('Tailscale HTTPS');
      expect(find.text('网络地址'), findsNothing);
      expect(
        sent().map((row) => row['action']),
        isNot(contains('share_start_tailscale')),
      );
      await tap('开始共享');
      final starting = find.widgetWithText(OxButton, '开始共享');
      expect(tester.widget<OxButton>(starting).busy, isTrue);
      expect(tester.widget<OxButton>(starting).onPressed, isNull);
      await waitFor(find.text('Tailscale 未连通，请检查登录和设备 DNS。'));

      endpointReply.writeAsStringSync(_https);
      await tap('开始共享');
      await waitFor(enabledButton('生成配对码'));
      expect(find.text(_https), findsOneWidget);
      await tap('生成配对码');
      await waitFor(find.text('483176'));
      await tap('复制配对邀请');
      expect(parseOxHarnessPairingInvite(copied!), (
        endpoint: _https,
        code: '483176',
      ));
      await tap('复制地址');
      expect(copied, _https);
      expect(tester.takeException(), isNull);

      await tester.runAsync(
        () => host.startSharing(project.path, '127.0.0.2', port: 18765),
      );
      await tap('刷新');
      await waitFor(enabledButton('刷新'));
      await tap('局域网');
      await waitFor(find.text(_lan));
      expect(find.text('483176'), findsNothing);
      await tap('生成配对码');
      await waitFor(find.text('512546'));
      await tap('复制配对邀请');
      expect(parseOxHarnessPairingInvite(copied!), (
        endpoint: _lan,
        code: '512546',
      ));
      await tap('Tailscale HTTPS');
      expect(find.text(_https), findsOneWidget);
      expect(find.text('512546'), findsNothing);

      tester.view.physicalSize = const Size(1000, 560);
      await tester.pumpAndSettle();
      await tap('移除');
      await tester.pumpAndSettle();
      final unavailable = File('${root.path}/list-unavailable')..createSync();
      await tap('移除设备');
      await waitFor(enabledButton('刷新'));
      expect(find.text('阅读设备'), findsNothing);
      expect(enabledButton('移除'), findsNothing);
      expect(find.text('0 台'), findsNothing);
      expect(find.text('清单待确认'), findsOneWidget);
      expect(enabledButton('停止共享'), findsOneWidget);
      unavailable.deleteSync();
      await tap('刷新');
      await waitFor(find.text('0 台'));
      await waitFor(enabledButton('停止共享'));
      await tap('停止共享');
      await waitFor(enabledButton('开始共享'));
      expect(find.text('上次共享地址'), findsOneWidget);
      expect(find.text(_https), findsOneWidget);
      expect(find.text('483176'), findsNothing);
      expect(find.text('复制配对邀请'), findsNothing);
      await tap('局域网');
      expect(find.text(_lan), findsOneWidget);
      expect(enabledButton('停止共享'), findsOneWidget);
      expect(find.text('512546'), findsOneWidget);
      await tap('Tailscale HTTPS');
      expect(find.text(_https), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tap('本机项目');
      await tester.pumpAndSettle();
      await tester.tap(find.text('另一项目').last);
      await tester.pump();
      await waitFor(find.text('绘图设备'));
      expect(find.text('阅读设备'), findsNothing);
      await tap('移除');
      await tester.pumpAndSettle();
      bindOther(project);
      await tap('移除设备');
      await waitFor(find.text('项目已切换，请刷新设备清单。'));
      expect(enabledButton('移除'), findsNothing);
      await tap('刷新');
      await waitFor(find.text('0 台'));
      expect(find.text('绘图设备'), findsNothing);
      final starts = sent().where(
        (row) => row['action'] == 'share_start_tailscale',
      );
      expect(starts.map((row) => row['port']), [0, 0]);
      expect(
        sent()
            .where((row) => row['action'] == 'device_revoke')
            .single['deviceId'],
        'oxd_0000000000000001',
      );
      expect(
        sent().where((row) => row['action'] == 'share_stop_tailscale'),
        hasLength(1),
      );
      expect(
        sent()
            .map((row) => row['action'] as String)
            .where((action) => action.startsWith('pair_issue_')),
        ['pair_issue_tailscale', 'pair_issue_lan'],
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !Platform.isLinux,
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  test('只接受有效的 Tailscale 共享地址并分开读取两类历史地址', () async {
    const invalid = [
      'http://desk.example.ts.net:8443$_path',
      'https://127.0.0.1:8443$_path',
      'https://desk_.example.ts.net:8443$_path',
      'https://desk.example.ts.net:65536$_path',
      'https://desk.example.ts.net:8443/ox-0123456789abcdef/other',
      'https://desk.example.ts.net:8443$_path?code=483176',
    ];
    for (final url in invalid) {
      await endpointReply.writeAsString(url);
      await expectLater(
        host.startTailscaleSharing(project.path),
        throwsA(isA<OxHarnessException>()),
      );
      final status = await host.shareStatus(project.path);
      expect(status.endpoint, isNull);
      expect(status.lastTailscaleEndpoint, isNull);
      expect(status.lastEndpoint, Uri.parse(_lan));
    }
    const defaultPort = 'https://desk.example.ts.net$_path';
    await endpointReply.writeAsString(defaultPort);
    expect(
      await host.startTailscaleSharing(project.path, port: 443),
      Uri.parse(defaultPort),
    );
    await host.stopSharing(project.path);
    final stopped = await host.shareStatus(project.path);
    expect(stopped.lanEndpoint, isNull);
    expect(stopped.tailscaleEndpoint, isNull);
    expect(stopped.lastEndpoint, Uri.parse(_lan));
    expect(stopped.lastTailscaleEndpoint, Uri.parse(defaultPort));
    final another = await Directory('${root.path}/another').create();
    expect(
      (await host.shareStatus(another.path)).lastTailscaleEndpoint,
      isNull,
    );
  }, skip: !Platform.isLinux);
}
