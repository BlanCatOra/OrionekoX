import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart' as zip;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:hjson_dart/hjson_dart.dart' show HjsonDecodeError, hjsonDecode;
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_typescript.dart';

part 'ox_operit_execution_artifact.dart';

typedef OxOperitTool = ({
  String name,
  String description,
  List<String> parameters,
  Map<String, dynamic> inputSchema,
  bool advice,
});

class OxOperitEnvironmentField {
  const OxOperitEnvironmentField({
    required this.name,
    required this.scope,
    required this.description,
    required this.required,
    this.defaultValue,
  });

  final String name, scope, description;
  final bool required;
  final String? defaultValue;
  String get slot => jsonEncode([scope, name]);

  Map<String, dynamic> toJson() => {
    'name': name,
    'scope': scope,
    'description': description,
    'required': required,
    'defaultValue': ?defaultValue,
  };
  factory OxOperitEnvironmentField.fromJson(Map<String, dynamic> row) =>
      OxOperitEnvironmentField(
        name: row['name'] as String,
        scope: row['scope'] as String,
        description: row['description'] as String,
        required: row['required'] as bool,
        defaultValue: row['defaultValue'] as String?,
      );
}

class OxOperitToolPackage {
  const OxOperitToolPackage({
    required this.id,
    required this.name,
    required this.version,
    required this.tools,
    this.environment = const [],
    this.requiresTypeScript = false,
    this.executionIssue,
  });

  final String id;
  final String name;
  final String version;
  final List<OxOperitTool> tools;
  final List<OxOperitEnvironmentField> environment;
  final bool requiresTypeScript;
  final String? executionIssue;

  OxOperitToolPackage withExecutionIssue(String issue) => OxOperitToolPackage(
    id: id,
    name: name,
    version: version,
    tools: tools,
    environment: environment,
    requiresTypeScript: requiresTypeScript,
    executionIssue: issue,
  );

  Map<String, OxOperitEnvironmentField> get mainEnvironment {
    final groups = <String, List<OxOperitEnvironmentField>>{};
    for (final field in environment) {
      (groups[field.name] ??= []).add(field);
    }
    // 主包可读自己的配置。子包同名项只有在主清单指定了同名项时才有唯一取值。
    final fields = <String, OxOperitEnvironmentField>{};
    for (final entry in groups.entries) {
      final field = entry.value.length == 1
          ? entry.value.single
          : entry.value.where((f) => f.scope.isEmpty).firstOrNull;
      if (field != null) fields[entry.key] = field;
    }
    return fields;
  }

  Map<String, OxOperitEnvironmentField> environmentFor(String tool) {
    final scope = tool.contains(':') ? tool.split(':').first : '';
    return {
      for (final field in environment)
        if (field.scope.isEmpty || field.scope == scope) field.name: field,
    };
  }
}

/// 读取脚本声明和 ZIP 中显式列出的子包。
class OxOperitToolPackageReader {
  static const _channel = MethodChannel('orionekox/file_picker');
  static const _maxScriptBytes = 2 * 1024 * 1024;
  static final _metadata = RegExp(
    r"""^\s*(?:(?:"use strict"|'use strict')\s*;\s*)?(/\*\s*METADATA\b([\s\S]*?)\*/)""",
  );

  Future<OxOperitToolPackage> read(
    OxPickedFile selected, {
    Uint8List? sourceBytes,
  }) async =>
      (await readWithManifest(selected, sourceBytes: sourceBytes)).package;

  Future<({OxOperitToolPackage package, Map<String, dynamic>? manifest})>
  readWithManifest(OxPickedFile selected, {Uint8List? sourceBytes}) async {
    final filename = selected.name.toLowerCase();
    if (filename.endsWith('.toolpkg')) {
      return _readArchive(
        path: sourceBytes == null ? selected.path : null,
        archive: sourceBytes,
      );
    }
    if (!filename.endsWith('.js') && !filename.endsWith('.ts')) {
      throw const FormatException('请选择 Operit 的 JS、TS 或 ToolPkg 文件');
    }
    final bytes = sourceBytes ?? await _readScriptBytes(selected.path);
    if (bytes.length > _maxScriptBytes) {
      throw const FormatException('脚本超过 2 MB');
    }
    return (
      package: _packageFromMetadata(
        await _decodeManifest(_scriptMetadata(utf8.decode(bytes))),
        requiresTypeScript: filename.endsWith('.ts'),
      ),
      manifest: null,
    );
  }

  static Future<Uint8List> _readScriptBytes(String path) async {
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in File(path).openRead(0, _maxScriptBytes + 1)) {
      buffer.add(chunk);
      if (buffer.length > _maxScriptBytes) {
        throw const FormatException('脚本超过 2 MB');
      }
    }
    return buffer.takeBytes();
  }

  Future<({OxOperitToolPackage package, Map<String, dynamic> manifest})>
  _readArchive({String? path, Uint8List? archive}) async {
    final manifest = await _readManifest(path: path, archive: archive);
    final id = _requiredName(manifest['toolpkg_id'], '工具包 ID');
    final scripts = _subpackageEntries(manifest, allowTypeScript: true);
    final documents = scripts.isEmpty
        ? const <String, Uint8List>{}
        : await _readEntries(
            scripts.values.toList(),
            path: path,
            archive: archive,
          );
    final tools = <OxOperitTool>[];
    final environment = _environment(manifest);
    for (final row in scripts.entries) {
      final source = documents[row.value];
      if (source == null) throw FormatException('子包缺少入口文件：${row.value}');
      final metadata = await _decodeManifest(
        _scriptMetadata(utf8.decode(source)),
      );
      tools.addAll(_parseTools(metadata, prefix: row.key));
      environment.addAll(_environment(metadata, scope: row.key));
      if (environment.length > 128) {
        throw const FormatException('工具包最多可声明 128 项环境配置');
      }
      if (tools.length > 200) throw const FormatException('工具包超过 200 个工具');
    }
    return (
      package: OxOperitToolPackage(
        id: id,
        name: _label(manifest['display_name'], fallback: id),
        version: _label(manifest['version']),
        tools: List.unmodifiable(tools),
        environment: List.unmodifiable(environment),
        requiresTypeScript: _requiresTypeScript(manifest, scripts),
      ),
      manifest: manifest,
    );
  }

  Future<Map<String, dynamic>> readArchiveManifest(Uint8List archive) =>
      _readManifest(archive: archive);

  static bool archiveRequiresTypeScript(Map<String, dynamic> manifest) =>
      _requiresTypeScript(
        manifest,
        _subpackageEntries(manifest, allowTypeScript: true),
      );

  static bool _requiresTypeScript(
    Map<String, dynamic> manifest,
    Map<String, String> scripts,
  ) {
    final main = manifest['main'];
    return (main is String && main.endsWith('.ts')) ||
        scripts.values.any((path) => path.endsWith('.ts'));
  }

  Future<({String entry, String source})?> readMainScript(
    Uint8List archive,
  ) async {
    final manifest = await _readManifest(archive: archive);
    final value = manifest['main'];
    if (value == null) return null;
    if (value is! String || !_isScriptPath(value)) {
      throw const FormatException('工具包主入口无效');
    }
    final documents = await _readEntries([value], archive: archive);
    final source = documents[value];
    if (source == null) throw FormatException('工具包缺少主入口：$value');
    return (entry: value, source: utf8.decode(source));
  }

  static bool _isScriptPath(String entry, {bool allowTypeScript = false}) =>
      (entry.endsWith('.js') || (allowTypeScript && entry.endsWith('.ts'))) &&
      !entry.contains('\\') &&
      entry
          .split('/')
          .every((part) => part.isNotEmpty && part != '.' && part != '..');

  Future<({String entry, String source})> readSubpackageScript(
    Uint8List archive,
    String subpackage,
  ) async {
    final manifest = await _readManifest(archive: archive);
    final entry = _subpackageEntries(manifest)[subpackage];
    if (entry == null) throw const FormatException('工具包缺少所选子包');
    final documents = await _readEntries([entry], archive: archive);
    final source = documents[entry];
    if (source == null) throw FormatException('子包缺少入口文件：$entry');
    return (entry: entry, source: utf8.decode(source));
  }

  /// Reads one relative CommonJS module from the already verified package.
  Future<Uint8List?> readLinuxTrialModule(
    Uint8List archive,
    String name,
    int remaining,
  ) async {
    if (name.length > 384 ||
        name.contains('\u0000') ||
        name.contains('\\') ||
        !(name.endsWith('.js') || name.endsWith('.json')) ||
        name
            .split('/')
            .any((part) => part.isEmpty || part == '.' || part == '..')) {
      return null;
    }
    return Isolate.run(
      () => _readDesktopEntries(
        [name],
        null,
        archive,
        limit: remaining.clamp(0, 96 * 1024),
      )[name],
    );
  }

  Future<Map<String, dynamic>> _readManifest({
    String? path,
    Uint8List? archive,
  }) async {
    final root = await _readEntries(
      ['manifest.json', 'manifest.hjson'],
      path: path,
      archive: archive,
    );
    final content = root['manifest.json'] ?? root['manifest.hjson'];
    if (content == null) {
      throw const FormatException('工具包缺少 manifest.json 或 manifest.hjson');
    }
    return _decodeManifest(utf8.decode(content));
  }

  static Map<String, String> _subpackageEntries(
    Map<String, dynamic> manifest, {
    bool allowTypeScript = false,
  }) {
    final subpackages = _objects(manifest['subpackages']);
    if (subpackages.length > 32) {
      throw const FormatException('一次最多预览 32 个子包');
    }
    final paths = <String>{};
    final scripts = <String, String>{};
    for (final subpackage in subpackages) {
      final subId = _requiredName(subpackage['id'], '子包 ID');
      final entry = _requiredName(subpackage['entry'], '子包入口');
      if (scripts.containsKey(subId) ||
          !paths.add(entry) ||
          !_isScriptPath(entry, allowTypeScript: allowTypeScript)) {
        throw const FormatException('工具包包含无效或重复的子包入口');
      }
      scripts[subId] = entry;
    }
    return scripts;
  }

  Future<Map<String, Uint8List>> _readEntries(
    List<String> entries, {
    String? path,
    Uint8List? archive,
  }) async {
    if (defaultTargetPlatform == TargetPlatform.linux) {
      return Isolate.run(() => _readDesktopEntries(entries, path, archive));
    }
    try {
      return await _channel.invokeMapMethod<String, Uint8List>(
            'readOperitToolPackage',
            {'path': ?path, 'archive': ?archive, 'entries': entries},
          ) ??
          const {};
    } on MissingPluginException {
      throw const FormatException('此设备支持预览独立脚本，ToolPkg 可在 Android 或 Linux 上预览');
    } on PlatformException catch (error) {
      throw FormatException(error.message ?? '无法读取 ToolPkg');
    }
  }

  static Map<String, Uint8List> _readDesktopEntries(
    List<String> names,
    String? path,
    Uint8List? archive, {
    int limit = _maxScriptBytes,
  }) {
    final selected = names.toSet();
    if (selected.isEmpty || selected.length > 32) {
      throw const FormatException('工具包子包数量超过上限');
    }
    final zip.InputStream input = archive == null
        ? zip.InputFileStream(path!)
        : zip.InputMemoryStream(archive);
    try {
      if (input.length > OxFilePickerService.maxAttachmentBytes) {
        throw const FormatException('工具包超过 16 MB');
      }
      final directory = zip.ZipDirectory();
      final documents = <String, Uint8List>{};
      var count = 0;
      var remaining = limit;
      for (final entry in directory.headers(input, verify: true)) {
        if (++count > 2048) throw const FormatException('工具包文件数量超过上限');
        if (!selected.contains(entry.filename)) continue;
        final file = entry.file;
        if (documents.containsKey(entry.filename) ||
            file == null ||
            (entry.generalPurposeBitFlag & 1) != 0 ||
            !const {0, 8}.contains(entry.compressionMethod) ||
            (entry.externalFileAttributes >> 16 & 0xf000) == 0xa000 ||
            entry.uncompressedSize < 0 ||
            entry.uncompressedSize > remaining ||
            file.uncompressedSize != entry.uncompressedSize) {
          throw const FormatException('工具包包含重复、过大或不支持的清单文件');
        }
        file.throwOnError = true;
        final output = zip.OutputMemoryStream(size: entry.uncompressedSize);
        file.decompress(output);
        if (output.length != entry.uncompressedSize) {
          throw const FormatException('工具包清单文件不完整');
        }
        documents[entry.filename] = output.getBytes();
        remaining -= output.length;
      }
      if (directory.filePosition < 0) {
        throw const FormatException('ToolPkg 压缩包不完整');
      }
      return documents;
    } on zip.ArchiveException {
      throw const FormatException('无法读取 ToolPkg 压缩包');
    } finally {
      input.closeSync();
    }
  }

  Future<Map<String, dynamic>> _decodeManifest(String source) async {
    if (defaultTargetPlatform == TargetPlatform.linux) {
      return Isolate.run(() => _decodeDesktopManifest(source));
    }
    try {
      return _decodeObject(source);
    } on FormatException {
      try {
        final normalized = await _channel.invokeMethod<String>(
          'decodeOperitHjson',
          {'source': _withoutBom(source)},
        );
        return _decodeObject(normalized ?? '');
      } on MissingPluginException {
        throw const FormatException('HJSON 清单可在 Android 上预览');
      } on PlatformException catch (error) {
        throw FormatException(error.message ?? '工具包声明无效');
      }
    }
  }

  static Map<String, dynamic> _decodeDesktopManifest(String source) {
    final text = _withoutBom(source);
    Object? value;
    try {
      value = jsonDecode(text);
    } on FormatException {
      try {
        value = hjsonDecode(text);
      } on HjsonDecodeError catch (error) {
        throw FormatException(
          'HJSON 清单在第 ${error.line} 行、第 ${error.column} 列附近无法解析',
        );
      } on StackOverflowError {
        throw const FormatException('工具包声明层级过深');
      } on FormatException {
        throw const FormatException('HJSON 清单中的数值无效');
      } on UnsupportedError {
        throw const FormatException('HJSON 清单中的数值超出范围');
      }
    }
    if (value is Map<String, dynamic>) return value;
    throw const FormatException('清单必须是对象');
  }

  static OxOperitToolPackage parseScript(String source) =>
      _packageFromMetadata(_decodeObject(_scriptMetadata(source)));

  static OxOperitToolPackage _packageFromMetadata(
    Map<String, dynamic> metadata, {
    bool requiresTypeScript = false,
  }) {
    final id = _requiredName(metadata['name'], '脚本名称');
    return OxOperitToolPackage(
      id: id,
      name: _label(metadata['display_name'], fallback: id),
      version: _label(metadata['version']),
      tools: List.unmodifiable(_parseTools(metadata)),
      environment: List.unmodifiable(_environment(metadata)),
      requiresTypeScript: requiresTypeScript,
    );
  }

  static String _scriptMetadata(String source) {
    final header = _metadata.firstMatch(_withoutBom(source));
    if (header == null) throw const FormatException('脚本开头缺少 METADATA 声明');
    return header.group(2)!;
  }

  static Map<String, dynamic> _decodeObject(String source) {
    try {
      final data = jsonDecode(_withoutBom(source));
      if (data is Map<String, dynamic>) return data;
    } on FormatException {
      throw const FormatException('预览需要有效的 JSON 清单');
    }
    throw const FormatException('清单必须是 JSON 对象');
  }

  static String _withoutBom(String source) =>
      source.startsWith('\uFEFF') ? source.substring(1) : source;

  static String _requiredName(Object? value, String field) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
    throw FormatException('清单缺少$field');
  }

  static String _label(Object? value, {String fallback = ''}) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is Map) {
      final translations = value.containsKey('values')
          ? value['values']
          : value;
      if (translations is! Map) return fallback;
      for (final text in [
        translations['zh-CN'],
        translations['zh'],
        translations['default'],
        translations['en'],
        ...translations.values,
      ]) {
        if (text is String && text.trim().isNotEmpty) return text.trim();
      }
    }
    return fallback;
  }

  static List<Map<String, dynamic>> _objects(Object? value) {
    if (value == null) return const [];
    if (value is List && value.every((item) => item is Map<String, dynamic>)) {
      return value.cast<Map<String, dynamic>>();
    }
    throw const FormatException('工具清单条目格式无效');
  }

  static List<OxOperitEnvironmentField> _environment(
    Map<String, dynamic> metadata, {
    String scope = '',
  }) {
    final entries = metadata['env'];
    if (entries == null) return [];
    if (entries is! List || entries.length > 128) {
      throw const FormatException('环境配置清单无效，最多可声明 128 项');
    }
    final names = <String>{};
    return [
      for (final item in entries)
        () {
          final data = item is String ? <String, dynamic>{'name': item} : item;
          if (data is! Map) throw const FormatException('环境配置条目格式无效');
          final name = _requiredName(data['name'], '环境配置名称');
          if (name.length > 128 ||
              name.contains(RegExp(r'[\x00-\x1f\x7f]')) ||
              !names.add(name)) {
            throw const FormatException('环境配置名称无效或重复');
          }
          final fallback = data['defaultValue'];
          if (fallback is Map || fallback is List) {
            throw const FormatException('环境配置默认值需要是文本、数字或布尔值');
          }
          return OxOperitEnvironmentField(
            name: name,
            scope: scope,
            description: _label(data['description']),
            required: data['required'] != false && data['required'] != 'false',
            defaultValue: fallback?.toString(),
          );
        }(),
    ];
  }

  static List<OxOperitTool> _parseTools(
    Map<String, dynamic> metadata, {
    String? prefix,
  }) {
    final declarations = _objects(metadata['tools']);
    if (declarations.length > 200) throw const FormatException('工具包超过 200 个工具');
    final names = <String>{};
    return [
      for (final tool in declarations)
        () {
          final name = _requiredName(tool['name'], '工具名称');
          if (!names.add(name)) throw FormatException('工具名称重复：$name');
          final properties = <String, dynamic>{};
          final required = <String>[];
          for (final parameter in _objects(tool['parameters'])) {
            final key = _requiredName(parameter['name'], '参数名称');
            final type = parameter['type'];
            final description = _label(parameter['description']);
            properties[key] = <String, dynamic>{
              if (const [
                'string',
                'integer',
                'number',
                'boolean',
                'object',
                'array',
              ].contains(type))
                'type': type,
              if (type == 'array') 'items': <String, dynamic>{},
              if (description.isNotEmpty) 'description': description,
            };
            if (parameter['required'] == true) required.add(key);
          }
          return (
            name: prefix == null ? name : '$prefix:$name',
            description: _label(tool['description']),
            parameters: properties.keys.toList(growable: false),
            inputSchema: <String, dynamic>{
              'type': 'object',
              'properties': properties,
              if (required.isNotEmpty) 'required': required,
            },
            advice: tool['advice'] == true,
          );
        }(),
    ];
  }
}
