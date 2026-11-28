part of 'ox_operit_prompt_runner.dart';

class OxOperitMenuItem {
  const OxOperitMenuItem._(
    this.hook,
    this.id,
    this.title,
    this.description,
    this.checked,
  );
  final String hook, id, title, description;
  final bool? checked;
}

/// 一次菜单展示绑定用户打开的安装版本和会话。点击后重新读取插件返回的菜单。
class OxOperitInputMenu {
  OxOperitInputMenu._(
    this._runner,
    this._module,
    this._chatId,
    this._locale,
    this.items,
  );
  final OxOperitPromptRunner _runner;
  final OxOperitPromptModule _module;
  final String _chatId, _locale;
  final List<OxOperitMenuItem> items;

  static Map<String, dynamic> _event(
    OxOperitPromptModule module,
    String hook,
    String chatId, {
    String? toggle,
  }) => {
    'event': 'toolpkg_input_menu_toggle',
    'eventName': 'toolpkg_input_menu_toggle',
    'toolPkgId': module.installed.package.id,
    'pluginId': hook,
    'hookId': hook,
    'timestampMs': DateTime.now().millisecondsSinceEpoch,
    'eventPayload': {
      'chatId': chatId,
      'runtime': 'main',
      'action': toggle == null ? 'create' : 'toggle',
      'toggleId': ?toggle,
    },
  };

  static Future<OxOperitInputMenu?> open(
    OxOperitPromptRunner runner,
    OxInstalledOperitPackage installed,
    String chatId, {
    required void Function() checkCurrent,
    String? locale,
  }) async {
    final configured = locale?.trim().replaceAll('_', '-');
    final language =
        configured == null ||
            configured.isEmpty ||
            configured == 'system' ||
            configured.length > 64
        ? PlatformDispatcher.instance.locale.toLanguageTag()
        : configured;
    checkCurrent();
    final module = await runner.open(installed);
    checkCurrent();
    if (module == null) return null;
    final hooks = await runner._invoke(
      'discoverInputMenu',
      module,
      {},
      checkCurrent: checkCurrent,
      menuLocale: language,
    );
    checkCurrent();
    if (hooks is! List ||
        hooks.length > 64 ||
        hooks.any((h) => h is! String || h.isEmpty || h.length > 160) ||
        hooks.toSet().length != hooks.length) {
      throw const FormatException('工具包的菜单注册信息无效');
    }
    final items = <OxOperitMenuItem>[];
    for (final hook in hooks.cast<String>()) {
      final raw = await runner._invoke(
        'createInputMenu',
        module,
        _event(module, hook, chatId),
        checkCurrent: checkCurrent,
        menuLocale: language,
      );
      checkCurrent();
      final rows = raw is Map ? raw['toggles'] : raw;
      if (rows == null) continue;
      if (rows is! List || rows.length > 128) {
        throw const FormatException('工具包菜单格式无效');
      }
      final ids = <String>{};
      for (final row in rows.whereType<Map>()) {
        final id = row['id'], title = row['title'];
        if (id is! String ||
            title is! String ||
            id.trim().isEmpty ||
            title.trim().isEmpty) {
          continue;
        }
        if (id.length > 256 ||
            title.length > 512 ||
            items.length >= 256 ||
            !ids.add(id.trim())) {
          throw const FormatException('工具包菜单标识重复或超出上限');
        }
        final description = row['description'], checked = row['isChecked'];
        if (description is String && description.length > 2048) {
          throw const FormatException('工具包菜单说明过长');
        }
        items.add(
          OxOperitMenuItem._(
            hook,
            id.trim(),
            title.trim(),
            description is String ? description.trim() : '',
            checked is bool ? checked : null,
          ),
        );
      }
    }
    return OxOperitInputMenu._(
      runner,
      module,
      chatId,
      language,
      List.unmodifiable(items),
    );
  }

  Future<void> activate(
    OxOperitMenuItem item, {
    required void Function() checkCurrent,
  }) async {
    checkCurrent();
    if (!items.contains(item)) throw const FormatException('菜单已更改，请重新打开');
    final output = await _runner._invoke(
      'toggleInputMenu',
      _module,
      _event(_module, item.hook, _chatId, toggle: item.id),
      checkCurrent: checkCurrent,
      menuLocale: _locale,
    );
    checkCurrent();
    if (output is! Map || output['writes'] is! Map) {
      throw const FormatException('工具包菜单回执无效');
    }
    final fields = _module.installed.package.mainEnvironment;
    final changes = <String, String>{};
    for (final entry in (output['writes'] as Map).entries) {
      final field = fields[entry.key];
      if (field == null || entry.value is! String) {
        throw const FormatException('菜单回执包含未声明的配置');
      }
      if (defaultTargetPlatform == TargetPlatform.linux &&
          !_module.environment.containsKey(entry.key)) {
        throw const FormatException('菜单回执包含未授权的配置');
      }
      changes[field.slot] = entry.value as String;
    }
    await _runner.store.saveEnvironment(
      _module.installed,
      changes,
      checkBeforeSave: checkCurrent,
    );
  }
}
