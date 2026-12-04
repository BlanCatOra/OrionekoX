import 'package:orionekox/core/services/tools/ox_shell_tool.dart';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/harness/harness.dart'
    show OxHarnessContinuationActivity, OxHarnessContinuationActivityStatus;
import 'package:orionekox/core/services/phone_display/ox_phone_display_service.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/core/services/tools/ox_agent_identity_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_activity_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_diary_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_reading_tool.dart';
import 'package:orionekox/core/services/tools/ox_phone_files_tool.dart';
import 'package:orionekox/core/services/tools/ox_deepseek_ocr_tool.dart';
import 'package:orionekox/core/services/tools/ox_provider_web_tool.dart';
import 'package:orionekox/core/services/tools/ox_schedule_follow_up_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_contact_tool.dart';
import 'package:orionekox/core/services/tools/ox_schedule_reminder_tool.dart';
import 'package:orionekox/core/services/tools/ox_workspace_document_tools.dart';
import 'package:orionekox/core/widgets/ox_approval_panel.dart';
import 'package:orionekox/core/widgets/ox_badge.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';
import 'package:orionekox/core/widgets/ox_icon_button.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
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

  static OxToolPresentation forTrace(OxToolCallTrace trace) {
    if (trace.toolName == 'phone_display' && trace.mcpLabel.isEmpty) {
      try {
        final args = jsonDecode(trace.argsSummary);
        if (args is Map) {
          final (title, icon) = switch (args['action']) {
            'view' when args['wait_for_change_ms'] != null => (
              '等待副屏画面',
              Icons.schedule_rounded,
            ),
            'view' => ('查看手机副屏', Icons.visibility_outlined),
            'apps' => ('查看副屏应用', Icons.apps_rounded),
            'switch_app' => ('切换副屏应用', Icons.swap_horiz_rounded),
            'sequence' => ('副屏连续操作', Icons.touch_app_outlined),
            'tap' => ('点按副屏', Icons.touch_app_outlined),
            'long_press' => ('长按副屏', Icons.touch_app_outlined),
            'swipe' => ('滑动副屏', Icons.swipe_outlined),
            'pinch' => ('双指缩放副屏', Icons.pinch_rounded),
            'back' => ('副屏返回', Icons.arrow_back_rounded),
            'type' => ('输入到副屏', Icons.keyboard_alt_outlined),
            'press_key' => (
              OxPhoneDisplayKey.values
                      .where((key) => key.name == args['key'])
                      .map((key) => '副屏${key.label}')
                      .firstOrNull ??
                  '发送副屏按键',
              Icons.keyboard_alt_outlined,
            ),
            _ => ('操作手机副屏', Icons.smartphone_outlined),
          };
          return OxToolPresentation(title: title, icon: icon, category: '手机');
        }
      } on FormatException {
        // 流式或旧记录可能只有部分参数，沿用工具级标题。
      }
    }
    return resolve(trace.toolName, mcpLabel: trace.mcpLabel);
  }

  static const _commandTools = {
    'shell_exec',
    'run_command',
    'terminal_exec',
    'shell',
    'shell_command',
    'terminal',
    'bash',
    'exec_command',
    'functions.exec_command',
  };

  static bool canInspectTerminal(OxChatMessage message, OxToolCallTrace trace) {
    if (trace.mcpLabel.isNotEmpty ||
        !_commandTools.contains(trace.toolName.trim().toLowerCase()) ||
        switch (trace.resolvedOutcome) {
          OxToolCallOutcome.denied ||
          OxToolCallOutcome.rejected ||
          OxToolCallOutcome.cancelled ||
          OxToolCallOutcome.timeout => true,
          _ => false,
        }) {
      return false;
    }

    if (message.backend == 'codex') {
      final event = message.harnessEvents
          .where((e) => e['type'] == 'tool_call' && e['id'] == trace.callId)
          .firstOrNull;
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
      final command = _adbCommand.firstMatch(
        (args['command'] as String).trim(),
      );
      if (command == null || (command[1] == 'connect' && command[3] != null)) {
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

  String detailTitle(String name) =>
      showIdentifier(name) ? '$title（$name）' : title;

  static OxToolPresentation resolve(
    String rawToolName, {
    String mcpLabel = '',
  }) {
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
      case 'phone_system':
        return const OxToolPresentation(
          title: '系统操作',
          icon: Icons.settings_outlined,
          category: '手机',
        );
      case 'music_playback':
      case 'music_lyrics':
        return OxToolPresentation(
          title: name == 'music_lyrics' ? '查询歌词' : '读取播放状态',
          icon: Icons.music_note_rounded,
          category: '音乐',
        );
      case 'phone_display':
        return const OxToolPresentation(
          title: '操作手机副屏',
          icon: Icons.smartphone_outlined,
          category: '手机',
        );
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
      case OxAgentContactTool.name:
        return const OxToolPresentation(
          title: '主动联系',
          icon: Icons.chat_bubble_outline_rounded,
          category: '自动化',
        );
      case OxScheduleReminderTool.name:
        return const OxToolPresentation(
          title: '预约提醒',
          icon: Icons.notifications_active_outlined,
          category: '提醒',
        );
      case OxScheduleFollowUpTool.name:
        return const OxToolPresentation(
          title: '安排定时跟进',
          icon: Icons.update_rounded,
          category: '自动化',
        );
      case 'desk_pet_set_svg':
        return const OxToolPresentation(
          title: '更新陪伴形象',
          icon: Icons.pets_outlined,
          category: '桌面',
        );
      case 'desk_list':
        return const OxToolPresentation(
          title: '查看桌面卡片',
          icon: Icons.dashboard_outlined,
          category: '桌面',
        );
      case OxWorkspaceDocumentTools.searchName:
        return const OxToolPresentation(
          title: '搜索工作区',
          icon: Icons.manage_search_rounded,
          category: '工作区',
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
      case 'workspace_publish':
        return const OxToolPresentation(
          title: '发布作品',
          icon: Icons.auto_stories_outlined,
          category: '工作区',
        );
      case OxAgentActivityTool.name:
        return const OxToolPresentation(
          title: '查看个人空间',
          icon: Icons.person_outline_rounded,
          category: '个人空间',
        );
      case OxAgentActivityTool.shareName:
        return const OxToolPresentation(
          title: '分享作品',
          icon: Icons.share_outlined,
          category: '工作区',
        );
      case 'agent_diary_append':
        return const OxToolPresentation(
          title: '写入日记',
          icon: Icons.menu_book_outlined,
          category: '日记本',
        );
      case OxAgentDiaryTool.readName:
        return const OxToolPresentation(
          title: '查阅共享日记',
          icon: Icons.menu_book_outlined,
          category: '日记本',
        );
      case OxAgentDiaryTool.visibilityName:
        return const OxToolPresentation(
          title: '管理日记',
          icon: Icons.lock_outline_rounded,
          category: '日记本',
        );
      case OxPhoneFilesTool.name:
        return const OxToolPresentation(
          title: '查看手机文件',
          icon: Icons.folder_open_outlined,
          category: '手机',
        );
      case OxAgentReadingTool.name:
        return const OxToolPresentation(
          title: '阅读资料',
          icon: Icons.local_library_outlined,
          category: '个人空间',
        );
      case 'agent_identity':
        return const OxToolPresentation(
          title: '查看自己的资料',
          icon: Icons.account_circle_outlined,
          category: '个人空间',
        );
      case 'update_agent_identity':
        return const OxToolPresentation(
          title: '修改自己的资料',
          icon: Icons.edit_outlined,
          category: '个人空间',
        );
      case 'agent_accounts':
        return const OxToolPresentation(
          title: '使用社区账号',
          icon: Icons.public_outlined,
          category: '账号',
        );
      case 'device_usage_today':
        return const OxToolPresentation(
          title: '读取应用使用时长',
          icon: Icons.timelapse_rounded,
          category: '设备',
        );
      case OxProviderWebTool.search:
      case OxProviderWebTool.fetch:
        return OxToolPresentation(
          title: name == OxProviderWebTool.search ? '搜索网页' : '读取网页',
          icon: Icons.public_rounded,
          category: '网络',
        );
      case OxProviderWebTool.name:
        return const OxToolPresentation(
          title: '搜索或读取网页',
          icon: Icons.public_rounded,
          category: '网络',
        );
      case OxDeepSeekOcrTool.name:
        return const OxToolPresentation(
          title: '识别图片文字',
          icon: Icons.document_scanner_outlined,
          category: '识别',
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
  OxToolCallOutcome.late || OxToolCallOutcome.cancelled => OxBadgeTone.neutral,
  OxToolCallOutcome.denied ||
  OxToolCallOutcome.unconfirmed => OxBadgeTone.warning,
  _ => OxBadgeTone.danger,
};

Color oxToolOutcomeColor(OxToolCallOutcome outcome, OxColorTokens colors) =>
    switch (outcome) {
      OxToolCallOutcome.pending => colors.brandPrimary,
      OxToolCallOutcome.success => colors.statusSuccess,
      OxToolCallOutcome.late ||
      OxToolCallOutcome.cancelled => colors.contentSecondary,
      OxToolCallOutcome.denied ||
      OxToolCallOutcome.unconfirmed => colors.statusWarning,
      _ => colors.statusError,
    };

/// 聊天中的工具调用摘要和逐次执行记录。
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
    this.onWebLink,
    this.onConfigureWeb,
    this.followUpDetailsAction,
  });

  final OxChatMessage message;
  final OxChatApproval? approval;
  final OxApprovalPanel? harnessApproval;
  final bool expanded;
  final bool highlighted;
  final VoidCallback onToggle;
  final VoidCallback? onOpenTerminal;
  final VoidCallback? onOpenToolChain;
  final ValueChanged<String>? onWebLink;
  final VoidCallback? onConfigureWeb;
  final VoidCallback? Function(String ruleId)? followUpDetailsAction;

  static bool showsFor(OxChatMessage message) =>
      message.approvalStatus != null ||
      message.terminalActivity.isNotEmpty ||
      message.toolChain.any((trace) => trace.showsInToolCallCard);

  static OxToolCallTrace _historyStep(
    int index,
    OxHarnessContinuationActivity activity,
  ) {
    final outcome = switch (activity.status) {
      OxHarnessContinuationActivityStatus.completed ||
      OxHarnessContinuationActivityStatus.approved => OxToolCallOutcome.success,
      OxHarnessContinuationActivityStatus.failed => OxToolCallOutcome.failed,
      OxHarnessContinuationActivityStatus.denied => OxToolCallOutcome.rejected,
      OxHarnessContinuationActivityStatus.expired => OxToolCallOutcome.timeout,
      OxHarnessContinuationActivityStatus.unconfirmed =>
        OxToolCallOutcome.unconfirmed,
    };
    return OxToolCallTrace(
      id: 'history-$index',
      toolName: activity.toolName ?? '工具审批',
      argsSummary: '',
      outputSummary: '',
      durationMs: 0,
      success: outcome == OxToolCallOutcome.success,
      outcome: outcome,
    );
  }

  static String? _approvalLabel(OxHarnessContinuationActivity? activity) =>
      switch (activity?.status) {
        OxHarnessContinuationActivityStatus.approved => '已批准',
        OxHarnessContinuationActivityStatus.denied => '已拒绝',
        OxHarnessContinuationActivityStatus.expired => '已过期',
        OxHarnessContinuationActivityStatus.unconfirmed
            when activity!.isApproval =>
          '审批结果未确认',
        _ => null,
      };

  // Only the summary can recover. Keep every individual tool receipt intact.
  static Set<int> _recoveredContactSteps(List<OxToolCallTrace> steps) {
    const stale = '计划或授权已变更，请重新查看。';
    final completed = <String>{};
    final recovered = <int>{};
    for (var i = steps.length - 1; i >= 0; i--) {
      final step = steps[i];
      if (step.toolName != OxAgentContactTool.name || step.mcpLabel.isNotEmpty) {
        continue;
      }
      final success = step.resolvedOutcome == OxToolCallOutcome.success &&
          step.success && !step.isError;
      final expired = step.resolvedOutcome == OxToolCallOutcome.failed &&
          step.outputSummary == stale;
      if (!success && !expired) continue;
      try {
        final args = jsonDecode(step.argsSummary);
        final action = args is Map ? args['action'] : null;
        if (action is! String || (action != 'plan' && action != 'feel')) continue;
        if (success) {
          completed.add(action);
        } else if (completed.contains(action)) {
          recovered.add(i);
        }
      } on FormatException {
        // Without the original action the failure cannot be matched.
      }
    }
    return recovered;
  }

  VoidCallback? _followUpAction(OxToolCallTrace step) {
    final id = step.followUpRuleId;
    if (!_isFollowUp(step) ||
        step.resolvedOutcome != OxToolCallOutcome.success ||
        id == null) {
      return null;
    }
    return followUpDetailsAction?.call(id);
  }

  Widget _followUpButton(VoidCallback action) => OxButton(
    label: '查看跟进计划',
    tone: OxButtonTone.ghost,
    size: OxButtonSize.compact,
    onPressed: action,
  );

  @override
  Widget build(BuildContext context) {
    final history = message.terminalActivity;
    final summarized = history.isNotEmpty;
    final steps = summarized
        ? [
            for (final (index, entry) in history.indexed)
              _historyStep(index, entry),
          ]
        : message.toolChain
              .where((trace) => trace.showsInToolCallCard)
              .toList(growable: false);
    if (steps.isEmpty && message.approvalStatus == null) {
      return const SizedBox.shrink();
    }
    final toolSteps = summarized
        ? [
            for (final (index, entry) in history.indexed)
              if (!entry.isApproval) steps[index],
          ]
        : steps;
    final statusSteps = toolSteps.isEmpty ? steps : toolSteps;

    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final motion = OxMotionScope.of(context);
    final animate = !motion.isReduced && TickerMode.valuesOf(context).enabled;
    final highContrast = MediaQuery.highContrastOf(context);
    final contrastInk = highContrast ? c.contentPrimary : c.contentSecondary;

    final waitingApproval = message.approvalStatus == OxApprovalStatus.pending;
    final localApproval = waitingApproval && approval?.tool != null
        ? approval
        : null;
    final pendingTool = localApproval?.tool;
    final running = message.deliveryState == 'streaming';
    final inProgress = running || waitingApproval
        ? steps.where((step) => !step.resolvedOutcome.isTerminal).firstOrNull
        : null;
    final headingStep = pendingTool ?? inProgress ?? statusSteps.firstOrNull;
    final presentation = headingStep == null
        ? null
        : OxToolPresentation.forTrace(headingStep);
    final heading = presentation?.title ?? '工具审批';
    final title = toolSteps.length > 1 && pendingTool == null
        ? '$heading 等 ${toolSteps.length} 步'
        : heading;
    final settled = statusSteps
        .where((step) => step.resolvedOutcome.isTerminal)
        .length;
    final outcomes = statusSteps.map((step) => step.resolvedOutcome);
    final approvalReceipt = switch (message.approvalStatus) {
      null || OxApprovalStatus.pending => null,
      OxApprovalStatus.approved
          when outcomes.contains(OxToolCallOutcome.denied) =>
        '已批准，执行前权限检查未通过',
      final OxApprovalStatus status => oxApprovalStatusLabel(status),
    };
    final canExpand = summarized
        ? steps.length > 1 ||
              OxToolPresentation.forTrace(steps.first)
                  .showIdentifier(steps.first.toolName)
        : steps.isNotEmpty || approvalReceipt != null;
    final detailsExpanded = expanded && canExpand;
    final recovered = !summarized &&
            !message.fromTranscript &&
            message.backend.isEmpty &&
            statusSteps.length > 1 &&
            outcomes.contains(OxToolCallOutcome.failed) &&
            (message.approvalStatus == null ||
                message.approvalStatus == OxApprovalStatus.approved)
        ? _recoveredContactSteps(statusSteps)
        : const <int>{};
    final failures = [
      for (final (index, step) in statusSteps.indexed)
        if (step.resolvedOutcome.isFailure && !recovered.contains(index))
          step.resolvedOutcome,
    ];
    final failure =
        failures
            .where((outcome) => outcome != OxToolCallOutcome.cancelled)
            .firstOrNull ??
        failures.firstOrNull;
    final (phase, label, tone) = switch ((
      waitingApproval,
      settled == statusSteps.length,
    )) {
      (true, _) => (OxStatusPhase.waitingApproval, '等待审批', c.statusWarning),
      (false, _) when steps.isEmpty => (
        OxStatusPhase.idle,
        '查看回执',
        contrastInk,
      ),
      (false, false) when running => (
        OxStatusPhase.running,
        '执行中',
        c.brandPrimary,
      ),
      (false, false) => (
        OxStatusPhase.thinking,
        OxToolCallOutcome.pending.label,
        contrastInk,
      ),
      (false, true) when failure != null => (
        switch (failure) {
          OxToolCallOutcome.denied => OxStatusPhase.blocked,
          OxToolCallOutcome.cancelled => OxStatusPhase.cancelled,
          _ => OxStatusPhase.failure,
        },
        statusSteps.length == 1 ||
                outcomes.every((outcome) => outcome == failure)
            ? failure.label
            : '${failures.length} 步未完成',
        oxToolOutcomeColor(failure, c),
      ),
      (false, true) when outcomes.contains(OxToolCallOutcome.unconfirmed) => (
        OxStatusPhase.unconfirmed,
        OxToolCallOutcome.unconfirmed.label,
        c.statusWarning,
      ),
      (false, true) when outcomes.contains(OxToolCallOutcome.late) => (
        OxStatusPhase.success,
        '结果晚到',
        contrastInk,
      ),
      (false, true) => (
        OxStatusPhase.success,
        recovered.isEmpty ? '已完成' : '已重试成功',
        c.statusSuccess,
      ),
    };
    final durationMs = steps.length == 1 ? steps.single.durationMs : 0;
    final progress = !summarized && steps.length > 1 && settled < steps.length
        ? '$settled/${steps.length} 步已结束'
        : null;
    final durationLabel = durationMs > 0 ? '${durationMs}ms' : null;
    final approvalCount = history.length - toolSteps.length;
    final historyReceipt =
        summarized && toolSteps.isNotEmpty && approvalCount > 0
        ? '$approvalCount 条审批'
        : null;
    final statusLabel = summarized
        ? _approvalLabel(history.singleOrNull) ??
              (toolSteps.isEmpty ? '$approvalCount 条回执' : label)
        : label;
    final metadata = [?progress, ?durationLabel, ?historyReceipt];
    final statusColor = highContrast ? c.contentPrimary : tone;
    final cardColor = detailsExpanded
        ? c.surfaceElevated
        : Color.alphaBlend(
            c.surfaceSubtle.withValues(alpha: 0.40),
            c.surfaceElevated,
          );
    final categoryInk = highContrast || !detailsExpanded
        ? c.contentPrimary
        : c.accentInk;
    final mutedStatus = highContrast
        ? statusColor
        : Color.lerp(statusColor, contrastInk, 0.25)!;
    final statusInk =
        OxContrastAudit.contrastRatio(
              mutedStatus,
              Color.alphaBlend(cardColor, c.canvas),
            ) >=
            4.5
        ? mutedStatus
        : contrastInk;
    final titleStyle = t.typography.body.copyWith(
      fontWeight: FontWeight.w600,
      color: c.contentPrimary,
      height: 1.25,
    );
    final metaStyle = t.typography.label.copyWith(color: contrastInk);
    final durationStyle = t.typography.resolvedTimestamp.copyWith(
      color: contrastInk,
    );

    void toggle() {
      OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
      onToggle();
    }

    final toggleDetails = canExpand ? toggle : null;
    final pendingIndex =
        detailsExpanded && steps.length > 1 && pendingTool != null
        ? steps.indexWhere((step) => step.id == pendingTool.id)
        : -1;
    String? identityChange;
    if (pendingTool != null && pendingTool.mcpLabel.isEmpty &&
        pendingTool.toolName == OxAgentIdentityTool.update) {
      try {
        identityChange = OxAgentIdentityTool.previewUpdate(pendingTool.argsSummary);
      } on FormatException {
        // 非本地同名工具仍展示原始参数。
      }
    }
    final reminder = _pendingReminder(pendingTool);
    final isFollowUp = pendingTool != null && _isFollowUp(pendingTool);
    final followUp = isFollowUp ? _pendingFollowUp(pendingTool) : null;
    final singleFollowUp = steps.length == 1
        ? _followUpAction(steps.single)
        : null;
    final approvalPanel = pendingTool != null && localApproval != null
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (pendingIndex >= 0) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    '第 ${pendingIndex + 1} 步等待审批 · $heading',
                    style: titleStyle,
                  ),
                ),
                SizedBox(height: sp.xs),
              ],
              if (identityChange != null) ...[
                Text(identityChange, style: titleStyle),
                SizedBox(height: sp.xs),
              ] else if (reminder != null) ...[
                _ScheduleApprovalPreview(
                  title: reminder.title,
                  timeLabel: reminder.timeLabel,
                  details: [reminder.reminder],
                ),
                SizedBox(height: sp.xs),
              ] else if (followUp != null) ...[
                _ScheduleApprovalPreview(
                  title: followUp.title,
                  timeLabel: followUp.timeLabel,
                  details: [
                    '${followUp.source.url == null ? '共享工作区' : '网页'} ${followUp.source.display}',
                    if (followUp.source.contains case final keyword?)
                      '检查含「$keyword」的行（区分大小写）'
                    else
                      '检查正文变化',
                  ],
                ),
                SizedBox(height: sp.xs),
              ] else if (!isFollowUp &&
                  pendingTool.argsSummary.trim().isNotEmpty &&
                  pendingTool.argsSummary.trim() != '{}') ...[
                _PayloadWell(
                  key: ValueKey(('approval', pendingTool.id)),
                  label: '输入参数',
                  content: pendingTool.argsSummary,
                ),
                SizedBox(height: sp.xs),
              ],
              OxApprovalPanel(
                key: ValueKey(pendingTool.id),
                state: OxApprovalPanelState.waiting,
                embedded: true,
                approveLabel: identityChange != null
                    ? '确认修改'
                    : isFollowUp
                    ? '确认跟进'
                    : (reminder == null ? '批准执行' : '确认提醒'),
                statusMessage: isFollowUp && followUp == null
                    ? '无法读取跟进计划参数。'
                    : null,
                rejectTone: OxButtonTone.ghost,
                onApprove: isFollowUp && followUp == null
                    ? null
                    : () => localApproval.decide(OxApprovalStatus.approved),
                onReject: () => localApproval.decide(OxApprovalStatus.rejected),
              ),
            ],
          )
        : harnessApproval;
    final canOpenTerminal =
        !summarized &&
        onOpenTerminal != null &&
        steps.any(
          (step) => OxToolPresentation.canInspectTerminal(message, step),
        );
    final occurrences = <(String, String), int>{};

    final surface = AnimatedContainer(
      duration: motion.scale(OxMotionSpec.microDuration),
      curve: OxMotionSpec.standardCurve,
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: t.radius.cardBorderRadius,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(
          color: highlighted
              ? c.brandPrimary
              : (waitingApproval
                    ? tone.withValues(alpha: 0.46)
                    : Color.alphaBlend(
                        c.accentInk.withValues(alpha: 0.12),
                        c.borderDefault,
                      )),
          width: highlighted
              ? t.components.borderFocus
              : t.components.borderThin,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ToolSummaryLayout(
            summary: Semantics(
              button: canExpand,
              expanded: canExpand ? detailsExpanded : null,
              onTap: toggleDetails,
              label: [title, statusLabel, ...metadata].join('，'),
              excludeSemantics: true,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: t.radius.controlBorderRadius,
                  onTap: toggleDetails,
                  splashFactory: motion.isReduced
                      ? NoSplash.splashFactory
                      : null,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: t.components.rowMinHeight,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: sp.md,
                        vertical: sp.sm,
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: EdgeInsets.all(sp.xs),
                            decoration: BoxDecoration(
                              color: detailsExpanded
                                  ? c.surfaceTinted
                                  : c.surfaceMuted,
                              borderRadius: t.radius.chipBorderRadius,
                            ),
                            child: presentation?.icon == Icons.terminal_rounded
                                ? SizedBox.square(
                                    dimension: t.components.iconSm,
                                    child: Center(
                                      child: Text(
                                        '>_',
                                        textScaler: TextScaler.noScaling,
                                        style: t.typography.mono.copyWith(
                                          fontSize: t.components.iconSm * .75,
                                          fontWeight: FontWeight.w600,
                                          height: 1,
                                          color: categoryInk,
                                        ),
                                      ),
                                    ),
                                  )
                                : Icon(
                                    presentation?.icon ?? Icons.shield_outlined,
                                    size: t.components.iconSm,
                                    color: categoryInk,
                                  ),
                          ),
                          SizedBox(width: sp.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                OxInlineTextMorph(
                                  text: title,
                                  style: titleStyle.copyWith(
                                    fontWeight: FontWeight.w500,
                                  ),
                                  maxLines: detailsExpanded ? null : 2,
                                  animated: animate,
                                ),
                                SizedBox(height: sp.xxs),
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: sp.sm,
                                  runSpacing: sp.xxs,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        OxStatusMorph(
                                          phase: phase,
                                          size: t.components.iconSm,
                                          color: statusColor,
                                        ),
                                        SizedBox(width: sp.xxs),
                                        Flexible(
                                          child: OxInlineTextMorph(
                                            text: statusLabel,
                                            style: metaStyle.copyWith(
                                              color: statusInk,
                                            ),
                                            maxLines: null,
                                            animated: animate,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (progress != null)
                                      OxInlineTextMorph(
                                        text: progress,
                                        style: metaStyle,
                                        animated: animate,
                                      ),
                                    if (durationLabel != null)
                                      Text(durationLabel, style: durationStyle),
                                    if (historyReceipt != null)
                                      Text(historyReceipt, style: metaStyle),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (canExpand) ...[
                            SizedBox(width: sp.xs),
                            AnimatedRotation(
                              turns: detailsExpanded ? 0.25 : 0,
                              duration: motion.expandDuration,
                              curve: OxMotionSpec.expandCollapseCurve,
                              child: Icon(
                                Icons.chevron_right_rounded,
                                size: t.components.iconSm,
                                color: contrastInk,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            terminal: canOpenTerminal
                ? Padding(
                    padding: EdgeInsetsDirectional.only(end: sp.sm),
                    child: OxIconButton(
                      icon: Icons.terminal_outlined,
                      semanticLabel: '打开终端',
                      tooltip: '打开终端',
                      color: contrastInk,
                      iconSize: t.components.iconMd,
                      minSize: _ToolSummaryLayout.terminalHitSize,
                      onPressed: onOpenTerminal,
                    ),
                  )
                : null,
          ),
          if (onWebLink != null && steps.any((step) =>
              step.mcpLabel.isEmpty && step.toolName == OxShellTool.name &&
              !step.success && step.outputSummary == OxShellTool.missingPowerShell))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OxButton(
                label: '安装 PowerShell 7', tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: () => onWebLink!(OxShellTool.installUrl),
              ),
            ),
          if (onConfigureWeb != null && steps.any((step) =>
              _isWeb(step) && (step.resolvedOutcome == OxToolCallOutcome.failed ||
                  step.resolvedOutcome == OxToolCallOutcome.timeout)))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OxButton(
                label: '更换联网服务', tone: OxButtonTone.ghost,
                size: OxButtonSize.compact, onPressed: onConfigureWeb,
              ),
            ),
          if (!summarized && steps.length > 1)
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(sp.md, 0, sp.md, sp.sm),
              child: OxSpringProgressBar(
                value: settled / steps.length,
                trackColor: c.borderDefault,
                fillColor: statusColor,
                height: 3,
                segments: steps.length <= 8 ? steps.length : 1,
                segmentDividerColor: c.surface,
                animated: animate,
              ),
            ),
          if (singleFollowUp != null)
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(sp.md, 0, sp.md, sp.xs),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: _followUpButton(singleFollowUp),
              ),
            ),
          OxCollapsible(
            expanded: detailsExpanded,
            child: IgnorePointer(
              ignoring: !detailsExpanded,
              child: ExcludeFocus(
                excluding: !detailsExpanded,
                child: ExcludeSemantics(
                  excluding: !detailsExpanded,
                  child: Container(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      sp.md,
                      sp.sm,
                      sp.md,
                      sp.sm,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: c.borderSubtle,
                          width: t.components.borderThin,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...steps.indexed.map((entry) {
                          final (index, step) = entry;
                          // 流式组装可能补发后端调用标识，本地记录 ID 保持稳定。
                          final identity = (
                            step.id,
                            step.id.isEmpty ? step.callId : '',
                          );
                          final occurrence = occurrences.update(
                            identity,
                            (count) => count + 1,
                            ifAbsent: () => 0,
                          );
                          return KeyedSubtree(
                            key: ValueKey((message.id, identity, occurrence)),
                            child: _buildStep(
                              context,
                              step,
                              index: steps.length == 1 ? null : index + 1,
                              showConnector: index < steps.length - 1,
                              awaitingApproval: pendingTool?.id == step.id,
                              animate: detailsExpanded && animate,
                              statusOverride: summarized
                                  ? _approvalLabel(history[index])
                                  : null,
                            ),
                          );
                        }),
                        if (approvalReceipt != null)
                          Padding(
                            padding: EdgeInsetsDirectional.only(
                              start:
                                  sp.sm +
                                  (steps.isEmpty
                                      ? t.components.iconMd
                                      : t.components.iconSm),
                              top: steps.isEmpty ? 0 : sp.sm,
                            ),
                            child: Text(approvalReceipt, style: metaStyle),
                          ),
                        if (!summarized &&
                            steps.isNotEmpty &&
                            onOpenToolChain != null)
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: OxButton(
                              label: '查看执行链详情 ›',
                              tone: OxButtonTone.ghost,
                              size: OxButtonSize.compact,
                              onPressed: onOpenToolChain,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // 聊天跟随末尾时，待确认的操作随其参数显示在执行链末端。
          OxAnimatedSize(
            alignment: AlignmentDirectional.topStart,
            curve: OxMotionSpec.expandCollapseCurve,
            child: approvalPanel == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      sp.md,
                      sp.xs,
                      sp.md,
                      sp.sm,
                    ),
                    child: approvalPanel,
                  ),
          ),
        ],
      ),
    );

    return TweenAnimationBuilder<double>(
      tween: Tween(
        begin: running && animate && !waitingApproval ? 0 : 1,
        end: 1,
      ),
      duration: motion.scale(OxMotionSpec.enterDuration),
      curve: OxMotionSpec.enterCurve,
      child: surface,
      builder: (context, progress, child) {
        final value = animate && !waitingApproval ? progress : 1.0;
        return Opacity(
          opacity: 0.62 + 0.38 * value,
          child: Transform.translate(
            offset: Offset(0, 4 * (1 - value)),
            child: child,
          ),
        );
      },
    );
  }

  bool _isWeb(OxToolCallTrace step) =>
      step.mcpLabel.isEmpty && OxProviderWebTool.names.contains(step.toolName);

  Widget? _webResult(OxToolCallTrace step, String text) {
    if (!_isWeb(step) || !step.success || text.isEmpty) return null;
    try {
      final data = jsonDecode(text);
      if (data is! Map) return null;
      final results = data['results'];
      final rows = results is List ? results.whereType<Map>().take(8) : [data];
      final tiles = <Widget>[];
      for (final row in rows) {
        final url = row['url'];
        if (url is! String || !OxProviderWebTool.publicUrl(url)) continue;
        final host = Uri.parse(url).host;
        final title = row['title'];
        final snippet = row['snippet'];
        tiles.add(OxListTile(
          title: title is String && title.trim().isNotEmpty ? title : host,
          subtitle: snippet is String && snippet.isNotEmpty ? '$host\n$snippet' : host,
          subtitleMaxLines: 3, horizontalPadding: 0, wrapTitle: true,
          showChevron: onWebLink != null,
          onTap: onWebLink == null ? null : () => onWebLink!(url),
        ));
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (data['engine'] case final String engine) Text('来源 · $engine'),
        if (tiles.isEmpty) const Text('未找到可用来源') else ...tiles,
        if (data['content'] case final String content)
          _PayloadWell(label: data['truncated'] == true ? '正文节选' : '正文', content: content),
      ]);
    } on FormatException {
      return null;
    }
  }

  Widget _buildStep(
    BuildContext context,
    OxToolCallTrace step, {
    required int? index,
    required bool showConnector,
    required bool awaitingApproval,
    required bool animate,
    String? statusOverride,
  }) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final presentation = OxToolPresentation.forTrace(step);
    final outcome = step.resolvedOutcome;
    final mutedInk = MediaQuery.highContrastOf(context)
        ? c.contentPrimary
        : c.contentSecondary;
    final tone = awaitingApproval
        ? c.statusWarning
        : oxToolOutcomeColor(outcome, c);
    final args = step.argsSummary;
    final output = awaitingApproval ? '' : step.outputSummary;
    final status =
        statusOverride ?? (awaitingApproval ? '等待审批' : outcome.label);
    final showName = presentation.showIdentifier(step.toolName);
    final followUp = index == null ? null : _followUpAction(step);

    return Stack(
      children: [
        if (showConnector)
          PositionedDirectional(
            start: (t.components.iconSm - t.components.borderThin) / 2,
            top: t.components.iconSm + sp.xxs,
            bottom: sp.xs,
            width: t.components.borderThin,
            child: ColoredBox(color: c.borderDefault),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              index == null
                  ? presentation.icon
                  : awaitingApproval
                  ? Icons.shield_outlined
                  : switch (outcome) {
                      OxToolCallOutcome.pending => Icons.more_horiz_rounded,
                      OxToolCallOutcome.unconfirmed =>
                        Icons.help_outline_rounded,
                      OxToolCallOutcome.denied => Icons.lock_outline_rounded,
                      OxToolCallOutcome.late => Icons.history_rounded,
                      OxToolCallOutcome.timeout => Icons.schedule_rounded,
                      OxToolCallOutcome.cancelled => Icons.stop_circle_outlined,
                      _ =>
                        outcome.isFailure
                            ? Icons.close_rounded
                            : Icons.check_rounded,
                    },
              size: t.components.iconSm,
              color: index == null ? mutedInk : tone,
            ),
            SizedBox(width: sp.sm),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: showConnector ? sp.md : 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (index != null) ...[
                      Text(
                        '$index. ${presentation.title}',
                        style: t.typography.body.copyWith(
                          fontWeight: FontWeight.w600,
                          color: c.contentPrimary,
                        ),
                      ),
                      SizedBox(height: sp.xxs),
                    ],
                    if (index != null || showName)
                      Wrap(
                        spacing: sp.sm,
                        runSpacing: sp.xxs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (index != null)
                            OxInlineTextMorph(
                              text: status,
                              animated: animate,
                              style: t.typography.label.copyWith(
                                color: mutedInk,
                              ),
                            ),
                          if (showName)
                            Text(
                              step.toolName,
                              style: t.typography.mono.copyWith(
                                color: mutedInk,
                              ),
                            ),
                          if (index != null && step.durationMs > 0)
                            Text(
                              '${step.durationMs}ms',
                              style: t.typography.resolvedTimestamp.copyWith(
                                color: mutedInk,
                              ),
                            ),
                        ],
                      ),
                    OxCollapsible(
                      expanded: !awaitingApproval && args.trim().isNotEmpty,
                      child: Padding(
                        padding: EdgeInsets.only(top: sp.xs),
                        child: _PayloadWell(label: '输入参数', content: args),
                      ),
                    ),
                    OxCollapsible(
                      expanded: output.trim().isNotEmpty,
                      child: Padding(
                        padding: EdgeInsets.only(top: sp.xs),
                        child: (expanded ? _webResult(step, output) : null) ?? _PayloadWell(
                          label: switch (outcome) {
                            OxToolCallOutcome.denied ||
                            OxToolCallOutcome.rejected => '未执行原因',
                            OxToolCallOutcome.cancelled => '结束状态',
                            _ => outcome.isFailure ? '错误输出' : '执行结果',
                          },
                          content: output,
                          isError:
                              outcome.isFailure &&
                              outcome != OxToolCallOutcome.cancelled,
                        ),
                      ),
                    ),
                    if (followUp != null)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: _followUpButton(followUp),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

OxReminderRequest? _pendingReminder(OxToolCallTrace? trace) {
  final raw = trace?.reminderApprovalArguments;
  if (raw == null || raw.isEmpty) return null;
  try {
    final arguments = jsonDecode(raw);
    if (arguments is Map<String, dynamic>) {
      return OxScheduleReminderTool.parse(arguments);
    }
  } on FormatException {
    // 保留旧记录和不完整参数的通用预览。
  }
  return null;
}

bool _isFollowUp(OxToolCallTrace trace) =>
    trace.toolName == OxScheduleFollowUpTool.name && trace.mcpLabel.isEmpty;

OxFollowUpRequest? _pendingFollowUp(OxToolCallTrace trace) {
  try {
    final arguments = jsonDecode(trace.followUpApprovalArguments);
    if (arguments is Map<String, dynamic>) {
      return OxScheduleFollowUpTool.parse(arguments);
    }
  } on FormatException {
    return null;
  }
  return null;
}

class _ToolSummaryLayout extends StatelessWidget {
  const _ToolSummaryLayout({required this.summary, required this.terminal});

  static const terminalHitSize = 44.0;

  final Widget summary;
  final Widget? terminal;

  @override
  Widget build(BuildContext context) {
    final control = terminal;
    if (control == null) return summary;
    final t = OxThemeScope.of(context);
    final em = MediaQuery.textScalerOf(context)
        .scale(t.typography.body.fontSize ?? 14.5);
    return LayoutBuilder(
      builder: (context, constraints) {
        // 标题至少留四个字宽；更窄时把终端操作移到下一行。
        final fixedWidth =
            terminalHitSize +
            t.components.iconSm * 2 +
            t.spacing.md * 2 +
            t.spacing.sm * 2 +
            t.spacing.xs * 3;
        if (constraints.maxWidth < fixedWidth + 4 * em) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              summary,
              Align(alignment: AlignmentDirectional.centerEnd, child: control),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: summary),
            control,
          ],
        );
      },
    );
  }
}

class _ScheduleApprovalPreview extends StatelessWidget {
  const _ScheduleApprovalPreview({
    required this.title,
    required this.timeLabel,
    required this.details,
  });

  final String title, timeLabel;
  final List<String> details;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final body = t.typography.body.copyWith(color: c.contentPrimary);
    final timeInk = MediaQuery.highContrastOf(context)
        ? c.contentPrimary
        : c.contentSecondary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surfaceSubtle,
        borderRadius: t.radius.chipBorderRadius,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: sp.sm, vertical: sp.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: body.copyWith(fontWeight: FontWeight.w600)),
            SizedBox(height: sp.xxs),
            Text(timeLabel, style: t.typography.label.copyWith(color: timeInk)),
            for (final detail in details) ...[
              SizedBox(height: sp.xs),
              Text(detail, style: body),
            ],
          ],
        ),
      ),
    );
  }
}

class _PayloadWell extends StatefulWidget {
  const _PayloadWell({
    super.key,
    required this.label,
    required this.content,
    this.isError = false,
  });

  final String label;
  final String content;
  final bool isError;

  @override
  State<_PayloadWell> createState() => _PayloadWellState();
}

class _PayloadWellState extends State<_PayloadWell> {
  static const _previewLines = 3;
  static const _previewCharacters = 320;
  GlobalKey<_PayloadReaderState>? _reader;

  @override
  void didUpdateWidget(_PayloadWell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reader = _reader;
    if (reader == null || oldWidget.content == widget.content) return;
    // 阅读面板在独立的路由中，工具卡完成本帧构建后再交付新内容。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(_reader, reader)) {
        reader.currentState?.updateContent(widget.content);
      }
    });
  }

  Future<void> _read() async {
    if (_reader != null) return;
    final reader = GlobalKey<_PayloadReaderState>();
    final motion = OxMotionScope.of(context);
    OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    _reader = reader;
    try {
      await OxSheet.show<void>(
        context,
        trigger: context,
        title: '查看${widget.label}',
        bodyHandlesScroll: true,
        child: _PayloadReader(
          key: reader,
          label: widget.label,
          initialContent: widget.content,
        ),
      );
    } finally {
      _reader = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final highContrast = MediaQuery.highContrastOf(context);
    final secondaryInk = highContrast ? c.contentPrimary : c.contentSecondary;
    final motion = OxMotionScope.of(context);
    final content = widget.content.trim();
    final excerpt = content.characters.take(_previewCharacters).toString();

    return Semantics(
      button: true,
      label: '查看完整${widget.label}',
      onTap: _read,
      excludeSemantics: true,
      child: Material(
        color: widget.isError
            ? Color.alphaBlend(
                c.statusError.withValues(alpha: 0.05),
                c.surfaceSubtle,
              )
            : c.surfaceSubtle,
        borderRadius: t.radius.chipBorderRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _read,
          splashFactory: motion.isReduced ? NoSplash.splashFactory : null,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: sp.sm, vertical: sp.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.label,
                        style: t.typography.label.copyWith(
                          fontWeight: FontWeight.w600,
                          color: widget.isError && !highContrast
                              ? c.statusError
                              : secondaryInk,
                        ),
                      ),
                    ),
                    SizedBox(width: sp.xs),
                    Icon(
                      Icons.open_in_full_rounded,
                      size: t.components.iconSm,
                      color: secondaryInk,
                    ),
                  ],
                ),
                SizedBox(height: sp.xxs),
                Text(
                  excerpt.length < content.length ? '$excerpt…' : excerpt,
                  style: t.typography.mono.copyWith(
                    height: 1.4,
                    color: c.contentPrimary,
                  ),
                  maxLines: _previewLines,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PayloadReader extends StatefulWidget {
  const _PayloadReader({
    super.key,
    required this.label,
    required this.initialContent,
  });

  final String label;
  final String initialContent;

  @override
  State<_PayloadReader> createState() => _PayloadReaderState();
}

class _PayloadReaderState extends State<_PayloadReader> {
  late String _raw = widget.initialContent;
  late String _text = _formatForReading(_raw);

  void updateContent(String raw) {
    if (raw == _raw || raw.trim().isEmpty) return;
    setState(() {
      _raw = raw;
      _text = _formatForReading(raw);
    });
  }

  static String _formatForReading(String raw) {
    if (raw.length > OxTextPassage.pageLength) return raw;
    final trimmed = raw.trim();
    if ((trimmed.startsWith('{') && trimmed.endsWith('}')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      try {
        return const JsonEncoder.withIndent('  ').convert(jsonDecode(trimmed));
      } on FormatException {
        return raw;
      }
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) => OxToolPayloadReader(
    label: widget.label,
    rawContent: _raw,
    displayText: _text,
  );
}

/// 分段阅读工具记录，复制时保留原始文本。
class OxToolPayloadReader extends StatelessWidget {
  const OxToolPayloadReader({
    super.key,
    required this.label,
    required this.rawContent,
    this.displayText,
    this.initialOffset = 0,
  });

  final String label;
  final String rawContent;
  final String? displayText;
  final int initialOffset;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final ink = MediaQuery.highContrastOf(context)
        ? c.contentPrimary
        : c.contentSecondary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.surfaceSubtle,
              borderRadius: t.radius.controlBorderRadius,
            ),
            child: Padding(
              padding: EdgeInsets.all(sp.sm),
              child: OxExcerptReader(
                text: displayText ?? rawContent,
                style: t.typography.mono.copyWith(
                  height: 1.5,
                  color: c.contentPrimary,
                ),
                searchLabel: '查找$label',
                initialOffset: initialOffset,
              ),
            ),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: SizedBox.square(
            dimension: t.components.buttonMinHeight,
            child: Tooltip(
              message: '复制原文',
              excludeFromSemantics: true,
              child: OxCopyFeedbackButton.clipboard(
                textToCopy: rawContent,
                semanticLabel: '复制原文',
                badgeBackgroundColor: c.contentPrimary,
                badgeTextColor: c.surface,
                idleIcon: Icon(
                  Icons.content_copy_rounded,
                  size: t.components.iconSm,
                  color: ink,
                ),
                copiedIcon: Icon(
                  Icons.check_rounded,
                  size: t.components.iconSm,
                  color: c.statusSuccess,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
