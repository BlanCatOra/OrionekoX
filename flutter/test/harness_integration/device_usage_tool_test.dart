import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/device_usage/ox_device_usage_platform.dart';
import 'package:orionekox/core/services/device_usage/ox_device_usage_sharing.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

const _selectedPackage = 'org.example.reader';
const _otherPackage = 'org.example.samples';
const _selectedLabel = 'Archive reader';
const _otherLabel = 'Samples';
const _owner = 'reader';
const _timeout = Duration(seconds: 5);

class _DeviceUsage extends OxDeviceUsagePlatform {
  final checking = Completer<void>();
  final ready = Completer<OxDeviceUsageStatus>();
  var reads = 0;

  @override
  Future<OxDeviceUsageApps> listApps() async => const OxDeviceUsageApps(
    status: OxDeviceUsageStatus.available,
    apps: [
      OxDeviceUsageApp(packageName: _selectedPackage, label: _selectedLabel),
      OxDeviceUsageApp(packageName: _otherPackage, label: _otherLabel),
    ],
  );

  @override
  Future<OxDeviceUsageToday> queryToday(Iterable<String> apps) async {
    expect(apps, [_selectedPackage]);
    reads++;
    return OxDeviceUsageToday(
      status: OxDeviceUsageStatus.available,
      windowStart: DateTime(2026, 1, 8),
      windowEnd: DateTime(2026, 1, 8, 12),
      foregroundByPackage: const {
        _selectedPackage: Duration(minutes: 17),
        _otherPackage: Duration(minutes: 27),
      },
    );
  }

  @override
  Future<OxDeviceUsageStatus> status() {
    if (!checking.isCompleted) checking.complete();
    return ready.future;
  }
}

void main() {
  for (final revoke in ['none', 'selection', 'system']) {
    test('设备时长续轮复核本机授权（$revoke）', () async {
      final directory = await Directory.systemTemp.createTemp('ox_usage_');
      addTearDown(() => directory.delete(recursive: true));
      final api = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => api.close(force: true));
      final requests = <Map<String, dynamic>>[];
      api.listen((request) async {
        requests.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        final first = requests.length == 1;
        final delta = first
            ? {
                'tool_calls': [
                  {
                    'index': 0,
                    'id': 'usage',
                    'type': 'function',
                    'function': {
                      'name': oxDeviceUsageToolName,
                      'arguments': '{}',
                    },
                  },
                ],
              }
            : {'content': '已核对今日的阅读时间。'};
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
        request.response.write(
          'data: ${jsonEncode({
            'choices': [
              {'delta': delta, 'finish_reason': first ? 'tool_calls' : 'stop'},
            ],
          })}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      late final OxAppProviders app;
      final system = _DeviceUsage();
      final sharing = OxDeviceUsageSharing(
        platform: system,
        isAgentActive: (id) => app.activeAgentById(id) != null,
        resolveDirectory: () async => directory.path,
      );
      app = OxAppProviders(providedDeviceUsage: sharing)..ensureBuiltinTools();
      addTearDown(app.dispose);
      app.upsertProvider(
        OxProviderConfig(
          id: 'fixture',
          name: 'Local model',
          models: const ['research'],
          selectedModel: 'research',
          endpoint: 'http://127.0.0.1:${api.port}/v1',
        ),
      );
      for (final id in [_owner, 'other']) {
        app.upsertAgent(
          OxAgentSummary(
            id: id,
            name: id,
            providerId: 'fixture',
            model: 'research',
          ),
        );
      }
      await sharing.saveSelection(_owner, {_selectedPackage});
      app.toolRegistry.setPolicy(oxDeviceUsageToolName, OxToolPolicy.auto);
      expect(
        app
            .toolsForAgent(app.activeAgentById('other')!)
            .map((tool) => tool.name),
        isNot(contains(oxDeviceUsageToolName)),
      );
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      )..createSession('Archive', agentId: _owner);
      addTearDown(chat.dispose);

      expect(
        await chat.sendMessageWithActiveConfig('读取今日使用时长。').timeout(_timeout),
        isTrue,
      );
      final reply = chat.messages.last;
      expect(reply.approvalStatus, OxApprovalStatus.pending);
      expect(system.reads, 0);
      expect(jsonEncode(requests.single), contains(oxDeviceUsageToolName));
      expect(jsonEncode(requests.single), isNot(contains(_selectedLabel)));

      final done = Completer<void>();
      void observe() {
        if (reply.deliveryState != 'streaming' && !done.isCompleted) {
          done.complete();
        }
      }

      chat.addListener(observe);
      try {
        chat.resolveApproval(reply.id, OxApprovalStatus.approved);
        await system.checking.future.timeout(_timeout);
        expect(await sharing.lastRead(_owner), isNotNull);
        if (revoke == 'selection') await sharing.saveSelection(_owner, {});
        system.ready.complete(
          revoke == 'system'
              ? OxDeviceUsageStatus.permissionRequired
              : OxDeviceUsageStatus.available,
        );
        await done.future.timeout(_timeout);
      } finally {
        chat.removeListener(observe);
        if (!system.ready.isCompleted) {
          system.ready.complete(OxDeviceUsageStatus.unavailable);
        }
      }

      expect(system.reads, 1);
      expect(
        reply.toolChain.single.outputSummary,
        isNot(contains(_selectedLabel)),
      );
      if (revoke == 'none') {
        expect(requests, hasLength(2));
        final message = (requests.last['messages'] as List).last as Map;
        expect(jsonDecode(message['content'] as String), {
          'date': '2026-01-08',
          'apps': [
            {'label': _selectedLabel, 'foreground_seconds': 1020},
          ],
        });
        expect(jsonEncode(requests.last), isNot(contains(_selectedPackage)));
        expect(jsonEncode(requests.last), isNot(contains(_otherLabel)));
        expect(reply.deliveryState, 'sent');
      } else {
        expect(requests, hasLength(1));
        expect(reply.deliveryState, 'failed');
      }
      await sharing.clearReadHistory(_owner);
      expect(await sharing.lastRead(_owner), isNull);
    });
  }
}
