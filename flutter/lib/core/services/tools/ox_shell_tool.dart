import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel;

import '../network/ox_app_proxy_runtime.dart';
import '../network/ox_network_proxy.dart';
import 'ox_tool_executor.dart';

abstract final class OxShellTool {
  static const name = 'shell_exec';
  static const installUrl =
      'https://learn.microsoft.com/powershell/scripting/install/install-powershell-on-windows#install-the-msi-package';
  static const missingPowerShell = '找不到 PowerShell 7。请选择适合本机的 MSI 安装包，安装后重试。';
  static const timeout = Duration(seconds: 10);
  static const outputLimit = 16 * 1024;

  static String description(String platform) {
    final shell = switch (platform) {
      'windows' => 'Windows 使用 PowerShell 7 (pwsh) 语法',
      'android' => 'Android /system/bin/sh，使用 sh 语法',
      _ => '/bin/sh，使用 sh 语法',
    };
    return '在本机当前目录执行命令。$shell。限时 10 秒，返回退出码和输出。';
  }

  // 先加入本轮 Job，再通过标准输入交付脚本。避免用户命令抢先启动子进程。
  static const powerShellArgs = [
    '-NoLogo',
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    r'''
if ($PSVersionTable.PSVersion.Major -ne 7) { exit 126 }
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$line = [Console]::ReadLine()
if (!$line) { exit 130 }
$script = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($line))
& ([ScriptBlock]::Create($script + [Environment]::NewLine + 'if (!$?) { if ($LASTEXITCODE) { exit $LASTEXITCODE }; exit 1 }'))
''',
  ];

  static Future<String> powerShellPath() async {
    final path = await const MethodChannel('orionekox/terminal')
        .invokeMethod<String>('resolvePowerShell', {'owner': 'main'});
    if (path == null || path.isEmpty) {
      throw const OxToolExecutionError(missingPowerShell);
    }
    return path;
  }

  static Future<String> run(
    String command,
    OxToolCancellation? cancellation,
    void Function() checkCurrent, {
    Duration limit = timeout,
  }) async {
    void check() {
      if (cancellation?.cancelled == true) {
        throw const OxToolExecutionError('已取消命令。');
      }
      checkCurrent();
    }

    check();
    if (command.trim().isEmpty || command.contains('\u0000')) {
      throw const OxToolExecutionError('请输入有效的命令。');
    }
    if (command.length > 16384) {
      throw const OxToolExecutionError('命令超过 16384 字符，请拆分。');
    }
    final String program;
    final List<String> args;
    final String input;
    final windows = Platform.isWindows;
    if (windows) {
      program = await powerShellPath();
      args = powerShellArgs;
      input = base64Encode(utf8.encode(command));
    } else {
      final shell = Platform.isAndroid ? '/system/bin/sh' : '/bin/sh';
      final launcher = Platform.isAndroid
          ? '/system/bin/setsid'
          : '/usr/bin/setsid';
      program = File(launcher).existsSync()
          ? launcher
          : Platform.isAndroid
          ? '/system/bin/toybox'
          : '/bin/setsid';
      args = [
        if (program.endsWith('/toybox')) 'setsid',
        shell,
        '-c',
        r'read -r start && [ "$start" = go ] && exec "$1" -c "$2"',
        'ox',
        shell,
        command,
      ];
      input = 'go';
    }
    check();
    final Process proc;
    try {
      proc = await Process.start(
        program,
        args,
        environment: OxAppProxyRuntime.instance.envFor(
          OxProxyScope.shell,
          baseEnv: Platform.environment,
        ),
      );
    } on ProcessException catch (e) {
      throw OxToolExecutionError('无法启动本机 Shell：${e.message}');
    }
    final out = _Output(proc.stdout);
    final err = _Output(proc.stderr);
    _WindowsJob? job;
    var stopped = false;
    void stop() {
      if (stopped) return;
      stopped = true;
      if (windows) {
        final group = job;
        if (group == null) {
          proc.kill();
        } else {
          group.close();
        }
      } else if (!Process.killPid(-proc.pid, ProcessSignal.sigkill)) {
        // cancellation may arrive before setsid starts.
        proc.kill(ProcessSignal.sigkill);
      }
    }

    final cancelled = Completer<void>();
    final finished = Future.wait([proc.exitCode, out.done, err.done]);
    try {
      if (windows) job = _WindowsJob(proc.pid);
      cancellation?.onCancel = () {
        stop();
        if (!cancelled.isCompleted) cancelled.complete();
      };
      check();
      proc.stdin.writeln(input);
      final delivered = proc.stdin.close().then<void>((_) {});
      await Future.any([
        Future.wait([finished, delivered], eagerError: true),
        cancelled.future,
      ]).timeout(limit);
      check();
      final code = await proc.exitCode;
      final stdout = out.text;
      final stderr = err.text;
      final result = jsonEncode({
        'exitCode': code,
        if (stdout.isNotEmpty) 'stdout': stdout,
        if (stderr.isNotEmpty) 'stderr': stderr,
        if (out.truncated || err.truncated) 'truncated': true,
      });
      if (code != 0) throw OxToolExecutionError(result);
      return result;
    } on TimeoutException {
      throw const OxToolExecutionError('命令执行超时（10 秒）。');
    } on IOException {
      check();
      throw const OxToolExecutionError('无法读写命令输出。');
    } finally {
      cancellation?.onCancel = null;
      stop();
      await Future.wait([out.close(), err.close()]);
    }
  }
}

class _Output {
  _Output(Stream<List<int>> stream) {
    _subscription = stream.listen((chunk) {
      final rest = OxShellTool.outputLimit - _bytes.length;
      if (chunk.length > rest) {
        truncated = true;
        if (rest > 0) _bytes.add(chunk.sublist(0, rest));
      } else {
        _bytes.add(chunk);
      }
    });
    done = _subscription.asFuture<void>();
  }
  late final StreamSubscription<List<int>> _subscription;
  late final Future<void> done;
  final _bytes = BytesBuilder();
  bool truncated = false;
  String get text =>
      utf8.decode(_bytes.takeBytes(), allowMalformed: true).trim();
  Future<void> close() => _subscription.cancel();
}

/// 只将本次创建的 PowerShell 和它的子进程放入独立 Job。
class _WindowsJob {
  static final _dll = DynamicLibrary.open('kernel32.dll');
  static final _create = _dll
      .lookupFunction<IntPtr Function(IntPtr, IntPtr), int Function(int, int)>(
        'CreateJobObjectW',
      );
  static final _open = _dll
      .lookupFunction<
        IntPtr Function(Uint32, Int32, Uint32),
        int Function(int, int, int)
      >('OpenProcess');
  static final _attach = _dll
      .lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>(
        'AssignProcessToJobObject',
      );
  static final _terminate = _dll
      .lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>(
        'TerminateJobObject',
      );
  static final _close = _dll
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

  final int _job;
  _WindowsJob(int pid) : _job = _create(0, 0) {
    // PROCESS_SET_QUOTA | PROCESS_TERMINATE
    final process = _open(0x0101, 0, pid);
    final attached = _job != 0 && process != 0 && _attach(_job, process) != 0;
    if (process != 0) _close(process);
    if (!attached) {
      if (_job != 0) _close(_job);
      throw const OxToolExecutionError('无法隔离 PowerShell 子进程，未执行命令。');
    }
  }

  void close() {
    _terminate(_job, 130);
    _close(_job);
  }
}
