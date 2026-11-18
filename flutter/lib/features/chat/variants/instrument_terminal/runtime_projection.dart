import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'chat_page.dart';

/// 把真实数据层的 [OxChatMessage] 投影为 instrument_terminal 变体使用的
/// [TermChatMessage]。
///
/// 与另两个变体的投影规则一致：一条真实消息可能同时带思考、工具与正文，
/// 按「思考 → 工具 → 审批 → 正文」展开为多条，保证流式更新时每段独立刷新。
List<TermChatMessage> projectTermRuntimeMessages(List<OxChatMessage> source) {
  final out = <TermChatMessage>[];
  for (final m in source) {
    final ts = m.timestampLabel;

    if (m.thinkingText.trim().isNotEmpty) {
      out.add(TermChatMessage(
        id: '${m.id}__thinking',
        kind: TermMessageKind.thinking,
        text: m.thinkingText,
        timestamp: ts,
      ));
    }

    for (var i = 0; i < m.toolChain.length; i++) {
      final t = m.toolChain[i];
      final failed = !t.success || t.isError;
      out.add(TermChatMessage(
        id: '${m.id}__tool_$i',
        kind: failed ? TermMessageKind.toolResult : TermMessageKind.toolCall,
        text: t.outputSummary.isEmpty ? t.argsSummary : t.outputSummary,
        timestamp: ts,
        toolName: t.toolName,
        toolSummary: t.argsSummary,
        toolStatus: failed ? TermToolStatus.failed : TermToolStatus.success,
        fullOutput: t.outputSummary,
      ));
    }

    final approval = m.approvalStatus;
    if (approval != null) {
      out.add(TermChatMessage(
        id: '${m.id}__approval',
        kind: TermMessageKind.approval,
        text: m.text,
        timestamp: ts,
        approvalTitle: '需要确认',
        approvalCommand: m.text,
        approvalImpact: '由真实会话状态驱动',
        approvalState: switch (approval) {
          OxApprovalStatus.pending => TermApprovalState.pending,
          OxApprovalStatus.approved => TermApprovalState.approved,
          OxApprovalStatus.rejected => TermApprovalState.rejected,
          OxApprovalStatus.timeout => TermApprovalState.rejected,
        },
      ));
    }

    final body = m.text.trim();
    if (body.isNotEmpty) {
      out.add(TermChatMessage(
        id: m.id,
        kind: m.isUser ? TermMessageKind.user : TermMessageKind.agentMarkdown,
        text: m.text,
        timestamp: ts,
        codeLanguage: m.rawMarkdown.contains('```') ? 'markdown' : null,
      ));
    } else if (m.thinkingText.trim().isEmpty &&
        m.toolChain.isEmpty &&
        approval == null &&
        m.deliveryState == 'streaming') {
      out.add(TermChatMessage(
        id: m.id,
        kind: TermMessageKind.agentMarkdown,
        text: '',
        timestamp: ts,
      ));
    }
  }
  return out;
}
