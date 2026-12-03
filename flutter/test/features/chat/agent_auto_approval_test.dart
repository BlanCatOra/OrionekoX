import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_phone_system_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

void main() {
  test('full approval follows the selected agent and registered tool', () async {
    final p = OxAppProviders();
    addTearDown(p.dispose);
    final id = p.currentAgentId;
    p.upsertAgent(const OxAgentSummary(id: 'other', name: 'Other', providerId: '', model: ''));
    const tool = OxToolSpec(name: 'probe', description: 'Read', source: OxToolSource.builtin);
    p.toolRegistry.upsert(tool);
    p.toolExecutor.registerHandler(tool.name, (_) async => 'ok');
    Future<bool> asks(String owner) async => (await p.toolExecutor.execute(
      callId: 'one', toolName: tool.name, context: (agentId: owner, sessionId: 's'),
    )).needsConfirmation;
    expect(await asks(id), isTrue);
    p.setToolPermissionMode(OxToolPermissionMode.full, agentId: id);
    expect(await asks(id), isFalse);
    expect(await asks('other'), isTrue);
    p.toolRegistry.setEnabled(tool.name, false);
    expect(p.hasFullToolGrant(id, tool), isFalse);
    p.toolRegistry.upsert(tool.copyWith(server: 'changed'));
    expect(await asks(id), isTrue);
    p.toolRegistry.upsert(tool);
    p.setAutomaticTools(id, false);
    expect(await asks(id), isTrue);
    p.setAutomaticTools(id, true);
    p.setToolPermissionMode(OxToolPermissionMode.workspaceFull);
    expect(await asks(id), isTrue);
  });

  test('full permission and phone exceptions survive restart', () async {
    final temp = await Directory.systemTemp.createTemp('approval-');
    addTearDown(() => temp.delete(recursive: true));
    final storage = OxPersistenceService(filePath: '${temp.path}/state.json');
    final p = OxAppProviders(persistence: storage);
    final id = p.currentAgentId;
    const tool = OxToolSpec(name: 'phone_system', description: 'System', source: OxToolSource.builtin);
    p.toolRegistry.upsert(tool);
    final groups = OxPhoneSystemApproval.values;
    p.setPhoneSystemApproval(id, groups.first, OxToolPolicy.deny);
    p.setToolPermissionMode(OxToolPermissionMode.full);
    p.setPhoneSystemApproval(id, groups[1], OxToolPolicy.ask);
    p.persistNow();
    p.dispose();
    final restored = OxAppProviders(persistence: storage)..restoreFromDisk();
    addTearDown(restored.dispose);
    restored.toolRegistry.upsert(tool);
    expect(restored.automaticToolsFor(id), isTrue);
    expect(restored.phoneSystemApprovalFor(id, groups.first), OxToolPolicy.deny);
    expect(restored.phoneSystemApprovalFor(id, groups[1]), OxToolPolicy.ask);
    expect(restored.phoneSystemApprovalFor(id, groups.last), OxToolPolicy.auto);
  });
}
