import 'dart:async';
import 'dart:ffi';
import 'dart:typed_data';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:ox_cpu_embedding/ox_cpu_embedding.dart';

import 'ox_bge_tokenizer.dart';

typedef OxBgeFile = ({String name, int bytes, String hash, String url});

class OxBgePackage {
  OxBgePackage(this.root);
  final String root;
  static const model = 'bge-small-zh-v1.5';
  static const graphRevision = '9507db33464b5da99a532ac26b2a251767cbc62b';
  static const tokenizerRevision = '7999e1d3359715c523056ef9478215996d62a620';
  static const version = 'bge-zh15-int8-$graphRevision-$tokenizerRevision';
  static const minSimilarity = .42;
  static const toolMinSimilarity = .62;
  static const toolMinGap = .05;
  static const dimension = OxCpuEmbeddingSession.dimension;
  static const queryInstruction = '为这个句子生成表示以用于检索相关文章：';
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

  Directory get directory => Directory('$root/models/$version');
  File _file(String name) => File('${directory.path}/$name');
  bool get installed {
    final marker = _file('verified');
    try {
      return FileSystemEntity.typeSync(marker.path, followLinks: false) ==
              FileSystemEntityType.file &&
          marker.lengthSync() == version.length &&
          marker.readAsStringSync() == version &&
          files.every((file) => _file(file.name).statSync().size == file.bytes);
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    }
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
    for (final spec in files) {
      if (!_matches(_file(spec.name), spec)) {
        throw FormatException('${spec.name} 缺失或 SHA-256 校验失败，请重新安装。');
      }
    }
  }

  OxBgeTokenizer tokenizer() =>
      OxBgeTokenizer(_file('tokenizer.json').readAsStringSync());
  OxCpuEmbeddingSession open() =>
      OxCpuEmbeddingSession.open(_file('model_quantized.onnx').path);

  /// Publishing only verified files under an immutable revision also allows retries to reuse them.
  Future<void> install({
    String? archivePath,
    void Function(int, int)? progress,
    OxBgeInstall? operation,
  }) async {
    operation?._throwIfCancelled();
    if (OxCpuEmbeddingSession.runtimeVersion == null) {
      throw const FormatException('当前设备没有可用的 ONNX Runtime CPU。');
    }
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
        if (zip.lengthSync() > totalBytes + 2 * 1024 * 1024) {
          throw const FormatException('模型 ZIP 超过此版本的大小。');
        }
        archiveInput = InputFileStream(archivePath);
        archive = {};
        final names = {for (final spec in files) spec.name};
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
      for (final spec in files) {
        await Future<void>.delayed(Duration.zero);
        operation?._throwIfCancelled();
        final target = _file(spec.name);
        if (!_matches(target, spec)) {
          final temp = File('${stage.path}/${spec.name}');
          if (archive != null) {
            final entry = archive[spec.name];
            final mode = entry == null
                ? 0
                : (entry.externalFileAttributes >> 16) & 0xf000;
            if (entry == null ||
                (mode != 0 && mode != 0x8000) ||
                entry.generalPurposeBitFlag & 1 != 0 ||
                (entry.compressionMethod != 0 &&
                    entry.compressionMethod != 8) ||
                entry.uncompressedSize != spec.bytes) {
              throw FormatException('模型 ZIP 缺少普通、大小正确的 ${spec.name}。');
            }
            final file = entry.file;
            if (file == null || file.uncompressedSize != spec.bytes) {
              throw FormatException('${spec.name} 的文件头无效。');
            }
            file.throwOnError = true;
            final output = _ModelOutput(temp.path, spec.bytes);
            try {
              file.decompress(output);
            } finally {
              output.closeSync();
            }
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
                progress?.call(done + received, totalBytes);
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
          temp.renameSync(target.path);
        }
        done += spec.bytes;
        progress?.call(done, totalBytes);
      }
      await Future<void>.delayed(Duration.zero);
      operation?._throwIfCancelled();
      final tokens = tokenizer().encode('记忆');
      final session = open();
      try {
        final vector = session.embed(tokens);
        final norm = vector.fold(0.0, (sum, v) => sum + v * v);
        if (!norm.isFinite || (norm - 1).abs() > 0.001) {
          throw const FormatException('模型返回的句向量无效。');
        }
      } finally {
        session.close();
      }
      await Future<void>.delayed(Duration.zero);
      operation?._throwIfCancelled();
      final ready = File('${stage.path}/ready')
        ..writeAsStringSync(version, flush: true);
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

  Future<void> installInWorker({
    String? archivePath,
    required OxBgeInstall operation,
    required void Function(int, int) progress,
  }) async {
    final events = ReceivePort(), finished = Completer<void>();
    final listener = events.listen((event) {
      if (event is SendPort) {
        operation._channel = event;
        if (operation.cancelled) operation.cancel();
      } else if (event case (int done, int total)) {
        progress(done, total);
      } else if (!finished.isCompleted) {
        if (event == true) {
          finished.complete();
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
        (root, archivePath, events.sendPort),
        onError: events.sendPort,
        onExit: events.sendPort,
        debugName: 'ox-bge-install',
      );
      await finished.future;
    } finally {
      operation._channel = null;
      await listener.cancel();
      events.close();
    }
  }

  static Future<void> _installWorker((String, String?, SendPort) task) async {
    final (root, archive, parent) = task;
    final requests = ReceivePort();
    final operation = OxBgeInstall();
    var last = -1024 * 1024;
    requests.listen((_) => operation.cancel());
    parent.send(requests.sendPort);
    try {
      await OxBgePackage(root).install(
        archivePath: archive,
        operation: operation,
        progress: (done, total) {
          if (done - last >= 256 * 1024 || done == total) {
            parent.send((done, total));
            last = done;
          }
        },
      );
      parent.send(true);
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
