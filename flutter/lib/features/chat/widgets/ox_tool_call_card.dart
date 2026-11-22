import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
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

  static OxToolPresentation resolve(String rawToolName) {
    final name = rawToolName.trim().toLowerCase();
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

/// 旗舰级工具调用卡片：语义图标 + 友好标题 + 等宽工具标识 + 结构化输入输出区块 + 一键复制 + 完整触控热区。
class OxToolCallCard extends StatelessWidget {
  const OxToolCallCard({
    super.key,
    required this.message,
    required this.expanded,
    required this.highlighted,
    required this.onToggle,
    this.onOpenTerminal,
    this.onOpenToolChain,
  });

  final OxChatMessage message;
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
    final steps = message.toolChain;
    if (steps.isEmpty) return const SizedBox.shrink();

    final first = steps.first;
    final firstPres = OxToolPresentation.resolve(first.toolName);
    final hasFailure = steps.any((s) => s.resolvedOutcome.isFailure);
    final isPendingApproval = message.approvalStatus == OxApprovalStatus.pending;
    final allDone = steps.every((s) => s.resolvedOutcome.isTerminal);
    final totalDurationMs = steps.fold<int>(0, (sum, s) => sum + s.durationMs);

    final firstFailure =
        hasFailure ? steps.firstWhere((s) => s.resolvedOutcome.isFailure) : null;
    final conciseErr = firstFailure?.outputSummary.trim() ?? '';
    final String statusLabel;
    final Color statusColor;
    final IconData statusGlyph;

    if (isPendingApproval) {
      statusLabel = '等待审批';
      statusColor = c.statusWarning;
      statusGlyph = Icons.shield_outlined;
    } else if (firstFailure != null) {
      statusLabel = (conciseErr.isNotEmpty &&
              conciseErr.length <= 16 &&
              !conciseErr.contains('\n'))
          ? conciseErr
          : firstFailure.resolvedOutcome.label;
      statusColor = c.statusError;
      statusGlyph = Icons.error_outline_rounded;
    } else if (allDone) {
      statusLabel = '已完成';
      statusColor = c.statusSuccess;
      statusGlyph = Icons.check_circle_outline_rounded;
    } else {
      statusLabel = '执行中';
      statusColor = c.brandPrimary;
      statusGlyph = Icons.sync_rounded;
    }

    final titleLabel = steps.length == 1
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
      duration: motion.scale(const Duration(milliseconds: 220)),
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
                                  Row(
                                    children: <Widget>[
                                      Flexible(
                                        child: Text(
                                          titleLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: t.typography.body.copyWith(
                                            fontSize: titleFontSize,
                                            height: 1.25,
                                            fontWeight: FontWeight.w600,
                                            color: c.contentPrimary,
                                          ),
                                        ),
                                      ),
                                      if (firstPres.title != first.toolName) ...[
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: c.surfaceMuted,
                                              borderRadius: BorderRadius.circular(5),
                                            ),
                                            child: Text(
                                              first.toolName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: t.typography.mono.copyWith(
                                                fontSize: (codeFontSize * 0.92)
                                                    .clamp(9.5, 14.0),
                                                color: c.contentSecondary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Row(
                                    children: <Widget>[
                                      Icon(
                                        statusGlyph,
                                        size: 13,
                                        color: statusColor,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          statusLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: t.typography.label.copyWith(
                                            fontSize: subFontSize,
                                            height: 1.2,
                                            fontWeight: FontWeight.w500,
                                            color: statusColor,
                                          ),
                                        ),
                                      ),
                                      if (totalDurationMs > 0) ...<Widget>[
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            '${totalDurationMs}ms',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: t.typography.mono.copyWith(
                                              fontSize: subFontSize,
                                              color: c.inkMuted,
                                              fontFeatures: const <FontFeature>[
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: AnimatedRotation(
                                turns: expanded ? 0.25 : 0.0,
                                duration: motion.microDuration,
                                curve: Curves.easeOutCubic,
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
                if (onOpenTerminal != null) ...<Widget>[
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
                    _buildStepBlock(
                      context,
                      steps[i],
                      index: i + 1,
                      total: steps.length,
                      isLast: i == steps.length - 1,
                      codeFontSize: codeFontSize,
                      subFontSize: subFontSize,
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
    final pres = OxToolPresentation.resolve(tc.toolName);
    final outcome = tc.resolvedOutcome;
    final Color stepColor = outcome.isFailure
        ? c.statusError
        : (outcome == OxToolCallOutcome.pending
              ? c.brandPrimary
              : c.statusSuccess);

    final prettyArgs = _prettyPayload(tc.argsSummary);
    final prettyOut = _prettyPayload(tc.outputSummary);

    final stepContent = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            if (total == 1) ...<Widget>[
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: stepColor.withValues(alpha: 0.14),
                ),
                alignment: Alignment.center,
                child: Icon(
                  outcome.isFailure
                      ? Icons.close_rounded
                      : (outcome == OxToolCallOutcome.pending
                            ? Icons.more_horiz_rounded
                            : Icons.check_rounded),
                  size: 11.5,
                  color: stepColor,
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                total > 1 ? '$index. ${pres.title}' : pres.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.typography.body.copyWith(
                  fontSize: (subFontSize * 1.06).clamp(12.0, 18.0),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
            OxBadge(
              label: outcome.label,
              tone: outcome.isFailure
                  ? OxBadgeTone.danger
                  : (outcome == OxToolCallOutcome.pending
                        ? OxBadgeTone.accent
                        : OxBadgeTone.success),
            ),
            if (tc.durationMs > 0) ...<Widget>[
              const SizedBox(width: 6),
              Flexible(
                flex: 0,
                child: Text(
                  '${tc.durationMs}ms',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.mono.copyWith(
                    fontSize: subFontSize,
                    color: c.inkMuted,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
            ],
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
        if (prettyOut.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          _PayloadWell(
            label: outcome.isFailure ? '错误输出' : '执行结果',
            content: prettyOut,
            fontSize: codeFontSize,
            isError: outcome.isFailure,
          ),
        ],
      ],
    );

    if (total <= 1) return stepContent;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: 22,
            child: Column(
              children: <Widget>[
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: stepColor.withValues(alpha: 0.14),
                    border: Border.all(
                      color: stepColor.withValues(alpha: 0.36),
                      width: 0.9,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    outcome.isFailure
                        ? Icons.close_rounded
                        : (outcome == OxToolCallOutcome.pending
                              ? Icons.more_horiz_rounded
                              : Icons.check_rounded),
                    size: 11.5,
                    color: stepColor,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.4,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        color: c.borderDefault.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
              child: stepContent,
            ),
          ),
        ],
      ),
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
                  canExpand
                      ? '${widget.label}（$lineCount 行）'
                      : widget.label,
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
