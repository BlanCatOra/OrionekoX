import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../tools/ox_tool_executor.dart' show OxToolContext;

typedef OxSharedWindow = ({int id, String application, String title});

class OxDesktopControlException implements Exception {
  const OxDesktopControlException(this.message);
  final String message;
}

class OxDesktopWindowControl extends ChangeNotifier {
  OxDesktopWindowControl({String? executable})
    : executable =
          executable ??
          '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}libexec${Platform.pathSeparator}ox-desktop-control${Platform.isWindows ? '.exe' : ''}';
  final String executable;
  Process? _helper;
  StreamIterator<String>? _reader;
  int _generation = 0, _snapshot = 0;
  bool _disposed = false;
  OxToolContext? _owner;
  OxSharedWindow? _window;
  String _action = '';
  final _offered = <int, OxSharedWindow>{};
  final _elements = <int, Map<String, dynamic>>{};
  Future<void> _tail = Future.value();

  OxSharedWindow? get window => _window;
  String get action => _action;
  OxToolContext? get owner => _owner;
  bool availableTo(String agentId, String? sessionId) =>
      _window != null && _owner == (agentId: agentId, sessionId: sessionId);

  Future<T> _serial<T>(Future<T> Function() job) {
    final result = _tail.then((_) => job());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  void _check(int generation) {
    if (_disposed || generation != _generation) {
      throw const OxDesktopControlException('窗口共享已结束。');
    }
  }

  Future<Map<String, dynamic>> _request(
    int generation,
    String line, [
    List<int>? text,
  ]) async {
    _check(generation);
    final process = _helper, reader = _reader;
    if (process == null || reader == null) {
      throw const OxDesktopControlException('请重新选择窗口。');
    }
    try {
      process.stdin.writeln(line);
      if (text != null) {
        process.stdin.add(text);
        process.stdin.add([10]);
      }
      await process.stdin.flush();
      final response = await reader.moveNext().timeout(
        const Duration(seconds: 12),
      );
      _check(generation);
      if (!response || reader.current.length > 512 * 1024) {
        throw const FormatException();
      }
      final result = jsonDecode(reader.current);
      if (result is! Map<String, dynamic>) throw const FormatException();
      return result;
    } on OxDesktopControlException {
      rethrow;
    } catch (_) {
      if (generation == _generation) release();
      throw const OxDesktopControlException('窗口已断开，请重新选择。');
    }
  }

  Future<List<OxSharedWindow>> browse(OxToolContext owner) {
    release();
    _owner = owner;
    final generation = _generation;
    return _serial(() async {
      _check(generation);
      late Process process;
      try {
        process = await Process.start(
          executable,
          const [],
          workingDirectory: File(executable).parent.path,
        );
      } on ProcessException {
        throw const OxDesktopControlException('桌面组件未安装，请使用完整的桌面安装包。');
      }
      if (generation != _generation || _disposed) {
        process.kill();
        throw const OxDesktopControlException('选窗已取消。');
      }
      _helper = process;
      unawaited(process.stderr.drain<void>());
      _reader = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      unawaited(
        process.exitCode.then((_) {
          if (identical(_helper, process)) release();
        }),
      );
      final data = await _request(generation, 'windows');
      if (data['ok'] != true || data['windows'] is! List) {
        throw OxDesktopControlException(
          Platform.isLinux
              ? '无法连接桌面无障碍服务，请检查当前会话的 AT-SPI。'
              : '无法连接 Windows UI Automation。',
        );
      }
      for (final row in (data['windows'] as List).whereType<Map>()) {
        if (row case {
          'id': final int id,
          'title': final String title,
          'application': final String application,
        }) {
          _offered[id] = (id: id, title: title, application: application);
        }
      }
      return _offered.values.toList(growable: false);
    });
  }

  Future<void> select(OxToolContext owner, OxSharedWindow candidate) {
    final generation = _generation;
    return _serial(() async {
      if (_owner != owner || _offered[candidate.id] != candidate) {
        throw const OxDesktopControlException('窗口列表已变化，请重新选择。');
      }
      final response = await _request(generation, 'select ${candidate.id}');
      if (response['ok'] != true) {
        throw const OxDesktopControlException('窗口已关闭或不可共享。');
      }
      _window = candidate;
      _offered.clear();
      notifyListeners();
    });
  }

  Future<Map<String, dynamic>> perform(
    OxToolContext owner,
    Map<String, dynamic> args,
    void Function() checkTurn,
  ) {
    final generation = _generation;
    void check() {
      checkTurn();
      _check(generation);
      if (_window == null || owner != _owner) {
        throw const OxDesktopControlException('请在当前对话选择共享窗口。');
      }
    }

    return _serial(() async {
      check();
      final action = args['action'];
      if (action == 'snapshot') {
        final response = await _request(generation, 'snapshot');
        check();
        if (response['ok'] != true || response['elements'] is! List) {
          release();
          throw const OxDesktopControlException('共享窗口已不可用。');
        }
        _elements.clear();
        _snapshot++;
        for (final item
            in (response['elements'] as List)
                .whereType<Map<String, dynamic>>()) {
          if (item['id'] is int) _elements[item['id'] as int] = item;
        }
        _action = '查看窗口';
        notifyListeners();
        return {
          'title': _window!.title,
          'snapshot': _snapshot,
          'elements': _elements.values.toList(),
        };
      }
      final element = _elements[args['element']];
      if (args['snapshot'] != _snapshot || element == null) {
        throw const OxDesktopControlException('先读取当前窗口，再使用返回的控件编号。');
      }
      List<int>? bytes;
      if (action == 'type' &&
          element['edit'] == true &&
          args['text'] is String) {
        final value = args['text'] as String;
        if (value.contains('\u0000') || value.length > 32768) {
          throw const OxDesktopControlException('输入文本无效。');
        }
        bytes = utf8.encode(value);
        if (bytes.length > 32768) {
          throw const OxDesktopControlException('文本超过 32 KiB。');
        }
      } else if (action != 'click' || element['click'] != true) {
        throw const OxDesktopControlException('所选控件不支持此操作。');
      }
      check();
      final line = bytes == null
          ? 'click ${element['id']}'
          : 'type ${element['id']} ${bytes.length}';
      final response = await _request(generation, line, bytes);
      check();
      _elements.clear();
      if (response['ok'] != true) {
        throw const OxDesktopControlException('控件已变化，请重新读取窗口。');
      }
      final name = element['name'];
      _action =
          '${bytes == null ? '点击' : '填写'} · ${name == '' ? element['role'] : name}';
      notifyListeners();
      return {'ok': true, 'title': _window!.title};
    });
  }

  void release() {
    _generation++;
    _snapshot++;
    final helper = _helper, reader = _reader;
    final active = _window != null;
    _helper = null;
    _reader = null;
    _owner = null;
    _window = null;
    _offered.clear();
    _elements.clear();
    _action = '';
    helper?.kill();
    if (reader != null) unawaited(reader.cancel().catchError((Object _) {}));
    if (active && !_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    release();
    super.dispose();
  }
}
