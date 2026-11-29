import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:ox_cpu_embedding/ox_cpu_embedding.dart';

import 'ox_bge_onnx.dart';
import 'ox_bge_tokenizer.dart';
import 'ox_granite_tokenizer.dart';

part 'ox_bge_custom_model.dart';

typedef OxBgeFile = ({String name, int bytes, String hash, String url});

class OxBgePackage {
  OxBgePackage(this.root, {this.modelId = model});
  final String root, modelId;
  static const model = 'bge-small-zh-v1.5';
  static const graniteModel = 'granite-embedding-97m-multilingual-r2';
  static const graniteDisplayName = 'IBM Granite Embedding 97M Multilingual R2';
  static const graniteRevision = '835ad14087e140460703cf0fae09f97d469d65c2';
  static const graniteVersion = 'granite-97m-multilingual-r2-int8-$graniteRevision';
  static const graniteTotalBytes = 123549550;
  static const graphRevision = '9507db33464b5da99a532ac26b2a251767cbc62b';
  static const tokenizerRevision = '7999e1d3359715c523056ef9478215996d62a620';
  static const version = 'bge-zh15-int8-$graphRevision-$tokenizerRevision';
  static const minSimilarity = .42;
  static const toolMinSimilarity = .62;
  static const toolMinGap = .05;
  static const dimension = OxCpuEmbeddingSession.dimension;
  static const queryInstruction = '为这个句子生成表示以用于检索相关文章：';
  static const _customPrefix = 'bge-custom-';
  static final _customId = RegExp('^$_customPrefix[a-f0-9]{64}\$');

  static bool isCustomModel(String id) =>
      id.length == _customPrefix.length + 64 && _customId.hasMatch(id);
  static bool isOfficialModel(String id) => id == model || id == graniteModel;
  static bool isNeuralModel(String id) =>
      id == graniteModel || supportsModelToolSemantics(id);
  static bool supportsModelToolSemantics(String id) =>
      id == model || isCustomModel(id);

  bool get _isGranite => modelId == graniteModel;
  String get modelVersion => switch (modelId) {
    model => version,
    graniteModel => graniteVersion,
    _ => '$modelId-$tokenizerRevision',
  };
  String get displayName => switch (modelId) {
    model => model,
    graniteModel => graniteDisplayName,
    _ => _readCustom().name,
  };
  int get downloadBytes => _isGranite ? graniteTotalBytes : totalBytes;
  int get embeddingDimension => _isGranite ? OxCpuEmbeddingSession.graniteDimension : dimension;
  int get maxInputTokens => OxCpuEmbeddingSession.maxTokens;
  String get embeddingRevision => _isGranite
      ? 'cls384-no-prefix-$maxInputTokens-1'
      : 'cls512-query-zh-1';
  static double minSimilarityFor(String modelId) =>
      modelId == graniteModel ? .80 : minSimilarity;
  double get embeddingMinSimilarity => minSimilarityFor(modelId);
  String embedQuery(String query) => _isGranite ? query : '$queryInstruction$query';

  static const _graphBase =
      'https://huggingface.co/onnx-community/bge-small-zh-v1.5-ONNX/resolve/$graphRevision/onnx';
  static const _sourceBase =
      'https://huggingface.co/BAAI/bge-small-zh-v1.5/resolve/$tokenizerRevision';
  static const files = <OxBgeFile>[
    (
      name: 'model_quantized.onnx',
      bytes: 168002,
      hash: '99a6e522710c00220c89f8c52e0cc5aa09d4cbb1c34c0e932eab3a9dfdc65df3',
      url: '$_graphBase/model_quantized.onnx',
    ),
    (
      name: 'model_quantized.onnx_data',
      bytes: 23774208,
      hash: '952623481ca8beea884e3d3c9ecaf8a3c7bf1d0c21de29e970cd31af9d37a90b',
      url: '$_graphBase/model_quantized.onnx_data',
    ),
    (
      name: 'tokenizer.json',
      bytes: 439125,
      hash: '48cea5d44424912a6fd1ea647bf4fe50b55ab8b1e5879c3275f80e339e8fae26',
      url: '$_sourceBase/tokenizer.json',
    ),
  ];
  static const _graniteBase =
      'https://huggingface.co/ibm-granite/granite-embedding-97m-multilingual-r2/resolve/$graniteRevision';
  static const _graniteGraphName = 'model_quint8_avx2.onnx';
  static const graniteFiles = <OxBgeFile>[
    (
      name: _graniteGraphName,
      bytes: 98247878,
      hash: 'a6022dd8220ea6f6595562a1328ee216f4a94faa55362f2f4747c80f1e78772e',
      url: '$_graniteBase/onnx/$_graniteGraphName',
    ),
    (
      name: _tokenizerName,
      bytes: 25301672,
      hash: '4f2842d568e2724370aec203652a42ac783c7937f8347a1a2cc7506d71f1582f',
      url: '$_graniteBase/$_tokenizerName',
    ),
  ];

  Directory get _customDirectory => Directory('$root/models/custom');
  Directory get directory {
    if (isOfficialModel(modelId)) return Directory('$root/models/$modelVersion');
    if (!isCustomModel(modelId)) throw const FormatException('模型标识无效。');
    return Directory('${_customDirectory.path}/$modelId');
  }

  File _file(String name) => File('${directory.path}/$name');

  OxBgeCustomModel _readCustom() {
    if (FileSystemEntity.typeSync(directory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FormatException('自定义模型文件缺失，请重新导入 ZIP。');
    }
    final spec = _readCustomManifest(_file(_manifestName));
    if (spec.id != modelId) {
      throw const FormatException('自定义模型修订与安装记录不符，请重新导入 ZIP。');
    }
    return spec;
  }

  List<OxBgeFile> get _specs => switch (modelId) {
    model => files,
    graniteModel => graniteFiles,
    _ => _readCustom()._files,
  };
  List<File> get revisionFiles => [
    for (final spec in _specs) _file(spec.name),
    if (isCustomModel(modelId)) _file(_manifestName),
  ];

  Future<List<OxBgeCustomModel>> listCustomModels() => Isolate.run(() {
    final result = <OxBgeCustomModel>[];
    if (!_customDirectory.existsSync()) return result;
    for (final dir in _customDirectory.listSync(followLinks: false)) {
      if (dir is! Directory) continue;
      final id = dir.uri.pathSegments.where((part) => part.isNotEmpty).last;
      if (!isCustomModel(id)) continue;
      final candidate = OxBgePackage(root, modelId: id);
      try {
        final metadata = candidate._readCustom();
        if (candidate._installed(metadata._files)) result.add(metadata);
      } on FormatException {
        continue;
      } on FileSystemException {
        continue;
      }
    }
    return result..sort((a, b) {
      final byName = a.name.compareTo(b.name);
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
  });

  bool get installed {
    try {
      return _installed(_specs);
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    }
  }

  bool _installed(List<OxBgeFile> specs) {
    final marker = _file('verified');
    final revision = isOfficialModel(modelId) ? modelVersion : modelId;
    return FileSystemEntity.typeSync(marker.path, followLinks: false) ==
            FileSystemEntityType.file &&
        marker.lengthSync() == revision.length &&
        marker.readAsStringSync() == revision &&
        specs.every(
          (file) =>
              FileSystemEntity.typeSync(
                    _file(file.name).path,
                    followLinks: false,
                  ) ==
                  FileSystemEntityType.file &&
              _file(file.name).lengthSync() == file.bytes,
        );
  }

  static const totalBytes = 24381335;

  bool _matches(File file, OxBgeFile spec) {
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        file.lengthSync() != spec.bytes) {
      return false;
    }
    final input = file.openSync();
    final digest = _DigestSink();
    final sink = sha256.startChunkedConversion(digest);
    try {
      while (true) {
        final data = input.readSync(128 * 1024);
        if (data.isEmpty) break;
        sink.add(data);
      }
      sink.close();
      return digest.value.toString() == spec.hash;
    } finally {
      input.closeSync();
    }
  }

  void verify() {
    for (final spec in _specs) {
      if (!_matches(_file(spec.name), spec)) {
        throw FormatException('${spec.name} 缺失或 SHA-256 校验失败，请重新安装。');
      }
    }
  }

  OxBgeTokenizer tokenizer() =>
      OxBgeTokenizer(_file(_tokenizerName).readAsStringSync());

  List<int> Function(String) loadEncoder() {
    if (!_isGranite) return tokenizer().encode;
    final graniteTokenizer = OxGraniteTokenizer.fromFile(_file(_tokenizerName));
    return (text) => graniteTokenizer.encode(text, maxTokens: maxInputTokens);
  }

  OxCpuEmbeddingSession open() => switch (modelId) {
    model => OxCpuEmbeddingSession.open(_file(_graphName).path),
    graniteModel => OxCpuEmbeddingSession.openGranite(_file(_graniteGraphName).path),
    _ => _openCustom(directory, _readCustom()),
  };

  static Float32List embed(OxCpuEmbeddingSession session, List<int> tokens) {
    final vector = session.embed(tokens);
    final norm = vector.fold(0.0, (sum, v) => sum + v * v);
    if (!norm.isFinite || (norm - 1).abs() > .001) {
      throw const FormatException('模型返回的句向量未通过归一化校验。');
    }
    return vector;
  }

  void _probeOfficial() {
    final encode = loadEncoder();
    try {
      final session = open();
      try {
        embed(session, encode('记忆'));
        if (_isGranite) {
          embed(session, encode('一段用于检查模型输入长度的文本。' * maxInputTokens));
        }
      } finally {
        session.close();
      }
    } on StateError {
      throw const FormatException('官方模型的 CPU 推理失败，请校验并修复。');
    }
  }

  Future<void> verifyForUse() => Isolate.run(() {
    if (OxCpuEmbeddingSession.runtimeVersion == null) {
      throw const FormatException('当前设备没有可用的 ONNX Runtime CPU。');
    }
    verify();
    if (!installed) throw const FormatException('模型未完成安装，请重新导入。');
    if (isOfficialModel(modelId)) {
      _probeOfficial();
    } else {
      _probeCustom(directory, _readCustom());
    }
  });

  /// Publishing only verified files under an immutable revision also allows retries to reuse them.
  Future<void> install({
    String? archivePath,
    void Function(int, int)? progress,
    OxBgeInstall? operation,
  }) async {
    operation?._throwIfCancelled();
    if (!isOfficialModel(modelId)) throw const FormatException('请通过自定义模型 ZIP 安装此模型。');
    if (OxCpuEmbeddingSession.runtimeVersion == null) {
      throw const FormatException('当前设备没有可用的 ONNX Runtime CPU。');
    }
    final specs = _specs;
    final total = downloadBytes;
    final directory = this.directory..createSync(recursive: true);
    final stage = directory.createTempSync('.install-');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    InputFileStream? archiveInput;
    var done = 0;
    operation?._interrupt = () => client.close(force: true);

    try {
      Map<String, ZipFileHeader>? archive;
      if (archivePath != null) {
        final zip = File(archivePath);
        if (zip.lengthSync() > total + 2 * 1024 * 1024) {
          throw const FormatException('模型 ZIP 超过此版本的大小。');
        }
        archiveInput = InputFileStream(archivePath);
        archive = {};
        final names = {for (final spec in specs) spec.name};
        for (final entry in ZipDirectory().headers(
          archiveInput,
          verify: true,
        )) {
          final name = entry.filename.startsWith('onnx/')
              ? entry.filename.substring(5)
              : entry.filename;
          if (!names.contains(name)) continue;
          if (archive.containsKey(name)) {
            throw FormatException('模型 ZIP 包含重复的 $name。');
          }
          archive[name] = entry;
        }
      }
      for (final spec in specs) {
        await Future<void>.delayed(Duration.zero);
        operation?._throwIfCancelled();
        final target = _file(spec.name);
        final reusable = _matches(target, spec);
        if (!reusable || (_isGranite && archive != null)) {
          final temp = File('${stage.path}/${spec.name}');
          if (archive != null) {
            final entry = archive[spec.name];
            if (entry == null) {
              throw FormatException('模型 ZIP 缺少普通、大小正确的 ${spec.name}。');
            }
            _extractModelEntry(entry, temp, spec.bytes);
          } else {
            final request = await client.getUrl(Uri.parse(spec.url));
            final response = await request.close().timeout(
              const Duration(seconds: 45),
            );
            if (response.statusCode != HttpStatus.ok) {
              throw FormatException(
                '下载 ${spec.name} 失败（HTTP ${response.statusCode}）。',
              );
            }
            final output = temp.openSync(mode: FileMode.write);
            var received = 0;
            try {
              await for (final block in response.timeout(
                const Duration(seconds: 45),
              )) {
                operation?._throwIfCancelled();
                received += block.length;
                if (received > spec.bytes) {
                  throw FormatException('${spec.name} 超过声明大小。');
                }
                output.writeFromSync(block);
                progress?.call(done + received, total);
              }
              output.flushSync();
            } finally {
              output.closeSync();
            }
          }
          operation?._throwIfCancelled();
          if (!_matches(temp, spec)) {
            throw FormatException('${spec.name} 的大小或 SHA-256 与发布版本不符。');
          }
          if (!reusable) temp.renameSync(target.path);
        }
        done += spec.bytes;
        progress?.call(done, total);
      }
      await Future<void>.delayed(Duration.zero);
      operation?._throwIfCancelled();
      _probeOfficial();
      await Future<void>.delayed(Duration.zero);
      operation?._throwIfCancelled();
      final ready = File('${stage.path}/ready')
        ..writeAsStringSync(modelVersion, flush: true);
      ready.renameSync(_file('verified').path);
    } catch (_) {
      operation?._throwIfCancelled();
      rethrow;
    } finally {
      operation?._interrupt = null;
      client.close(force: true);
      archiveInput?.closeSync();
      stage.deleteSync(recursive: true);
    }
  }

  Future<OxBgeDevice> inspect({bool verifyFiles = false}) => Isolate.run(() {
    String? hardware;
    int? ram;
    try {
      final lines = File('/proc/cpuinfo').readAsLinesSync();
      for (final key in ['Hardware', 'model name']) {
        for (final line in lines) {
          if (line.split(':').first.trim() == key) {
            hardware = line.substring(line.indexOf(':') + 1).trim();
            break;
          }
        }
        if (hardware != null) break;
      }
      final match = RegExp(r'MemTotal:\s*(\d+) kB')
          .firstMatch(File('/proc/meminfo').readAsStringSync());
      if (match != null) ram = int.parse(match[1]!) * 1024;
    } on FileSystemException {
      /* Optional OS information. */
    }
    var dir = Directory(root);
    while (!dir.existsSync() && dir.parent.path != dir.path) {
      dir = dir.parent;
    }
    var ready = installed;
    String? problem;
    if (ready && verifyFiles) {
      try {
        verify();
      } on FormatException catch (error) {
        ready = false;
        problem = error.message;
      }
    }
    return OxBgeDevice(
      OxCpuEmbeddingSession.runtimeVersion,
      Abi.current().toString(),
      hardware,
      ram,
      OxCpuEmbeddingSession.freeSpace(dir.path),
      ready,
      problem,
    );
  });

  Future<OxBgeCustomModel> installCustomArchive(
    String archivePath, {
    void Function(int, int)? progress,
    OxBgeInstall? operation,
  }) async {
    operation?._throwIfCancelled();
    if (OxCpuEmbeddingSession.runtimeVersion == null) {
      throw const FormatException('当前设备没有可用的 ONNX Runtime CPU。');
    }
    final size = File(archivePath).lengthSync();
    if (size > _archiveLimit) {
      throw const FormatException('自定义模型 ZIP 大小上限为 26 MiB。');
    }
    if (size < ZipDirectory.eocdSize) {
      throw const FormatException('无法读取自定义模型 ZIP。');
    }
    final stage = (_customDirectory..createSync(recursive: true))
        .createTempSync('.import-');
    InputFileStream? input;
    try {
      input = InputFileStream(archivePath);
      if (input.readUint32() != ZipFile.zipSignature) {
        throw const FormatException('无法读取自定义模型 ZIP。');
      }
      input.setPosition(0);
      final entries = <String, ZipFileHeader>{};
      const names = {_manifestName, _graphName, _tokenizerName};
      for (final entry in ZipDirectory().headers(input, verify: true)) {
        if (!names.contains(entry.filename) ||
            entries.containsKey(entry.filename)) {
          throw const FormatException(
            '自定义模型 ZIP 只能包含根目录的 manifest.json、model_quantized.onnx 和 tokenizer.json。',
          );
        }
        entries[entry.filename] = entry;
      }
      if (entries.length != names.length) {
        throw const FormatException('自定义模型 ZIP 缺少声明、ONNX 图或分词器文件。');
      }
      final manifest = entries[_manifestName]!;
      final manifestSize = manifest.uncompressedSize;
      if (manifestSize <= 0 || manifestSize > _manifestLimit) {
        throw const FormatException('manifest.json 大小上限为 16 KiB。');
      }
      final file = File('${stage.path}/$_manifestName');
      _extractModelEntry(manifest, file, manifestSize);
      final metadata = _readCustomManifest(file);
      var done = manifestSize;
      final total = metadata.bytes + manifestSize;
      progress?.call(done, total);
      for (final spec in metadata._files) {
        await Future<void>.delayed(Duration.zero);
        operation?._throwIfCancelled();
        final target = File('${stage.path}/${spec.name}');
        _extractModelEntry(entries[spec.name]!, target, spec.bytes);
        if (!_matches(target, spec)) {
          throw FormatException('${spec.name} 的大小或 SHA-256 与模型声明不符。');
        }
        done += spec.bytes;
        progress?.call(done, total);
      }
      await Future<void>.delayed(Duration.zero);
      operation?._throwIfCancelled();
      _probeCustom(stage, metadata);
      for (final name in names) {
        OxCpuEmbeddingSession.syncPath('${stage.path}/$name');
      }
      await Future<void>.delayed(Duration.zero);
      operation?._throwIfCancelled();
      File('${stage.path}/verified')
          .writeAsStringSync(metadata.id, flush: true);
      OxCpuEmbeddingSession.syncPath(stage.path);
      final installed = _publishCustom(this, stage, metadata);
      // 同步原子重命名及首次导入时新建的目录项。
      final recall = Directory(root);
      for (final folder in [
        _customDirectory,
        _customDirectory.parent,
        recall,
        recall.parent,
      ]) {
        OxCpuEmbeddingSession.syncPath(folder.path);
      }
      return installed;
    } on ArchiveException {
      operation?._throwIfCancelled();
      throw const FormatException('自定义模型 ZIP 已损坏或无法解压。');
    } finally {
      input?.closeSync();
      if (stage.existsSync()) stage.deleteSync(recursive: true);
    }
  }

  Future<String> installInWorker({
    String? archivePath,
    bool custom = false,
    required OxBgeInstall operation,
    required void Function(int, int) progress,
  }) async {
    operation._throwIfCancelled();
    final events = ReceivePort(), finished = Completer<String>();
    final listener = events.listen((event) {
      if (event is SendPort) {
        operation._channel = event;
        if (operation.cancelled) operation.cancel();
      } else if (event case (int done, int total)) {
        progress(done, total);
      } else if (!finished.isCompleted) {
        if (event case (String id,)) {
          finished.complete(id);
        } else {
          finished.completeError(
            FormatException(event is String ? event : '模型安装进程已退出。'),
          );
        }
      }
    });
    try {
      await Isolate.spawn(
        _installWorker,
        (root, modelId, archivePath, custom, events.sendPort),
        onError: events.sendPort,
        onExit: events.sendPort,
        debugName: 'ox-embedding-install',
      );
      return await finished.future;
    } finally {
      operation._channel = null;
      await listener.cancel();
      events.close();
    }
  }

  static Future<void> _installWorker(
    (String, String, String?, bool, SendPort) task,
  ) async {
    final (root, modelId, archive, custom, parent) = task;
    final requests = ReceivePort();
    final operation = OxBgeInstall();
    var last = -1024 * 1024;
    requests.listen((_) => operation.cancel());
    parent.send(requests.sendPort);
    try {
      void progress(int done, int total) {
        if (done - last >= 256 * 1024 || done == total) {
          parent.send((done, total));
          last = done;
        }
      }

      final package = OxBgePackage(root, modelId: modelId);
      if (custom) {
        if (archive == null) throw const FormatException('请先选择自定义模型 ZIP。');
        final installed = await package.installCustomArchive(
          archive,
          operation: operation,
          progress: progress,
        );
        parent.send((installed.id,));
      } else {
        await package.install(
          archivePath: archive,
          operation: operation,
          progress: progress,
        );
        parent.send((modelId,));
      }
    } on FormatException catch (error) {
      parent.send(error.message);
    } on SocketException {
      parent.send('无法连接模型发布站点，请检查网络或导入已下载的 ZIP。');
    } on TimeoutException {
      parent.send('下载模型超时，请重试或导入 ZIP。');
    } on FileSystemException {
      parent.send('无法读写模型文件，请检查文件和可用空间。');
    } catch (_) {
      parent.send('模型文件、ZIP 或 CPU 推理校验失败，请核对版本后重试。');
    } finally {
      requests.close();
    }
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest event) => value = event;
  @override
  void close() {}
}

class OxBgeInstall {
  SendPort? _channel;
  void Function()? _interrupt;
  bool _cancelled = false;
  bool get cancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    _interrupt?.call();
    _channel?.send(true);
  }

  void _throwIfCancelled() {
    if (_cancelled) {
      throw const FormatException('已取消安装，已校验的文件可在下次继续使用。');
    }
  }
}

class OxBgeDevice {
  const OxBgeDevice(
    this.runtimeVersion,
    this.abi,
    this.hardware,
    this.ram,
    this.freeBytes,
    this.installed,
    this.problem,
  );
  final String? runtimeVersion, hardware, problem;
  final String abi;
  final int? ram, freeBytes;
  final bool installed;
}

class _ModelOutput extends OutputFileStream {
  _ModelOutput(String path, this.limit)
    : super.withFileHandle(FileHandle(path, mode: FileAccess.write));
  final int limit;
  void _check(int added) {
    if (added < 0 || length + added > limit) {
      throw const FormatException('模型 ZIP 展开超过声明大小。');
    }
  }

  @override
  void writeByte(int value) {
    _check(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _check(length ?? bytes.length);
    super.writeBytes(bytes, length: length);
  }

  @override
  void writeRange(Uint8List bytes, int start, int end) {
    _check(end - start);
    super.writeRange(bytes, start, end);
  }

  @override
  void writeZeros(int count) {
    _check(count);
    super.writeZeros(count);
  }
}

void _extractModelEntry(ZipFileHeader entry, File target, int bytes) {
  final mode = (entry.externalFileAttributes >> 16) & 0xf000;
  if ((mode != 0 && mode != 0x8000) ||
      (entry.externalFileAttributes & 0x10) != 0 ||
      (entry.generalPurposeBitFlag & 1) != 0 ||
      (entry.compressionMethod != 0 && entry.compressionMethod != 8) ||
      entry.uncompressedSize != bytes) {
    throw FormatException('模型 ZIP 中的 ${entry.filename} 需要是大小正确的普通文件。');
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
