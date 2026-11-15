import 'package:material_ui/material_ui.dart';
import '../../terminal_models.dart';

/// 仪器与终端：航空航电与示波器精密面板。深炭灰基底 + 高对比象牙白/琥珀光标。
/// 对比度校验：象牙白 #F1F5F9 对深炭底 #0D1117 对比度 ≈ 16.4:1；琥珀 #FBBF24 对比度 ≈ 11.2:1。
class InstrumentTerminalView extends StatefulWidget {
  const InstrumentTerminalView({super.key});

  @override
  State<InstrumentTerminalView> createState() => _InstrumentTerminalViewState();
}

class _InstrumentTerminalViewState extends State<InstrumentTerminalView> {
  final TerminalController _controller = TerminalController();
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  static const Color _chassisBg = Color(0xFF0D1117);
  static const Color _panelBg = Color(0xFF161B22);
  static const Color _bezelBorder = Color(0xFF30363D);
  static const Color _phosphorWhite = Color(0xFFF1F5F9);
  static const Color _amberSignal = Color(0xFFFBBF24);
  static const Color _cyanSignal = Color(0xFF38BDF8);
  static const Color _crimsonAlert = Color(0xFFF87171);
  static const Color _dimSlate = Color(0xFF94A3B8);

  @override
  void dispose() {
    _controller.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _inputController.text;
    if (text.trim().isEmpty) return;
    _controller.submitCommand(text);
    _inputController.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final session = _controller.activeSession;
        final container = _controller.container;
        final isRunning = container.health == ContainerHealth.running;
        final diskRatio =
            (container.diskUsedGb / container.diskTotalGb).clamp(0.0, 1.0);

        return Scaffold(
          backgroundColor: _chassisBg,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. 顶部遥测仪表条（容器状态 + 磁盘条形表 + 启停开关）
                Container(
                  margin: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                  padding: const EdgeInsets.fromLTRB(12, 10, 96, 10),
                  decoration: BoxDecoration(
                    color: _panelBg,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: _bezelBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isRunning
                                  ? _cyanSignal.withValues(alpha: 0.16)
                                  : _crimsonAlert.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(
                                color: isRunning ? _cyanSignal : _crimsonAlert,
                              ),
                            ),
                            child: Text(
                              isRunning ? 'ONLINE' : 'HALTED',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: isRunning ? _cyanSignal : _crimsonAlert,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              container.imageTag,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _phosphorWhite,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'STORAGE ${container.diskUsedGb.toStringAsFixed(1)}/${container.diskTotalGb.toStringAsFixed(0)} GB',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10,
                                    color: _dimSlate,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: LinearProgressIndicator(
                                    value: diskRatio,
                                    minHeight: 4,
                                    backgroundColor: _chassisBg,
                                    valueColor: const AlwaysStoppedAnimation(
                                      _amberSignal,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          InkWell(
                            onTap: _controller.toggleContainerPower,
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                border: Border.all(color: _bezelBorder),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                isRunning ? 'PWR OFF' : 'PWR ON',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: _amberSignal,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // 2. 通道切换器（多会话槽位 + 模式切换）
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 32,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _controller.sessions.length + 1,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 6),
                            itemBuilder: (context, idx) {
                              if (idx == _controller.sessions.length) {
                                return InkWell(
                                  onTap: _controller.createSession,
                                  borderRadius: BorderRadius.circular(4),
                                  child: Container(
                                    width: 32,
                                    decoration: BoxDecoration(
                                      color: _panelBg,
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(color: _bezelBorder),
                                    ),
                                    child: const Icon(
                                      Icons.add,
                                      size: 16,
                                      color: _phosphorWhite,
                                    ),
                                  ),
                                );
                              }
                              final item = _controller.sessions[idx];
                              final active = idx == _controller.activeIndex;
                              return InkWell(
                                onTap: () => _controller.selectSession(idx),
                                borderRadius: BorderRadius.circular(4),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? _amberSignal.withValues(alpha: 0.15)
                                        : _panelBg,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color:
                                          active ? _amberSignal : _bezelBorder,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    'CH0${idx + 1}:${item.title}',
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: active
                                          ? _amberSignal
                                          : _phosphorWhite,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () => _controller.setMode(
                          _controller.mode == TerminalMode.observe
                              ? TerminalMode.interact
                              : TerminalMode.observe,
                        ),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: _controller.mode == TerminalMode.interact
                                ? _cyanSignal.withValues(alpha: 0.18)
                                : _panelBg,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: _controller.mode == TerminalMode.interact
                                  ? _cyanSignal
                                  : _bezelBorder,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            _controller.mode == TerminalMode.observe
                                ? 'MON'
                                : 'CTL',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: _controller.mode == TerminalMode.interact
                                  ? _cyanSignal
                                  : _dimSlate,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // 3. 主示波输出视口
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF090C10),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: _bezelBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: const BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: _bezelBorder),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${session.agentName}@orion:${session.cwd}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    color: _cyanSignal,
                                  ),
                                ),
                              ),
                              Text(
                                session.isBusy ? 'EXEC' : 'IDLE',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: session.isBusy
                                      ? _amberSignal
                                      : _dimSlate,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.all(10),
                            itemCount: session.logs.length,
                            itemBuilder: (context, index) {
                              final line = session.logs[index];
                              return _InstrumentLogRow(line: line);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // 4. 硬件拨键区 + 命令行输入
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                  decoration: const BoxDecoration(
                    color: _panelBg,
                    border: Border(top: BorderSide(color: _bezelBorder)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 30,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final key in const [
                              'Ctrl+C',
                              'Esc',
                              'Tab',
                              'Ctrl+D',
                              '↑',
                              '↓',
                              'clear',
                            ])
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: InkWell(
                                  onTap: () {
                                    if (key == 'clear') {
                                      _controller.submitCommand('clear');
                                    } else {
                                      _controller.sendShortcut(key);
                                    }
                                  },
                                  borderRadius: BorderRadius.circular(4),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _chassisBg,
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: key == 'Ctrl+C'
                                            ? _crimsonAlert
                                            : _bezelBorder,
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      key,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: key == 'Ctrl+C'
                                            ? _crimsonAlert
                                            : _phosphorWhite,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _amberSignal,
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: const Text(
                              'SH>',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                color: _chassisBg,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _inputController,
                              onTap: () =>
                                  _controller.setMode(TerminalMode.interact),
                              onSubmitted: (_) => _submit(),
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 13,
                                color: _phosphorWhite,
                              ),
                              decoration: const InputDecoration(
                                isDense: true,
                                hintText: 'SEND COMMAND...',
                                hintStyle: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color: _dimSlate,
                                ),
                                border: InputBorder.none,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: _submit,
                            icon: const Icon(Icons.send_rounded, size: 18),
                            color: _amberSignal,
                            tooltip: '发送指令',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _InstrumentLogRow extends StatelessWidget {
  const _InstrumentLogRow({required this.line});

  final TerminalLogLine line;

  @override
  Widget build(BuildContext context) {
    const phosphor = Color(0xFFF1F5F9);
    const amber = Color(0xFFFBBF24);
    const cyan = Color(0xFF38BDF8);
    const crimson = Color(0xFFF87171);
    const dim = Color(0xFF94A3B8);

    final color = switch (line.kind) {
      LogLineKind.command => amber,
      LogLineKind.stderr => crimson,
      LogLineKind.agentNote => cyan,
      LogLineKind.system => dim,
      LogLineKind.stdout => phosphor,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            line.timestamp.substring(3),
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              color: dim,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              line.kind == LogLineKind.command ? '\$ ${line.text}' : line.text,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.5,
                height: 1.4,
                fontWeight: line.kind == LogLineKind.command
                    ? FontWeight.w700
                    : FontWeight.w400,
                color: color,
              ),
            ),
          ),
          if (line.exitCode != null) ...[
            const SizedBox(width: 6),
            Text(
              '[${line.exitCode}]',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: line.exitCode == 0 ? cyan : crimson,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
