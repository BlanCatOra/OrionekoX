import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import '../data_migration/synthetic_keyed_vault.dart';

class _LocalHttp extends HttpOverrides {}

Future<void> _waitFor(bool Function() ready) async {
  final limit = DateTime.now().add(const Duration(seconds: 7));
  while (!ready() && DateTime.now().isBefore(limit)) {
    await Future<void>.delayed(const Duration(milliseconds: 15));
  }
  expect(ready(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final root = Platform.environment['OX_RESTART_FIXTURE'];
  test(
    '远端轮次在进程重启后继续原回复',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final persistence = await OxPersistenceService.create(
        overrideFilePath: '$root/state.json',
        vaultClient: SyntheticKeyedVault(),
      );
      final providers = OxAppProviders(persistence: persistence)
        ..restoreFromDisk();
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      final phase = Platform.environment['OX_RESTART_PHASE'];
      if (phase == 'send' || phase == 'stop') {
        await providers.saveAgent(
          OxAgentSummary(
            id: 'fixture',
            name: 'Fixture',
            harness: 'claude',
            harnessCwd: root!,
            harnessEndpoint: Platform.environment['OX_RESTART_URL']!,
            harnessToken: Platform.environment['OX_RESTART_TOKEN']!,
          ),
        );
        providers.upsertAgent(const OxAgentSummary(id: 'other', name: 'Other'));
        runtime.createSession('原会话', agentId: 'fixture');
        final owner = runtime.activeSessionId;
        expect(await runtime.sendMessageWithActiveConfig('唯一输入'), isTrue);
        await _waitFor(() => runtime.messages.last.toolChain.isNotEmpty);
        File('$root/trace-id')
            .writeAsStringSync(runtime.messages.last.toolChain.single.id);
        runtime.checkpointActiveReply();
        if (phase == 'stop') runtime.stopStream();
        runtime.createSession('另一条会话', agentId: 'other');
        File('$root/owner').writeAsStringSync(owner);
        File('$root/ready').writeAsStringSync('$pid');
        await Completer<void>().future;
      } else {
        final owner = File('$root/owner').readAsStringSync();
        if (phase == 'finished') {
          expect(runtime.activeSessionId, owner);
        } else {
          expect(runtime.activeSessionId, isNot(owner));
          expect(runtime.messages, isEmpty);
        }
        if (phase == 'skip' || phase == 'failed') {
          await _waitFor(() => runtime.phase == OxStreamPhase.idle);
          final reply = runtime.messagesOf(owner).lastOrNull;
          if (reply != null) {
            expect(
              reply.deliveryState,
              phase == 'failed' ? 'failed' : 'interrupted',
            );
            expect(reply.text, '起始');
            if (phase == 'failed') {
              expect(reply.harnessError, isNotEmpty);
              final disk = persistence.loadSync()['chatMessages'][owner].last;
              expect(disk['harnessError'], reply.harnessError);
            }
          }
        } else {
          if (phase == 'answered') {
            runtime.switchSession(owner);
            var offered = false;
            runtime.addListener(() {
              if (runtime.harnessApprovalFor(runtime.messages.last.id) !=
                  null) {
                offered = true;
              }
            });
            await _waitFor(() => runtime.messages.last.deliveryState == 'sent');
            expect(offered, isFalse);
          }
          if (phase == 'restore') {
            runtime.switchSession(owner);
            await _waitFor(
              () =>
                  runtime.harnessApprovalFor(runtime.messages.last.id) != null,
            );
            final approval = runtime.harnessApprovalFor(
              runtime.messages.last.id,
            )!;
            expect(approval.detail, 'fixture.txt');
            runtime.resolveApproval(
              runtime.messages.last.id,
              OxApprovalStatus.approved,
            );
            await _waitFor(() => runtime.messages.last.deliveryState == 'sent');
          }
          final replies = runtime.messagesOf(owner);
          expect(replies.map((m) => m.isUser), [true, false]);
          final reply = replies.last;
          expect(reply.deliveryState, 'sent');
          expect(reply.text, '起始完成');
          expect(reply.toolChain.single.callId, 'call-1');
          expect(
            reply.toolChain.single.id,
            File('$root/trace-id').readAsStringSync(),
          );
          expect(
            reply.toolChain.single.resolvedOutcome,
            OxToolCallOutcome.success,
          );
          expect(reply.harnessEvents.map((e) => e['type']), [
            'tool_call',
            'tool_result',
          ]);
          expect(reply.approvalStatus, OxApprovalStatus.approved);
          expect(reply.thinkingText, '推理');
          expect(reply.nativeSession, 'native-fixture');
        }
        final state =
            jsonDecode(File('$root/state.json').readAsStringSync()) as Map;
        expect(state['chatHarnessReplay'], isNull);
        runtime.dispose();
        providers.dispose();
      }
    }, _LocalHttp()),
    skip: root == null ? '由 tools/check_harness_restart.py 驱动运行' : false,
  );
}
