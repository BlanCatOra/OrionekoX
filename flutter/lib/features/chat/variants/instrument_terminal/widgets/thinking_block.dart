import 'package:material_ui/material_ui.dart';

class TermThinkingBlock extends StatefulWidget {
  const TermThinkingBlock({
    super.key,
    required this.content,
    this.isStreaming = false,
  });

  final String content;
  final bool isStreaming;

  @override
  State<TermThinkingBlock> createState() => _TermThinkingBlockState();
}

class _TermThinkingBlockState extends State<TermThinkingBlock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF13171C),
        border: Border.all(color: const Color(0xFF28303A)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                children: [
                  Icon(
                    _expanded ? Icons.expand_more : Icons.chevron_right,
                    size: 16,
                    color: const Color(0xFF7D8590),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    widget.isStreaming ? 'TRACE // STREAMING' : 'TRACE // REASONING',
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: Color(0xFF7D8590),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 160),
            crossFadeState: _expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox.shrink(),
            secondChild: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 9),
              child: Text(
                widget.content,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  fontFamily: 'monospace',
                  color: Color(0xFF9BA3AE),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
