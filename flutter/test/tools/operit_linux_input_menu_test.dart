import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_family.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_grants.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_runner.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _sandboxMenu = '''
exports.registerToolPkg = async () => {
  if (typeof process !== 'undefined' || Tools.System !== undefined ||
      getEnv('PRIVATE') || getEnv('PATH') || getLang() !== 'zh-CN') {
    throw new Error('unexpected host API');
  }
  const write = Tools.SoftwareSettings.writeEnvironmentVariable;
  try {
    await write('COUNT', '97');
    throw new Error('menu registration became writable');
  } catch (error) {
    if (error.message !== 'Menu settings are read-only') throw error;
  }
  ToolPkg.registerPromptFinalizeHook(null);
  ToolPkg.registerInputMenuTogglePlugin({
    id: 'reader',
    async function(event) {
      const payload = event.eventPayload;
      if (event.pluginId !== 'reader' || event.hookId !== 'reader' ||
          event.event !== 'toolpkg_input_menu_toggle' ||
          event.toolPkgId !== 'menu_fixture' || payload.chatId !== 'fixture-chat' ||
          payload.runtime !== 'main' || getLang() !== 'zh-CN') {
        throw new Error('unexpected menu event');
      }
      if (payload.action === 'create') {
        try {
          await write('COUNT', '98');
          throw new Error('menu create became writable');
        } catch (error) {
          if (error.message !== 'Menu settings are read-only') throw error;
        }
        return {toggles: [
          {id: 'allowed', title: '行数 ' + getEnv('COUNT')},
          {id: 'denied', title: '越权写入测试'},
        ]};
      }
      const result = await write('COUNT', ' 11 ');
      if (result.value !== '11' || getEnv('COUNT') !== '11') {
        throw new Error('unexpected staged value');
      }
      if (payload.toggleId === 'denied') {
        try { await write('PRIVATE', 'replacement'); } catch (_) {}
      }
      return {writes: {PRIVATE: 'unused callback result'}};
    },
  });
};
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final arch = Abi.current() == Abi.linuxArm64 ? 'arm64' : 'x64';
  final binary = File(
    Platform.environment['OX_TEST_OPERIT_WORKER'] ??
        'build/linux/$arch/release/bundle/libexec/ox-operit-worker',
  ).absolute;
  final hasWorker = Platform.isLinux && binary.existsSync();
  final upstream = Platform.environment['OX_TEST_OPERIT_MENU_PACKAGE'];
  final planArchive = Platform.environment['OX_TEST_OPERIT_PLAN_TOOLPKG'];
  late Directory dir;
  late String statePath;
  late SyntheticKeyedVault vault;
  late OxOperitPackageStore store;
  late OxOperitPromptRunner runner;

  void connectStore() {
    store = OxOperitPackageStore(statePath: statePath, vault: vault);
    runner = OxOperitPromptRunner.forLinuxWorker(
      store,
      () => OxOperitLinuxTrial.forExecutable(binary.path),
    );
  }

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    dir = await Directory.systemTemp.createTemp('ox-operit-linux-menu-');
    statePath = '${dir.path}/state';
    vault = SyntheticKeyedVault();
    connectStore();
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await dir.delete(recursive: true);
  });

  Future<OxInstalledOperitPackage> install(File file) async {
    await store.install(
      await store.prepare(
        OxPickedFile(
          path: file.path,
          name: file.uri.pathSegments.last,
          sizeBytes: await file.length(),
        ),
      ),
    );
    return (await store.list()).single;
  }

  Future<OxOperitInputMenu> open(
    OxInstalledOperitPackage installed, {
    String chat = 'fixture-chat',
    String locale = 'zh_CN',
    String? agentId,
    OxOperitPromptGrants? grants,
  }) async => (await OxOperitInputMenu.open(
    runner,
    store.currentInstallation(installed),
    chat,
    checkCurrent: () {},
    locale: locale,
    agentId: agentId,
    grants: grants,
  ))!;

  test('Linux 菜单仅在点击期间更新已授权字段，非法写入整体丢弃', () async {
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'manifest.json',
          jsonEncode({
            'toolpkg_id': 'menu_fixture',
            'version': '1',
            'main': 'main.js',
            'subpackages': [],
            'env': ['COUNT', 'PRIVATE'],
          }),
        ),
      )
      ..addFile(ArchiveFile.string('main.js', _sandboxMenu));
    final installed = await install(
      File('${dir.path}/fixture.toolpkg')
        ..writeAsBytesSync(ZipEncoder().encode(archive)),
    );
    final fields = installed.package.mainEnvironment;
    final count = fields['COUNT']!.slot;
    await store.saveEnvironment(
      installed,
      {count: '5', fields['PRIVATE']!.slot: 'only local config'},
      chatReadable: {count},
    );
    final menu = await open(installed);
    expect(menu.items.first.title, '行数 5');
    expect(store.currentInstallation(installed).environmentRevision, 1);
    await expectLater(
      menu.activate(menu.items.last, checkCurrent: () {}),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          '原因',
          contains('允许聊天工具读取'),
        ),
      ),
    );
    expect(store.currentInstallation(installed).environmentRevision, 1);
    await menu.activate(menu.items.first, checkCurrent: () {});
    expect((await open(installed)).items.first.title, '行数 11');
    final current = store.currentInstallation(installed);
    expect(current.environmentRevision, 2);
    expect(current.chatReadableEnvironment, {count});
    final saved = await store.environmentForRun(current, fields);
    expect(saved, {'COUNT': '11', 'PRIVATE': 'only local config'});
    await expectLater(
      menu.activate(menu.items.first, checkCurrent: () {}),
      throwsFormatException,
    );
  }, skip: !hasWorker);

  test('原样楼层限制器在真实 Linux worker 切换层数和开关后可冷读', () async {
    final installed = await install(File(upstream!));
    expect(installed.package.id, 'com.operit.context_limiter_c');
    final fields = installed.package.mainEnvironment;
    final count = fields['CTX_LIMITER_C_FLOOR_LIMIT']!.slot;
    final enabled = fields['CTX_LIMITER_C_ENABLED']!.slot;
    await store.saveEnvironment(
      installed,
      {count: '5', enabled: 'true'},
      chatReadable: {count, enabled},
    );
    final initial = await open(installed);
    expect(initial.items.map((item) => item.title), ['楼层限制器', '调节楼层数 ▶ 5']);
    expect(initial.items.first.checked, isTrue);
    await initial.activate(initial.items.last, checkCurrent: () {});
    final adjusted = await open(installed);
    expect(adjusted.items.last.title, '调节楼层数 ▶ 8');
    await adjusted.activate(adjusted.items.first, checkCurrent: () {});
    connectStore();
    final reopened = await open(installed, chat: 'later-chat');
    expect(reopened.items.first.checked, isFalse);
    expect(reopened.items.first.description, '已关闭');
    expect(reopened.items.last.title, '调节楼层数 ▶ 8');
    expect(store.currentInstallation(installed).environmentRevision, 3);
  }, skip: !hasWorker || upstream == null || !File(upstream).existsSync());

  test(
    '同 ID 和版本的另一主脚本仍不能写入未声明设置',
    () async {
      final content = Archive()
        ..addFile(ArchiveFile.string('manifest.json', '''
          {"toolpkg_id":"com.operit.thinking_guidance","version":"1.0.0",
          "main":"dist/main.js","subpackages":[]}
        '''))
        ..addFile(ArchiveFile.string('dist/main.js', '''
          exports.registerToolPkg = () => {
            ToolPkg.registerSystemPromptComposeHook({
              id: 'thinking_guidance_prompt', function: () => null,
            });
            ToolPkg.registerInputMenuTogglePlugin({
              id: 'thinking_guidance_menu', async function(event) {
                const key = 'OPERIT_THINKING_GUIDANCE_ENABLED';
                if (event.eventPayload.action === 'create') {
                  return {toggles: [{id: 'thinking_guidance',
                    title: getEnv(key) || '未配置'}]};
                }
                await Tools.SoftwareSettings.writeEnvironmentVariable(key, 'true');
              },
            });
          };
        '''));
      final installed = await install(
        File('${dir.path}/fixture.toolpkg')
          ..writeAsBytesSync(ZipEncoder().encode(content)),
      );
      final grants = OxOperitPromptGrants(statePath);
      grants.setEnabled(
        'catalog', installed, 'thinking_guidance_prompt',
        family: OxOperitPromptFamily.compose, enabled: true,
      );
      final menu = await open(installed, agentId: 'catalog', grants: grants);
      expect(menu.items.single.title, '未配置');
      await expectLater(menu.activate(menu.items.single, checkCurrent: () {}),
        throwsA(isA<FormatException>().having(
          (error) => error.message, '原因', contains('允许聊天工具读取'),
        )),
      );
      expect(store.currentInstallation(installed).environmentRevision, 0);
    },
    skip: !hasWorker,
  );

  test(
    '原样计划模式回调按主聊天语言生成菜单',
    () async {
      final installed = await install(File(planArchive!));
      expect(installed.package.id, 'com.operit.plan_mode_bundle');
      for (final (locale, title) in [('zh-CN', '计划模式'), ('en', 'Plan Mode')]) {
        final menu = await open(installed, locale: locale);
        expect(menu.items.single.id, 'plan_mode');
        expect(menu.items.single.title, title);
        expect(menu.items.single.checked, isFalse);
      }
    },
    skip: !hasWorker || planArchive == null || !File(planArchive).existsSync(),
  );
}
