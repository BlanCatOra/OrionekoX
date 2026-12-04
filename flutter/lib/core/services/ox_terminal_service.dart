import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

import 'terminal_features/ox_terminal_history_store.dart';
import 'network/ox_app_proxy_runtime.dart';
import 'network/ox_network_proxy.dart';

/// 对齐 Java TerminalPty.Frame 与 OxTerminalScreen 单元格布局的终端帧快照。
class OxTerminalFrame {
  const OxTerminalFrame({
    required this.rows,
    required this.columns,
    required this.cursorRow,
    required this.cursorColumn,
    required this.cursorVisible,
    required this.history,
    required this.scrollTotal,
    required this.alternate,
    required this.cells,
  });

  final int rows;
  final int columns;
  final int cursorRow;
  final int cursorColumn;
  final bool cursorVisible;
  final int history;
  final int scrollTotal;
  final bool alternate;
  final Int32List cells;

  static const int concealFlag = 0x80;

  static int scalar(int cp) =>
      (cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff)) ? 0xfffd : cp;

  factory OxTerminalFrame.fromMap(Map<Object?, Object?> map) {
    final rawCells = map['cells'];
    final Int32List cellList;
    if (rawCells is Int32List) {
      cellList = rawCells;
    } else if (rawCells is List) {
      cellList = Int32List.fromList(rawCells.whereType<int>().toList());
    } else {
      cellList = Int32List(0);
    }
    return OxTerminalFrame(
      rows: (map['rows'] as num?)?.toInt() ?? 0,
      columns: (map['columns'] as num?)?.toInt() ?? 0,
      cursorRow: (map['cursorRow'] as num?)?.toInt() ?? 0,
      cursorColumn: (map['cursorColumn'] as num?)?.toInt() ?? 0,
      cursorVisible: map['cursorVisible'] as bool? ?? true,
      history: (map['history'] as num?)?.toInt() ?? 0,
      scrollTotal: (map['scrollTotal'] as num?)?.toInt() ?? 0,
      alternate: map['alternate'] as bool? ?? false,
      cells: cellList,
    );
  }

  /// 供无障碍与保存使用，按终端列宽将隐藏字形替为空格。
  String extractPlainText() {
    if (rows <= 0 || columns <= 0) return '';
    final buffer = StringBuffer();
    for (var row = 0; row < rows; row++) {
      final line = StringBuffer();
      for (var col = 0; col < columns; col++) {
        final at = 8 + (row * columns + col) * 10;
        if (at + 9 >= cells.length) break;
        final firstCp = cells[at];
        if (firstCp == -1) continue;
        if (firstCp == 0) {
          line.write(' ');
        } else if ((cells[at + 8] & concealFlag) != 0) {
          final coversNextColumn =
              cells[at + 9] == 2 &&
              col + 1 < columns &&
              at + 10 < cells.length &&
              cells[at + 10] == -1;
          line.write(coversNextColumn ? '  ' : ' ');
        } else {
          for (var i = 0; i < 6 && cells[at + i] > 0; i++) {
            line.writeCharCode(scalar(cells[at + i]));
          }
        }
      }
      buffer.writeln(line.toString().replaceFirst(RegExp(r' +$'), ''));
    }
    return buffer.toString();
  }
}

class OxTerminalSpawnInfo {
  const OxTerminalSpawnInfo({
    required this.sessionId,
    required this.pid,
    required this.shell,
    required this.cwd,
  });

  final String sessionId;
  final int pid;
  final String shell;
  final String cwd;
}

sealed class OxTerminalEvent {
  const OxTerminalEvent(this.sessionId);
  final String sessionId;
}

class OxTerminalFrameEvent extends OxTerminalEvent {
  const OxTerminalFrameEvent(super.sessionId, this.frame);
  final OxTerminalFrame frame;
}

class OxTerminalExitEvent extends OxTerminalEvent {
  const OxTerminalExitEvent(super.sessionId, this.status, {this.history});
  final int status;
  final OxTerminalHistoryEntry? history;
}

class OxTerminalErrorEvent extends OxTerminalEvent {
  const OxTerminalErrorEvent(super.sessionId, this.message);
  final String message;
}

/// 原生 PTY 通道抽象接口，便于单元测试注入假实现或验证真实通道行为。
abstract class OxTerminalBridge {
  bool get isPlatformSupported;
  String get unsupportedReason;
  Stream<OxTerminalEvent> get events;

  Future<OxTerminalSpawnInfo> createSession({
    required String sessionId,
    String shell = '/system/bin/sh',
    String? cwd,
    String? ubuntuStartupCommand,
    int rows = 24,
    int columns = 80,
    int history = 5000,
  });

  Future<void> writeText(String sessionId, String text);
  Future<void> sendKey(
    String sessionId, {
    required int key,
    int modifiers = 0,
    bool unicode = false,
  });
  Future<void> pasteText(String sessionId, String text);
  Future<void> resize(
    String sessionId, {
    required int rows,
    required int columns,
  });
  Future<OxTerminalFrame?> getFrame(String sessionId, {int scroll = 0});
  Future<bool> stopSession(String sessionId);
  Future<bool> closeSession(String sessionId);
  Future<String?> getCwd(String sessionId);
  Future<bool> isAlive(String sessionId);
}

typedef OxRunningTerminal = ({
  OxTerminalSpawnInfo process,
  String name,
  bool selected,
  String? agent,
  bool alive,
  int? exitCode,
});

class MethodChannelOxTerminalBridge implements OxTerminalBridge {
  MethodChannelOxTerminalBridge({
    MethodChannel? methodChannel,
    this.eventChannel,
    this.platformSupportedOverride,
    this.owner = 'main',
  }) : _methodChannel =
           methodChannel ?? const MethodChannel('orionekox/terminal');

  final MethodChannel _methodChannel;
  final EventChannel? eventChannel;
  // 所有页面共用一次 EventChannel 订阅，关闭 Ubuntu 页不会断开普通终端。
  static final _nativeEvents = const EventChannel('orionekox/terminal_events')
      .receiveBroadcastStream();
  final String owner;
  final bool? platformSupportedOverride;
  Stream<OxTerminalEvent>? _cachedStream;

  bool get _desktopShell =>
      owner == 'main' &&
      ((Platform.isLinux && defaultTargetPlatform == TargetPlatform.linux) ||
          (Platform.isWindows && defaultTargetPlatform == TargetPlatform.windows));

  @override
  bool get isPlatformSupported =>
      platformSupportedOverride ?? (Platform.isAndroid || _desktopShell);

  @override
  String get unsupportedReason => owner == 'ubuntu'
      ? 'Ubuntu 容器终端可在 Android 设备上打开。'
      : '本机交互终端支持 Android、Linux 和 Windows 11。';

  @override
  Stream<OxTerminalEvent> get events {
    if (!isPlatformSupported) {
      return const Stream<OxTerminalEvent>.empty();
    }
    return _cachedStream ??=
        (eventChannel?.receiveBroadcastStream() ?? _nativeEvents).map((raw) {
          if (raw is! Map) {
            return const OxTerminalErrorEvent('', '收到无效的终端事件负载');
          }
          final sessionId = raw['sessionId'] as String? ?? '';
          final type = raw['type'] as String? ?? '';
          switch (type) {
            case 'frame':
              return OxTerminalFrameEvent(
                sessionId,
                OxTerminalFrame.fromMap(raw),
              );
            case 'exit':
              return OxTerminalExitEvent(
                sessionId,
                (raw['status'] as num?)?.toInt() ?? -1,
                history: _readHistoryEntry(raw['history']),
              );
            case 'error':
            default:
              return OxTerminalErrorEvent(
                sessionId,
                raw['message'] as String? ?? '未知终端异常',
              );
          }
        });
  }

  Future<List<OxRunningTerminal>> runningSessions() async {
    final rows = await _methodChannel.invokeListMethod<Object?>(
      'runningSessions',
      {'owner': owner},
    );
    if (rows == null) throw PlatformException(code: 'EMPTY_RESPONSE');
    return rows.map((row) {
      if (row case {
        'sessionId': String id,
        'pid': int pid,
        'shell': String shell,
        'cwd': String cwd,
        'name': String name,
        'selected': bool selected,
        'agent': String? agent,
      }) {
        return (
          process: OxTerminalSpawnInfo(
            sessionId: id,
            pid: pid,
            shell: shell,
            cwd: cwd,
          ),
          name: name,
          selected: selected,
          agent: agent,
          alive: row['alive'] as bool? ?? true,
          exitCode: row['exitCode'] as int?,
        );
      }
      throw PlatformException(code: 'INVALID_RESPONSE');
    }).toList();
  }

  Future<void> updateSession(
    String id,
    String name,
    String? agent,
    bool selected,
  ) => _methodChannel.invokeMethod<void>('updateSession', {
    'owner': owner,
    'sessionId': id,
    'name': name,
    'agent': agent,
    'selected': selected,
  });

  @override
  Future<OxTerminalSpawnInfo> createSession({
    required String sessionId,
    String shell = '/system/bin/sh',
    String? cwd,
    String? ubuntuStartupCommand,
    int rows = 24,
    int columns = 80,
    int history = 5000,
  }) async {
    if (!isPlatformSupported) {
      throw UnsupportedError(unsupportedReason);
    }
    final res = await _methodChannel.invokeMapMethod<String, dynamic>(
      'createSession',
      <String, dynamic>{
        'owner': owner,
        'sessionId': sessionId,
        'shell': _desktopShell && shell == '/system/bin/sh'
            ? 'login-shell'
            : shell,
        'cwd': ?cwd,
        'ubuntuStartupCommand': ?ubuntuStartupCommand,
        'rows': rows,
        'columns': columns,
        'history': history,
        'proxyEnv': OxAppProxyRuntime.instance.envFor(
          owner == 'ubuntu' ? OxProxyScope.containerCli : OxProxyScope.shell,
        ),
      },
    );
    if (res == null) {
      throw PlatformException(code: 'EMPTY_RESPONSE', message: '原生终端创建返回为空');
    }
    return OxTerminalSpawnInfo(
      sessionId: res['sessionId'] as String? ?? sessionId,
      pid: (res['pid'] as num?)?.toInt() ?? -1,
      shell: res['shell'] as String? ?? shell,
      cwd: res['cwd'] as String? ?? '',
    );
  }

  @override
  Future<void> writeText(String sessionId, String text) async {
    if (!isPlatformSupported || text.isEmpty) return;
    await _methodChannel.invokeMethod<void>('writeText', <String, dynamic>{
      'owner': owner,
      'sessionId': sessionId,
      'text': text,
    });
  }

  @override
  Future<void> sendKey(
    String sessionId, {
    required int key,
    int modifiers = 0,
    bool unicode = false,
  }) async {
    if (!isPlatformSupported) return;
    await _methodChannel.invokeMethod<void>('sendKey', <String, dynamic>{
      'owner': owner,
      'sessionId': sessionId,
      'key': key,
      'modifiers': modifiers,
      'unicode': unicode,
    });
  }

  @override
  Future<void> pasteText(String sessionId, String text) async {
    if (!isPlatformSupported || text.isEmpty) return;
    await _methodChannel.invokeMethod<void>('pasteText', <String, dynamic>{
      'owner': owner,
      'sessionId': sessionId,
      'text': text,
    });
  }

  @override
  Future<void> resize(
    String sessionId, {
    required int rows,
    required int columns,
  }) async {
    if (!isPlatformSupported) return;
    await _methodChannel.invokeMethod<void>('resize', <String, dynamic>{
      'owner': owner,
      'sessionId': sessionId,
      'rows': rows,
      'columns': columns,
    });
  }

  @override
  Future<OxTerminalFrame?> getFrame(String sessionId, {int scroll = 0}) async {
    if (!isPlatformSupported) return null;
    final raw = await _methodChannel.invokeMapMethod<Object?, Object?>(
      'getFrame',
      <String, dynamic>{
        'owner': owner,
        'sessionId': sessionId,
        'scroll': scroll,
      },
    );
    if (raw == null) return null;
    return OxTerminalFrame.fromMap(raw);
  }

  Future<List<OxTerminalHistoryEntry>?> readLiveHistory() async {
    if (!isPlatformSupported) return null;
    try {
      final snapshots = await _methodChannel.invokeListMethod<Object?>(
        'readHistory', {'owner': owner},
      );
      return snapshots?.map(_readHistoryEntry).nonNulls.toList();
    } on MissingPluginException {
      return null;
    }
  }

  static OxTerminalHistoryEntry? _readHistoryEntry(Object? value) {
    if (value is! Map ||
        value['sessionId'] is! String ||
        value['output'] is! String ||
        value['atMs'] is! int) {
      return null;
    }
    final id = value['sessionId'] as String;
    final text = (value['output'] as String).trimRight();
    if (id.isEmpty || text.isEmpty) return null;
    return OxTerminalHistoryEntry(
      id: 'session_$id',
      sessionId: id,
      screenTitle: value['name']?.toString() ?? '终端',
      command: '',
      output: text,
      outputTruncated: value['outputTruncated'] is bool
          ? value['outputTruncated'] as bool
          : null,
      exitCode: value['exitCode'] as int? ?? -1,
      at: DateTime.fromMillisecondsSinceEpoch(value['atMs'] as int, isUtc: true)
          .toIso8601String(),
    );
  }

  @override
  Future<bool> stopSession(String sessionId) async {
    if (!isPlatformSupported) return false;
    return await _methodChannel.invokeMethod<bool>(
          'stopSession',
          <String, dynamic>{'owner': owner, 'sessionId': sessionId},
        ) ??
        false;
  }

  @override
  Future<bool> closeSession(String sessionId) async {
    if (!isPlatformSupported) return false;
    return await _methodChannel.invokeMethod<bool>(
          'closeSession',
          <String, dynamic>{'owner': owner, 'sessionId': sessionId},
        ) ??
        false;
  }

  Future<({bool closed, bool captured, OxTerminalHistoryEntry? history})>
  closeWithHistory(String sessionId) async {
    final value = await _methodChannel.invokeMethod<Object?>(
      'closeSession',
      {'owner': owner, 'sessionId': sessionId, 'captureHistory': true},
    );
    if (value is Map) {
      return (
        closed: value['closed'] == true,
        captured: true,
        history: _readHistoryEntry(value['history']),
      );
    }
    return (closed: value == true, captured: false, history: null);
  }

  @override
  Future<String?> getCwd(String sessionId) async {
    if (!isPlatformSupported) return null;
    return await _methodChannel.invokeMethod<String>(
      'getCwd',
      <String, dynamic>{'owner': owner, 'sessionId': sessionId},
    );
  }

  @override
  Future<bool> isAlive(String sessionId) async {
    if (!isPlatformSupported) return false;
    return await _methodChannel.invokeMethod<bool>('isAlive', <String, dynamic>{
          'owner': owner,
          'sessionId': sessionId,
        }) ??
        false;
  }
}
