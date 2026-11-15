import 'package:material_ui/material_ui.dart';

import '../chat_page.dart';
import 'thinking_block.dart';
import 'tool_card.dart';

class TermMessageRow extends StatelessWidget {
  const TermMessageRow({
    super.key,
    required this.message,
    required this.isStreaming,
    required this.onApprove,
    required this.onReject,
  });

  final TermChatMessage message;
  final bool isStreaming;
  final ValueChanged<String> onApprove;
  final ValueChanged<String> onReject;

  static const Color _panel = Color(0xFF161B20);
  static const Color _userSlot = Color(0xFF1C2229);
  static const Color _border = Color(0xFF28303A);
  static const Color _textPrimary = Color(0xFFE6EDF3);
  static const Color _textMuted = Color(0xFF7D8590);
  static const Color _signalBlue = Color(0xFF58A6FF);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: switch (message.kind) {
        TermMessageKind.systemEvent => _buildSystemEvent(),
        TermMessageKind.user => _buildUserMessage(context),
        TermMessageKind.agentMarkdown => _buildAgentMessage(),
        TermMessageKind.thinking => TermThinkingBlock(
            content: message.text,
            isStreaming: isStreaming,
          ),
        TermMessageKind.toolCall => TermToolCard.call(
            toolName: message.toolName ?? 'tool',
            summary: message.toolSummary ?? '',
            status: message.toolStatus ?? TermToolStatus.running,
          ),
        TermMessageKind.toolResult => TermToolCard.result(
            toolName: message.toolName ?? 'tool',
            summary: message.toolSummary ?? '',
            fullOutput: message.fullOutput ?? '',
          ),
        TermMessageKind.approval => TermToolCard.approval(
            title: message.approvalTitle ?? 'RISK CONFIRMATION',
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
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          border: Border.all(color: _border),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Text(
          message.text,
          style: const TextStyle(
            fontSize: 10.5,
            fontFamily: 'monospace',
            color: _textMuted,
            letterSpacing: 0.4,
          ),
        ),
      ),
    );
  }

  Widget _buildUserMessage(BuildContext context) {
    final maxWidth = MediaQuery.sizeOf(context).width * 0.80;
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: _userSlot,
            border: Border.all(color: _border),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'INPUT>',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w600,
                      color: _signalBlue,
                    ),
                  ),
                  if (message.timestamp != null) ...[
                    const SizedBox(width: 8),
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
              const SizedBox(height: 4),
              Text(
                message.text,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: _textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAgentMessage() {
    final paragraphs = message.text.split('\n\n');
    return Container(
      padding: const EdgeInsets.only(left: 10),
      decoration: const BoxDecoration(
        border: Border(
          left: BorderSide(color: _signalBlue, width: 2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int i = 0; i < paragraphs.length; i++) ...[
            if (paragraphs[i].isNotEmpty)
              Text(
                paragraphs[i],
                style: const TextStyle(
                  fontSize: 14.5,
                  height: 1.55,
                  color: _textPrimary,
                ),
              ),
            if (i < paragraphs.length - 1) const SizedBox(height: 8),
          ],
          if (message.codeSnippet != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: _panel,
                border: Border.all(color: _border),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: _border)),
                    ),
                    child: Text(
                      (message.codeLanguage ?? 'sh').toUpperCase(),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                        color: _textMuted,
                      ),
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(10),
                    child: SelectableText(
                      message.codeSnippet!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        fontFamily: 'monospace',
                        color: _textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (isStreaming) ...[
            const SizedBox(height: 4),
            const Text(
              '_',
              style: TextStyle(
                fontSize: 14,
                fontFamily: 'monospace',
                color: _signalBlue,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
