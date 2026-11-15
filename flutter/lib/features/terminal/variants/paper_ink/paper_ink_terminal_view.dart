import 'package:material_ui/material_ui.dart';
import '../../terminal_models.dart';

/// 纸张与墨：像一份持续走纸的工程电传卷轴，暖宣纸底色 + 浓墨等宽字 + 朱砂红批注。
/// 对比度校验：浓墨 #1C1917 对宣纸 #F6F1E7 对比度 ≈ 15.2:1 (远超 4.5:1)。
class PaperInkTerminalView extends StatefulWidget {
  const PaperInkTerminalView({super.key});

  @override
  State<PaperInkTerminalView> createState() => _PaperInkTerminalViewState();
}

class _PaperInkTerminalViewState extends State<PaperInkTerminalView> {
  final TerminalController _controller = TerminalController();
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  static const Color _paperBg = Color(0xFFF6F1E7);
  static const Color _paperCard = Color(0xFFEDE5D5);
  static const Color _inkPrimary = Color(0xFF1C1917);
  static const Color _inkMuted = Color(0xFF57534E);
  static const Color _cinnabar = Color(0xFF9F2D20);
  static const Color _jade = Color(0xFF1E5631);
  static const Color _hairline = Color(0xFFD6CCB8);

  @override
  void dispose() {
    _controller.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleSubmit() {
    final text = _inputController.text;
    if (text.trim().isEmpty) return;
    _controller.submitCommand(text);
    _inputController.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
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

        return Scaffold(
          backgroundColor: _paperBg,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. 顶部：卷首标识与容器状态栏（留出右侧切换器空间）
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 108, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isRunning ? _jade : _cinnabar,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '执行卷宗 · ${container.imageTag}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _inkPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            isRunning ? '容器运行中' : '容器已挂起',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isRunning ? _jade : _cinnabar,
                            ),
                          ),
                          Text(
                            '磁盘 ${container.diskUsedGb}/${container.diskTotalGb}G',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: _inkMuted,
                            ),
                          ),
                          InkWell(
                            onTap: _controller.toggleContainerPower,
                            child: Text(
                              isRunning ? '[停用]' : '[启动]',
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: _inkPrimary,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // 2. 多会话索引标签栏（横滑不溢出）
                Container(
                  height: 38,
                  decoration: const BoxDecoration(
                    border: Border.symmetric(
                      horizontal: BorderSide(color: _hairline),
                    ),
                    color: _paperCard,
                  ),
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    scrollDirection: Axis.horizontal,
                    itemCount: _controller.sessions.length + 1,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, idx) {
                      if (idx == _controller.sessions.length) {
                        return IconButton(
                          onPressed: _controller.createSession,
                          icon: const Icon(Icons.add, size: 18),
                          color: _inkPrimary,
                          tooltip: '新建终端会话',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 32),
                        );
                      }
                      final item = _controller.sessions[idx];
                      final selected = idx == _controller.activeIndex;
                      return GestureDetector(
                        onTap: () => _controller.selectSession(idx),
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: selected ? _paperBg : Colors.transparent,
                            border: Border.all(
                              color: selected ? _inkPrimary : _hairline,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${idx + 1}. ${item.title}',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _inkPrimary,
                                ),
                              ),
                              if (item.isBusy) ...[
                                const SizedBox(width: 5),
                                const Text(
                                  '●',
                                  style: TextStyle(
                                    fontSize: 8,
                                    color: _cinnabar,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // 3. 模式提示条（观察 Agent vs 自己接管）
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  color: _paperBg,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _controller.mode == TerminalMode.observe
                              ? '正在观察 ${session.agentName} · ${session.cwd}'
                              : '手动接管中 · ${session.cwd}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: _inkMuted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SegmentedButton<TerminalMode>(
                        showSelectedIcon: false,
                        style: SegmentedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          backgroundColor: _paperCard,
                          selectedBackgroundColor: _inkPrimary,
                          foregroundColor: _inkPrimary,
                          selectedForegroundColor: _paperBg,
                          textStyle: const TextStyle(fontSize: 11),
                        ),
                        segments: const [
                          ButtonSegment(
                            value: TerminalMode.observe,
                            label: Text('观察'),
                          ),
                          ButtonSegment(
                            value: TerminalMode.interact,
                            label: Text('接管'),
                          ),
                        ],
                        selected: {_controller.mode},
                        onSelectionChanged: (set) =>
                            _controller.setMode(set.first),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: _hairline),

                // 4. 输出流（纸张卷轴区）
                Expanded(
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    itemCount: session.logs.length,
                    itemBuilder: (context, index) {
                      final line = session.logs[index];
                      return _PaperLogEntry(line: line);
                    },
                  ),
                ),

                // 5. 底部快捷键 + 墨迹输入区
                Container(
                  decoration: const BoxDecoration(
                    color: _paperCard,
                    border: Border(top: BorderSide(color: _hairline)),
                  ),
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final key in const [
                              'Ctrl+C',
                              'Tab',
                              'Esc',
                              '↑',
                              '↓',
                              'clear',
                            ])
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: OutlinedButton(
                                  onPressed: () {
                                    if (key == 'clear') {
                                      _controller.submitCommand('clear');
                                    } else {
                                      _controller.sendShortcut(key);
                                    }
                                  },
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(44, 28),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    side: const BorderSide(color: _hairline),
                                    backgroundColor: _paperBg,
                                    foregroundColor: key == 'Ctrl+C'
                                        ? _cinnabar
                                        : _inkPrimary,
                                  ),
                                  child: Text(
                                    key,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Text(
                            '❯',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: _inkPrimary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _inputController,
                              onTap: () =>
                                  _controller.setMode(TerminalMode.interact),
                              onSubmitted: (_) => _handleSubmit(),
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 13,
                                color: _inkPrimary,
                              ),
                              decoration: const InputDecoration(
                                isDense: true,
                                hintText: '输入指令接管终端...',
                                hintStyle: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 13,
                                  color: _inkMuted,
                                ),
                                border: InputBorder.none,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: _handleSubmit,
                            icon: const Icon(Icons.keyboard_return, size: 18),
                            color: _inkPrimary,
                            tooltip: '执行',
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

class _PaperLogEntry extends StatelessWidget {
  const _PaperLogEntry({required this.line});

  final TerminalLogLine line;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF1C1917);
    const muted = Color(0xFF57534E);
    const cinnabar = Color(0xFF9F2D20);
    const jade = Color(0xFF1E5631);

    final Color textColor = switch (line.kind) {
      LogLineKind.stderr => cinnabar,
      LogLineKind.agentNote => jade,
      LogLineKind.system => muted,
      _ => ink,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                line.timestamp,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10,
                  color: muted,
                ),
              ),
              if (line.kind == LogLineKind.command) ...[
                const SizedBox(width: 6),
                const Text(
                  'CMD',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ],
              if (line.exitCode != null) ...[
                const Spacer(),
                Text(
                  'EXIT ${line.exitCode}',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: line.exitCode == 0 ? jade : cinnabar,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Container(
            width: double.infinity,
            padding: line.kind == LogLineKind.command
                ? const EdgeInsets.only(left: 8)
                : EdgeInsets.zero,
            decoration: line.kind == LogLineKind.command
                ? const BoxDecoration(
                    border: Border(left: BorderSide(color: ink, width: 2)),
                  )
                : null,
            child: SelectableText(
              line.kind == LogLineKind.command ? '\$ ${line.text}' : line.text,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.45,
                fontWeight: line.kind == LogLineKind.command
                    ? FontWeight.w700
                    : FontWeight.w400,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
