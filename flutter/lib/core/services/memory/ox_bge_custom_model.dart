part of 'ox_bge_package.dart';

const _manifestName = 'manifest.json';
const _graphName = 'model_quantized.onnx';
const _tokenizerName = 'tokenizer.json';
const _manifestLimit = 16 * 1024;
const _graphLimit = 25 * 1024 * 1024;
const _archiveLimit = 26 * 1024 * 1024;
final _sha256Pattern = RegExp(r'^[a-f0-9]{64}$');
final _controlCharacters = RegExp(
  r'[\u0000-\u001F\u007F-\u009F\u2028-\u202E\u2066-\u2069]',
);

class OxBgeCustomModel {
  const OxBgeCustomModel._(this.name, this._graph);

  final String name;
  final OxBgeFile _graph;
  String get id => '${OxBgePackage._customPrefix}$sha256';
  String get sha256 => _graph.hash;
  int get bytes => _graph.bytes + OxBgePackage.files.last.bytes;
  List<OxBgeFile> get _files => [_graph, OxBgePackage.files.last];
}

OxBgeCustomModel _readCustomManifest(File manifest) {
  if (FileSystemEntity.typeSync(manifest.path, followLinks: false) !=
          FileSystemEntityType.file ||
      manifest.lengthSync() > _manifestLimit) {
    throw const FormatException('自定义模型的 manifest.json 缺失或超过大小上限。');
  }
  final data = jsonDecode(manifest.readAsStringSync());
  if (data is! Map ||
      data['schema'] != 1 ||
      data['base'] != OxBgePackage.model ||
      data['tokenizerRevision'] != OxBgePackage.tokenizerRevision ||
      data['graphFormat'] != 'onnx-int8' ||
      data['pooling'] != 'cls' ||
      data['dimension'] != OxBgePackage.dimension ||
      data['maxTokens'] != OxCpuEmbeddingSession.maxTokens) {
    throw const FormatException(
      '模型声明需要匹配 bge-small-zh-v1.5 的分词、CLS 池化及 512 维输出。',
    );
  }
  final rawName = data['name'];
  if (rawName is! String ||
      rawName.trim().isEmpty ||
      rawName.runes.length > 80 ||
      _controlCharacters.hasMatch(rawName)) {
    throw const FormatException('manifest.json 需要 1–80 个字符的模型名称。');
  }
  final files = data['files'];
  if (files is! Map || files.length != 2) {
    throw const FormatException(
      '模型声明需要包含 ONNX 图和 tokenizer.json 的大小与 SHA-256。',
    );
  }
  final tokenizer = files[_tokenizerName];
  final bundled = OxBgePackage.files.last;
  if (tokenizer is! Map ||
      tokenizer['bytes'] != bundled.bytes ||
      tokenizer['sha256'] != bundled.hash) {
    throw const FormatException('分词器校验值需要匹配 BAAI 的固定版本。');
  }
  final graph = files[_graphName];
  final bytes = graph is Map ? graph['bytes'] : null;
  final hash = graph is Map ? graph['sha256'] : null;
  if (bytes is! int ||
      bytes <= 0 ||
      bytes > _graphLimit ||
      hash is! String ||
      hash.length != 64 ||
      !_sha256Pattern.hasMatch(hash)) {
    throw const FormatException('ONNX 图需要有效的 SHA-256，大小上限为 25 MiB。');
  }
  return OxBgeCustomModel._(rawName.trim(), (
    name: _graphName,
    bytes: bytes,
    hash: hash,
    url: '',
  ));
}

OxCpuEmbeddingSession _openCustom(Directory dir, OxBgeCustomModel model) {
  final file = File('${dir.path}/$_graphName');
  if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw const FormatException('自定义模型的 ONNX 图缺失，请重新导入 ZIP。');
  }
  final input = file.openSync();
  final Uint8List graph;
  try {
    graph = input.readSync(model._graph.bytes + 1);
  } finally {
    input.closeSync();
  }
  if (graph.length != model._graph.bytes ||
      sha256.convert(graph).toString() != model.sha256) {
    throw const FormatException('ONNX 图的 SHA-256 校验失败，请重新导入 ZIP。');
  }
  verifyBgeOnnx(graph);
  try {
    return OxCpuEmbeddingSession.openBytes(graph);
  } on StateError {
    throw const FormatException('ONNX Runtime CPU 无法加载此图，请核对导出版本和算子。');
  }
}

void _probeCustom(Directory stage, OxBgeCustomModel metadata) {
  final tokenizer = OxBgeTokenizer(
    File('${stage.path}/$_tokenizerName').readAsStringSync(),
  );
  final session = _openCustom(stage, metadata);
  try {
    final short = OxBgePackage.embed(session, tokenizer.encode('记忆检索'));
    final full = OxBgePackage.embed(
      session,
      tokenizer.encode(
        '${OxBgePackage.queryInstruction}${'用于检索的文本' * OxCpuEmbeddingSession.maxTokens}',
      ),
    );
    if (short.indexed.every((entry) => entry.$2 == full[entry.$1])) {
      throw const FormatException('模型对不同文本返回了相同的句向量。');
    }
  } on StateError {
    throw const FormatException(
      'CPU 推理失败，请检查三项 INT64 输入和 sentence_embedding 输出。',
    );
  } finally {
    session.close();
  }
}

void _extractCustom(ZipFileHeader entry, File target, int bytes) {
  final mode = (entry.externalFileAttributes >> 16) & 0xf000;
  if ((mode != 0 && mode != 0x8000) ||
      (entry.externalFileAttributes & 0x10) != 0 ||
      (entry.generalPurposeBitFlag & 1) != 0 ||
      (entry.compressionMethod != 0 && entry.compressionMethod != 8) ||
      entry.uncompressedSize != bytes) {
    throw FormatException('自定义模型 ZIP 中的 ${entry.filename} 需要是大小正确的普通文件。');
  }
  final file = entry.file;
  if (file == null ||
      file.filename != entry.filename ||
      file.uncompressedSize != bytes ||
      (file.flags & 1) != 0 ||
      file.compressionMethod !=
          (entry.compressionMethod == 0
              ? CompressionType.none
              : CompressionType.deflate)) {
    throw FormatException('${entry.filename} 的 ZIP 文件头无效。');
  }
  file.throwOnError = true;
  final output = _ModelOutput(target.path, bytes);
  try {
    file.decompress(output);
  } finally {
    output.closeSync();
  }
}

OxBgeCustomModel _publishCustom(
  OxBgePackage library,
  Directory stage,
  OxBgeCustomModel metadata,
) {
  final target = OxBgePackage(library.root, modelId: metadata.id);
  try {
    stage.renameSync(target.directory.path);
    return metadata;
  } on FileSystemException {
    if (FileSystemEntity.typeSync(target.directory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      rethrow;
    }
  }
  if (target.installed) {
    try {
      target.verify();
      return target._readCustom();
    } on FormatException {
      // 用已通过校验的新副本修复同一修订。
    }
  }
  final backup = library._customDirectory.createTempSync('.repair-');
  final previous = Directory('${backup.path}/previous');
  var keepBackup = false;
  try {
    target.directory.renameSync(previous.path);
    try {
      stage.renameSync(target.directory.path);
    } on FileSystemException {
      if (!target.directory.existsSync()) {
        keepBackup = true;
        previous.renameSync(target.directory.path);
        keepBackup = false;
      }
      rethrow;
    }
    return metadata;
  } finally {
    if (!keepBackup) backup.deleteSync(recursive: true);
  }
}
