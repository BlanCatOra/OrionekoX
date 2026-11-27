import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';

part 'ox_operit_environment.dart';

typedef OxOperitPackageDraft = ({
  OxOperitToolPackage package,
  OxPickedFile file,
  String sourceDigest,
});

const _packageIndexVersion = 2;
typedef _FileStamp = (DateTime, DateTime, int);

class OxInstalledOperitPackage {
  const OxInstalledOperitPackage({
    required this.key,
    required this.package,
    required this.filename,
    required this.sourceDigest,
    this.indexVersion = _packageIndexVersion,
    this.installation = '',
    this.environmentRevision = 0,
    this.sealedEnvironment = const {},
    this.chatReadableEnvironment = const {},
  });

  final String key;
  final OxOperitToolPackage package;
  final String filename;
  final String sourceDigest;
  final int indexVersion, environmentRevision;
  final String installation;
  final Map<String, String> sealedEnvironment;
  final Set<String> chatReadableEnvironment;

  List<String> missingEnvironment(
    Iterable<OxOperitEnvironmentField> fields, {
    bool forLinuxChat = false,
  }) => [
    for (final f in fields)
      if (f.required &&
          (!sealedEnvironment.containsKey(f.slot) ||
              (forLinuxChat && !chatReadableEnvironment.contains(f.slot))))
        f.name,
  ];
  String? environmentIssue(
    Iterable<OxOperitEnvironmentField> fields, {
    bool forLinuxChat = false,
  }) {
    final missing = missingEnvironment(fields);
    if (missing.isNotEmpty) return '请先配置：${missing.join('、')}';
    if (!forLinuxChat) return null;
    final private = missingEnvironment(fields, forLinuxChat: true);
    return private.isEmpty ? null : '请在工具包配置中允许聊天工具读取：${private.join('、')}';
  }

  bool get needsIndexUpdate => indexVersion < _packageIndexVersion;
}

/// 每个工具包用独立文件保存。文件头记录预览内容，其后保留原始文件的字节。
class OxOperitPackageStore {
  OxOperitPackageStore({required String statePath, OxVaultClient? vault})
    : _vault = vault ?? OxPlatformVaultClient(),
      _directory = Directory(
        '${File(statePath).parent.path}${Platform.pathSeparator}operit-packages',
      );

  static const _maxHeaderBytes = 4 * 1024 * 1024;
  static final _keyPattern = RegExp(r'^[a-f0-9]{64}$');
  final Directory _directory;
  final OxVaultClient _vault;
  static String _installationId() {
    final random = Random.secure();
    return base64Url.encode(List.generate(16, (_) => random.nextInt(256)));
  }

  final _indexUpdates = <(String, String), Future<OxInstalledOperitPackage?>>{};

  Future<OxOperitPackageDraft> prepare(OxPickedFile file) async {
    final bytes = await _readSource(file);
    final sourceDigest = OxHarnessDigest.sha256HexBytes(bytes);
    final package = await OxOperitToolPackageReader().read(
      file,
      sourceBytes: bytes,
    );
    return (package: package, file: file, sourceDigest: sourceDigest);
  }

  Future<List<OxInstalledOperitPackage>> list() async {
    if (!await _directory.exists()) return const [];
    final installed = <OxInstalledOperitPackage>[];
    for (final entity in await _directory.list(followLinks: false).toList()) {
      if (entity is! File || !entity.path.endsWith('.oxpkg')) continue;
      final key = entity.uri.pathSegments.last.split('.').first;
      if (!_keyPattern.hasMatch(key)) continue;
      try {
        final record = _readRecord(entity, key);
        final current = record.needsIndexUpdate
            ? await refreshIndex(key, record.sourceDigest) ?? find(key)
            : record;
        if (current != null) installed.add(current);
      } on Exception {
        continue;
      } on TypeError {
        continue;
      }
    }
    return installed..sort((a, b) => a.package.name.compareTo(b.package.name));
  }

  /// 列表与聊天可同时请求同一版索引，共用一次读取、校验和写入。
  Future<OxInstalledOperitPackage?> refreshIndex(String key, String digest) {
    final binding = (key, digest);
    return _indexUpdates.putIfAbsent(
      binding,
      () => _updateIndex(key, digest).whenComplete(() {
        _indexUpdates.remove(binding);
      }),
    );
  }

  Future<OxInstalledOperitPackage?> _updateIndex(
    String key,
    String digest,
  ) async {
    final saved = find(key);
    if (saved == null ||
        saved.sourceDigest != digest ||
        !saved.needsIndexUpdate) {
      return saved;
    }
    final Uint8List bytes;
    final _FileStamp stamp;
    try {
      stamp = _fileStamp(_recordFile(saved.key));
      bytes = await readSource(saved);
    } on FormatException {
      return null;
    } on FileSystemException {
      return find(saved.key);
    }
    try {
      final source = OxPickedFile(
        path: _recordFile(saved.key).path,
        name: saved.filename,
        sizeBytes: bytes.length,
      );
      final package = await OxOperitToolPackageReader().read(
        source,
        sourceBytes: bytes,
      );
      final draft = (
        file: source,
        package: package,
        sourceDigest: saved.sourceDigest,
      );
      if (keyFor(draft) == saved.key) {
        final valid = await _write(
          draft,
          bytes,
          replaceDigest: saved.sourceDigest,
          indexedAt: stamp,
        );
        if (!valid) return null;
      }
    } on Exception {
      // 归档读取器不可用或索引写入失败时，保留已有清单。
    }
    return find(saved.key);
  }

  String keyFor(OxOperitPackageDraft draft) {
    final kind = draft.file.name.toLowerCase().endsWith('.toolpkg')
        ? 'toolpkg'
        : 'script';
    return OxHarnessDigest.sha256Hex('$kind:${draft.package.id}');
  }

  Future<void> install(
    OxOperitPackageDraft draft, {
    String? replaceDigest,
    Future<void> Function(void Function() commit)? confirmReplacement,
  }) async {
    final bytes = await _readSource(draft.file);
    if (OxHarnessDigest.sha256HexBytes(bytes) != draft.sourceDigest) {
      throw const FormatException('文件已更改，请重新预览');
    }
    await _write(
      draft,
      bytes,
      replaceDigest: replaceDigest,
      confirmReplacement: confirmReplacement,
    );
  }

  Future<bool> _write(
    OxOperitPackageDraft draft,
    Uint8List bytes, {
    required String? replaceDigest,
    _FileStamp? indexedAt,
    OxInstalledOperitPackage? editing,
    Map<String, String>? sealed,
    Set<String>? chatReadable,
    Future<void> Function(void Function() commit)? confirmReplacement,
  }) async {
    final package = draft.package;
    final key = keyFor(draft);
    final retain = editing ?? (indexedAt == null ? null : find(key));
    final access =
        chatReadable ?? retain?.chatReadableEnvironment ?? const <String>{};
    final manifest = utf8.encode(
      jsonEncode({
        'indexVersion': _packageIndexVersion,
        'installation': retain?.installation ?? _installationId(),
        'environmentRevision':
            (retain?.environmentRevision ?? 0) + (editing == null ? 0 : 1),
        'environment': [
          for (final field in package.environment) field.toJson(),
        ],
        'settings': sealed ?? retain?.sealedEnvironment ?? <String, String>{},
        if (access.isNotEmpty)
          'chatReadableEnvironment': (access.toList()..sort()),
        'id': package.id,
        'name': package.name,
        'version': package.version,
        'filename': draft.file.name,
        'digest': draft.sourceDigest,
        'size': bytes.length,
        'tools': package.tools
            .map(
              (tool) => {
                'name': tool.name,
                'description': tool.description,
                'parameters': tool.parameters,
                'inputSchema': tool.inputSchema,
                'advice': tool.advice,
              },
            )
            .toList(),
      }),
    );
    if (manifest.length > _maxHeaderBytes) {
      throw const FormatException('工具清单超过保存上限');
    }
    await _directory.create(recursive: true);
    final temporary = await _directory.createTemp('.pending-');
    try {
      final target = _recordFile(key);
      final stage = File(
        '${temporary.path}${Platform.pathSeparator}package.oxpkg',
      );
      final output = await stage.open(mode: FileMode.write);
      try {
        await output.writeFrom(
          (ByteData(4)..setUint32(0, manifest.length)).buffer.asUint8List(),
        );
        await output.writeFrom(manifest);
        await output.writeFrom(bytes);
        await output.flush();
      } finally {
        await output.close();
      }
      if (indexedAt != null) {
        final now = _fileStamp(target);
        if (now != indexedAt) {
          final changed = find(key);
          if (changed == null ||
              changed.sourceDigest != replaceDigest ||
              !changed.needsIndexUpdate) {
            return true;
          }
          // 文件在解包期间被改写。原始字节仍匹配才可用暂存的索引替换它。
          try {
            await readSource(changed);
          } on FormatException {
            return false;
          }
          if (_fileStamp(target) != now) return false;
        }
      }
      void commit() => _withRecordLock(() {
        // 检查和替换在同一个同步段完成，防止旧确认覆盖更新后的包。
        final current = target.existsSync() ? _readRecord(target, key) : null;
        if (current?.sourceDigest != replaceDigest) {
          throw const FormatException('工具包已更改，请刷新后重试');
        }
        if (editing != null &&
            (current?.installation != editing.installation ||
                current?.environmentRevision != editing.environmentRevision)) {
          throw const FormatException('配置已更改，请重新打开工具包');
        }
        if (editing != null ||
            current == null ||
            current.sourceDigest != draft.sourceDigest ||
            (current.indexVersion < _packageIndexVersion &&
                current.filename == draft.file.name)) {
          stage.renameSync(target.path);
        }
      });

      if (confirmReplacement == null) {
        commit();
      } else {
        await confirmReplacement(commit);
      }
      return true;
    } finally {
      await temporary.delete(recursive: true);
    }
  }

  static _FileStamp _fileStamp(File file) {
    final stat = file.statSync();
    return (stat.modified, stat.changed, stat.size);
  }

  void _withRecordLock(void Function() change) {
    final lock = File('${_directory.path}.lock')
        .openSync(mode: FileMode.append);
    try {
      try {
        lock.lockSync(FileLock.exclusive);
      } on FileSystemException {
        throw const FormatException('工具包正在保存，请稍后重试');
      }
      change();
    } finally {
      lock.closeSync();
    }
  }

  Future<void> remove(OxInstalledOperitPackage installed) async =>
      removeSync(installed);

  void removeSync(OxInstalledOperitPackage installed) {
    final file = _recordFile(installed.key);
    if (!file.existsSync()) return;
    _withRecordLock(() {
      if (!file.existsSync()) return;
      currentInstallation(installed);
      file.deleteSync();
    });
  }

  Future<Uint8List> readSource(OxInstalledOperitPackage installed) async {
    final input = await _recordFile(installed.key).open();
    try {
      final prefix = await input.read(4);
      if (prefix.length != 4) throw const FormatException('工具包记录不完整');
      final offset = 4 + ByteData.sublistView(prefix).getUint32(0);
      final size = await input.length() - offset;
      if (offset > 4 + _maxHeaderBytes ||
          size < 1 ||
          size > OxFilePickerService.maxAttachmentBytes) {
        throw const FormatException('工具包文件大小无效');
      }
      await input.setPosition(offset);
      final bytes = await input.read(size);
      if (OxHarnessDigest.sha256HexBytes(bytes) != installed.sourceDigest) {
        throw const FormatException('工具包已更改，请重新打开');
      }
      return bytes;
    } finally {
      await input.close();
    }
  }

  File _recordFile(String key) {
    if (!_keyPattern.hasMatch(key)) throw const FormatException('工具包标识无效');
    return File('${_directory.path}${Platform.pathSeparator}$key.oxpkg');
  }

  OxInstalledOperitPackage? find(String key) {
    if (!_keyPattern.hasMatch(key)) return null;
    try {
      return _readRecord(_recordFile(key), key);
    } on Exception {
      return null;
    } on TypeError {
      return null;
    }
  }

  static OxInstalledOperitPackage _readRecord(File file, String key) {
    final input = file.openSync();
    try {
      final prefix = input.readSync(4);
      if (prefix.length != 4) throw const FormatException('工具包记录不完整');
      final length = ByteData.sublistView(prefix).getUint32(0);
      if (length > _maxHeaderBytes) throw const FormatException('工具清单过大');
      final metadata = input.readSync(length);
      if (metadata.length != length) throw const FormatException('工具清单不完整');
      final record = jsonDecode(utf8.decode(metadata)) as Map<String, dynamic>;
      final size = record['size'] as int;
      if (size < 1 ||
          size > OxFilePickerService.maxAttachmentBytes ||
          input.lengthSync() != 4 + length + size) {
        throw const FormatException('工具包文件不完整');
      }
      return OxInstalledOperitPackage(
        key: key,
        indexVersion: record['indexVersion'] as int? ?? 0,
        installation:
            record['installation'] as String? ?? 'legacy:${record['digest']}',
        environmentRevision: record['environmentRevision'] as int? ?? 0,
        chatReadableEnvironment: Set<String>.unmodifiable(
          (record['chatReadableEnvironment'] as List? ?? const [])
              .whereType<String>(),
        ),
        sealedEnvironment: Map<String, String>.unmodifiable(
          (record['settings'] as Map? ?? const {}).cast<String, String>(),
        ),
        filename: record['filename'] as String,
        sourceDigest: record['digest'] as String,
        package: OxOperitToolPackage(
          id: record['id'] as String,
          environment: List.unmodifiable([
            for (final item in record['environment'] as List? ?? const [])
              OxOperitEnvironmentField.fromJson(item as Map<String, dynamic>),
          ]),
          name: record['name'] as String,
          version: record['version'] as String,
          tools: List.unmodifiable([
            for (final tool in record['tools'] as List)
              (
                name: tool['name'] as String,
                description: tool['description'] as String,
                parameters: List<String>.unmodifiable(
                  tool['parameters'] as List,
                ),
                inputSchema: tool['inputSchema'] is Map<String, dynamic>
                    ? tool['inputSchema'] as Map<String, dynamic>
                    : <String, dynamic>{
                        'type': 'object',
                        'properties': <String, dynamic>{
                          for (final name in tool['parameters'] as List)
                            name as String: <String, dynamic>{},
                        },
                      },
                advice: tool['advice'] as bool,
              ),
          ]),
        ),
      );
    } finally {
      input.closeSync();
    }
  }

  static Future<Uint8List> _readSource(OxPickedFile selected) async {
    const maxBytes = OxFilePickerService.maxAttachmentBytes;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in File(selected.path).openRead(0, maxBytes + 1)) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) throw const FormatException('工具包超过 16 MB');
    }
    if (bytes.isEmpty) throw const FormatException('所选文件为空');
    return bytes.takeBytes();
  }
}
