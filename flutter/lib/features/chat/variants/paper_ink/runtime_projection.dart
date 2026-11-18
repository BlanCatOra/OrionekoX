import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'chat_page.dart';

/// 把真实数据层的 [OxChatMessage] 投影为 paper_ink 变体使用的 [PaperChatMessage]。
///
/// 页面不再持有写死的演示文本，
/// 而是从 [OxChatRuntimeController] 读取真实消息（含工具链、思考文本、
/// 审批状态、harness 事件）并投影为本变体的展示模型。
///
/// 投影规则：
/// - `isUser` → [PaperMessageKind.user]
/// - 有 `thinkingText` 且正文为空 → [PaperMessageKind.thinking]
/// - 工具链里 `success == false` 的项 → [PaperMessageKind.toolResult]（失败态）
/// - 工具链里其余项 → [PaperMessageKind.toolCall]
/// - `approvalStatus` 非空 → [PaperMessageKind.approval]
/// - 其余 → [PaperMessageKind.agentMarkdown]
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

    // 工具段：按工具链顺序展开
    for (var i = 0; i < m.toolChain.length; i++) {
      final t = m.toolChain[i];
      final failed = !t.success || t.isError;
      out.add(PaperChatMessage(
        id: '${m.id}__tool_$i',
        kind: failed ? PaperMessageKind.toolResult : PaperMessageKind.toolCall,
        text: t.outputSummary.isEmpty ? t.argsSummary : t.outputSummary,
        timestamp: ts,
        toolName: t.toolName,
        toolSummary: t.argsSummary,
        toolStatus: failed ? PaperToolStatus.failed : PaperToolStatus.success,
        fullOutput: t.outputSummary,
      ));
    }

    // 审批段
    final approval = m.approvalStatus;
    if (approval != null) {
      out.add(PaperChatMessage(
        id: '${m.id}__approval',
        kind: PaperMessageKind.approval,
        text: m.text,
        timestamp: ts,
        approvalTitle: '需要确认',
        approvalCommand: m.text,
        approvalImpact: '由真实会话状态驱动',
        approvalState: switch (approval) {
          OxApprovalStatus.pending => PaperApprovalState.pending,
          OxApprovalStatus.approved => PaperApprovalState.approved,
          OxApprovalStatus.rejected => PaperApprovalState.rejected,
          OxApprovalStatus.timeout => PaperApprovalState.rejected,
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
