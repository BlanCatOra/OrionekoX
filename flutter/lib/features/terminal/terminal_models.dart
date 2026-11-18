import 'package:material_ui/material_ui.dart';

enum TerminalMode { observe, interact }

enum ContainerHealth { running, degraded, stopped }

enum LogLineKind { command, stdout, stderr, system, agentNote }

class TerminalLogLine {
  const TerminalLogLine({
    required this.id,
    required this.timestamp,
    required this.kind,
    required this.text,
    this.exitCode,
  });

  final String id;
  final String timestamp;
  final LogLineKind kind;
  final String text;
  final int? exitCode;
}

class TerminalSession {
  const TerminalSession({
    required this.id,
    required this.title,
    required this.agentName,
    required this.cwd,
    required this.isBusy,
    required this.logs,
  });

  final String id;
  final String title;
  final String agentName;
  final String cwd;
  final bool isBusy;
  final List<TerminalLogLine> logs;

  TerminalSession copyWith({
    String? title,
    String? cwd,
    bool? isBusy,
    List<TerminalLogLine>? logs,
  }) {
    return TerminalSession(
      id: id,
      title: title ?? this.title,
      agentName: agentName,
      cwd: cwd ?? this.cwd,
      isBusy: isBusy ?? this.isBusy,
      logs: logs ?? this.logs,
    );
  }
}

class ContainerStatusInfo {
  const ContainerStatusInfo({
    required this.health,
    required this.imageTag,
    required this.diskUsedGb,
    required this.diskTotalGb,
    required this.runtimeReady,
  });

  final ContainerHealth health;
  final String imageTag;
  final double diskUsedGb;
  final double diskTotalGb;
  final bool runtimeReady;
}

class TerminalMockStore {
  static ContainerStatusInfo initialContainer() => const ContainerStatusInfo(
        health: ContainerHealth.running,
        imageTag: 'orion-debian:12.8-slim',
        diskUsedGb: 4.2,
        diskTotalGb: 16.0,
        runtimeReady: true,
      );

  static List<TerminalSession> initialSessions() => [
        const TerminalSession(
          id: 's-1',
          title: 'build-runner',
          agentName: 'CodeWeaver',
          cwd: '~/workspace/orionekox',
          isBusy: true,
          logs: [
            TerminalLogLine(
              id: '1',
              timestamp: '14:20:01',
              kind: LogLineKind.agentNote,
              text: 'Agent [CodeWeaver] 接管会话：检查依赖并执行构建验证',
            ),
            TerminalLogLine(
              id: '2',
              timestamp: '14:20:02',
              kind: LogLineKind.command,
              text: 'flutter pub get && flutter analyze',
            ),
            TerminalLogLine(
              id: '3',
              timestamp: '14:20:05',
              kind: LogLineKind.stdout,
              text: 'Resolving dependencies... (2.8s)\nGot dependencies!',
            ),
            TerminalLogLine(
              id: '4',
              timestamp: '14:20:09',
              kind: LogLineKind.stderr,
              text: 'warning • Unused import: package:ox_glass/legacy.dart:3:8',
            ),
            TerminalLogLine(
              id: '5',
              timestamp: '14:20:10',
              kind: LogLineKind.system,
              text: '进程结束',
              exitCode: 0,
            ),
            TerminalLogLine(
              id: '6',
              timestamp: '14:20:12',
              kind: LogLineKind.command,
              text: 'dart test test/terminal_parser_test.dart',
            ),
            TerminalLogLine(
              id: '7',
              timestamp: '14:20:14',
              kind: LogLineKind.stdout,
              text: '00:02 +14: All tests passed!',
            ),
          ],
        ),
        const TerminalSession(
          id: 's-2',
          title: 'env-setup',
          agentName: 'SysOps',
          cwd: '/opt/toolchain',
          isBusy: false,
          logs: [
            TerminalLogLine(
              id: '201',
              timestamp: '13:58:10',
              kind: LogLineKind.command,
              text: 'python3 --version && ripgrep --version',
            ),
            TerminalLogLine(
              id: '202',
              timestamp: '13:58:11',
              kind: LogLineKind.stdout,
              text: 'Python 3.12.7\nripgrep 14.1.1',
              exitCode: 0,
            ),
          ],
        ),
        const TerminalSession(
          id: 's-3',
          title: 'manual-sh',
          agentName: 'You',
          cwd: '~',
          isBusy: false,
          logs: [
            TerminalLogLine(
              id: '301',
              timestamp: '12:10:00',
              kind: LogLineKind.system,
              text: '交互式 Shell 已就绪 (zsh 5.9)',
            ),
          ],
        ),
      ];
}

class TerminalController extends ChangeNotifier {
  TerminalController()
      : _sessions = TerminalMockStore.initialSessions(),
        _container = TerminalMockStore.initialContainer();

  final List<TerminalSession> _sessions;
  ContainerStatusInfo _container;
  int _activeIndex = 0;
  TerminalMode _mode = TerminalMode.observe;

  List<TerminalSession> get sessions => List.unmodifiable(_sessions);
  int get activeIndex => _activeIndex;
  /// 当前会话。
  ///
  /// 索引可能因外部状态变化而失配，夹紧到有效范围；
  /// 列表为空时抛明确错误，而不是让 RangeError 冒到界面。
  TerminalSession get activeSession {
    if (_sessions.isEmpty) {
      throw StateError('没有可用的终端会话');
    }
    return _sessions[_activeIndex.clamp(0, _sessions.length - 1)];
  }
  ContainerStatusInfo get container => _container;
  TerminalMode get mode => _mode;

  void selectSession(int index) {
    if (index < 0 || index >= _sessions.length) return;
    _activeIndex = index;
    notifyListeners();
  }

  void createSession() {
    final nextNum = _sessions.length + 1;
    _sessions.add(
      TerminalSession(
        id: 's-$nextNum-${DateTime.now().millisecondsSinceEpoch}',
        title: 'sh-$nextNum',
        agentName: 'You',
        cwd: '~',
        isBusy: false,
        logs: [
          TerminalLogLine(
            id: 'init-$nextNum',
            timestamp: _nowTime(),
            kind: LogLineKind.system,
            text: '新建本地容器会话 A$nextNum',
          ),
        ],
      ),
    );
    _activeIndex = _sessions.length - 1;
    _mode = TerminalMode.interact;
    notifyListeners();
  }

  void closeSession(int index) {
    if (_sessions.length <= 1) return;
    // 索引越界时直接忽略：removeAt 会抛 RangeError，
    // 而关闭一个不存在的会话本就不该让页面崩。
    if (index < 0 || index >= _sessions.length) return;
    _sessions.removeAt(index);
    if (_activeIndex >= _sessions.length) {
      _activeIndex = _sessions.length - 1;
    }
    notifyListeners();
  }

  void setMode(TerminalMode nextMode) {
    if (_mode == nextMode) return;
    _mode = nextMode;
    notifyListeners();
  }

  void toggleContainerPower() {
    final nextHealth = _container.health == ContainerHealth.running
        ? ContainerHealth.stopped
        : ContainerHealth.running;
    _container = ContainerStatusInfo(
      health: nextHealth,
      imageTag: _container.imageTag,
      diskUsedGb: _container.diskUsedGb,
      diskTotalGb: _container.diskTotalGb,
      runtimeReady: nextHealth == ContainerHealth.running,
    );
    notifyListeners();
  }

  void sendShortcut(String keyLabel) {
    if (_container.health != ContainerHealth.running) return;
    final current = activeSession;
    final updatedLogs = List<TerminalLogLine>.from(current.logs)
      ..add(
        TerminalLogLine(
          id: 'key-${DateTime.now().microsecondsSinceEpoch}',
          timestamp: _nowTime(),
          kind: LogLineKind.system,
          text: keyLabel == 'Ctrl+C' ? '^C (SIGINT 已发送)' : '发送控制序列: [$keyLabel]',
          exitCode: keyLabel == 'Ctrl+C' ? 130 : null,
        ),
      );
    _sessions[_activeIndex] = current.copyWith(
      isBusy: keyLabel == 'Ctrl+C' ? false : current.isBusy,
      logs: updatedLogs,
    );
    notifyListeners();
  }

  void submitCommand(String rawCommand) {
    final cmd = rawCommand.trim();
    if (cmd.isEmpty) return;
    _mode = TerminalMode.interact;

    final current = activeSession;
    final updatedLogs = List<TerminalLogLine>.from(current.logs)
      ..add(
        TerminalLogLine(
          id: 'cmd-${DateTime.now().microsecondsSinceEpoch}',
          timestamp: _nowTime(),
          kind: LogLineKind.command,
          text: cmd,
        ),
      );

    if (_container.health != ContainerHealth.running) {
      updatedLogs.add(
        TerminalLogLine(
          id: 'err-${DateTime.now().microsecondsSinceEpoch}',
          timestamp: _nowTime(),
          kind: LogLineKind.stderr,
          text: 'container offline: 请先启动 Linux 运行时容器',
          exitCode: 125,
        ),
      );
    } else if (cmd == 'clear') {
      _sessions[_activeIndex] = current.copyWith(logs: []);
      notifyListeners();
      return;
    } else {
      updatedLogs.add(
        TerminalLogLine(
          id: 'out-${DateTime.now().microsecondsSinceEpoch}',
          timestamp: _nowTime(),
          kind: LogLineKind.stdout,
          text: _mockResponse(cmd, current.cwd),
          exitCode: 0,
        ),
      );
    }

    _sessions[_activeIndex] = current.copyWith(
      cwd: cmd.startsWith('cd ') ? cmd.substring(3).trim() : current.cwd,
      logs: updatedLogs,
    );
    notifyListeners();
  }

  String _mockResponse(String cmd, String cwd) {
    if (cmd == 'ls' || cmd == 'll') {
      return 'drwxr-xr-x  lib/\n-rw-r--r--  pubspec.yaml\n-rw-r--r--  README.md';
    }
    if (cmd == 'pwd') return cwd;
    if (cmd == 'df -h') {
      return 'overlay   16.0G   4.2G  11.8G  27% /';
    }
    return 'executed: $cmd (ok)';
  }

  String _nowTime() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
  }
}
