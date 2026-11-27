import 'package:orionekox/features/chat/chat_runtime_state.dart';

import '../../widgets/ox_tool_call_card.dart';
import 'chat_page.dart';

/// 把真实数据层的 [OxChatMessage] 投影为 paper_ink 变体使用的 [PaperChatMessage]。
///
/// 一条真实消息可能同时带思考、工具与正文。展示层按「思考 → 工具 → 正文」
/// 展开为多条，保证流式更新时每一段都能独立刷新。
List<PaperChatMessage> projectRuntimeMessages(List<OxChatMessage> source) {
  final out = <PaperChatMessage>[];
  for (final m in source) {
    final ts = m.timestampLabel;

    // 思考段
    if (m.thinkingText.trim().isNotEmpty) {
      out.add(PaperChatMessage(
        id: '${m.id}__thinking',
        kind: PaperMessageKind.thinking,
        text: m.thinkingText,
        timestamp: ts,
      ));
    }

    final approval = m.approvalStatus;
    final pendingIndex = approval == OxApprovalStatus.pending
        ? m.toolChain.indexWhere((t) => t.resolvedOutcome == OxToolCallOutcome.pending)
        : -1;
    // 工具段：按工具链顺序展开
    for (var i = 0; i < m.toolChain.length; i++) {
      final t = m.toolChain[i];
      final outcome = t.resolvedOutcome;
      final status = switch (outcome) {
        OxToolCallOutcome.pending when i == pendingIndex => PaperToolStatus.pendingApproval,
        OxToolCallOutcome.pending when pendingIndex >= 0 && i > pendingIndex => PaperToolStatus.queued,
        OxToolCallOutcome.pending => PaperToolStatus.running,
        OxToolCallOutcome.success => PaperToolStatus.success,
        OxToolCallOutcome.failed => PaperToolStatus.failed,
        OxToolCallOutcome.unconfirmed => PaperToolStatus.unconfirmed,
        OxToolCallOutcome.late => PaperToolStatus.late,
        OxToolCallOutcome.cancelled => PaperToolStatus.cancelled,
        OxToolCallOutcome.rejected => PaperToolStatus.rejected,
        OxToolCallOutcome.denied => PaperToolStatus.denied,
        OxToolCallOutcome.timeout => PaperToolStatus.timeout,
      };
      final presentation = OxToolPresentation.forTrace(t);
      out.add(PaperChatMessage(
        id: '${m.id}__tool_$i',
        kind: outcome == OxToolCallOutcome.failed ? PaperMessageKind.toolResult : PaperMessageKind.toolCall,
        text: t.outputSummary.isEmpty ? t.argsSummary : t.outputSummary,
        timestamp: ts,
        toolName: presentation.category == 'MCP' ? presentation.title : t.toolName,
        toolSummary: t.argsSummary,
        toolStatus: status,
        fullOutput: t.outputSummary,
      ));
    }

    // 审批段
    if (approval != null) {
      final trace = pendingIndex >= 0 ? m.toolChain[pendingIndex] : null;
      out.add(PaperChatMessage(
        id: '${m.id}__approval',
        kind: PaperMessageKind.approval,
        text: m.text,
        timestamp: ts,
        approvalTitle: trace == null ? '工具审批' : OxToolPresentation.forTrace(trace).title,
        approvalCommand: trace?.argsSummary ?? m.text,
        approvalState: switch (approval) {
          OxApprovalStatus.pending => PaperApprovalState.pending,
          OxApprovalStatus.approved => PaperApprovalState.approved,
          OxApprovalStatus.rejected => PaperApprovalState.rejected,
          OxApprovalStatus.timeout => PaperApprovalState.timeout,
        },
      ));
    }

    // 正文段
    final body = m.text.trim();
    if (body.isNotEmpty) {
      out.add(PaperChatMessage(
        id: m.id,
        kind: m.isUser ? PaperMessageKind.user : PaperMessageKind.agentMarkdown,
        text: m.text,
        timestamp: ts,
        codeLanguage: m.rawMarkdown.contains('```') ? 'markdown' : null,
      ));
    } else if (m.thinkingText.trim().isEmpty &&
        m.toolChain.isEmpty &&
        approval == null &&
        m.deliveryState == 'streaming') {
      // 流式刚开始、尚无内容：保留一个空正文占位，避免列表闪空
      out.add(PaperChatMessage(
        id: m.id,
        kind: PaperMessageKind.agentMarkdown,
        text: '',
        timestamp: ts,
      ));
    }
  }
  return out;
}
