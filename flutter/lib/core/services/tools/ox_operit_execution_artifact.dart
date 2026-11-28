part of 'ox_operit_tool_package.dart';

typedef OxOperitTranspile = Future<OxOperitTsUnit> Function({
  required String fileName,
  required String source,
  bool inspectOnly,
  void Function()? checkCurrent,
});

/// 从原始字节和清单生成运行时使用的 CommonJS 脚本或归档。
class OxOperitExecutionArtifact {
  const OxOperitExecutionArtifact(this.transpile);

  static const maxScriptBytes = 96 * 1024;
  static const _maxDependencyBytes = 512 * 1024;
  static final _invalidPath = RegExp(r'[\\:\x00-\x1f\x7f]');
  final OxOperitTranspile transpile;

  Future<Uint8List> build({
    required String filename,
    required Uint8List bytes,
    required Map<String, dynamic>? manifest,
    void Function()? checkCurrent,
  }) async {
    checkCurrent?.call();
    if (manifest == null) {
      final path = '${filename.substring(0, filename.length - 3)}.ts';
      if (!_validModulePath(path) ||
          path.contains('/') ||
          !_isTypeScript(path)) {
        throw FormatException('TypeScript 文件名无效：$filename');
      }
      _checkSize(path, bytes.length);
      final source = _decodeSource(path, bytes);
      final result = await transpile(
        fileName: path,
        source: source,
        checkCurrent: checkCurrent,
      );
      checkCurrent?.call();
      if (result.imports.isNotEmpty) {
        final dependency = result.imports.first;
        throw _importError(path, dependency, '独立脚本的运行依赖须放在 ToolPkg 中');
      }
      return _scriptBytes(path, source, result.output);
    }
    return _buildArchive(bytes, manifest, checkCurrent);
  }

  Future<Uint8List> _buildArchive(
    Uint8List bytes,
    Map<String, dynamic> manifest,
    void Function()? checkCurrent,
  ) async {
    final archive = await Isolate.run(() => _OperitArtifactArchive.read(bytes));
    checkCurrent?.call();
    final main = manifest['main'];
    if (main != null && main is! String) {
      throw const FormatException('工具包主入口无效');
    }
    final subpackages = OxOperitToolPackageReader._subpackageEntries(
      manifest,
      allowTypeScript: true,
    );
    final roots = {if (main is String) main, ...subpackages.values};
    for (final entry in roots) {
      if (!_validModulePath(entry) ||
          !(_isTypeScript(entry) || entry.endsWith('.js')) ||
          !archive.hasFile(entry)) {
        throw FormatException('工具包入口无效或缺失：$entry');
      }
    }

    final sources = roots.toSet();
    final pending = roots.toList();
    final generated = <String, Uint8List>{};
    var sourceBytes = 0;
    var executableBytes = 0;
    for (var i = 0; i < pending.length; i++) {
      checkCurrent?.call();
      final path = pending[i];
      final isTypeScript = _isTypeScript(path);
      final outputPath = _javascriptPath(path);
      if (isTypeScript && archive.entries.containsKey(outputPath)) {
        throw FormatException('TypeScript 运行路径冲突：$path → $outputPath');
      }
      final bytes = archive.readModule(path);
      final source = _decodeSource(path, bytes);
      if (path.endsWith('.json')) {
        sourceBytes += bytes.length;
        executableBytes += bytes.length;
      } else {
        final compiled = await transpile(
          fileName: path,
          source: source,
          inspectOnly: !isTypeScript,
          checkCurrent: checkCurrent,
        );
        checkCurrent?.call();
        final output = _scriptBytes(path, source, compiled.output);
        if (isTypeScript || compiled.output != source) {
          generated[outputPath] = output;
        }
        if (!roots.contains(path)) {
          sourceBytes += bytes.length;
          executableBytes += output.length;
        }
        for (final dependency in compiled.imports) {
          final resolved = _resolve(archive, path, dependency);
          if (sources.add(resolved)) pending.add(resolved);
        }
      }
      if (sourceBytes > _maxDependencyBytes ||
          executableBytes > _maxDependencyBytes) {
        throw const FormatException('工具包模块超过 512 KiB');
      }
    }

    final executionManifest = {
      ...manifest,
      if (main is String) 'main': _javascriptPath(main),
      if (manifest['subpackages'] != null)
        'subpackages': [
          for (final sub in OxOperitToolPackageReader._objects(
            manifest['subpackages'],
          ))
            {
              ...sub,
              'entry': _javascriptPath(
                subpackages[(sub['id'] as String).trim()]!,
              ),
            },
        ],
    };
    final result = await Isolate.run(
      () => archive.encode(executionManifest, generated),
    );
    checkCurrent?.call();
    return result;
  }

  static String _resolve(
    _OperitArtifactArchive archive,
    String importer,
    OxOperitTsImport import,
  ) {
    final request = import.specifier;
    final base = _resolveRelative(importer, request, import);
    final original = import.originalSpecifier;
    if (original != null && _isTypeScript(original)) {
      final path = _resolveRelative(importer, original, import);
      if (archive.hasFile(path)) return path;
    }
    if (request.endsWith('.ts') ||
        request.endsWith('.tsx') ||
        request.endsWith('.mts') ||
        request.endsWith('.cts')) {
      throw _importError(importer, import, '模块扩展名不受支持');
    }
    final candidates = base.isEmpty
        ? const ['index.js']
        : [base, '$base.js', '$base.json', '$base/index.js'];
    for (final candidate in candidates) {
      if (!_validModulePath(candidate)) continue;
      if (candidate.endsWith('.json') && archive.hasFile(candidate)) {
        return candidate;
      }
      if (!candidate.endsWith('.js')) continue;
      if (archive.hasFile(candidate)) return candidate;
      final source = '${candidate.substring(0, candidate.length - 3)}.ts';
      if (_isTypeScript(source) && archive.hasFile(source)) return source;
    }
    throw _importError(importer, import, '找不到包内模块');
  }

  static String _resolveRelative(
    String importer,
    String request,
    OxOperitTsImport import,
  ) {
    if (request.length > 384 ||
        _invalidPath.hasMatch(request) ||
        !(request.startsWith('./') || request.startsWith('../'))) {
      throw _importError(importer, import, '模块须使用包内相对路径');
    }
    final parts = importer.split('/')..removeLast();
    for (final part in request.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part != '..') {
        parts.add(part);
      } else if (parts.isEmpty) {
        throw _importError(importer, import, '模块路径超出工具包');
      } else {
        parts.removeLast();
      }
    }
    return parts.join('/');
  }

  static bool _validModulePath(String path) =>
      path.length <= 384 &&
      !_invalidPath.hasMatch(path) &&
      path
          .split('/')
          .every((part) => part.isNotEmpty && part != '.' && part != '..');

  static bool _isTypeScript(String path) =>
      path.endsWith('.ts') && !path.endsWith('.d.ts');

  static String _javascriptPath(String path) =>
      _isTypeScript(path) ? '${path.substring(0, path.length - 3)}.js' : path;

  static FormatException _importError(
    String path,
    OxOperitTsImport import,
    String reason,
  ) {
    final location = import.line == null
        ? path
        : '$path:${import.line}:${import.column ?? 1}';
    return FormatException(
      '$location $reason：${import.originalSpecifier ?? import.specifier}',
    );
  }

  static void _checkSize(String path, int length) {
    if (length > maxScriptBytes) {
      throw FormatException('模块超过 96 KiB：$path');
    }
  }

  static String _decodeSource(String path, Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw FormatException('模块须使用 UTF-8 编码：$path');
    }
  }

  static Uint8List _scriptBytes(String path, String source, String output) {
    String? metadata(String text) => OxOperitToolPackageReader._metadata
        .firstMatch(OxOperitToolPackageReader._withoutBom(text))
        ?.group(1);
    final declaration = metadata(source);
    final bytes = utf8.encode(
      declaration == null || metadata(output) == declaration
          ? output
          : '$declaration\n$output',
    );
    _checkSize(path, bytes.length);
    return bytes;
  }
}

class _OperitArtifactArchive {
  const _OperitArtifactArchive(this.entries);

  final Map<String, zip.ZipFileHeader> entries;

  static _OperitArtifactArchive read(Uint8List bytes) {
    final input = zip.InputMemoryStream(bytes);
    final directory = zip.ZipDirectory();
    final entries = <String, zip.ZipFileHeader>{};
    try {
      for (final entry in directory.headers(input, verify: true)) {
        if (entries.length >= 2048) {
          throw const FormatException('工具包文件数量超过上限');
        }
        final name = entry.filename;
        final path = name.endsWith('/')
            ? name.substring(0, name.length - 1)
            : name;
        if (!OxOperitExecutionArtifact._validModulePath(path) ||
            entries.containsKey(path) ||
            (entry.externalFileAttributes >> 16 & 0xf000) == 0xa000) {
          throw FormatException('工具包包含无效或重复的归档路径：$name');
        }
        entries[path] = entry;
      }
      if (directory.filePosition < 0) {
        throw const FormatException('ToolPkg 压缩包不完整');
      }
      return _OperitArtifactArchive(entries);
    } on zip.ArchiveException {
      throw const FormatException('无法读取 ToolPkg 压缩包');
    }
  }

  bool hasFile(String path) => entries[path]?.filename == path;

  Uint8List readModule(String path) {
    final entry = entries[path]!;
    OxOperitExecutionArtifact._checkSize(path, entry.uncompressedSize);
    try {
      final file = _file(entry);
      final output = zip.OutputMemoryStream(size: entry.uncompressedSize);
      file.decompress(output);
      return output.getBytes();
    } on zip.ArchiveException {
      throw FormatException('工具包模块无法解压：$path');
    }
  }

  static zip.ZipFile _file(zip.ZipFileHeader entry) {
    final file = entry.file;
    if (file == null ||
        (entry.generalPurposeBitFlag & 1) != 0 ||
        (file.flags & 1) != 0 ||
        !const {0, 8}.contains(entry.compressionMethod) ||
        entry.uncompressedSize < 0 ||
        file.uncompressedSize != entry.uncompressedSize) {
      throw FormatException('工具包模块格式无效：${entry.filename}');
    }
    file.throwOnError = true;
    return file;
  }

  Uint8List encode(
    Map<String, dynamic> manifest,
    Map<String, Uint8List> generated,
  ) {
    final outputManifest = utf8.encode(jsonEncode(manifest));
    if (outputManifest.length > OxOperitToolPackageReader._maxScriptBytes) {
      throw const FormatException('派生清单超过读取上限');
    }
    final output = zip.Archive();
    output.addFile(
      zip.ArchiveFile.bytes('manifest.json', outputManifest)..lastModTime = 0,
    );
    try {
      for (final entry in entries.values) {
        final path = entry.filename;
        if (path == 'manifest.json' ||
            generated.containsKey(path) ||
            !(path.endsWith('.js') || path.endsWith('.json'))) {
          continue;
        }
        final file = _file(entry);
        // 已构建模块沿用归档中的数据，运行时按原有大小及路径规则读取。
        output.addFile(
          zip.ArchiveFile.file(path, entry.uncompressedSize, file)
            ..lastModTime = 0
            ..crc32 = entry.crc32
            ..compression = file.compressionMethod,
        );
      }
      for (final entry in generated.entries) {
        output.addFile(
          zip.ArchiveFile.bytes(entry.key, entry.value)..lastModTime = 0,
        );
      }
      if (output.length > 2048) {
        throw const FormatException('工具包文件数量超过上限');
      }
      final bytes = zip.ZipEncoder().encodeBytes(output);
      if (bytes.length > OxFilePickerService.maxAttachmentBytes) {
        throw const FormatException('派生工具包超过 16 MB');
      }
      return bytes;
    } on zip.ArchiveException {
      throw const FormatException('无法构造派生 ToolPkg 压缩包');
    }
  }
}
