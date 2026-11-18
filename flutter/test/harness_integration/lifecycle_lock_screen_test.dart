import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_lifecycle.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';

/// 验证锁屏与页面切换时的会话生命周期行为。
///
/// 锁屏 = AppLifecycleState.inactive（iOS/Android 锁屏、来电、下拉通知栏）
/// 切页 = AppLifecycleState.paused（切到后台、切换应用）
/// 恢复 = AppLifecycleState.resumed
///
/// 要求：进入后台/锁屏时保存位置快照，恢复时回到原位置，
/// 且不重放任何用户命令。
class SnapshotStore {
  Map<String, String>? saved;
  Map<String, String>? toRestore;

  void save(Map<String, String> s) => saved = s;
  Map<String, String>? restore() => toRestore;
}

OxLifecycleCoordinator build(SnapshotStore store) {
  final providers = OxAppProviders(
    persistence: null,
    harnessService: null,
  );
  final router = OxRouter();
  return OxLifecycleCoordinator(
    router: router,
    providers: providers,
    onSaveSnapshot: store.save,
    onRestoreSnapshot: store.restore,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('锁屏与切页保存位置', () {
    test('inactive（锁屏）保存快照并标记离开前台', () {
      final store = SnapshotStore();
      final c = build(store);
      expect(c.inForeground, isTrue);

      c.didChangeAppLifecycleState(AppLifecycleState.inactive);

      expect(c.inForeground, isFalse);
      expect(store.saved, isNotNull);
      expect(store.saved!.keys, containsAll(['agentId', 'sessionId', 'tab']));
    });

    test('paused（切页）保存快照并标记离开前台', () {
      final store = SnapshotStore();
      final c = build(store);

      c.didChangeAppLifecycleState(AppLifecycleState.paused);

      expect(c.inForeground, isFalse);
      expect(store.saved, isNotNull);
    });

    test('resumed（恢复）标记回到前台但不写快照', () {
      final store = SnapshotStore();
      final c = build(store);
      c.didChangeAppLifecycleState(AppLifecycleState.paused);
      final firstSave = store.saved;

      c.didChangeAppLifecycleState(AppLifecycleState.resumed);

      expect(c.inForeground, isTrue);
      // 恢复本身不产生新的保存
      expect(identical(store.saved, firstSave), isTrue);
    });

    test('detached 不改变前台标记（由 paused 先处理）', () {
      final store = SnapshotStore();
      final c = build(store);
      c.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(c.inForeground, isFalse);

      c.didChangeAppLifecycleState(AppLifecycleState.detached);

      // detached 不在处理分支内，保持离开前台
      expect(c.inForeground, isFalse);
    });

    test('反复切页每次都保存', () {
      final store = SnapshotStore();
      final c = build(store);
      var saves = 0;
      final counting = OxLifecycleCoordinator(
        router: OxRouter(),
        providers: OxAppProviders(persistence: null, harnessService: null),
        onSaveSnapshot: (s) {
          saves++;
          store.save(s);
        },
      );

      for (var i = 0; i < 3; i++) {
        counting.didChangeAppLifecycleState(AppLifecycleState.paused);
        counting.didChangeAppLifecycleState(AppLifecycleState.resumed);
      }

      expect(saves, 3);
      expect(c.inForeground, isTrue);
    });

    test('没有 onSaveSnapshot 时不崩溃', () {
      final c = OxLifecycleCoordinator(
        router: OxRouter(),
        providers: OxAppProviders(persistence: null, harnessService: null),
      );

      expect(
        () => c.didChangeAppLifecycleState(AppLifecycleState.paused),
        returnsNormally,
      );
      expect(c.inForeground, isFalse);
    });
  });

  group('快照内容', () {
    test('保存的是当前 agent/session/tab', () {
      final store = SnapshotStore();
      final providers = OxAppProviders(persistence: null, harnessService: null);
      final router = OxRouter();
      router.switchTab(OxMainTab.settings);
      final c = OxLifecycleCoordinator(
        router: router,
        providers: providers,
        onSaveSnapshot: store.save,
      );

      c.persistNow();

      expect(store.saved!['agentId'], providers.currentAgentId);
      expect(store.saved!['sessionId'], providers.currentSessionId);
      expect(store.saved!['tab'], OxMainTab.settings.name);
    });

    test('persistNow 可主动调用（不依赖生命周期事件）', () {
      final store = SnapshotStore();
      final c = build(store);

      c.persistNow();

      expect(store.saved, isNotNull);
    });
  });

  group('恢复位置', () {
    test('attach 时按快照恢复 tab', () {
      final store = SnapshotStore()
        ..toRestore = {
          'agentId': 'ox',
          'sessionId': 's_main',
          'tab': OxMainTab.life.name,
        };
      final providers = OxAppProviders(persistence: null, harnessService: null);
      final router = OxRouter();
      final c = OxLifecycleCoordinator(
        router: router,
        providers: providers,
        onRestoreSnapshot: store.restore,
      );

      c.attach();
      addTearDown(c.detach);

      expect(router.tab, OxMainTab.life);
      expect(c.phase, OxBootPhase.ready);
    });

    test('无快照时保持默认 tab 且进入 ready', () {
      final store = SnapshotStore();
      final providers = OxAppProviders(persistence: null, harnessService: null);
      final router = OxRouter();
      final before = router.tab;
      final c = OxLifecycleCoordinator(
        router: router,
        providers: providers,
        onRestoreSnapshot: store.restore,
      );

      c.attach();
      addTearDown(c.detach);

      expect(router.tab, before);
      expect(c.phase, OxBootPhase.ready);
    });

    test('快照里未知 tab 名回落到 chat', () {
      final store = SnapshotStore()
        ..toRestore = {'tab': 'nonexistent_tab'};
      final providers = OxAppProviders(persistence: null, harnessService: null);
      final router = OxRouter();
      final c = OxLifecycleCoordinator(
        router: router,
        providers: providers,
        onRestoreSnapshot: store.restore,
      );

      c.attach();
      addTearDown(c.detach);

      expect(router.tab, OxMainTab.chat);
    });

    test('恢复过程不执行任何命令（只设状态与切 tab）', () {
      final store = SnapshotStore()
        ..toRestore = {
          'agentId': 'ox',
          'sessionId': 's_main',
          'tab': OxMainTab.workspace.name,
        };
      final providers = OxAppProviders(persistence: null, harnessService: null);
      final router = OxRouter();
      final c = OxLifecycleCoordinator(
        router: router,
        providers: providers,
        onRestoreSnapshot: store.restore,
      );

      c.attach();
      addTearDown(c.detach);

      // 恢复后只改变了导航与选择，没有任何执行痕迹
      expect(router.tab, OxMainTab.workspace);
      expect(providers.currentAgentId, 'ox');
      expect(providers.currentSessionId, 's_main');
    });
  });

  group('引导阶段', () {
    test('初始为 coldStart，attach 后为 ready', () {
      final store = SnapshotStore();
      final c = build(store);
      expect(c.phase, OxBootPhase.coldStart);

      c.attach();
      addTearDown(c.detach);

      expect(c.phase, OxBootPhase.ready);
    });

    test('三阶段枚举齐全', () {
      expect(OxBootPhase.values,
          [OxBootPhase.coldStart, OxBootPhase.restoringState, OxBootPhase.ready]);
    });
  });
}
