import 'package:material_ui/material_ui.dart';

import '../chat_page.dart';
import 'thinking_block.dart';
import 'tool_card.dart';

class GlassMessageRow extends StatelessWidget {
  const GlassMessageRow({
    super.key,
    required this.message,
    required this.isStreaming,
    required this.onApprove,
    required this.onReject,
  });

  final GlassChatMessage message;
  final bool isStreaming;
  final ValueChanged<String> onApprove;
  final ValueChanged<String> onReject;

  static const Color _textPrimary = Color(0xFFF2F5F9);
  static const Color _textMuted = Color(0xFF94A3B8);
  static const Color _iceCyan = Color(0xFF7DD3FC);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: switch (message.kind) {
        GlassMessageKind.systemEvent => _buildSystemEvent(),
        GlassMessageKind.user => _buildUserMessage(context),
        GlassMessageKind.agentMarkdown => _buildAgentMessage(),
        GlassMessageKind.thinking => GlassThinkingBlock(
            content: message.text,
            isStreaming: isStreaming,
          ),
        GlassMessageKind.toolCall => GlassToolCard.call(
            toolName: message.toolName ?? 'tool',
            summary: message.toolSummary ?? '',
            status: message.toolStatus ?? GlassToolStatus.running,
          ),
        GlassMessageKind.toolResult => GlassToolCard.result(
            toolName: message.toolName ?? 'tool',
            summary: message.toolSummary ?? '',
            fullOutput: message.fullOutput ?? '',
          ),
        GlassMessageKind.approval => GlassToolCard.approval(
            title: message.approvalTitle ?? '危险操作确认',
            command: message.approvalCommand ?? '',
            impact: message.approvalImpact ?? '',
            approvalState: message.approvalState,
            onApprove: () => onApprove(message.id),
            onReject: () => onReject(message.id),
          ),
      },
    );
  }

  Widget _buildSystemEvent() {
    return Center(
      child: Text(
        message.text,
        style: const TextStyle(
          fontSize: 11.5,
          color: _textMuted,
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  Widget _buildUserMessage(BuildContext context) {
    final maxWidth = MediaQuery.sizeOf(context).width * 0.78;
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B).withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.10),
              width: 0.8,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                message.text,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: _textPrimary,
                ),
              ),
              if (message.timestamp != null) ...[
                const SizedBox(height: 4),
                Text(
                  message.timestamp!,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontFamily: 'monospace',
                    color: _textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAgentMessage() {
    final paragraphs = message.text.split('\n\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < paragraphs.length; i++) ...[
          if (paragraphs[i].isNotEmpty)
            Text(
              paragraphs[i],
              style: const TextStyle(
                fontSize: 15.5,
                height: 1.6,
                color: _textPrimary,
              ),
            ),
          if (i < paragraphs.length - 1) const SizedBox(height: 10),
        ],
        if (message.codeSnippet != null) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFF111827),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.09),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: Text(
                    (message.codeLanguage ?? 'code').toUpperCase(),
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                      color: _textMuted,
                    ),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  child: SelectableText(
                    message.codeSnippet!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      fontFamily: 'monospace',
                      color: Color(0xFFE2E8F0),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (isStreaming) ...[
          const SizedBox(height: 6),
          const Text(
            '●',
            style: TextStyle(fontSize: 10, color: _iceCyan),
          ),
        ],
      ],
    );
  }
}
