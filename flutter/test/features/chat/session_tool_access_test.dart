import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/session_settings_page.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/tools/ox_phone_system_tool.dart';

void main() {
  testWidgets('会话权限独立，可恢复跟随默认', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.reset);
    final providers = OxAppProviders()..ensureBuiltinTools();
    addTearDown(providers.dispose);
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    final a = runtime.createSession('甲');
    final b = runtime.createSession('乙', select: false);
    Future<void> mount() async {
      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: MaterialApp(
              home: SessionSettingsPage(
                key: ValueKey(runtime.activeSessionId),
                providers: providers,
                runtime: runtime,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(String label) async {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await mount();
    await tap('只读');
    expect(providers.sessionToolMode(a.id), OxToolPermissionMode.readOnly);
    expect(providers.sessionToolMode(b.id), isNull);
    expect(providers.toolPermissionMode, OxToolPermissionMode.workspaceFull);
    providers.updatePermExecCmd(false);
    await tap('完全');
    expect(find.text('终端命令已关闭'), findsOneWidget);
    await tap('全局权限');
    expect(find.text('工具权限等级'), findsOneWidget);
    providers.updatePermExecCmd(true);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('终端命令已关闭'), findsNothing);
    expect(providers.automaticToolsFor(a.agentId, sessionId: a.id), isTrue);
    expect(providers.automaticToolsFor(a.agentId, sessionId: b.id), isFalse);
    await tap('跟随全局 · 工作区内完全');
    expect(providers.sessionToolMode(a.id), isNull);
    await tap('自定义');
    expect(find.text("应用到此会话").hitTestable(), findsOneWidget);
    await tap('应用到此会话');
    expect(
      providers.sessionToolProfile(a.id)!.allowedPermissions,
      contains('fs_read'),
    );
    expect(providers.customPermissionProfiles, isEmpty);
    runtime.deleteSession(a.id);
    expect(providers.sessionToolMode(a.id), isNull);
    expect(providers.sessionToolMode(b.id), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('按发起会话检查可见性、自动批准和手动批准', () async {
    final p = OxAppProviders()..ensureBuiltinTools();
    addTearDown(p.dispose);
    final agent = p.activeAgentById(p.currentAgentId)!;
    const tool = OxToolSpec(
      name: 'test_write',
      description: 'Write',
      source: OxToolSource.builtin,
    );
    p.toolRegistry.upsert(tool);
    var calls = 0;
    p.toolExecutor.registerHandler(tool.name, (_) async => '${++calls}');
    p.setToolPermissionMode(OxToolPermissionMode.full);
    p.setSessionToolMode('a', agent.id, OxToolPermissionMode.readOnly);
    p.setSessionToolMode('c', agent.id, OxToolPermissionMode.workspaceFull);
    Future<bool> call(String sid, bool confirmed) async =>
        (await p.toolExecutor.execute(
          callId: 'call',
          toolName: tool.name,
          confirmed: confirmed,
          context: (agentId: agent.id, sessionId: sid),
        )).ok;
    final read = p.toolsForAgent(agent, sessionId: 'a').map((t) => t.name);
    expect(read, contains('workspace_read'));
    for (final name in [
      'workspace_write',
      'memory_add',
      'shell_exec',
      tool.name,
    ]) {
      expect(read, isNot(contains(name)));
    }
    expect(await call('a', true), isFalse);
    expect(await call('b', false), isTrue);
    expect(await call('c', false), isFalse);
    expect(await call('c', true), isTrue);
    expect(calls, 2);
    p.setSessionToolMode('a', agent.id, OxToolPermissionMode.full);
    p.setToolPermissionMode(OxToolPermissionMode.readOnly);
    expect(await call('a', false), isTrue);
    expect(await call('b', true), isFalse);
    expect(
      p.toolsForAgent(agent, sessionId: 'a').map((t) => t.name),
      isNot(contains('web_search')),
    );
    p.toolRegistry.setEnabled(tool.name, false);
    expect(await call('a', true), isFalse);
    expect(calls, 3);
  });

  test('冷开保留会话授权与系统例外，新 Agent 和工具版本不继承', () async {
    final dir = await Directory.systemTemp.createTemp('session-policy-');
    addTearDown(() => dir.delete(recursive: true));
    final storage = OxPersistenceService(filePath: '${dir.path}/state.json');
    final p = OxAppProviders(persistence: storage);
    const phone = OxToolSpec(
      name: 'phone_system',
      description: 'Phone',
      source: OxToolSource.builtin,
    );
    p.toolRegistry.upsert(phone);
    final id = p.currentAgentId;
    p.setSessionToolMode('a', id, OxToolPermissionMode.full);
    p.setSessionToolMode(
      'c',
      id,
      OxToolPermissionMode.custom,
      profile: const OxCustomPermissionProfile(
        id: 'c',
        name: 'files',
        allowedPermissions: ['fs_read'],
      ),
    );
    final exceptions = OxPhoneSystemApproval.values;
    p.setPhoneSystemApproval(id, exceptions.first, OxToolPolicy.ask);
    p.dispose();
    final restored = OxAppProviders(persistence: storage)..restoreFromDisk();
    addTearDown(restored.dispose);
    restored.toolRegistry.upsert(phone);
    expect(restored.sessionToolProfile('c')!.allowedPermissions, ['fs_read']);
    expect(restored.hasFullToolGrant(id, phone, sessionId: 'a'), isTrue);
    expect(restored.hasFullToolGrant(id, phone, sessionId: 'b'), isFalse);
    expect(restored.automaticToolsFor('other', sessionId: 'a'), isFalse);
    expect(
      restored.phoneSystemApprovalFor(id, exceptions.first, sessionId: 'a'),
      OxToolPolicy.ask,
    );
    expect(
      restored.phoneSystemApprovalFor(id, exceptions.last, sessionId: 'a'),
      OxToolPolicy.auto,
    );
    restored.toolRegistry.upsert(phone.copyWith(server: 'new'));
    expect(restored.hasFullToolGrant(id, phone, sessionId: 'a'), isFalse);
  });

  test('工具等待时撤回该会话的许可，不执行后续操作', () async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    final owner = (agentId: app.currentAgentId, sessionId: 'pending');
    const tool = OxToolSpec(
      name: 'test_update',
      description: 'Update',
      source: OxToolSource.builtin,
    );
    app.toolRegistry.upsert(tool);
    final entered = Completer<void>();
    final resume = Completer<void>();
    var changed = false;
    app.toolExecutor.registerCancellableLocalHandler(tool.name, (
      _,
      _,
      _,
      check,
      _,
    ) async {
      entered.complete();
      await resume.future;
      check();
      changed = true;
      return (text: 'ok', memorySources: null, image: null);
    });
    app.setSessionToolMode(
      owner.sessionId,
      owner.agentId,
      OxToolPermissionMode.full,
    );
    final result = app.toolExecutor.execute(
      callId: 'pending',
      toolName: tool.name,
      context: owner,
    );
    await entered.future.timeout(const Duration(seconds: 2));
    app.setSessionToolMode(
      owner.sessionId,
      owner.agentId,
      OxToolPermissionMode.readOnly,
    );
    resume.complete();
    expect((await result).ok, isFalse);
    expect(changed, isFalse);
  });

  test('手动关闭的全局开关跨等级和重开保持，重新开启后恢复', () async {
    final dir = await Directory.systemTemp.createTemp('tool-switches-');
    addTearDown(() => dir.delete(recursive: true));
    final store = OxPersistenceService(filePath: '${dir.path}/state.json');
    final p = OxAppProviders(persistence: store)..ensureBuiltinTools();
    final id = p.currentAgentId;
    p.updatePermNetAccess(false);
    p.updatePermExecCmd(false);
    p.updatePermFsWrite(false);
    p.setToolPermissionMode(OxToolPermissionMode.full);
    p.setSessionToolMode('s', id, OxToolPermissionMode.full);
    expect(p.toolBlocksFor('s'), ['外部网络', '工作区写入', '终端命令']);
    p.dispose();
    final app = OxAppProviders(persistence: store)
      ..restoreFromDisk()
      ..ensureBuiltinTools();
    addTearDown(app.dispose);
    expect(app.toolBlocksFor('s'), hasLength(3));
    final agent = app.activeAgentById(id)!;
    Set<String> allowed() =>
        app.toolsForAgent(agent, sessionId: 's').map((s) => s.name).toSet();
    expect(allowed(), isNot(contains('shell_exec')));
    expect(allowed(), isNot(contains('workspace_write')));
    app.updatePermExecCmd(true);
    expect(allowed(), contains('shell_exec'));
    expect(allowed(), isNot(contains('workspace_write')));
    app.updatePermNetAccess(true);
    app.updatePermFsWrite(true);
    expect(app.toolBlocksFor('s'), isEmpty);
    expect(allowed(), contains('workspace_write'));
  });
}
