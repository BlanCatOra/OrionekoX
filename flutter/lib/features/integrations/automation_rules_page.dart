import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

import 'workflow_policy_sheet.dart';

class AutomationRulesPage extends StatelessWidget {
  const AutomationRulesPage({super.key, required this.runtime, this.openChat})
    : _focus = null;

  const AutomationRulesPage._focused(
    this._focus, {
    required this.runtime,
    required this.openChat,
  });

  final void Function(OxChatTaskRef)? openChat;
  final OxWorkflowRuntime runtime;
  final ({String agentId, String id, bool isRun})? _focus;

  static Future<void> showRunDetails(
    BuildContext context, {
    required OxWorkflowRuntime runtime,
    required String agentId,
    required String runId,
    void Function(OxChatTaskRef)? openChat,
  }) => OxSheet.show<void>(
    context,
    title: '运行记录',
    child: AutomationRulesPage._focused(
      (agentId: agentId, id: runId, isRun: true),
      runtime: runtime,
      openChat: openChat,
    ),
  );

  static Future<void> showRuleDetails(
    BuildContext context, {
    required OxWorkflowRuntime runtime,
    required String agentId,
    required String ruleId,
    void Function(OxChatTaskRef)? openChat,
  }) => OxSheet.show<void>(
    context,
    title: '自动化规则',
    child: AutomationRulesPage._focused(
      (agentId: agentId, id: ruleId, isRun: false),
      runtime: runtime,
      openChat: openChat,
    ),
  );

  String _owner(String agent, String? session) {
    final name =
        runtime.chat.appProviders?.activeAgentById(agent)?.name ??
        (agent.isEmpty ? '旧版未记录 Agent' : 'Agent 不可用');
    final target = runtime.chat.sessions
        .where((s) => s.id == session && s.agentId == agent)
        .firstOrNull;
    return '$name · ${target?.title ?? (session == null ? '待绑定会话' : '原会话不可用')}';
  }

  void _action(BuildContext context, VoidCallback action) {
    try {
      action();
    } catch (error) {
      OxToast.show(
        context,
        error is StateError ? error.message : error.toString(),
      );
    }
  }

  Future<void> _edit(BuildContext context, [OxWorkflowRule? original]) async {
    final chat = runtime.chat;
    final choices = chat.sessions
        .where(
          (s) =>
              chat.appProviders?.activeAgentById(s.agentId) != null &&
              (original == null ||
                  original.agent.isEmpty ||
                  original.agent == s.agentId),
        )
        .toList();
    var session = original == null ? chat.activeSessionId : original.session;
    if (!choices.any((s) => s.id == session)) session = null;
    var trigger = original?.trigger ?? OxWorkflowTrigger.manual;
    final initialMinutes = original?.minutes ?? 0;
    var enabled = original?.enabled ?? true;
    var publicationEnabled =
        trigger == OxWorkflowTrigger.artifactPublished && enabled;
    String? error;
    await OxSheet.show<void>(
      context,
      title: original == null ? '新建自动化规则' : '编辑自动化规则',
      child: OxModalControllers(
        create: () => [
          TextEditingController(text: original?.name),
          TextEditingController(text: original?.prompt),
          TextEditingController(
            text: trigger == OxWorkflowTrigger.daily
                ? '${(initialMinutes ~/ 60).toString().padLeft(2, '0')}:${(initialMinutes % 60).toString().padLeft(2, '0')}'
                : '09:00',
          ),
          TextEditingController(
            text: trigger == OxWorkflowTrigger.interval
                ? initialMinutes.toString()
                : '30',
          ),
        ],
        builder: (_, ctrls) => StatefulBuilder(
          builder: (ctx, update) {
            final sp = OxThemeScope.of(ctx).spacing;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OxTextField(
                  label: '规则名称',
                  hint: '输入规则名称',
                  controller: ctrls[0],
                ),
                SizedBox(height: sp.md),
                Text('执行会话', style: OxThemeScope.of(ctx).typography.label),
                DropdownButton<String>(
                  isExpanded: true,
                  value: session,
                  hint: const Text('选择所属会话'),
                  items: [
                    for (final s in choices)
                      DropdownMenuItem(
                        value: s.id,
                        child: Text(
                          _owner(s.agentId, s.id),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => update(() => session = v),
                ),
                SizedBox(height: sp.md),
                Text('触发时机', style: OxThemeScope.of(ctx).typography.label),
                OxChoiceChipGroup<OxWorkflowTrigger>(
                  compact: true,
                  scrollable: false,
                  items: const [
                    OxSegmentItem(value: OxWorkflowTrigger.manual, label: '手动'),
                    OxSegmentItem(
                      value: OxWorkflowTrigger.startup,
                      label: '启动时',
                    ),
                    OxSegmentItem(value: OxWorkflowTrigger.daily, label: '每天'),
                    OxSegmentItem(
                      value: OxWorkflowTrigger.interval,
                      label: '间隔',
                    ),
                    OxSegmentItem(
                      value: OxWorkflowTrigger.artifactPublished,
                      label: '作品发布',
                    ),
                  ],
                  selectedValue: trigger,
                  onChanged: (value) => update(() {
                    trigger = value;
                    error = null;
                  }),
                ),
                if (trigger == OxWorkflowTrigger.artifactPublished) ...[
                  SizedBox(height: sp.sm),
                  const Text('所属会话发布作品，且来源回复完成后运行。同一份作品最多触发一条规则，24 小时后过期。'),
                ],
                if (trigger == OxWorkflowTrigger.daily ||
                    trigger == OxWorkflowTrigger.interval) ...[
                  SizedBox(height: sp.sm),
                  if (trigger == OxWorkflowTrigger.daily)
                    OxTextField(
                      label: '本地时间',
                      hint: '09:00',
                      key: const ValueKey('daily-time'),
                      controller: ctrls[2],
                      keyboardType: TextInputType.datetime,
                    )
                  else
                    OxTextField(
                      label: '间隔分钟数',
                      key: const ValueKey('interval-minutes'),
                      controller: ctrls[3],
                      keyboardType: TextInputType.number,
                    ),
                ],
                if (trigger != OxWorkflowTrigger.manual)
                  OxListTile(
                    title: '启用自动触发',
                    showDivider: false,
                    trailing: OxSwitch(
                      value: trigger == OxWorkflowTrigger.artifactPublished
                          ? publicationEnabled
                          : enabled,
                      semanticLabel: '启用自动触发',
                      onChanged: (v) => update(() {
                        if (trigger == OxWorkflowTrigger.artifactPublished) {
                          publicationEnabled = v;
                        } else {
                          enabled = v;
                        }
                      }),
                    ),
                  ),
                SizedBox(height: sp.md),
                OxTextField(
                  label: '执行指令',
                  hint: '写下要交给这个会话的任务',
                  controller: ctrls[1],
                  maxLines: 3,
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: OxThemeScope.of(ctx).colors.statusError,
                    ),
                  ),
                SizedBox(height: sp.md),
                OxButton(
                  label: '保存规则',
                  expanded: true,
                  onPressed: () {
                    final selected = choices
                        .where((s) => s.id == session)
                        .firstOrNull;
                    if (selected == null || ctrls[1].text.trim().isEmpty) {
                      update(() => error = '请选择执行会话并填写指令。');
                      return;
                    }
                    try {
                      var minutes = 0;
                      if (trigger == OxWorkflowTrigger.daily) {
                        final clock = RegExp(r'^([01]?\d|2[0-3])[:：]([0-5]\d)$')
                            .firstMatch(ctrls[2].text.trim());
                        if (clock == null) {
                          update(() => error = '请输入 00:00 至 23:59 的时间。');
                          return;
                        }
                        minutes =
                            int.parse(clock.group(1)!) * 60 +
                            int.parse(clock.group(2)!);
                      } else if (trigger == OxWorkflowTrigger.interval) {
                        final value = int.tryParse(ctrls[3].text.trim());
                        if (value == null || value < 1) {
                          update(() => error = '请输入至少 1 分钟的整数。');
                          return;
                        }
                        minutes = value;
                      }
                      runtime.save(
                        original: original,
                        name: ctrls[0].text,
                        agent: selected.agentId,
                        session: selected.id,
                        prompt: ctrls[1].text,
                        trigger: trigger,
                        minutes: minutes,
                        enabled: trigger == OxWorkflowTrigger.artifactPublished
                            ? publicationEnabled
                            : enabled,
                      );
                      Navigator.of(ctx).pop();
                    } catch (e) {
                      update(
                        () =>
                            error = e is StateError ? e.message : e.toString(),
                      );
                    }
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _history(BuildContext context, [OxWorkflowRule? rule]) {
    var limit = 20;
    return OxSheet.show<void>(
      context,
      title: rule == null ? '全部运行记录' : '运行记录 · ${rule.name}',
      child: StatefulBuilder(
        builder: (ctx, update) => ListenableBuilder(
          listenable: runtime,
          builder: (ctx, _) {
            final page = runtime.store.history(rule?.id, limit: limit + 1);
            final runs = page.take(limit).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (runs.isEmpty) const Text('尚无运行记录。'),
                if (rule != null && rule.legacyPreview.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SelectableText('旧版最近一次结果预览\n${rule.legacyPreview}'),
                  ),
                for (final run in runs)
                  _runRecord(
                    ctx,
                    run,
                    showName: rule == null,
                    expanded: run.id == runs.first.id,
                  ),
                if (page.length > limit)
                  OxButton(
                    label: '更早的运行记录',
                    tone: OxButtonTone.ghost,
                    onPressed: () => update(() => limit += 20),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _runRecord(
    BuildContext context,
    OxWorkflowRun run, {
    required bool showName,
    required bool expanded,
  }) => Material(
    type: MaterialType.transparency,
    child: ExpansionTile(
      key: PageStorageKey(run.id),
      initiallyExpanded: expanded,
      title: Text(
        showName ? '${run.name} · ${run.status.label}' : run.status.label,
      ),
      subtitle: Text(_time(run.endedMs ?? run.startedMs ?? run.createdMs)),
      childrenPadding: const EdgeInsets.all(12),
      expandedAlignment: Alignment.centerLeft,
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(run.session == null ? '旧版会话未记录' : _owner(run.agent, run.session)),
        Text(switch (run.trigger) {
          'manual' => '手动运行',
          'startup' => '启动触发',
          'daily' => '每日定时',
          'interval' => '间隔定时',
          'artifactPublished' => '作品发布触发',
          _ => '旧版记录',
        }),
        if (run.publication case final event?)
          Text('作品「${event.name}」 · ${_time(event.publishedAtMs)}'),
        if (run.prompt != null) SelectableText(run.prompt!),
        if (run.detail.isNotEmpty) SelectableText(run.detail),
        if (run.notice.isNotEmpty) Text(run.notice),
        if (run.result != null && run.result!.isNotEmpty)
          SelectableText(run.result!),
        if (run.status == OxWorkflowStatus.approval)
          const Text('请在所属会话中处理工具审批。'),
        if ((openChat == null ? null : runtime.chatTarget(run))
            case final task?)
          OxButton(
            label: '查看所属会话',
            tone: OxButtonTone.ghost,
            onPressed: () {
              Navigator.of(context).pop();
              openChat!(task);
            },
          ),
        if (run.status.active)
          OxButton(
            label: '取消运行',
            tone: OxButtonTone.secondary,
            onPressed: () => _action(context, () => runtime.cancel(run.id)),
          ),
      ],
    ),
  );

  Future<void> _ruleActions(BuildContext context, OxWorkflowRule rule) async {
    final action = await OxSheet.show<String>(
      context,
      title: rule.name.isEmpty ? '规则操作' : rule.name,
      trigger: context,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            OxListTile(
              leading: const Icon(Icons.edit_outlined),
              title: '编辑规则',
              onTap: () => Navigator.pop(sheet, 'edit'),
            ),
            OxListTile(
              leading: const Icon(Icons.delete_outline),
              title: '删除规则',
              destructive: true,
              showDivider: false,
              onTap: () => Navigator.pop(sheet, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    if (action == 'edit') {
      await _edit(context, rule);
      return;
    }
    final confirmed = await OxDialog.confirm(
      context,
      title: '删除规则',
      message: '删除「${rule.name}」？',
      confirmLabel: '删除',
      destructive: true,
    );
    if (confirmed && context.mounted) {
      _action(context, () => runtime.remove(rule));
    }
  }

  Widget _ruleCard(
    BuildContext context,
    OxWorkflowRule rule,
    OxWorkflowRun? active,
    OxWorkflowStatus? last,
  ) {
    final theme = OxThemeScope.of(context);
    final sp = theme.spacing;
    final canBind =
        rule.agent.isEmpty ||
        runtime.chat.appProviders?.activeAgentById(rule.agent) != null;
    final schedule = rule.enabled || rule.trigger == OxWorkflowTrigger.manual
        ? rule.schedule
        : '${rule.schedule} · 已暂停';
    final status = active?.status ?? last;
    final statusLabel = status == null
        ? ''
        : (active != null ? status.label : '上次运行 · ${status.label}');
    final statusTone = switch (status) {
      OxWorkflowStatus.succeeded => OxBadgeTone.success,
      OxWorkflowStatus.failed => OxBadgeTone.danger,
      OxWorkflowStatus.approval ||
      OxWorkflowStatus.interrupted => OxBadgeTone.warning,
      OxWorkflowStatus.running || OxWorkflowStatus.queued => OxBadgeTone.accent,
      _ => OxBadgeTone.neutral,
    };
    return OxCard(
      key: ValueKey(rule.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rule.name.isEmpty ? '旧版规则' : rule.name,
                      style: theme.typography.cardTitle,
                    ),
                    SizedBox(height: sp.xs),
                    Text(
                      _owner(rule.agent, rule.session),
                      style: theme.typography.bodyMuted,
                    ),
                  ],
                ),
              ),
              Builder(
                builder: (anchor) => OxIconButton(
                  icon: Icons.more_horiz,
                  semanticLabel: '规则操作',
                  tooltip: '规则操作',
                  onPressed: () => _ruleActions(anchor, rule),
                ),
              ),
            ],
          ),
          SizedBox(height: sp.md),
          Text(
            rule.prompt,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.typography.body,
          ),
          SizedBox(height: sp.md),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(schedule, style: theme.typography.bodyMuted),
              Semantics(
                liveRegion: true,
                child: AnimatedSwitcher(
                  duration: OxMotionScope.of(context)
                      .scale(OxMotionSpec.microDuration),
                  child: status == null
                      ? const SizedBox.shrink()
                      : OxBadge(
                          key: ValueKey(statusLabel),
                          label: statusLabel,
                          tone: statusTone,
                        ),
                ),
              ),
            ],
          ),
          SizedBox(height: sp.sm),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.xs,
            children: [
              if (active != null)
                OxButton(
                  label: '取消运行',
                  icon: Icons.stop_rounded,
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: () =>
                      _action(context, () => runtime.cancel(active.id)),
                )
              else
                OxButton(
                  label: rule.session == null ? '绑定会话' : '立即运行',
                  icon: rule.session == null
                      ? Icons.link_rounded
                      : Icons.play_arrow_rounded,
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: canBind
                      ? () => rule.session == null
                            ? _edit(context, rule)
                            : _action(context, () => runtime.start(rule.id))
                      : null,
                ),
              OxButton(
                label: '运行记录',
                icon: Icons.history_rounded,
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: () => _history(context, rule),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _time(int? ms) => ms == null
      ? '时间未记录'
      : DateTime.fromMillisecondsSinceEpoch(ms)
            .toLocal()
            .toString()
            .split('.')
            .first;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: runtime,
    builder: (ctx, _) {
      if (_focus case final focus? when focus.isRun) {
        final run = runtime.store.run(focus.id);
        return run == null || run.agent != focus.agentId
            ? const Text('运行记录不可用。')
            : _runRecord(ctx, run, showName: true, expanded: true);
      }
      final open = <String, OxWorkflowRun>{};
      for (final run in runtime.store.openRuns()) {
        if (run.status != OxWorkflowStatus.queued ||
            !open.containsKey(run.rule)) {
          open[run.rule] = run;
        }
      }
      final latest = runtime.store.latestStatuses();
      if (_focus case final focus?) {
        final rule = runtime.store.rule(focus.id);
        return rule == null || rule.agent != focus.agentId
            ? const Text('规则不可用。')
            : _ruleCard(ctx, rule, open[rule.id], latest[rule.id]);
      }
      final rules = runtime.store.rules();
      return OxPageScaffold(
        title: '自动化规则',
        trailing: OxButton(
          label: '新建',
          icon: Icons.add_rounded,
          tone: OxButtonTone.ghost,
          size: OxButtonSize.compact,
          onPressed: () => _edit(ctx),
        ),
        children: [
          if (runtime.storageError case final String error) Text(error),
          OxCard(
            padding: EdgeInsets.zero,
            child: OxListTile(
              title: '自动运行设置',
              subtitle:
                  runtime.automation.policy.enabled &&
                      runtime.automation.policy.allowChat
                  ? (Platform.isAndroid
                        ? '已启用 · Android 在到期后按系统调度运行'
                        : '已启用 · 应用运行期间按时执行')
                  : '已关闭',
              showDivider: false,
              showChevron: true,
              onTap: () => showWorkflowPolicy(ctx, runtime),
            ),
          ),
          if (runtime.automation.scheduleError case final String error)
            OxListTile(
              title: error,
              trailing: OxButton(
                label: '重试调度',
                onPressed: () => runtime.automation.rearm(force: true),
              ),
            ),

          if (runtime.store.hasHistory)
            OxListTile(
              title: '全部运行记录',
              showChevron: true,
              onTap: () => _history(ctx),
            ),
          if (rules.isEmpty) const OxCard(child: Text('暂无自动化规则')),
          for (final rule in rules)
            _ruleCard(ctx, rule, open[rule.id], latest[rule.id]),
        ],
      );
    },
  );
}
