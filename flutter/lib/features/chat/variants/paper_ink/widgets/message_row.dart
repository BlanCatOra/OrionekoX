import 'package:material_ui/material_ui.dart';

import '../chat_page.dart';
import 'thinking_block.dart';
import 'tool_card.dart';

class PaperMessageRow extends StatelessWidget {
  const PaperMessageRow({
    super.key,
    required this.message,
    required this.isStreaming,
    required this.onApprove,
    required this.onReject,
  });

  final PaperChatMessage message;
  final bool isStreaming;
  final ValueChanged<String> onApprove;
  final ValueChanged<String> onReject;

  static const Color _inkPrimary = Color(0xFF1C1B18);
  static const Color _inkMuted = Color(0xFF68635B);
  static const Color _userNoteBg = Color(0xFFEAE4D8);
  static const Color _paperRule = Color(0xFFDCD5C9);
  static const Color _codeBg = Color(0xFFEDE8DE);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: switch (message.kind) {
        PaperMessageKind.systemEvent => _buildSystemEvent(),
        PaperMessageKind.user => _buildUserMessage(context),
        PaperMessageKind.agentMarkdown => _buildAgentMessage(),
        PaperMessageKind.thinking => PaperThinkingBlock(
            content: message.text,
            isStreaming: isStreaming,
          ),
        PaperMessageKind.toolCall => PaperToolCard.call(
            toolName: message.toolName ?? 'tool',
            summary: message.toolSummary ?? '',
            status: message.toolStatus ?? PaperToolStatus.running,
          ),
        PaperMessageKind.toolResult => PaperToolCard.result(
            toolName: message.toolName ?? 'tool',
            summary: message.toolSummary ?? '',
            fullOutput: message.fullOutput ?? '',
          ),
        PaperMessageKind.approval => PaperToolCard.approval(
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
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          message.text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 12,
            color: _inkMuted,
            letterSpacing: 0.2,
          ),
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
          decoration: const BoxDecoration(
            color: _userNoteBg,
            border: Border(
              right: BorderSide(color: _inkPrimary, width: 2),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                message.text,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.55,
                  color: _inkPrimary,
                ),
              ),
              if (message.timestamp != null) ...[
                const SizedBox(height: 4),
                Text(
                  message.timestamp!,
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: _inkMuted,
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
    return Container(
      padding: const EdgeInsets.only(left: 12),
      decoration: const BoxDecoration(
        border: Border(
          left: BorderSide(color: _paperRule, width: 1.5),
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
                  fontSize: 15.5,
                  height: 1.65,
                  color: _inkPrimary,
                ),
              ),
            if (i < paragraphs.length - 1) const SizedBox(height: 10),
          ],
          if (message.codeSnippet != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: _codeBg,
                border: Border.all(color: _paperRule),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: _paperRule)),
                    ),
                    child: Text(
                      (message.codeLanguage ?? 'code').toUpperCase(),
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: _inkMuted,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(
                      message.codeSnippet!,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        fontFamily: 'monospace',
                        color: _inkPrimary,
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
              '▍',
              style: TextStyle(fontSize: 13, color: Color(0xFFB43E2F)),
            ),
          ],
        ],
      ),
    );
  }
}
