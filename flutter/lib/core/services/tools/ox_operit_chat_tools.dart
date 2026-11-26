import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_script_runner.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

class OxOperitChatTools {
  OxOperitChatTools(this.store, this.registry);

  final OxOperitPackageStore store;
  final OxToolRegistry registry;
  final _pendingDigests = <String, String>{};
  bool get hasLegacyPackages => _pendingDigests.isNotEmpty;

  /// 只有本次声明用到旧索引时，发送方才需要等待。
  Future<void>? prepareDeclarations(Set<String> disabledTools) {
    if (_pendingDigests.isEmpty) return null;
    for (final spec in registry.availableTo(disabledTools)) {
      if (spec.source != OxToolSource.operit) continue;
      final parts = spec.server.split(':');
      if (parts.length >= 3 && _pendingDigests[parts.first] == parts[1]) {
        return _preparePackage(parts.first, parts[1]);
      }
    }
    return null;
  }

  Future<void> _preparePackage(String key, String digest) async {
    final current = await store.refreshIndex(key, digest);
    if (_pendingDigests[key] != digest) return;
    _pendingDigests.remove(key);
    if (current != null && current.sourceDigest == digest) {
      _refreshToolMetadata([current]);
    } else {
      for (final spec in _specsFor(key)) {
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
    final tools = {
      for (final package in packages)
        for (final tool in package.package.tools)
          '${package.key}:${package.sourceDigest}:${tool.name}': tool,
    };
    for (final spec in registry.tools) {
      if (spec.source != OxToolSource.operit) continue;
      final tool = tools[spec.server];
      if (tool != null) {
        registry.upsert(
          spec.copyWith(
            description: tool.description.isEmpty
                ? tool.name
                : tool.description,
            inputSchema: tool.inputSchema,
          ),
        );
      }
    }
  }

  static bool supports(OxInstalledOperitPackage package) => package
      .package
      .tools
      .any((tool) => OxOperitScriptRunner.canRun(package, tool));

  Iterable<OxToolSpec> _specsFor(String key) => registry.tools.where(
    (spec) =>
        spec.source == OxToolSource.operit && spec.server.startsWith('$key:'),
  );

  bool isEnabled(OxInstalledOperitPackage package) =>
      _specsFor(package.key).any(
        (spec) =>
            spec.enabled &&
            spec.server.startsWith('${package.key}:${package.sourceDigest}:'),
      );

  void enable(OxInstalledOperitPackage package) {
    if (!supports(package) ||
        store.find(package.key)?.sourceDigest != package.sourceDigest) {
      throw const FormatException('工具包已更改，请重新打开');
    }
    final previous = {
      for (final spec in _specsFor(package.key)) spec.server: spec,
    };
    forget(package.key);
    if (package.needsIndexUpdate) {
      _pendingDigests[package.key] = package.sourceDigest;
    }
    for (final tool in package.package.tools) {
      if (!OxOperitScriptRunner.canRun(package, tool)) continue;
      final binding = '${package.key}:${package.sourceDigest}:${tool.name}';
      final digest = OxHarnessDigest.sha256Hex(binding).substring(0, 16);
      final alias = tool.name.replaceAll(RegExp('[^A-Za-z0-9_]'), '_');
      final label = alias.length <= 36 ? alias : alias.substring(0, 36);
      registry.upsert(
        OxToolSpec(
          name: 'operit_${label}_$digest',
          description: tool.description.isEmpty ? tool.name : tool.description,
          source: OxToolSource.operit,
          policy: previous[binding]?.policy ?? OxToolPolicy.ask,
          server: binding,
          inputSchema: tool.inputSchema,
        ),
      );
    }
  }

  void disable(String key) {
    for (final spec in _specsFor(key)) {
      registry.setEnabled(spec.name, false);
    }
  }

  /// 移除已安装版本时撤下注册信息及该版本的授权策略。
  void forget(String key) {
    _pendingDigests.remove(key);
    for (final spec in _specsFor(key)) {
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

  Future<String> execute(OxToolSpec spec, Map<String, dynamic> args) async {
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
    return OxOperitScriptRunner(store).run(saved, tool, args);
  }
}
