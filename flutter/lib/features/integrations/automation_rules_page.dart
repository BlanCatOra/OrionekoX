import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'workflow_policy_sheet.dart';

import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

class AutomationRulesPage extends StatelessWidget {
  const AutomationRulesPage({super.key, required this.runtime, this.openChat});
  final void Function(OxChatTaskRef)? openChat;
  final OxWorkflowRuntime runtime;

  String _owner(String agent, String? session) {
    final name =
        runtime.chat.appProviders?.activeAgentById(agent)?.name ??
        (agent.isEmpty ? '旧版未记录 Agent' : agent);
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
    var minutes = original?.minutes ?? 0;
    var enabled = original?.enabled ?? true;
    String? error;
    await OxSheet.show<void>(
      context,
      title: original == null ? '新建自动化规则' : '编辑自动化规则',
      child: OxModalControllers(
        create: () => [
          TextEditingController(text: original?.name),
          TextEditingController(text: original?.prompt),
        ],
        builder: (_, ctrls) => StatefulBuilder(
          builder: (ctx, update) {
            final sp = OxThemeScope.of(ctx).spacing;
            final times = <(OxWorkflowTrigger, int), String>{
              (OxWorkflowTrigger.manual, 0): '手动触发',
              (OxWorkflowTrigger.startup, 0): '启动应用时',
              (OxWorkflowTrigger.daily, 540): '每日 09:00',
              (OxWorkflowTrigger.daily, 1260): '每日 21:00',
              (OxWorkflowTrigger.interval, 30): '每 30 分钟',
              (OxWorkflowTrigger.interval, 60): '每小时',
              (OxWorkflowTrigger.interval, 360): '每 6 小时',
            };
            if (original != null) {
              times.putIfAbsent((
                original.trigger,
                original.minutes,
              ), () => original.schedule);
            }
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
                OxChoiceChipGroup<(OxWorkflowTrigger, int)>(
                  compact: true,
                  scrollable: false,
                  items: [
                    for (final entry in times.entries)
                      OxSegmentItem(value: entry.key, label: entry.value),
                  ],
                  selectedValue: (trigger, minutes),
                  onChanged: (v) => update(() {
                    trigger = v.$1;
                    minutes = v.$2;
                  }),
                ),
                if (trigger != OxWorkflowTrigger.manual)
                  OxListTile(
                    title: '启用自动触发',
                    showDivider: false,
                    trailing: OxSwitch(
                      value: enabled,
                      semanticLabel: '启用自动触发',
                      onChanged: (v) => update(() => enabled = v),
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
                      runtime.save(
                        original: original,
                        name: ctrls[0].text,
                        agent: selected.agentId,
                        session: selected.id,
                        prompt: ctrls[1].text,
                        trigger: trigger,
                        minutes: minutes,
                        enabled: enabled,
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
                  Material(
                    type: MaterialType.transparency,
                    child: ExpansionTile(
                      key: PageStorageKey(run.id),
                      initiallyExpanded: run.id == runs.first.id,
                      title: Text(
                        rule == null
                            ? '${run.name} · ${run.status.label}'
                            : run.status.label,
                      ),
                      subtitle: Text(
                        _time(run.endedMs ?? run.startedMs ?? run.createdMs),
                      ),
                      childrenPadding: const EdgeInsets.all(12),
                      expandedAlignment: Alignment.centerLeft,
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          run.session == null
                              ? '旧版会话未记录'
                              : _owner(run.agent, run.session),
                        ),
                        Text(switch (run.trigger) {
                          'manual' => '手动运行',
                          'startup' => '启动触发',
                          'daily' => '每日定时',
                          'interval' => '间隔定时',
                          _ => '旧版记录',
                        }),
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
                              Navigator.of(ctx).pop();
                              openChat!(task);
                            },
                          ),
                        if (run.status.active)
                          OxButton(
                            label: '取消运行',
                            tone: OxButtonTone.secondary,
                            onPressed: () =>
                                _action(ctx, () => runtime.cancel(run.id)),
                          ),
                      ],
                    ),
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
      final rules = runtime.store.rules();
      final open = {for (final run in runtime.store.openRuns()) run.rule: run};
      final sp = OxThemeScope.of(ctx).spacing;
      return OxPageScaffold(
        title: '自动化规则',
        trailing: OxButton(
          label: '新建',
          icon: Icons.add_rounded,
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
                  : '自动运行已关闭，可手动运行规则。',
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
            OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    rule.name.isEmpty ? '旧版规则' : rule.name,
                    style: OxThemeScope.of(ctx).typography.label,
                  ),
                  Text(_owner(rule.agent, rule.session)),
                  Text(
                    '${rule.schedule}${!rule.enabled && rule.trigger != OxWorkflowTrigger.manual ? ' · 已暂停' : ''}',
                  ),
                  if (rule.nextMs != null &&
                      rule.enabled &&
                      runtime.automation.policy.enabled &&
                      runtime.automation.policy.allowChat &&
                      rule.session != null)
                    Text('下次 ${_time(rule.nextMs)}'),
                  SizedBox(height: sp.sm),
                  Text(
                    rule.prompt,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (open[rule.id] case final run?) Text(run.status.label),
                  SizedBox(height: sp.sm),
                  Wrap(
                    spacing: sp.xs,
                    runSpacing: sp.xs,
                    children: [
                      if (open[rule.id] case final run?)
                        OxButton(
                          label: '取消运行',
                          size: OxButtonSize.compact,
                          onPressed: () =>
                              _action(ctx, () => runtime.cancel(run.id)),
                        )
                      else
                        OxButton(
                          label: rule.session == null ? '绑定会话' : '立即运行',
                          size: OxButtonSize.compact,
                          onPressed: () => rule.session == null
                              ? _edit(ctx, rule)
                              : _action(ctx, () => runtime.start(rule.id)),
                        ),
                      OxButton(
                        label: '运行记录',
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        onPressed: () => _history(ctx, rule),
                      ),
                      OxButton(
                        label: '编辑',
                        tone: OxButtonTone.ghost,
                        size: OxButtonSize.compact,
                        onPressed: () => _edit(ctx, rule),
                      ),
                      OxButton(
                        label: '删除',
                        tone: OxButtonTone.ghost,
                        size: OxButtonSize.compact,
                        onPressed: () async {
                          final ok = await OxDialog.confirm(
                            ctx,
                            title: '删除规则',
                            message: '删除「${rule.name}」并移出规则列表？',
                            confirmLabel: '删除',
                            destructive: true,
                          );
                          if (ok && ctx.mounted) {
                            _action(ctx, () => runtime.remove(rule));
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}
