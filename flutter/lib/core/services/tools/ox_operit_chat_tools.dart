import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_script_runner.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

class OxOperitChatTools {
  OxOperitChatTools(this.store, this.registry);

  final OxOperitPackageStore store;
  final OxToolRegistry registry;
  final _requiredBindings = <String>{};
  final _pendingDigests = <String, String>{};
  bool get hasLegacyPackages => _pendingDigests.isNotEmpty;

  /// 只有本次声明用到旧索引时，发送方才需要等待。
  Future<void>? prepareDeclarations(Set<String> disabledTools) {
    if (_pendingDigests.isEmpty) return null;
    final packages = <String, String>{};
    for (final spec in registry.availableTo(disabledTools)) {
      if (spec.source != OxToolSource.operit) continue;
      final parts = spec.server.split(':');
      if (parts.length >= 3 && _pendingDigests[parts.first] == parts[1]) {
        if (defaultTargetPlatform != TargetPlatform.linux) {
          return _preparePackage(parts.first, parts[1]);
        }
        packages[parts.first] = parts[1];
      }
    }
    if (packages.isEmpty) return null;
    return _preparePackages(packages);
  }

  Future<void> _preparePackages(Map<String, String> packages) async {
    for (final entry in packages.entries) {
      if (_pendingDigests[entry.key] == entry.value) {
        await _preparePackage(entry.key, entry.value);
      }
    }
  }

  Future<void> _preparePackage(String key, String digest) async {
    final current = await store.refreshIndex(key, digest);
    if (_pendingDigests[key] != digest) return;
    _pendingDigests.remove(key);
    if (current != null && current.sourceDigest == digest) {
      _refreshToolMetadata([current]);
    } else {
      for (final spec in entriesForKey(key)) {
        if (spec.server.startsWith('$key:$digest:')) {
          registry.remove(spec.name);
        }
      }
    }
  }

  Future<List<OxInstalledOperitPackage>> listPackages() async {
    final packages = await store.list();
    for (final saved in packages) {
      if (!saved.needsIndexUpdate &&
          _pendingDigests[saved.key] == saved.sourceDigest) {
        _pendingDigests.remove(saved.key);
      }
    }
    _refreshToolMetadata(packages);
    return packages;
  }

  void _refreshToolMetadata(Iterable<OxInstalledOperitPackage> packages) {
    for (final package in packages) {
      _indexEnvironment(package);
    }
    final tools = {
      for (final package in packages)
        for (final tool in package.package.tools)
          '${package.key}:${package.sourceDigest}:${tool.name}': (
            tool,
            package.package.name,
          ),
    };
    for (final spec in registry.tools) {
      if (spec.source != OxToolSource.operit) continue;
      final entry = tools[spec.server];
      if (entry != null) {
        final (tool, packageName) = entry;
        registry.upsert(
          spec.copyWith(
            packageName: packageName,
            description: tool.description.isEmpty
                ? tool.name
                : tool.description,
            inputSchema: tool.inputSchema,
          ),
        );
      }
    }
  }

  void _indexEnvironment(OxInstalledOperitPackage package) {
    final prefix = '${package.key}:';
    _requiredBindings.removeWhere((key) => key.startsWith(prefix));
    for (final tool in package.package.tools) {
      if (package.package
          .environmentFor(tool.name)
          .values
          .any((f) => f.required)) {
        _requiredBindings.add('$prefix${package.sourceDigest}:${tool.name}');
      }
    }
  }

  Iterable<OxToolSpec> configured(Iterable<OxToolSpec> specs) sync* {
    final packages = <String, OxInstalledOperitPackage?>{};
    final linux = defaultTargetPlatform == TargetPlatform.linux;
    bool? installed;
    for (final spec in specs) {
      if (linux &&
          spec.source == OxToolSource.operit &&
          !(installed ??= OxOperitLinuxTrial.installed)) {
        continue;
      }
      if (spec.source == OxToolSource.operit &&
          _requiredBindings.contains(spec.server)) {
        final parts = spec.server.split(':');
        final saved = packages.putIfAbsent(
          parts.first,
          () => store.find(parts.first),
        );
        if (saved == null ||
            saved.sourceDigest != parts[1] ||
            saved
                .missingEnvironment(
                  saved.package.environmentFor(parts.skip(2).join(':')).values,
                  forLinuxChat: linux,
                )
                .isNotEmpty) {
          continue;
        }
      }
      yield spec;
    }
  }

  static bool supports(OxInstalledOperitPackage package) => package
      .package
      .tools
      .any((tool) => OxOperitScriptRunner.canRun(package, tool));

  static bool supportsChat(OxInstalledOperitPackage package) =>
      supports(package);

  Iterable<OxToolSpec> entriesForKey(String key) => registry.tools.where(
    (spec) =>
        spec.source == OxToolSource.operit && spec.server.startsWith('$key:'),
  );

  Iterable<OxToolSpec> entriesFor(OxInstalledOperitPackage package) =>
      entriesForKey(package.key).where(
        (spec) =>
            spec.server.startsWith('${package.key}:${package.sourceDigest}:'),
      );

  /// 发布已写盘的包设置，保留其余来源各自的开关、策略与索引准备状态。
  void publishPackage(
    String key,
    OxOperitChatTools staged, {
    String? legacyDigest,
  }) {
    forget(key);
    if (store.find(key) case final package?) _indexEnvironment(package);
    for (final spec in staged.entriesForKey(key)) {
      registry.upsert(spec);
      if (legacyDigest != null && spec.enabled) {
        _pendingDigests[key] = legacyDigest;
      }
    }
  }

  bool isEnabled(OxInstalledOperitPackage package) =>
      entriesFor(package).any((spec) => spec.enabled);

  void enable(OxInstalledOperitPackage package) {
    final saved = store.currentInstallation(package);
    if (!supportsChat(saved)) throw const FormatException('工具包没有可用于对话的工具');
    if (defaultTargetPlatform == TargetPlatform.linux &&
        !OxOperitLinuxTrial.installed) {
      throw const FormatException('当前安装没有可用的 Linux 工具执行程序');
    }
    final linux = defaultTargetPlatform == TargetPlatform.linux;
    final runnable = saved.package.tools.where(
      (tool) => OxOperitScriptRunner.canRun(saved, tool),
    );
    final fields = {
      for (final tool in runnable)
        for (final field in saved.package.environmentFor(tool.name).values)
          field.slot: field,
    };
    final issue = saved.environmentIssue(fields.values, forLinuxChat: linux);
    if (issue != null) {
      final anyReady =
          linux &&
          runnable.any(
            (tool) => saved
                .missingEnvironment(
                  saved.package.environmentFor(tool.name).values,
                  forLinuxChat: true,
                )
                .isEmpty,
          );
      if (!anyReady) throw FormatException(issue);
    }
    final previous = {
      for (final spec in entriesForKey(package.key)) spec.server: spec,
    };
    forget(package.key);
    _indexEnvironment(saved);
    if (package.needsIndexUpdate) {
      _pendingDigests[package.key] = package.sourceDigest;
    }
    for (final tool in runnable) {
      final binding = '${package.key}:${package.sourceDigest}:${tool.name}';
      registry.upsert(
        _spec(
          saved,
          tool,
          binding,
          previous[binding]?.policy ?? OxToolPolicy.ask,
        ),
      );
    }
  }

  static OxToolSpec _spec(
    OxInstalledOperitPackage saved,
    OxOperitTool tool,
    String binding,
    OxToolPolicy policy,
  ) {
    final digest = OxHarnessDigest.sha256Hex(binding).substring(0, 16);
    final alias = tool.name.replaceAll(RegExp('[^A-Za-z0-9_]'), '_');
    final label = alias.length <= 36 ? alias : alias.substring(0, 36);
    return OxToolSpec(
      name: 'operit_${label}_$digest',
      description: tool.description.isEmpty ? tool.name : tool.description,
      source: OxToolSource.operit,
      policy: policy,
      server: binding,
      packageName: saved.package.name,
      inputSchema: tool.inputSchema,
    );
  }

  /// 旧 Linux 版本在启用混合包时没有登记需要必填配置的子工具。
  Iterable<OxToolSpec> missingGrantedLinuxTools(
    OxInstalledOperitPackage saved,
  ) sync* {
    if (!isEnabled(saved)) return;
    final existing = entriesFor(saved).map((spec) => spec.server).toSet();
    for (final tool in saved.package.tools) {
      final binding = '${saved.key}:${saved.sourceDigest}:${tool.name}';
      if (existing.contains(binding) ||
          !OxOperitScriptRunner.canRun(saved, tool)) {
        continue;
      }
      final fields = saved.package.environmentFor(tool.name).values;
      if (!fields.any((f) => f.required) ||
          saved.missingEnvironment(fields, forLinuxChat: true).isNotEmpty) {
        continue;
      }
      final spec = _spec(saved, tool, binding, OxToolPolicy.ask);
      if (registry.byName(spec.name) == null) yield spec;
    }
  }

  void disable(String key) {
    for (final spec in entriesForKey(key)) {
      registry.setEnabled(spec.name, false);
    }
  }

  /// 移除已安装版本时撤下注册信息及该版本的授权策略。
  void forget(String key) {
    _pendingDigests.remove(key);
    _requiredBindings.removeWhere((binding) => binding.startsWith('$key:'));
    for (final spec in entriesForKey(key)) {
      registry.remove(spec.name);
    }
  }

  void prune() {
    _pendingDigests.clear();
    final checked = <String, OxInstalledOperitPackage?>{};
    for (final spec in registry.tools) {
      if (spec.source != OxToolSource.operit) continue;
      final parts = spec.server.split(':');
      final saved = checked.putIfAbsent(
        parts.first,
        () => store.find(parts.first),
      );
      if (parts.length < 3 || saved?.sourceDigest != parts[1]) {
        registry.remove(spec.name);
      } else if (saved != null && saved.needsIndexUpdate) {
        _pendingDigests[saved.key] = saved.sourceDigest;
      }
    }
    _refreshToolMetadata(checked.values.nonNulls);
  }

  Future<String> execute(
    OxToolSpec spec,
    Map<String, dynamic> args, {
    OxOperitLinuxTrial? linuxRun,
    void Function()? checkCurrent,
  }) async {
    final parts = spec.server.split(':');
    final saved = parts.length >= 3 ? store.find(parts[0]) : null;
    if (saved == null || saved.sourceDigest != parts[1]) {
      throw const FormatException('工具包已移除或更改');
    }
    final name = parts.skip(2).join(':');
    final tool = saved.package.tools
        .where((tool) => tool.name == name && !tool.advice)
        .firstOrNull;
    if (tool == null) throw const FormatException('工具已移除');
    if (defaultTargetPlatform != TargetPlatform.linux) {
      return OxOperitScriptRunner(store).run(saved, tool, args);
    }
    void validate() {
      checkCurrent?.call();
      if (registry.byName(spec.name)?.server != spec.server ||
          registry.denyReason(spec.name) != null) {
        throw const FormatException('此对话工具已停用或更改');
      }
    }

    return OxOperitScriptRunner(store).run(
      saved,
      tool,
      args,
      linuxRun: linuxRun ?? OxOperitLinuxTrial(),
      checkCurrent: validate,
    );
  }
}
