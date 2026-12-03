import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart';
import '../../terminal_models.dart';

/// 液态玻璃：深海极光基底上悬浮三层通透磨砂面板（遥测胶囊、主终端视口、悬浮操控坞）。
/// 对比度校验：纯白高光字 #F8FAFC 对深色半透磨砂底 (合成亮度 < 0.12) 对比度 > 12:1。
class LiquidGlassTerminalView extends StatefulWidget {
  const LiquidGlassTerminalView({super.key});

  @override
  State<LiquidGlassTerminalView> createState() =>
      _LiquidGlassTerminalViewState();
}

class _LiquidGlassTerminalViewState extends State<LiquidGlassTerminalView> {
  final TerminalController _controller = TerminalController();
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  static const Color _textPrimary = Color(0xFFF8FAFC);
  static const Color _textSecondary = Color(0xFFCBD5E1);
  static const Color _mintGlow = Color(0xFF5EEAD4);
  static const Color _roseGlow = Color(0xFFFDA4AF);
  static const Color _skyGlow = Color(0xFF7DD3FC);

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
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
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
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF07131F),
                  Color(0xFF0F2338),
                  Color(0xFF091524),
                ],
              ),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. 顶部玻璃状态舱（容器信息 + 多会话胶囊）
                    OxGlassSurface(
                      borderRadius: BorderRadius.circular(18),
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(right: 84),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: 9,
                                  color: isRunning ? _mintGlow : _roseGlow,
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    container.imageTag,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: _textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Text(
                                '${container.diskUsedGb}/${container.diskTotalGb} GB',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  color: _textSecondary,
                                ),
                              ),
                              const SizedBox(width: 10),
                              GestureDetector(
                                onTap: _controller.toggleContainerPower,
                                child: Text(
                                  isRunning ? '运行中 · 暂停' : '已停止 · 唤醒',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: isRunning ? _mintGlow : _roseGlow,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              GestureDetector(
                                onTap: () => _controller.setMode(
                                  _controller.mode == TerminalMode.observe
                                      ? TerminalMode.interact
                                      : TerminalMode.observe,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    _controller.mode == TerminalMode.observe
                                        ? '观察中'
                                        : '手动接管',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: _skyGlow,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 30,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: _controller.sessions.length + 1,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 6),
                              itemBuilder: (context, idx) {
                                if (idx == _controller.sessions.length) {
                                  return GestureDetector(
                                    onTap: _controller.createSession,
                                    child: Container(
                                      width: 30,
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.08),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.add,
                                        size: 16,
                                        color: _textPrimary,
                                      ),
                                    ),
                                  );
                                }
                                final item = _controller.sessions[idx];
                                final selected = idx == _controller.activeIndex;
                                return GestureDetector(
                                  onTap: () => _controller.selectSession(idx),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? Colors.white.withValues(alpha: 0.22)
                                          : Colors.white
                                              .withValues(alpha: 0.06),
                                      borderRadius: BorderRadius.circular(15),
                                      border: Border.all(
                                        color: selected
                                            ? _skyGlow.withValues(alpha: 0.7)
                                            : Colors.white
                                                .withValues(alpha: 0.12),
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      item.title,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 11.5,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: _textPrimary,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 10),

                    // 2. 中部主玻璃终端视口
                    Expanded(
                      child: OxGlassSurface(
                        innerHighlightColor: Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${session.agentName} · ${session.cwd}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 11,
                                      color: _skyGlow,
                                    ),
                                  ),
                                ),
                                if (session.isBusy)
                                  const Text(
                                    '运行中…',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: _mintGlow,
                                    ),
                                  ),
                              ],
                            ),
                            Divider(
                              height: 14,
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                            Expanded(
                              child: ListView.builder(
                                controller: _scrollController,
                                itemCount: session.logs.length,
                                itemBuilder: (context, index) {
                                  final line = session.logs[index];
                                  return _GlassLogLine(line: line);
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),

                    // 3. 底部悬浮玻璃操控坞（快捷键 + 输入框）
                    OxGlassSurface(
                      borderRadius: BorderRadius.circular(18),
                      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: 28,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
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
                                    child: GestureDetector(
                                      onTap: () {
                                        if (key == 'clear') {
                                          _controller.submitCommand('clear');
                                        } else {
                                          _controller.sendShortcut(key);
                                        }
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white
                                              .withValues(alpha: 0.10),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          key,
                                          style: TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: key == 'Ctrl+C'
                                                ? _roseGlow
                                                : _textPrimary,
                                          ),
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
                                '›',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: _mintGlow,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _inputController,
                                  onTap: () => _controller
                                      .setMode(TerminalMode.interact),
                                  onSubmitted: (_) => _submit(),
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 13,
                                    color: _textPrimary,
                                  ),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    hintText: '输入 Shell 指令...',
                                    hintStyle: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12.5,
                                      color: _textSecondary,
                                    ),
                                    border: InputBorder.none,
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed: _submit,
                                icon: const Icon(
                                  Icons.arrow_upward_rounded,
                                  size: 18,
                                ),
                                color: _mintGlow,
                                tooltip: '执行',
                                constraints: const BoxConstraints(
                                  minWidth: 34,
                                  minHeight: 34,
                                ),
                                padding: EdgeInsets.zero,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GlassLogLine extends StatelessWidget {
  const _GlassLogLine({required this.line});

  final TerminalLogLine line;

  @override
  Widget build(BuildContext context) {
    const primary = Color(0xFFF8FAFC);
    const secondary = Color(0xFFCBD5E1);
    const mint = Color(0xFF5EEAD4);
    const rose = Color(0xFFFDA4AF);
    const sky = Color(0xFF7DD3FC);

    final color = switch (line.kind) {
      LogLineKind.command => mint,
      LogLineKind.stderr => rose,
      LogLineKind.agentNote => sky,
      LogLineKind.system => secondary,
      LogLineKind.stdout => primary,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SelectableText.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '${line.timestamp}  ',
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 10.5,
                color: secondary,
              ),
            ),
            TextSpan(
              text: line.kind == LogLineKind.command
                  ? '\$ ${line.text}'
                  : line.text,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.5,
                height: 1.45,
                fontWeight: line.kind == LogLineKind.command
                    ? FontWeight.w700
                    : FontWeight.w400,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
