import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/core/widgets/ox_approval_panel.dart';
import 'package:orionekox/core/widgets/ox_badge.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 将原始工具名映射为直观的中文语义名称与专属图标。
@immutable
class OxToolPresentation {
  const OxToolPresentation({
    required this.title,
    required this.icon,
    required this.category,
  });

  final String title;
  final IconData icon;
  final String category;

  static final _operitName = RegExp(r'^operit_(.+)_[0-9a-f]{16}$');

  static final _mcpName = RegExp(r'^mcp_([A-Za-z0-9_-]+)_[0-9a-f]{24}$');

  static OxToolPresentation forTrace(OxToolCallTrace trace) =>
      resolve(trace.toolName, mcpLabel: trace.mcpLabel);

  static const _commandTools = {
    'shell_exec', 'run_command', 'terminal_exec', 'shell', 'shell_command',
    'terminal', 'bash', 'exec_command', 'functions.exec_command',
  };

  static bool canInspectTerminal(OxChatMessage message, OxToolCallTrace trace) {
    if (trace.mcpLabel.isNotEmpty ||
        !_commandTools.contains(trace.toolName.trim().toLowerCase()) ||
        switch (trace.resolvedOutcome) {
          OxToolCallOutcome.denied || OxToolCallOutcome.rejected ||
          OxToolCallOutcome.cancelled || OxToolCallOutcome.timeout => true,
          _ => false,
        }) {
      return false;
    }

    if (message.backend == 'codex') {
      final event = message.harnessEvents.where(
        (e) => e['type'] == 'tool_call' && e['id'] == trace.callId,
      ).firstOrNull;
      final kind = event?['item_type'];
      if (kind != null) return kind == 'commandExecution';
      // 旧桥把原生命令记为 terminal 加命令行，MCP 参数保留 JSON 对象。
      final arguments = trace.argsSummary.trimLeft();
      return trace.toolName == 'terminal' &&
          arguments.isNotEmpty &&
          !arguments.startsWith('{');
    }
    return true;
  }

  static final _adbCommand = RegExp(
    r'^(?:/[a-zA-Z0-9_./+-]+/)?adb[ \t]+(pair|connect)[ \t]+([a-zA-Z0-9_.:%\[\]-]+)(?:[ \t]+(\d{6}))?$',
  );
  static final _adbPairError = RegExp(
    r'failed to (?:pair|authenticate)\b|pairing failed|authentication failed|protocol fault \(couldn.t read status message',
    caseSensitive: false,
  );

  /// adb connect 使用调试端口，重新配对时需另行填写系统显示的配对端口。
  static String? wirelessPairingTarget(OxToolCallTrace trace) {
    if (trace.toolName != 'shell_exec' ||
        trace.mcpLabel.isNotEmpty ||
        trace.resolvedOutcome != OxToolCallOutcome.failed) {
      return null;
    }
    try {
      final args = jsonDecode(trace.argsSummary);
      final result = jsonDecode(trace.outputSummary);
      if (args is! Map ||
          args['command'] is! String ||
          result is! Map ||
          result['exitCode'] is! int ||
          result['exitCode'] == 0) {
        return null;
      }
      final command = _adbCommand.firstMatch((args['command'] as String).trim());
      if (command == null ||
          (command[1] == 'connect' && command[3] != null)) {
        return null;
      }
      final target = parseWirelessPairingTarget(command[2]!);
      final output = '${result['stderr'] ?? ''}\n${result['stdout'] ?? ''}';
      if (target == null || !_adbPairError.hasMatch(output)) return null;
      return command[1] == 'pair' ? target.authority : '';
    } on FormatException {
      return null;
    }
  }

  bool showIdentifier(String name) =>
      category != 'MCP' && !_operitName.hasMatch(name) && title != name;

  String detailTitle(String name) => showIdentifier(name) ? '$title（$name）' : title;

  static OxToolPresentation resolve(String rawToolName, {String mcpLabel = ''}) {
    final name = rawToolName.trim().toLowerCase();
    final mcp = _mcpName.firstMatch(rawToolName.trim());
    if (mcpLabel.isNotEmpty || mcp != null) {
      return OxToolPresentation(
        title: mcpLabel.isNotEmpty ? mcpLabel : mcp!.group(1)!,
        icon: Icons.extension_outlined,
        category: 'MCP',
      );
    }
    final operit = _operitName.firstMatch(rawToolName.trim());
    if (operit != null) {
      return OxToolPresentation(
        title: _humanize(operit.group(1)!),
        icon: Icons.extension_outlined,
        category: 'Operit',
      );
    }
    switch (name) {
      case 'memory_search':
      case 'search_memory':
        return const OxToolPresentation(
          title: '检索记忆',
          icon: Icons.manage_search_rounded,
          category: '记忆',
        );
      case 'memory_add':
      case 'memory_write':
      case 'memory_save':
        return const OxToolPresentation(
          title: '写入记忆',
          icon: Icons.bookmark_add_outlined,
          category: '记忆',
        );
      case 'memory_delete':
      case 'memory_remove':
        return const OxToolPresentation(
          title: '清理记忆',
          icon: Icons.bookmark_remove_outlined,
          category: '记忆',
        );
      case 'desk_note_add':
        return const OxToolPresentation(
          title: '添加桌面便笺',
          icon: Icons.sticky_note_2_outlined,
          category: '桌面',
        );
      case 'desk_todo_add':
        return const OxToolPresentation(
          title: '添加桌面待办',
          icon: Icons.check_box_outlined,
          category: '桌面',
        );
      case 'desk_pet_set_svg':
        return const OxToolPresentation(
          title: '绘制桌宠形象',
          icon: Icons.pets_outlined,
          category: '桌面',
        );
      case 'desk_list':
        return const OxToolPresentation(
          title: '查看桌面卡片',
          icon: Icons.dashboard_outlined,
          category: '桌面',
        );
      case 'workspace_read':
      case 'file_read':
      case 'read_file':
        return const OxToolPresentation(
          title: '读取文件',
          icon: Icons.description_outlined,
          category: '工作区',
        );
      case 'workspace_write':
      case 'file_write':
      case 'write_file':
        return const OxToolPresentation(
          title: '写入文件',
          icon: Icons.edit_note_rounded,
          category: '工作区',
        );
      case 'workspace_list':
      case 'list_files':
        return const OxToolPresentation(
          title: '浏览目录',
          icon: Icons.folder_open_rounded,
          category: '工作区',
        );
      case 'shell_exec':
      case 'run_command':
      case 'terminal_exec':
        return const OxToolPresentation(
          title: '执行终端命令',
          icon: Icons.terminal_rounded,
          category: '终端',
        );
    }

    if (name.startsWith('memory_') || name.contains('memory')) {
      return OxToolPresentation(
        title: _humanize(rawToolName),
        icon: Icons.psychology_alt_outlined,
        category: '记忆',
      );
    }
    if (name.startsWith('desk_') || name.startsWith('life_')) {
      return OxToolPresentation(
        title: _humanize(rawToolName),
        icon: Icons.widgets_outlined,
        category: '桌面',
      );
    }
    if (name.startsWith('workspace_') ||
        name.contains('file') ||
        name.contains('dir')) {
      return OxToolPresentation(
        title: _humanize(rawToolName),
        icon: Icons.folder_outlined,
        category: '工作区',
      );
    }
    if (name.contains('shell') ||
        name.contains('bash') ||
        name.contains('exec') ||
        name.contains('terminal') ||
        name.contains('ssh')) {
      return OxToolPresentation(
        title: _humanize(rawToolName),
        icon: Icons.terminal_rounded,
        category: '终端',
      );
    }
    if (name.contains('web') ||
        name.contains('http') ||
        name.contains('fetch') ||
        name.contains('search')) {
      return OxToolPresentation(
        title: _humanize(rawToolName),
        icon: Icons.public_rounded,
        category: '网络',
      );
    }
    return OxToolPresentation(
      title: _humanize(rawToolName),
      icon: Icons.extension_outlined,
      category: '工具',
    );
  }

  static String _humanize(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '工具调用';
    // 兼容 MCP 命名空间 mcp__server__tool
    if (trimmed.startsWith('mcp__')) {
      final parts = trimmed.split('__').where((e) => e.isNotEmpty).toList();
      if (parts.length >= 3) {
        return '${parts[1]} · ${parts.sublist(2).join('_')}';
      }
    }
    return trimmed;
  }
}

/// 将审批状态枚举映射为中文可读文案（杜绝裸英文 enum.name）。
String oxApprovalStatusLabel(OxApprovalStatus status) {
  switch (status) {
    case OxApprovalStatus.pending:
      return '等待你的确认';
    case OxApprovalStatus.approved:
      return '已批准执行';
    case OxApprovalStatus.rejected:
      return '已拒绝执行';
    case OxApprovalStatus.timeout:
      return '审批已超时';
  }
}

OxBadgeTone oxToolOutcomeTone(OxToolCallOutcome outcome) => switch (outcome) {
  OxToolCallOutcome.pending => OxBadgeTone.accent,
  OxToolCallOutcome.success => OxBadgeTone.success,
  OxToolCallOutcome.late => OxBadgeTone.neutral,
  OxToolCallOutcome.denied || OxToolCallOutcome.unconfirmed => OxBadgeTone.warning,
  _ => OxBadgeTone.danger,
};

Color oxToolOutcomeColor(OxToolCallOutcome outcome, OxColorTokens colors) =>
    switch (outcome) {
      OxToolCallOutcome.pending => colors.brandPrimary,
      OxToolCallOutcome.success => colors.statusSuccess,
      OxToolCallOutcome.late => colors.contentSecondary,
      OxToolCallOutcome.denied || OxToolCallOutcome.unconfirmed => colors.statusWarning,
      _ => colors.statusError,
    };

/// 工具调用卡片：语义图标 + 友好标题 + 等宽工具标识 + 结构化输入输出区块 + 一键复制 + 触控热区。
class OxToolCallCard extends StatelessWidget {
  const OxToolCallCard({
    super.key,
    required this.message,
    this.approval,
    this.harnessApproval,
    required this.expanded,
    required this.highlighted,
    required this.onToggle,
    this.onOpenTerminal,
    this.onOpenToolChain,
  });

  final OxChatMessage message;
  final OxChatApproval? approval;
  final OxApprovalPanel? harnessApproval;
  final bool expanded;
  final bool highlighted;
  final VoidCallback onToggle;
  final VoidCallback? onOpenTerminal;
  final VoidCallback? onOpenToolChain;

  static String _prettyPayload(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      try {
        final decoded = jsonDecode(trimmed);
        return const JsonEncoder.withIndent('  ').convert(decoded);
      } catch (_) {
        return trimmed;
      }
    }
    return trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final isDark = t.brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final steps = message.toolChain;
    if (steps.isEmpty) return const SizedBox.shrink();

    final isPendingApproval =
        message.approvalStatus == OxApprovalStatus.pending;
    final localApproval = isPendingApproval ? approval : null;
    final pendingTool = localApproval?.tool;
    final first = pendingTool ?? steps.first;
    final firstPres = OxToolPresentation.forTrace(first);
    final hasFailure = steps.any((s) => s.resolvedOutcome.isFailure);
    final resolvedCount = steps
        .where((s) => s.resolvedOutcome.isTerminal)
        .length;
    final allDone = resolvedCount == steps.length;
    final hasUnconfirmed = steps.any(
      (s) => s.resolvedOutcome == OxToolCallOutcome.unconfirmed,
    );
    final totalDurationMs = steps.fold<int>(0, (sum, s) => sum + s.durationMs);

    final firstFailure = hasFailure
        ? steps.firstWhere((s) => s.resolvedOutcome.isFailure)
        : null;
    final String statusLabel;
    final Color statusColor;
    final OxStatusPhase statusPhase;

    if (isPendingApproval) {
      statusLabel = '等待审批';
      statusColor = c.statusWarning;
      statusPhase = OxStatusPhase.waitingApproval;
    } else if (firstFailure != null) {
      statusLabel = firstFailure.resolvedOutcome.label;
      statusColor = oxToolOutcomeColor(firstFailure.resolvedOutcome, c);
      statusPhase = firstFailure.resolvedOutcome == OxToolCallOutcome.denied
          ? OxStatusPhase.blocked
          : OxStatusPhase.failure;
    } else if (allDone && hasUnconfirmed) {
      statusLabel = OxToolCallOutcome.unconfirmed.label;
      statusColor = c.statusWarning;
      statusPhase = OxStatusPhase.unconfirmed;
    } else if (allDone) {
      statusLabel = '已完成';
      statusColor = c.statusSuccess;
      statusPhase = OxStatusPhase.success;
    } else {
      statusLabel = '执行中';
      statusColor = c.brandPrimary;
      statusPhase = OxStatusPhase.running;
    }
    final readableStatusColor = highContrast ? c.contentPrimary : statusColor;

    final titleLabel = steps.length == 1 || pendingTool != null
        ? firstPres.title
        : '${firstPres.title} 等 ${steps.length} 步';

    final bodySize = t.typography.body.fontSize ?? 15.0;
    final titleFontSize = (bodySize * 0.90).clamp(12.5, 20.0);
    final subFontSize = (bodySize * 0.78).clamp(11.0, 17.0);
    final codeFontSize = (bodySize * 0.76).clamp(10.5, 16.5);

    final cardBg = expanded ? c.surfaceElevated : c.surface;
    final cardBorder = highlighted
        ? c.brandPrimary
        : (isPendingApproval
              ? c.statusWarning.withValues(alpha: 0.52)
              : (hasFailure
                    ? c.statusError.withValues(alpha: 0.42)
                    : c.borderDefault));

    return AnimatedContainer(
      duration: motion.scale(OxMotionSpec.microDuration),
      curve: OxMotionSpec.standardCurve,
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(
          color: cardBorder,
          width: highlighted ? 1.5 : t.components.borderThin,
        ),
        boxShadow: isDark ? null : t.resolvedCardShadows,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Semantics(
                    button: true,
                    expanded: expanded,
                    label: '$titleLabel，$statusLabel',
                    child: InkWell(
                      borderRadius: t.radius.controlBorderRadius,
                      onTap: () {
                        OxHaptics.trigger(
                          OxHapticKind.select,
                          enabled: motion.hapticsEnabled,
                        );
                        onToggle();
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 46.0),
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: statusColor.withValues(
                                  alpha: isDark ? 0.18 : 0.11,
                                ),
                                borderRadius: t.radius.controlBorderRadius,
                                border: Border.all(
                                  color: statusColor.withValues(alpha: 0.28),
                                  width: 0.85,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                isPendingApproval
                                    ? Icons.shield_outlined
                                    : firstPres.icon,
                                size: 17,
                                color: statusColor,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Text(
                                    titleLabel,
                                    style: t.typography.body.copyWith(
                                      fontSize: titleFontSize,
                                      height: 1.25,
                                      fontWeight: FontWeight.w600,
                                      color: c.contentPrimary,
                                    ),
                                  ),
                                  if (firstPres.showIdentifier(first.toolName))
                                    Text(
                                      first.toolName,
                                      style: t.typography.mono.copyWith(
                                        fontSize: codeFontSize,
                                        color: c.contentSecondary,
                                      ),
                                    ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 3,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          OxStatusMorph(
                                            phase: statusPhase,
                                            size: 13,
                                            color: readableStatusColor,
                                          ),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              statusLabel,
                                              style: t.typography.label
                                                  .copyWith(
                                                    fontSize: subFontSize,
                                                    color: readableStatusColor,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (steps.length > 1)
                                        Text(
                                          '$resolvedCount/${steps.length} 步已结束',
                                          style: t.typography.label.copyWith(
                                            fontSize: subFontSize,
                                            color: c.contentSecondary,
                                          ),
                                        ),
                                      if (totalDurationMs > 0)
                                        Text(
                                          '${totalDurationMs}ms',
                                          style: t.typography.mono.copyWith(
                                            fontSize: subFontSize,
                                            color: c.inkMuted,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              child: AnimatedRotation(
                                turns: expanded ? 0.25 : 0.0,
                                duration: motion.expandDuration,
                                curve: OxMotionSpec.expandCollapseCurve,
                                child: Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: c.contentSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (onOpenTerminal != null && steps.any((s) => OxToolPresentation.canInspectTerminal(message, s))) ...<Widget>[
                  const SizedBox(width: 4),
                  OxSpringPress(
                    pressedScale: 0.94,
                    child: Semantics(
                      button: true,
                      label: '打开终端',
                      child: Material(
                        color: c.surfaceTinted,
                        borderRadius: t.radius.controlBorderRadius,
                        child: InkWell(
                          borderRadius: t.radius.controlBorderRadius,
                          onTap: onOpenTerminal,
                          child: Container(
                            constraints: const BoxConstraints(
                              minHeight: 44,
                              minWidth: 64,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: t.radius.controlBorderRadius,
                              border: Border.all(
                                color: c.brandPrimary.withValues(alpha: 0.28),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '终端 ↗',
                              style: t.typography.label.copyWith(
                                fontSize: (bodySize * 0.84).clamp(11.5, 17.0),
                                fontWeight: FontWeight.w600,
                                color: c.accentInk,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (localApproval != null && pendingTool != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!expanded && pendingTool.argsSummary.trim().isNotEmpty &&
                      pendingTool.argsSummary.trim() != '{}') ...[
                    Text(
                      pendingTool.argsSummary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.mono.copyWith(color: c.contentSecondary),
                    ),
                    const SizedBox(height: 8),
                  ],
                  OxApprovalPanel(
                    key: ValueKey(pendingTool.id),
                    state: OxApprovalPanelState.waiting,
                    embedded: true,
                    approveLabel: '批准执行',
                    rejectTone: OxButtonTone.ghost,
                    onApprove: () =>
                        localApproval.decide(OxApprovalStatus.approved),
                    onReject: () =>
                        localApproval.decide(OxApprovalStatus.rejected),
                  ),
                ],
              ),
            )
          else if (harnessApproval case final panel?)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: panel,
            ),
          OxCollapsible(
            expanded: steps.length > 1,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: OxSpringProgressBar(
                value: resolvedCount / steps.length,
                trackColor: c.borderSubtle,
                fillColor: statusColor,
                height: 2,
              ),
            ),
          ),
          OxCollapsible(
            expanded: expanded,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: isDark
                    ? c.surface.withValues(alpha: 0.65)
                    : c.surfaceSubtle.withValues(alpha: 0.55),
                border: Border(
                  top: BorderSide(
                    color: c.borderSubtle,
                    width: t.components.borderThin,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var i = 0; i < steps.length; i++)
                    KeyedSubtree(
                      key: ValueKey((steps[i].id, i)),
                      child: _buildStepBlock(
                        context,
                        steps[i],
                        index: i + 1,
                        total: steps.length,
                        isLast: i == steps.length - 1,
                        codeFontSize: codeFontSize,
                        subFontSize: subFontSize,
                      ),
                    ),
                  if (onOpenToolChain != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OxButton(
                        label: '查看执行链详情 ›',
                        tone: OxButtonTone.ghost,
                        size: OxButtonSize.compact,
                        onPressed: onOpenToolChain,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepBlock(
    BuildContext context,
    OxToolCallTrace tc, {
    required int index,
    required int total,
    required bool isLast,
    required double codeFontSize,
    required double subFontSize,
  }) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final pres = OxToolPresentation.forTrace(tc);
    final outcome = tc.resolvedOutcome;
    final stepColor = oxToolOutcomeColor(outcome, c);

    final prettyArgs = _prettyPayload(tc.argsSummary);
    final awaitingApproval = message.approvalStatus == OxApprovalStatus.pending &&
        approval?.tool?.id == tc.id;
    final prettyOut = awaitingApproval ? '' : _prettyPayload(tc.outputSummary);

    final marker = Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: stepColor.withValues(alpha: 0.14),
        border: Border.all(color: stepColor.withValues(alpha: 0.32)),
      ),
      alignment: Alignment.center,
      child: Icon(
        switch (outcome) {
          OxToolCallOutcome.pending => Icons.more_horiz_rounded,
          OxToolCallOutcome.unconfirmed => Icons.question_mark_rounded,
          OxToolCallOutcome.denied => Icons.shield_outlined,
          _ => outcome.isFailure ? Icons.close_rounded : Icons.check_rounded,
        },
        size: 12,
        color: stepColor,
      ),
    );

    final stepContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          total > 1 ? '$index. ${pres.title}' : pres.title,
          style: t.typography.body.copyWith(
            fontSize: (subFontSize * 1.06).clamp(12.0, 18.0),
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OxBadge(
              label: outcome.label,
              tone: oxToolOutcomeTone(outcome),
            ),
            if (tc.durationMs > 0)
              Text(
                '${tc.durationMs}ms',
                style: t.typography.mono.copyWith(
                  fontSize: subFontSize,
                  color: c.inkMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        ),
        if (prettyArgs.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          _PayloadWell(
            label: '输入参数',
            content: prettyArgs,
            fontSize: codeFontSize,
          ),
        ],
        OxCollapsible(
          key: const ValueKey('tool-output'),
          expanded: prettyOut.isNotEmpty,
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: _PayloadWell(
              label: switch (outcome) {
                OxToolCallOutcome.denied || OxToolCallOutcome.rejected => '未执行原因',
                _ => outcome.isFailure ? '错误输出' : '执行结果',
              },
              content: prettyOut,
              fontSize: codeFontSize,
              isError: outcome.isFailure,
            ),
          ),
        ),
      ],
    );

    return Stack(
      children: [
        if (!isLast)
          Positioned(
            left: 9,
            top: 24,
            bottom: 4,
            width: 1.4,
            child: ColoredBox(color: c.borderDefault.withValues(alpha: 0.72)),
          ),
        Row(
          key: const ValueKey('step-content'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            marker,
            const SizedBox(width: 8),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
                child: stepContent,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PayloadWell extends StatefulWidget {
  const _PayloadWell({
    required this.label,
    required this.content,
    required this.fontSize,
    this.isError = false,
  });

  final String label;
  final String content;
  final double fontSize;
  final bool isError;

  @override
  State<_PayloadWell> createState() => _PayloadWellState();
}

class _PayloadWellState extends State<_PayloadWell> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final lineCount = '\n'.allMatches(widget.content).length + 1;
    final canExpand = lineCount > 6 || widget.content.length > 260;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 7, 8, 8),
      decoration: BoxDecoration(
        color: widget.isError
            ? c.statusError.withValues(alpha: 0.06)
            : c.surfaceMuted.withValues(alpha: 0.72),
        borderRadius: t.radius.chipBorderRadius,
        border: Border.all(
          color: widget.isError
              ? c.statusError.withValues(alpha: 0.30)
              : c.borderSubtle,
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  canExpand ? '${widget.label}（$lineCount 行）' : widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.label.copyWith(
                    fontSize: (widget.fontSize * 0.92).clamp(10.0, 14.5),
                    fontWeight: FontWeight.w600,
                    color: widget.isError ? c.statusError : c.contentSecondary,
                  ),
                ),
              ),
              OxCopyFeedbackButton.clipboard(
                textToCopy: widget.content,
                semanticLabel: '复制${widget.label}',
                copiedLabel: '已复制',
                badgeBackgroundColor: c.contentPrimary,
                badgeTextColor: c.surface,
                idleIcon: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  child: Icon(
                    Icons.content_copy_rounded,
                    size: 13,
                    color: c.contentSecondary,
                  ),
                ),
                copiedIcon: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    size: 13,
                    color: c.statusSuccess,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          OxAnimatedSize(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.topLeft,
            child: _expanded
                ? SelectableText(
                    widget.content,
                    style: t.typography.mono.copyWith(
                      fontSize: widget.fontSize,
                      height: 1.48,
                      color: widget.isError ? c.statusError : c.contentPrimary,
                    ),
                  )
                : Text(
                    widget.content,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.mono.copyWith(
                      fontSize: widget.fontSize,
                      height: 1.48,
                      color: widget.isError ? c.statusError : c.contentPrimary,
                    ),
                  ),
          ),
          if (canExpand) ...<Widget>[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    _expanded ? '收起内容' : '展开全部（共 $lineCount 行）',
                    style: t.typography.label.copyWith(
                      fontSize: (widget.fontSize * 0.92).clamp(10.5, 14.5),
                      fontWeight: FontWeight.w600,
                      color: c.accentInk,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
