import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

/// 单次 Linux 隔离解释器调用，供试运行、聊天工具和 ToolPkg 回调复用。
class OxOperitLinuxTrial {
  OxOperitLinuxTrial() : _executable = bundledExecutable;

  @visibleForTesting
  OxOperitLinuxTrial.forExecutable(this._executable);

  static String get bundledExecutable =>
      '${File(Platform.resolvedExecutable).parent.path}/libexec/ox-operit-worker';
  static bool get _supported =>
      Platform.isLinux &&
      (Abi.current() == Abi.linuxX64 || Abi.current() == Abi.linuxArm64);
  static bool get installed =>
      _supported && File(bundledExecutable).existsSync();
  static Future<bool> available() async =>
      _supported && await File(bundledExecutable).exists();

  final String _executable;
  Process? _process;
  bool _started = false;
  bool _cancelled = false;
  bool _usedConfiguration = false;
  bool get usedConfiguration => _usedConfiguration;
  bool get cancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    _process?.kill(ProcessSignal.sigkill);
  }

  Future<String> run({
    required String source,
    required String tool,
    required Map<String, dynamic> arguments,
    Map<String, String> environment = const {},
    void Function()? checkCurrent,
    String? entry,
    Future<Uint8List?> Function(String name, int remaining)? readModule,
    void Function(Map<String, dynamic>)? onEnvironmentWrites,
  }) => _run(
    operation: onEnvironmentWrites == null ? null : '--tool-with-settings',
    source: source,
    tool: tool,
    arguments: arguments,
    environment: environment,
    checkCurrent: checkCurrent,
    entry: entry,
    readModule: readModule,
    onEnvironmentWrites: onEnvironmentWrites,
  );

  Future<String> runHook({
    required String method,
    required String source,
    required String entry,
    required Map<String, dynamic> arguments,
    required Map<String, String> environment,
    required void Function() checkCurrent,
    required Future<Uint8List?> Function(String name, int remaining) readModule,
    bool planPrompt = false,
    String? languageTag,
  }) => _run(
    operation: switch (method) {
      'discoverFinalize' => '--discover-finalize',
      'runFinalize' => '--run-finalize',
      'discoverCompose' => '--discover-compose',
      'runCompose' => '--run-compose',
      'discoverToolCompose' => '--discover-tool-compose',
      'runToolCompose' => '--run-tool-compose',
      'discoverHistory' => '--discover-history',
      'runHistory' => '--run-history',
      'discoverInput' => '--discover-input',
      'runInput' => '--run-input',
      'discoverSummary' => '--discover-summary',
      'runSummary' => '--run-summary',
      'discoverEstimateHistory' => '--discover-estimate-history',
      'runEstimateHistory' => '--run-estimate-history',
      'discoverEstimateFinalize' => '--discover-estimate-finalize',
      'runEstimateFinalize' => '--run-estimate-finalize',
      'discoverToolLifecycle' => '--discover-tool-lifecycle',
      'runToolLifecycle' || 'runToolLifecycleNotification' =>
        '--run-tool-lifecycle',
      'discoverInputMenu' => '--discover-input-menu',
      'createInputMenu' => '--create-input-menu',
      'toggleInputMenu' => '--toggle-input-menu',
      _ => throw const FormatException('不支持的 ToolPkg 回调'),
    },
    source: source,
    arguments: arguments,
    environment: environment,
    checkCurrent: checkCurrent,
    entry: entry,
    readModule: readModule,
    planPrompt: planPrompt,
    languageTag: languageTag,
  );

  Future<String> transpile({
    required String fileName,
    required String source,
    required bool inspectOnly,
    void Function()? checkCurrent,
  }) => _run(
    operation: '--transpile-ts',
    source: source,
    arguments: const {},
    environment: const {},
    checkCurrent: checkCurrent,
    fileName: fileName,
    inspectOnly: inspectOnly,
  );

  Future<String> _run({
    String? operation,
    String? tool,
    required String source,
    required Map<String, dynamic> arguments,
    required Map<String, String> environment,
    void Function()? checkCurrent,
    String? entry,
    Future<Uint8List?> Function(String name, int remaining)? readModule,
    String? fileName,
    bool inspectOnly = false,
    bool planPrompt = false,
    String? languageTag,
    void Function(Map<String, dynamic>)? onEnvironmentWrites,
  }) async {
    if (_cancelled) throw const FormatException('Operit 工具运行已取消');
    if (_started || !Platform.isLinux) {
      throw const FormatException('无法启动此次 Linux 工具运行');
    }
    _started = true;
    final writableTool = onEnvironmentWrites != null;
    final isCompile = operation == '--transpile-ts';
    final isMenu = operation?.endsWith('-input-menu') == true;
    final isPrompt =
        operation != null && !isMenu && !isCompile && !writableTool;
    final inputLimit = isPrompt ? 4 * 1024 * 1024 : 24 * 1024;
    final outputLimit = isCompile ? 1024 * 1024 : isMenu ? 96 * 1024 : inputLimit;
    const settingsFrameLimit = 96 * 1024;
    const settingsOutputError = '工具包配置回执超过 96 KiB';
    final frameLimit = writableTool ? settingsFrameLimit : outputLimit;
    final outputError = isCompile
        ? 'TypeScript 编译结果超过 1 MiB'
        : isMenu
        ? '插件菜单输出超过 96 KiB'
        : isPrompt
        ? '预处理输出超过 4 MiB'
        : '工具输出超过 24 KiB';
    if (utf8.encode(source).length > 96 * 1024 ||
        utf8.encode(jsonEncode(arguments)).length > inputLimit) {
      throw FormatException(
        isPrompt ? '脚本超过 96 KiB 或预处理输入超过 4 MiB' : '脚本超过 96 KiB 或参数超过 24 KiB',
      );
    }
    if (utf8.encode(jsonEncode(environment)).length > 96 * 1024) {
      throw const FormatException('此工具的配置超过 96 KB');
    }
    final Process process;
    try {
      process = await Process.start(
        _executable,
        [?operation],
        workingDirectory: '/',
        includeParentEnvironment: false,
        environment: const {},
      );
    } on ProcessException {
      throw const FormatException('无法启动随应用安装的 QuickJS 工具程序');
    }
    _process = process;
    var timedOut = false;
    final watchdog = Timer(const Duration(seconds: 4), () {
      timedOut = true;
      process.kill(ProcessSignal.sigkill);
    });
    unawaited(process.stderr.drain<void>());
    // A cancellation can close the pipe even if no writes are currently awaited.
    unawaited(process.stdin.done.catchError((Object _) {}));
    FormatException failure(int code) {
      if (_cancelled) return const FormatException('Operit 工具运行已取消');
      if (timedOut || code == 5 || code == -14 || code == -24) {
        return FormatException(isCompile ? 'TypeScript 编译超时' : 'Operit 脚本执行超时');
      }
      if (isCompile) {
        return FormatException(switch (code) {
          6 => outputError,
          7 => '当前 Linux 系统无法建立 TypeScript 编译隔离环境',
          8 => '应用的 TypeScript 编译器资源不可读取',
          _ => 'TypeScript 编译失败，请核对脚本和模块大小',
        });
      }
      return FormatException(switch (code) {
        3 => '无法加载 ToolPkg 模块，请检查引用路径与包内文件',
        4 =>
          isMenu
              ? 'Operit 插件菜单回调执行失败'
              : isPrompt
              ? 'Operit 预处理回调执行失败'
              : 'Operit 工具返回了 Promise 拒绝',
        6 => outputError,
        7 => '当前 Linux 系统无法建立工具隔离环境',
        8 =>
          isMenu || writableTool
              ? '请在工具包配置中保存对应字段并允许聊天工具读取'
              : '此运行方式仅支持读取工具包配置，请在工具包配置中修改',
        9 => settingsOutputError,
        _ => '运行失败，请检查脚本、参数、内存和所需的系统能力',
      });
    }

    var remaining = 512 * 1024;
    var requests = 0;
    String? result;
    Map<String, dynamic>? writes;
    try {
      if (_cancelled) throw const FormatException('Operit 工具运行已取消');
      checkCurrent?.call();
      _usedConfiguration = environment.isNotEmpty;
      process.stdin.writeln(
        jsonEncode(isCompile
            ? {'fileName': fileName, 'source': source, 'inspectOnly': inspectOnly}
            : {
                'source': source,
                'tool': ?tool,
                'args': arguments,
                if (environment.isNotEmpty) 'environment': environment,
                'entry': ?entry,
                if (planPrompt) 'planPrompt': true,
                'languageTag': ?languageTag,
              }),
      );
      await process.stdin.flush();
      final frame = BytesBuilder(copy: true);
      await for (final chunk in process.stdout) {
        var start = 0;
        for (var i = 0; i <= chunk.length; i++) {
          if (i < chunk.length && chunk[i] != 10) continue;
          if (i > start) frame.add(chunk.sublist(start, i));
          if (frame.length > frameLimit + 1) {
            throw FormatException(
              writableTool ? settingsOutputError : outputError,
            );
          }
          if (i == chunk.length) break;
          final frameLength = frame.length;
          final line = utf8.decode(frame.takeBytes());
          start = i + 1;
          if (line.startsWith('V') && result == null) {
            if (frameLength > outputLimit + 1) {
              throw FormatException(outputError);
            }
            result = line.substring(1);
          } else if (line.startsWith('W') &&
              writableTool &&
              result == null &&
              writes == null) {
            Object? decoded;
            try {
              decoded = jsonDecode(line.substring(1));
            } on FormatException {
              throw const FormatException('工具包配置回执无效');
            }
            if (decoded is! Map<String, dynamic>) {
              throw const FormatException('工具包配置回执无效');
            }
            writes = decoded;
          } else if (line.startsWith('M') &&
              line.length <= 3072 &&
              result == null &&
              writes == null &&
              entry != null &&
              readModule != null &&
              ++requests <= 128) {
            final name = jsonDecode(line.substring(1));
            if (name is! String) throw const FormatException('包内模块名无效');
            final bytes = await readModule(name, remaining);
            if (bytes != null) remaining -= bytes.length;
            if (remaining < 0) throw const FormatException('包内模块超过 512 KiB');
            process.stdin.writeln(
              jsonEncode(bytes == null ? null : utf8.decode(bytes)),
            );
            await process.stdin.flush();
          } else {
            throw const FormatException('工具响应无效或包内模块查询过多');
          }
        }
      }
      final code = await process.exitCode;
      if (_cancelled ||
          timedOut ||
          code != 0 ||
          result == null ||
          frame.isNotEmpty) {
        throw failure(code);
      }
      if (writes != null) onEnvironmentWrites!(writes);
      return result;
    } on IOException {
      // A worker that cannot establish isolation exits before reading stdin.
      throw failure(await process.exitCode);
    } finally {
      watchdog.cancel();
      _process = null;
      process.kill(ProcessSignal.sigkill);
      try {
        await process.stdin.close();
      } on IOException {
        // The worker can exit immediately after rejecting a request.
      }
      await process.exitCode;
    }
  }
}
