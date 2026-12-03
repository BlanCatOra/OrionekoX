import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/features/appearance/theme_presets_page.dart';
import 'package:orionekox/main.dart';

const _paper = OxThemeVariant.paperInk;
const _glass = OxThemeVariant.obsidianGlass;
const _accent = Color(0xFF3D5A80);
final _page = find.byType(ThemePresetsPage);
final _restore = find.text('切回自定义主题');

class _Profile {
  _Profile() : root = Directory.systemTemp.createTempSync('ox-theme-choice-') {
    addTearDown(() => root.deleteSync(recursive: true));
    disk.saveSync({
      'onboardingCompleted': true,
      'themeBrightnessMode': 'light',
    });
  }

  final Directory root;
  OxPersistenceService get disk =>
      OxPersistenceService(filePath: '${root.path}/state.json');
  File get skin => File('${root.path}/oxskin/oxui.json');

  String saveCustom() {
    final app = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(app.dispose);
    expect(
      app.themeSkinService
          .saveCommitted(
            variant: _paper,
            config: OxAppearanceConfig.forVariant(_paper)
                .copyWith(accentHex: _accent.toARGB32(), fontScale: 1.15),
            document: OxSkinDocument(extensions: {'sample': '原方案扩展'}),
            controller: app.themeController,
          )
          .ok,
      isTrue,
    );
    return skin.readAsStringSync();
  }

  Future<OxAppProviders> open(WidgetTester tester) async {
    final persistence = disk;
    final app = OxAppProviders(persistence: persistence);
    final router = OxRouter()
      ..switchTab(OxMainTab.settings)
      ..openDeepLink('orionekox://settings/theme_presets');
    addTearDown(app.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      OxApp(persistence: persistence, providers: app, router: router),
    );
    await tester.pumpAndSettle();
    expect(_page, findsOneWidget);
    return app;
  }
}

class _FontActivation extends OxThemeSkinService {
  _FontActivation({required super.store});

  final loading = Completer<bool>();
  int reads = 0;

  @override
  Future<bool> activateFonts(OxAppearanceConfig config) {
    reads++;
    return loading.future;
  }
}

Finder _status(OxThemeVariant variant, String label) => find.descendant(
  of: find.byKey(ValueKey('preset-row-${variant.name}')),
  matching: find.text(label),
);

void _viewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(480, 890);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _tap(WidgetTester tester, Finder control) async {
  if (control.evaluate().isEmpty) {
    final scroll = find.descendant(
      of: _page,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(control, 160, scrollable: scroll.first);
  }
  await tester.ensureVisible(control);
  await tester.pumpAndSettle();
  expect(control.hitTestable(), findsOneWidget);
  await tester.tap(control.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void _expectBuiltin(
  WidgetTester tester,
  OxAppProviders app,
  OxThemeVariant variant,
) {
  expect(app.themeController.value, variant);
  expect(app.themeController.hasCommittedSkin, isFalse);
  expect(app.fontScaleOverride, isNull);
  expect(app.fontScale, 1.0);
  final tokens = OxThemeScope.of(tester.element(_page));
  final builtin = OxThemes.of(variant, dark: false);
  expect(tokens.colors.accent, builtin.colors.accent);
  expect(tokens.typography.body.fontSize, builtin.typography.body.fontSize);
  expect(_status(variant, '当前'), findsOneWidget);
}

void _expectCustom(WidgetTester tester, OxAppProviders app) {
  expect(app.themeController.value, _paper);
  expect(app.themeController.hasCommittedSkin, isTrue);
  expect(app.fontScaleOverride, isNull);
  expect(app.fontScale, 1.15);
  expect(app.themeController.committedConfig?.fontScale, 1.15);
  final tokens = OxThemeScope.of(tester.element(_page));
  expect(tokens.colors.accent, _accent);
  final paperSize = OxThemes.of(_paper, dark: false).typography.body.fontSize!;
  expect(tokens.typography.body.fontSize, closeTo(paperSize * 1.15, 0.0001));
  expect(_status(_paper, '当前'), findsNothing);
  expect(find.text('当前为自定义主题'), findsOneWidget);
}

void main() {
  testWidgets('主题库切到玻璃冷开仍生效，原纸墨方案可以切回', (tester) async {
    _viewport(tester);
    final profile = _Profile();
    final original = profile.saveCustom();
    final app = await profile.open(tester);
    _expectCustom(tester, app);

    await _tap(tester, _status(_glass, '应用'));
    _expectBuiltin(tester, app, _glass);
    final state = profile.disk.loadSync();
    expect(state['theme'], _glass.name);
    expect(app.themeSkinService.savedFingerprint, isNotNull);
    expect(
      state[OxPersistenceService.parkedCustomSkinKey],
      app.themeSkinService.savedFingerprint,
    );
    expect(profile.skin.readAsStringSync(), original);
    await _close(tester);

    final cold = await profile.open(tester);
    _expectBuiltin(tester, cold, _glass);
    expect(cold.themeSkinService.effectiveSaved().baseVariant, _glass);
    expect(
      cold.themeSkinService.savedSnapshot?.document.extensions['sample'],
      '原方案扩展',
    );
    await _tap(tester, _restore);
    _expectCustom(tester, cold);
    expect(profile.skin.readAsStringSync(), original);
    await _close(tester);

    _expectCustom(tester, await profile.open(tester));
    await _close(tester);
  });

  testWidgets('同基色的内置纸墨仍可应用，冷开后可转回自定义纸墨', (tester) async {
    _viewport(tester);
    final profile = _Profile();
    final original = profile.saveCustom();
    final app = await profile.open(tester);
    _expectCustom(tester, app);
    await _tap(tester, _status(_paper, '应用'));
    _expectBuiltin(tester, app, _paper);
    await _close(tester);

    final cold = await profile.open(tester);
    _expectBuiltin(tester, cold, _paper);
    await _tap(tester, _restore);
    _expectCustom(tester, cold);
    expect(profile.skin.readAsStringSync(), original);
    await _close(tester);
  });

  testWidgets('切换与切回写入失败时保留已选方案，重试后才改变', (tester) async {
    _viewport(tester);
    final profile = _Profile();
    final original = profile.saveCustom();
    final app = await profile.open(tester);
    final lockPath = '${profile.disk.filePath}.lock';
    File(lockPath).deleteSync();
    final blocked = Directory(lockPath)..createSync();
    final stateFile = File(profile.disk.filePath);
    final beforeSwitch = stateFile.readAsStringSync();

    await _tap(tester, _status(_glass, '应用'));
    expect(find.text('主题切换失败，请重试。'), findsOneWidget);
    _expectCustom(tester, app);
    expect(stateFile.readAsStringSync(), beforeSwitch);
    expect(profile.skin.readAsStringSync(), original);
    blocked.deleteSync();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await _tap(tester, _status(_glass, '应用'));
    _expectBuiltin(tester, app, _glass);
    final beforeRestore = stateFile.readAsStringSync();
    File(lockPath).deleteSync();
    blocked.createSync();
    await _tap(tester, _restore);
    expect(find.text('自定义主题切换失败，请重试。'), findsOneWidget);
    _expectBuiltin(tester, app, _glass);
    expect(stateFile.readAsStringSync(), beforeRestore);
    expect(profile.skin.readAsStringSync(), original);
    blocked.deleteSync();
    await _close(tester);

    final cold = await profile.open(tester);
    _expectBuiltin(tester, cold, _glass);
    await _tap(tester, _restore);
    _expectCustom(tester, cold);
    expect(profile.skin.readAsStringSync(), original);
    await _close(tester);
  });

  testWidgets('主状态损坏时拒绝换肤，修复后同一按钮读取最新数据并重试', (tester) async {
    _viewport(tester);
    final profile = _Profile();
    final original = profile.saveCustom();
    final app = await profile.open(tester);
    final disk = app.persistence!;
    final stateFile = File(disk.filePath);
    final restored =
        jsonDecode(stateFile.readAsStringSync()) as Map<String, dynamic>;
    const broken = '{"theme":';
    stateFile.writeAsStringSync(broken);

    final applyGlass = _status(_glass, '应用');
    await _tap(tester, applyGlass);
    expect(find.text('主题切换失败，请重试。'), findsOneWidget);
    expect(disk.stateUnavailable, isTrue);
    expect(
      () => disk.saveThemePreferenceSync(_glass.name),
      throwsFormatException,
    );
    expect(stateFile.readAsStringSync(), broken);
    expect(profile.skin.readAsStringSync(), original);
    _expectCustom(tester, app);

    final repaired = File('${profile.root.path}/repaired.json');
    repaired.writeAsStringSync(
      jsonEncode(restored..['notifyQuietHours'] = true),
    );
    repaired.renameSync(stateFile.path);
    expect(disk.stateUnavailable, isTrue);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await _tap(tester, applyGlass);

    _expectBuiltin(tester, app, _glass);
    expect(disk.stateUnavailable, isFalse);
    final written = disk.loadSync();
    expect(written['theme'], _glass.name);
    expect(written['notifyQuietHours'], isTrue);
    expect(
      written[OxPersistenceService.parkedCustomSkinKey],
      app.themeSkinService.savedFingerprint,
    );
    expect(profile.skin.readAsStringSync(), original);
    await _close(tester);

    final cold = await profile.open(tester);
    _expectBuiltin(tester, cold, _glass);
    expect(cold.notifyQuietHours, isTrue);
    await _close(tester);
  });

  testWidgets('无原方案时选择玻璃也能冷开，后续保存的自定义方案接管', (tester) async {
    _viewport(tester);
    final profile = _Profile();
    final app = await profile.open(tester);
    await _tap(tester, _status(_glass, '应用'));
    _expectBuiltin(tester, app, _glass);
    expect(_restore, findsNothing);
    await _close(tester);

    final cold = await profile.open(tester);
    _expectBuiltin(tester, cold, _glass);
    expect(cold.themeSkinService.savedSnapshot, isNull);
    await _close(tester);

    final merge = profile.disk;
    merge.saveSync(merge.loadSync()..['theme'] = _paper.name);
    _expectBuiltin(tester, await profile.open(tester), _paper);
    await _close(tester);

    profile.saveCustom();
    _expectCustom(tester, await profile.open(tester));
    await _close(tester);
  });

  test('旧皮肤的字体异步加载完成后不能覆盖新选择', () async {
    final controller = OxThemeController();
    final store = OxMemorySkinStore();
    final service = _FontActivation(store: store);
    addTearDown(controller.dispose);
    addTearDown(service.dispose);
    expect(
      service
          .saveCommitted(
            variant: _paper,
            config: OxAppearanceConfig.forVariant(_paper),
            controller: controller,
          )
          .ok,
      isTrue,
    );
    expect(service.reads, 1);
    service.activateBuiltInPreset(_glass, controller: controller);
    service.loading.complete(true);
    await Future<void>.delayed(Duration.zero);
    expect(controller.value, _glass);
    expect(controller.hasCommittedSkin, isFalse);
    expect(service.hasSavedCustomSkin, isTrue);
  });
}
