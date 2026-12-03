import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/appearance/widgets/typography_motion_panel.dart';
import 'package:orionekox/main.dart';

import '../data_migration/synthetic_keyed_vault.dart';

void main() {
  late Directory dir;
  OxPersistenceService storage() =>
      OxPersistenceService(filePath: '${dir.path}/state.json');
  OxAppProviders openProviders() => OxAppProviders(persistence: storage());

  setUp(() => dir = Directory.systemTemp.createTempSync('ox_motion_'));
  tearDown(() => dir.deleteSync(recursive: true));

  const personal = OxMotionConfig(
    enabled: false,
    durationScale: 1.5,
    hapticsEnabled: false,
  );

  test('使用内置主题时从状态文件恢复动效和触感', () {
    final first = openProviders()..restoreFromDisk();
    first.updateMotion(personal);
    first.dispose();

    final restarted = openProviders()..restoreFromDisk();
    addTearDown(restarted.dispose);
    expect(restarted.motion, personal);
    expect(restarted.themeSkinService.hasSavedCustomSkin, isFalse);
  });

  test('更新单项偏好保留其他磁盘字段，损坏或读取失败时保留原文件', () {
    final state = File(storage().filePath);
    const other = {
      'userNickname': '示例',
      'unknown': [1, 2],
    };
    state.writeAsStringSync(jsonEncode(other));
    final fresh = openProviders();
    addTearDown(fresh.dispose);
    expect(fresh.updateMotion(personal), isTrue);
    final saved = jsonDecode(state.readAsStringSync()) as Map;
    expect(saved..remove('motion'), other);
    for (final invalid in ['', '[1,2]', '{"motion":']) {
      state.writeAsStringSync(invalid);
      expect(fresh.updateMotion(const OxMotionConfig()), isFalse);
      expect(fresh.motion, personal);
      expect(state.readAsStringSync(), invalid);
    }
    state.deleteSync();
    Directory(state.path).createSync();
    expect(fresh.updateMotion(const OxMotionConfig()), isFalse);
    expect(Directory(state.path).existsSync(), isTrue);
  });

  test('只有旧外观文件时同步与异步启动都能恢复动效', () async {
    final oldSkin = OxThemeSkinService.withRoot(dir);
    expect(
      oldSkin
          .saveCommitted(
            variant: OxThemeVariant.paperInk,
            config: const OxAppearanceConfig(
              reduceMotion: true,
              motionScale: 0.8,
            ),
          )
          .ok,
      isTrue,
    );
    oldSkin.dispose();
    expect(File(storage().filePath).existsSync(), isFalse);

    const expected = OxMotionConfig(reduceMotion: true, durationScale: 0.8);
    final asyncStart = openProviders();
    await asyncStart.restoreFromDiskAsync();
    expect(asyncStart.motion, expected);
    asyncStart.dispose();
    final syncStart = openProviders()..restoreFromDisk();
    addTearDown(syncStart.dispose);
    expect(syncStart.motion, expected);
  });

  test('已应用外观提供动效，快捷修改保留方案内容和独立触感偏好', () {
    final initial = openProviders()..restoreFromDisk();
    initial.updateMotion(personal);
    initial.dispose();
    final existing = OxThemeSkinService.withRoot(dir);
    const appearance = OxAppearanceConfig(
      customRadius: 22,
      reduceMotion: true,
      motionScale: 0.8,
      extensions: {'sample': 7},
    );
    expect(
      existing
          .saveCommitted(
            variant: OxThemeVariant.terminalMono,
            config: appearance,
          )
          .ok,
      isTrue,
    );
    existing.dispose();

    final restored = openProviders()..restoreFromDisk();
    expect(
      restored.motion,
      const OxMotionConfig(
        reduceMotion: true,
        durationScale: 0.8,
        hapticsEnabled: false,
      ),
    );
    restored.updateMotion(personal);
    restored.dispose();

    final restarted = openProviders()..restoreFromDisk();
    addTearDown(restarted.dispose);
    expect(restarted.motion, personal);
    expect(
      restarted.themeController.committedConfig,
      appearance.copyWith(
        motionEnabled: false,
        reduceMotion: false,
        motionScale: 1.5,
      ),
    );
    expect(restarted.themeController.value, OxThemeVariant.terminalMono);
  });

  test('已应用皮肤时分别处理触感写入失败与组合修改回滚', () {
    final skinService = OxThemeSkinService.withRoot(dir);
    expect(
      skinService
          .saveCommitted(
            variant: OxThemeVariant.paperInk,
            config: const OxAppearanceConfig(motionScale: 2.4),
          )
          .ok,
      isTrue,
    );
    skinService.dispose();
    final p = openProviders()..restoreFromDisk();
    addTearDown(p.dispose);
    const before = OxMotionConfig(durationScale: 2.4);
    final changedHaptics = before.copyWith(hapticsEnabled: false);
    final combined = changedHaptics.copyWith(reduceMotion: true);
    expect(p.motion, before);

    final state = File(storage().filePath)..writeAsStringSync('invalid');
    expect(p.updateMotion(changedHaptics), isFalse);
    expect(p.updateMotion(combined), isFalse);
    expect(p.motion, before);
    expect(state.readAsStringSync(), 'invalid');
    expect(p.updateMotion(before.copyWith(reduceMotion: true)), isTrue);
    expect(state.readAsStringSync(), 'invalid');
    expect(p.updateMotion(before), isTrue);
    state.writeAsStringSync('{}');

    final skinFile = File('${dir.path}/oxskin/oxui.json');
    final intactSkin = skinFile.renameSync('${skinFile.path}.saved');
    final blockedDestination = Directory(skinFile.path)..createSync();
    expect(p.updateMotion(combined), isFalse);
    expect(p.motion, before);
    expect(storage().loadSync()['motion']['hapticsEnabled'], isTrue);
    blockedDestination.deleteSync();
    intactSkin.renameSync(skinFile.path);
    expect(p.updateMotion(combined), isTrue);
    final restarted = openProviders()..restoreFromDisk();
    addTearDown(restarted.dispose);
    expect(restarted.motion, combined);
  });

  test('凭据加密等待期间设置动效，保留新偏好与已确认密文', () async {
    final started = Completer<void>();
    final resume = Completer<void>();
    final vault = SyntheticKeyedVault()
      ..wrapStarted = started
      ..wrapGate = resume;
    final service = OxPersistenceService(
      filePath: storage().filePath,
      vaultClient: vault,
    );
    final p = OxAppProviders(persistence: service)..restoreFromDisk();
    addTearDown(() async {
      if (!resume.isCompleted) resume.complete();
      await service.flush();
      p.dispose();
    });
    final saving = service.saveConfirmed({
      'providers': [
        {'id': 'sample', 'apiKey': 'sample-secret'},
      ],
      'motion': {'enabled': true},
    });
    await started.future;
    final chosen = personal.copyWith(durationScale: 0.3);
    expect(p.updateMotion(chosen), isTrue);
    resume.complete();
    await saving;
    final raw = File(service.filePath).readAsStringSync();
    final disk = jsonDecode(raw);
    expect(
      disk['providers'][0]['apiKey'],
      vault.encodeForCurrentDevice('sample-secret'),
    );
    expect(raw, isNot(contains('sample-secret')));
    expect(disk['motion']['durationScale'], 0.3);
    expect(disk['motion']['hapticsEnabled'], isFalse);
    final restarted = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: service.filePath,
        vaultClient: vault,
      ),
    );
    addTearDown(restarted.dispose);
    await restarted.restoreFromDiskAsync();
    expect(restarted.motion, chosen);
  });

  testWidgets('三个设置入口共用用户选择，系统临时减弱动效只影响显示', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final initial = openProviders()..restoreFromDisk();
    initial.updateMotion(personal);
    initial.dispose();
    final router = OxRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(OxApp(persistence: storage(), router: router));
    router.switchTab(OxMainTab.settings);
    await tester.pumpAndSettle();
    final providers = tester.widget<OxShell>(find.byType(OxShell)).providers;
    Finder row(String label) => find.byWidgetPredicate(
      (widget) => widget is OxListTile && widget.title == label,
    );
    Finder toggle(String label) =>
        find.descendant(of: row(label), matching: find.byType(OxSwitch));
    expect(tester.widget<OxSwitch>(toggle('减弱动效')).value, isFalse);
    expect(
      OxMotionScope.of(tester.element(toggle('减弱动效'))).reduceMotion,
      isTrue,
    );
    await tester.tap(toggle('减弱动效'));
    await tester.pumpAndSettle();
    expect(providers.motion, personal.copyWith(reduceMotion: true));

    expect(row('减弱动效').hitTestable(), findsOneWidget);
    await tester.tap(row('减弱动效'));
    await tester.pumpAndSettle();
    expect(tester.widget<OxSwitch>(toggle('界面过渡动画')).value, isFalse);
    expect(tester.widget<OxSwitch>(toggle('减弱动态效果')).value, isTrue);
    await tester.tap(toggle('减弱动态效果'));
    await tester.pumpAndSettle();
    expect(providers.motion, personal);

    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观与主题'));
    await tester.pumpAndSettle();
    final appearanceSwitch = toggle('减弱动态效果');
    await tester.scrollUntilVisible(
      appearanceSwitch.hitTestable(),
      320,
      scrollable: find
          .ancestor(of: find.text('外观中心'), matching: find.byType(Scrollable))
          .first,
    );
    final draft = tester
        .widget<TypographyMotionPanel>(find.byType(TypographyMotionPanel))
        .config;
    expect(draft.motionEnabled, isFalse);
    expect(draft.reduceMotion, isFalse);
    expect(draft.motionScale, 1.5);
    await tester.tap(appearanceSwitch);
    await tester.pumpAndSettle();
    expect(providers.motion, personal);
    await tester.tap(find.text('保存方案'));
    await tester.pumpAndSettle();
    expect(providers.motion, personal.copyWith(reduceMotion: true));
    expect(providers.themeController.committedConfig?.reduceMotion, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pumpWidget(OxApp(persistence: storage(), router: router));
    await tester.pumpAndSettle();
    final restarted = tester.widget<OxShell>(find.byType(OxShell)).providers;
    expect(restarted.motion, personal.copyWith(reduceMotion: true));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
