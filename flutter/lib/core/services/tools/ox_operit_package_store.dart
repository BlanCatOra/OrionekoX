import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';
import 'package:orionekox/core/services/tools/ox_operit_typescript.dart';

part 'ox_operit_environment.dart';

typedef OxOperitPackageDraft = ({
  OxOperitToolPackage package,
  OxPickedFile file,
  String sourceDigest,
});

const _packageIndexVersion = 2;
typedef _FileStamp = (DateTime, DateTime, int);
const _artifactVersion = 1;

typedef OxOperitExecutionReference = ({
  String kind,
  String sourceDigest,
  String compilerKey,
  String artifactDigest,
  int size,
});

typedef _CompiledExecution = ({
  OxOperitExecutionReference reference,
  Uint8List bytes,
});

extension on OxOperitExecutionReference {
  String get _filename =>
      '$sourceDigest-${OxHarnessDigest.sha256Hex(compilerKey)}-$artifactDigest.bin';

  Map<String, dynamic> _toJson() => {
    'version': _artifactVersion,
    'kind': kind,
    'sourceDigest': sourceDigest,
    'compilerKey': compilerKey,
    'artifactDigest': artifactDigest,
    'size': size,
  };
}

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
    this.archiveNeedsTypeScript,
    this.executionArtifact,
  });

  final String key;
  final OxOperitToolPackage package;
  final String filename;
  final String sourceDigest;
  final int indexVersion, environmentRevision;
  final String installation;
  final Map<String, String> sealedEnvironment;
  final Set<String> chatReadableEnvironment;
  final bool? archiveNeedsTypeScript;
  final OxOperitExecutionReference? executionArtifact;
  bool get requiresTypeScript =>
      filename.toLowerCase().endsWith('.ts') ||
      (archiveNeedsTypeScript ?? package.requiresTypeScript);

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
  OxOperitPackageStore({
    required String statePath,
    OxVaultClient? vault,
    OxOperitTranspile? transpile,
    String compilerKey = OxOperitTypeScript.compilerKey,
  }) : _vault = vault ?? OxPlatformVaultClient(),
       _builder = OxOperitExecutionArtifact(
         transpile ?? const OxOperitTypeScript().transpile,
       ),
       _compilerKey = '$compilerKey;artifact=$_artifactVersion',
       _directory = Directory(
         '${File(statePath).parent.path}${Platform.pathSeparator}operit-packages',
       );

  static const _maxHeaderBytes = 4 * 1024 * 1024;
  static final _keyPattern = RegExp(r'^[a-f0-9]{64}$');
  final Directory _directory;
  final OxVaultClient _vault;
  final OxOperitExecutionArtifact _builder;
  final String _compilerKey;
  static String _installationId() {
    final random = Random.secure();
    return base64Url.encode(List.generate(16, (_) => random.nextInt(256)));
  }

  final _indexUpdates = <(String, String), Future<OxInstalledOperitPackage?>>{};
  final _compilations = <(String, String), Future<_CompiledExecution>>{};
  final _previews = Expando<_CompiledExecution>();

  Future<OxOperitPackageDraft> prepare(OxPickedFile file) async {
    final bytes = await _readSource(file);
    final sourceDigest = OxHarnessDigest.sha256HexBytes(bytes);
    final source = await OxOperitToolPackageReader().readWithManifest(
      file,
      sourceBytes: bytes,
    );
    final draft = (
      package: source.package,
      file: file,
      sourceDigest: sourceDigest,
    );
    if (!source.package.requiresTypeScript) return draft;
    try {
      _previews[source.package] = await _compile(
        key: keyFor(draft),
        filename: file.name,
        sourceDigest: sourceDigest,
        source: bytes,
        manifest: source.manifest,
      );
      return draft;
    } on FormatException catch (error) {
      return (
        package: source.package.withExecutionIssue(error.message),
        file: file,
        sourceDigest: sourceDigest,
      );
    }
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
    OxInstalledOperitPackage? replacingSnapshot,
    Future<void> Function(void Function() commit)? confirmReplacement,
  }) async {
    final previous = find(keyFor(draft));
    if (previous?.sourceDigest != replaceDigest) _changedPackage();
    if (replacingSnapshot != null) _verifySnapshot(previous, replacingSnapshot);
    final bytes = await _readSource(draft.file);
    if (OxHarnessDigest.sha256HexBytes(bytes) != draft.sourceDigest) {
      throw const FormatException('文件已更改，请重新预览');
    }
    final issue = draft.package.executionIssue;
    if (issue != null) throw FormatException(issue);
    _CompiledExecution? compiled;
    if (draft.package.requiresTypeScript ||
        draft.file.name.toLowerCase().endsWith('.ts')) {
      final prepared = _previews[draft.package];
      final isArchive = _isArchive(draft.file.name);
      if (prepared != null &&
          prepared.reference.sourceDigest == draft.sourceDigest &&
          prepared.reference.kind == (isArchive ? 'archive' : 'script')) {
        compiled = prepared;
      } else {
        final manifest = isArchive
            ? await OxOperitToolPackageReader().readArchiveManifest(bytes)
            : null;
        compiled = await _compile(
          key: keyFor(draft),
          filename: draft.file.name,
          sourceDigest: draft.sourceDigest,
          source: bytes,
          manifest: manifest,
        );
      }
    }
    await _write(
      draft,
      bytes,
      replaceDigest: replaceDigest,
      expected: previous,
      compiled: compiled,
      confirmReplacement: confirmReplacement,
    );
  }

  Future<_CompiledExecution> _compile({
    required String key,
    required String filename,
    required String sourceDigest,
    required Uint8List source,
    required Map<String, dynamic>? manifest,
  }) {
    final binding = (key, sourceDigest);
    return _compilations.putIfAbsent(binding, () async {
      try {
        final bytes = await _builder.build(
          filename: filename,
          bytes: source,
          manifest: manifest,
        );
        return (
          bytes: bytes,
          reference: (
            kind: manifest == null ? 'script' : 'archive',
            sourceDigest: sourceDigest,
            compilerKey: _compilerKey,
            artifactDigest: OxHarnessDigest.sha256HexBytes(bytes),
            size: bytes.length,
          ),
        );
      } finally {
        _compilations.remove(binding);
      }
    });
  }

  Future<bool> _write(
    OxOperitPackageDraft draft,
    Uint8List bytes, {
    required String? replaceDigest,
    _FileStamp? indexedAt,
    OxInstalledOperitPackage? editing,
    OxInstalledOperitPackage? expected,
    bool repairing = false,
    _CompiledExecution? compiled,
    Map<String, String>? sealed,
    Set<String>? chatReadable,
    Future<void> Function(void Function() commit)? confirmReplacement,
  }) async {
    final package = draft.package;
    final key = keyFor(draft);
    final base = editing ?? expected ?? (indexedAt == null ? null : find(key));
    final retain = base?.sourceDigest == draft.sourceDigest ? base : null;
    final installation = retain?.installation ?? _installationId();
    OxOperitExecutionReference? artifactFor(
      OxInstalledOperitPackage? current,
    ) =>
        compiled?.reference ??
        (current?.sourceDigest == draft.sourceDigest
            ? current?.executionArtifact
            : null);
    Uint8List header(
      OxInstalledOperitPackage? saved,
      OxOperitExecutionReference? artifact,
    ) {
      final access =
          chatReadable ?? saved?.chatReadableEnvironment ?? const <String>{};
      final archive = _isArchive(draft.file.name);
      final needsTypeScript =
          package.requiresTypeScript ||
          saved?.archiveNeedsTypeScript == true ||
          artifact?.kind == 'archive';
      final manifest = utf8.encode(
        jsonEncode({
          'indexVersion': repairing
              ? saved!.indexVersion
              : _packageIndexVersion,
          'installation': saved?.installation ?? installation,
          'environmentRevision':
              (saved?.environmentRevision ?? 0) + (editing == null ? 0 : 1),
          'environment': [
            for (final field in package.environment) field.toJson(),
          ],
          'settings': sealed ?? saved?.sealedEnvironment ?? <String, String>{},
          if (access.isNotEmpty)
            'chatReadableEnvironment': (access.toList()..sort()),
          'id': package.id,
          'name': package.name,
          'version': package.version,
          'filename': draft.file.name,
          'digest': draft.sourceDigest,
          'size': bytes.length,
          if (archive &&
              (needsTypeScript ||
                  editing == null ||
                  saved?.archiveNeedsTypeScript != null))
            'requiresTypeScript': needsTypeScript,
          if (artifact != null) 'executionArtifact': artifact._toJson(),
          'tools': [
            for (final tool in package.tools)
              {
                'name': tool.name,
                'description': tool.description,
                'parameters': tool.parameters,
                'inputSchema': tool.inputSchema,
                'advice': tool.advice,
              },
          ],
        }),
      );
      if (manifest.length > _maxHeaderBytes) {
        throw const FormatException('工具清单超过保存上限');
      }
      return manifest;
    }

    final initialArtifact = artifactFor(retain);
    final manifest = header(retain, initialArtifact);
    await _directory.create(recursive: true);
    final temporary = await _directory.createTemp('.pending-');
    try {
      final target = _recordFile(key);
      final stage = File(
        '${temporary.path}${Platform.pathSeparator}package.oxpkg',
      );
      final stagedArtifact = compiled == null
          ? null
          : File('${temporary.path}${Platform.pathSeparator}executable.bin');
      final output = await stage.open(mode: FileMode.write);
      try {
        await output.writeFrom(_prefix(manifest.length));
        await output.writeFrom(manifest);
        await output.writeFrom(bytes);
        await output.flush();
      } finally {
        await output.close();
      }
      if (stagedArtifact != null) {
        await stagedArtifact.writeAsBytes(compiled!.bytes, flush: true);
      }
      var validatedStamp = indexedAt;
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
          validatedStamp = now;
        }
      }
      var committed = false;
      void commit() => _withRecordLock(() {
        if (committed) return;
        // 检查和替换在同一个同步段完成，防止旧确认覆盖更新后的包。
        final current = target.existsSync() ? _readRecord(target, key) : null;
        if (current?.sourceDigest != replaceDigest) _changedPackage();
        if (editing != null) _verifySnapshot(current, editing);
        if (expected != null) _verifySnapshot(current, expected);
        if (validatedStamp != null && _fileStamp(target) != validatedStamp) {
          _changedPackage();
        }
        if (editing != null ||
            current == null ||
            current.sourceDigest != draft.sourceDigest ||
            (current.filename == draft.file.name &&
                (current.needsIndexUpdate || compiled != null))) {
          final next = artifactFor(current);
          if (next != initialArtifact) {
            final latest = header(current, next);
            final output = stage.openSync(mode: FileMode.write);
            try {
              output.writeFromSync(_prefix(latest.length));
              output.writeFromSync(latest);
              output.writeFromSync(bytes);
              output.flushSync();
            } finally {
              output.closeSync();
            }
          }
          _publish(
            target,
            stage,
            key: key,
            previous: current?.executionArtifact,
            next: next,
            stagedArtifact: stagedArtifact,
          );
        }
        committed = true;
      });

      if (confirmReplacement == null) {
        commit();
      } else {
        await confirmReplacement(commit);
      }
      if (!committed) throw const FormatException('已取消保存工具包');
      return true;
    } finally {
      await temporary.delete(recursive: true);
    }
  }

  static Uint8List _prefix(int length) =>
      (ByteData(4)..setUint32(0, length)).buffer.asUint8List();

  static bool _isArchive(String filename) =>
      filename.toLowerCase().endsWith('.toolpkg');

  static Never _changedPackage() =>
      throw const FormatException('工具包已更改，请刷新后重试');

  static void _verifySnapshot(
    OxInstalledOperitPackage? current,
    OxInstalledOperitPackage snapshot,
  ) {
    if (current == null ||
        current.key != snapshot.key ||
        current.sourceDigest != snapshot.sourceDigest ||
        current.installation != snapshot.installation) {
      _changedPackage();
    }
    if (current.environmentRevision != snapshot.environmentRevision) {
      throw const FormatException('配置已更改，请重新打开工具包');
    }
  }

  File _artifactFile(String key, OxOperitExecutionReference reference) {
    final separator = Platform.pathSeparator;
    return File(
      '${_directory.path}$separator.artifacts$separator$key'
      '$separator${reference._filename}',
    );
  }

  void _publish(
    File target,
    File stage, {
    required String key,
    required OxOperitExecutionReference? previous,
    required OxOperitExecutionReference? next,
    required File? stagedArtifact,
  }) {
    final changed = previous?._filename != next?._filename;
    if (stagedArtifact != null) {
      final artifact = _artifactFile(key, next!);
      artifact.parent.createSync(recursive: true);
      stagedArtifact.renameSync(artifact.path);
    }
    try {
      stage.renameSync(target.path);
    } catch (_) {
      if (stagedArtifact != null && changed) _discardArtifact(key, next);
      rethrow;
    }
    if (changed) _discardArtifact(key, previous);
  }

  void _discardArtifact(String key, OxOperitExecutionReference? reference) {
    if (reference == null) return;
    final file = _artifactFile(key, reference);
    try {
      if (file.existsSync()) file.deleteSync();
    } on FileSystemException {
      // 清理失败时仍保留已提交的安装记录。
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
      final current = currentInstallation(installed);
      file.deleteSync();
      _discardArtifact(installed.key, current.executionArtifact);
    });
  }

  /// 校验已安装的来源和执行字节，必要时从同一原件重新生成执行产物。
  Future<Uint8List> readExecutable(
    OxInstalledOperitPackage installed, {
    void Function()? checkCurrent,
  }) async {
    OxInstalledOperitPackage validate() {
      checkCurrent?.call();
      final current = currentInstallation(installed);
      _verifySnapshot(current, installed);
      return current;
    }

    final source = await readSource(validate());
    final current = validate();
    final isArchive = _isArchive(current.filename);
    if (!current.requiresTypeScript &&
        (!isArchive || current.archiveNeedsTypeScript == false)) {
      return source;
    }
    final reference = current.executionArtifact;
    if (current.requiresTypeScript &&
        reference != null &&
        reference.sourceDigest == current.sourceDigest &&
        reference.compilerKey == _compilerKey &&
        reference.kind == (isArchive ? 'archive' : 'script')) {
      final bytes = await _readArtifact(current.key, reference);
      validate();
      if (bytes != null) return bytes;
    }
    final manifest = isArchive
        ? await OxOperitToolPackageReader().readArchiveManifest(source)
        : null;
    validate();
    if (manifest != null &&
        !OxOperitToolPackageReader.archiveRequiresTypeScript(manifest)) {
      return source;
    }
    final compiled = await _compile(
      key: current.key,
      filename: current.filename,
      sourceDigest: current.sourceDigest,
      source: source,
      manifest: manifest,
    );
    validate();
    final draft = (
      file: OxPickedFile(
        path: _recordFile(current.key).path,
        name: current.filename,
        sizeBytes: source.length,
      ),
      sourceDigest: current.sourceDigest,
      package: current.package,
    );
    if (keyFor(draft) != current.key) _changedPackage();
    await _write(
      draft,
      source,
      replaceDigest: current.sourceDigest,
      expected: current,
      repairing: true,
      compiled: compiled,
      confirmReplacement: (commit) async {
        validate();
        commit();
      },
    );
    validate();
    return Uint8List.fromList(compiled.bytes);
  }

  Future<Uint8List?> _readArtifact(
    String key,
    OxOperitExecutionReference reference,
  ) async {
    final file = _artifactFile(key, reference);
    try {
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return null;
      }
      final input = await file.open();
      try {
        if (await input.length() != reference.size) return null;
        final bytes = await input.read(reference.size + 1);
        if (bytes.length != reference.size ||
            OxHarnessDigest.sha256HexBytes(bytes) != reference.artifactDigest) {
          return null;
        }
        return bytes;
      } finally {
        await input.close();
      }
    } on FileSystemException {
      return null;
    }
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

  static OxOperitExecutionReference? _readReference(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['version'] != _artifactVersion) {
      return null;
    }
    final kind = value['kind'];
    final sourceDigest = value['sourceDigest'];
    final artifactDigest = value['artifactDigest'];
    final compilerKey = value['compilerKey'];
    final size = value['size'];
    if (kind is! String ||
        (kind != 'script' && kind != 'archive') ||
        sourceDigest is! String ||
        !_keyPattern.hasMatch(sourceDigest) ||
        artifactDigest is! String ||
        !_keyPattern.hasMatch(artifactDigest) ||
        compilerKey is! String ||
        compilerKey.isEmpty ||
        compilerKey.length > 1024 ||
        size is! int ||
        size < 1 ||
        size >
            (kind == 'script'
                ? OxOperitExecutionArtifact.maxScriptBytes
                : OxFilePickerService.maxAttachmentBytes)) {
      return null;
    }
    return (
      sourceDigest: sourceDigest,
      artifactDigest: artifactDigest,
      compilerKey: compilerKey,
      kind: kind,
      size: size,
    );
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
      final filename = record['filename'] as String;
      final needsTypeScript = record['requiresTypeScript'];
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
        filename: filename,
        sourceDigest: record['digest'] as String,
        archiveNeedsTypeScript: needsTypeScript is bool
            ? needsTypeScript
            : null,
        executionArtifact: _readReference(record['executionArtifact']),
        package: OxOperitToolPackage(
          id: record['id'] as String,
          environment: List.unmodifiable([
            for (final item in record['environment'] as List? ?? const [])
              OxOperitEnvironmentField.fromJson(item as Map<String, dynamic>),
          ]),
          name: record['name'] as String,
          version: record['version'] as String,
          requiresTypeScript:
              needsTypeScript == true || filename.toLowerCase().endsWith('.ts'),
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
