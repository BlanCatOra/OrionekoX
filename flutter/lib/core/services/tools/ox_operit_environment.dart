part of 'ox_operit_package_store.dart';

enum OxOperitEnvironmentUse { package, linuxTrial, linuxChat }

extension OxOperitEnvironment on OxOperitPackageStore {
  OxInstalledOperitPackage currentInstallation(
    OxInstalledOperitPackage opened,
  ) {
    final current = find(opened.key);
    if (current == null ||
        current.sourceDigest != opened.sourceDigest ||
        current.installation != opened.installation) {
      throw const FormatException('工具包已更改，请重新打开');
    }
    return current;
  }

  Future<Map<String, String>> environmentForRun(
    OxInstalledOperitPackage package,
    Map<String, OxOperitEnvironmentField> fields, {
    bool requireConfigured = true,
    OxOperitEnvironmentUse use = OxOperitEnvironmentUse.package,
  }) async {
    final forLinuxChat = use == OxOperitEnvironmentUse.linuxChat;
    if (requireConfigured) {
      final issue = package.environmentIssue(
        fields.values,
        forLinuxChat: forLinuxChat,
      );
      if (issue != null) throw FormatException(issue);
    }
    final stored = <String, String>{
      for (final field in fields.values)
        if (!forLinuxChat ||
            package.chatReadableEnvironment.contains(field.slot))
          if (package.sealedEnvironment[field.slot] case final String cipher)
            field.slot: cipher,
    };
    final Map<String, OxUnwrapItem> opened;
    try {
      opened = stored.isEmpty ? {} : await _vault.unwrapBatch(stored);
    } on OxVaultException {
      throw const FormatException('系统密钥存储暂时无法读取工具包配置');
    }
    return {
      for (final field in fields.values)
        if (use == OxOperitEnvironmentUse.package ||
            stored.containsKey(field.slot))
          field.name: () {
            if (!stored.containsKey(field.slot)) {
              return field.defaultValue ?? '';
            }
            final value = opened[field.slot];
            if (value?.status != OxUnwrapStatus.ok) {
              throw FormatException('配置无法读取，请重新填写：${field.name}');
            }
            return value!.value;
          }(),
    };
  }

  /// 将改动与原包原子替换。用户打开表单或工具运行后发生的其它编辑会使旧版本失效。
  Future<void> saveEnvironment(
    OxInstalledOperitPackage snapshot,
    Map<String, String> changes, {
    void Function()? checkBeforeSave,
    Set<String>? chatReadable,
  }) async {
    if (changes.isEmpty && chatReadable == null) return;
    final current = currentInstallation(snapshot);
    if (current.environmentRevision != snapshot.environmentRevision) {
      throw const FormatException('配置已更改，请重新打开工具包');
    }
    final allowed = {for (final f in snapshot.package.environment) f.slot};
    if (chatReadable != null && !allowed.containsAll(chatReadable)) {
      throw const FormatException('此工具包没有声明所选配置');
    }
    final plain = <String, String>{};
    final sealed = Map.of(snapshot.sealedEnvironment);
    for (final entry in changes.entries) {
      if (!allowed.contains(entry.key)) {
        throw const FormatException('此工具包没有声明所选配置');
      }
      final value = entry.value.trim();
      if (utf8.encode(value).length > 8192) {
        throw const FormatException('单项配置最多 8 KB');
      }
      if (value.isEmpty) {
        sealed.remove(entry.key);
      } else {
        plain[entry.key] = value;
      }
    }
    if (plain.isNotEmpty) {
      final Map<String, String> wrapped;
      try {
        wrapped = await _vault.wrapBatch(plain);
      } on OxVaultException {
        throw const FormatException('系统密钥存储暂时无法保存工具包配置');
      }
      for (final key in plain.keys) {
        final value = wrapped[key];
        if (!isOxVaultWrapped(value)) throw const FormatException('配置加密失败，请重试');
        sealed[key] = value!;
      }
    }
    final bytes = await readSource(snapshot);
    await _write(
      (
        file: OxPickedFile(
          path: _recordFile(snapshot.key).path,
          name: snapshot.filename,
          sizeBytes: bytes.length,
        ),
        sourceDigest: snapshot.sourceDigest,
        package: snapshot.package,
      ),
      bytes,
      replaceDigest: snapshot.sourceDigest,
      editing: snapshot,
      sealed: sealed,
      chatReadable: (chatReadable ?? current.chatReadableEnvironment)
          .intersection(sealed.keys.toSet()),
      confirmReplacement: checkBeforeSave == null
          ? null
          : (commit) async {
              checkBeforeSave();
              commit();
            },
    );
  }
}
