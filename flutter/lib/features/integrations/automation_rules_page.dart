import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/tools/ox_agent_reading_tool.dart';
import 'package:orionekox/core/services/tools/ox_schedule_follow_up_tool.dart';
import 'package:orionekox/core/services/tools/ox_schedule_reminder_tool.dart';
import 'package:orionekox/core/services/workflows/ox_follow_up_source.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

import 'workflow_policy_sheet.dart';

part 'proactive_contact.dart';

String oxFollowUpCheckStatusLabel(OxWorkflowStatus status) => switch (status) {
  OxWorkflowStatus.queued => '等待检查',
  OxWorkflowStatus.running => '正在检查',
  _ => status.label,
};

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
  final ({String agentId, String id, bool isRun, String? originSessionId})?
  _focus;

  static const _leisureReadingName = '闲暇阅读';
  static const _leisureReadingPrompt =
      '用 agent_reading 列出自己的阅读资料，从可读条目中选一项，优先续读。'
      '逐页阅读工具返回的正文。读到末页后，结合实际内容写下感想并通过工具完成该项。'
      '未读完时保留可续读的进度。最后只留简短回执，说明材料、实际进度或遇到的问题。';

  static Future<void> showLeisureReadingPreset(
    BuildContext context, {
    required OxWorkflowRuntime runtime,
    String? agentId,
  }) =>
      AutomationRulesPage(runtime: runtime)
          ._edit(context, leisureReading: true, readingAgentId: agentId);

  static Future<void> showRunDetails(
    BuildContext context, {
    required OxWorkflowRuntime runtime,
    required String agentId,
    required String runId,
    void Function(OxChatTaskRef)? openChat,
  }) {
    final run = runtime.store.run(runId);
    final isFollowUp = run?.agent == agentId && run?.followUp != null;
    return OxSheet.show<void>(
      context,
      title: isFollowUp ? '检查记录' : '运行记录',
      child: AutomationRulesPage._focused(
        (agentId: agentId, id: runId, isRun: true, originSessionId: null),
        runtime: runtime,
        openChat: openChat,
      ),
    );
  }

  static Future<void> showRuleDetails(
    BuildContext context, {
    required OxWorkflowRuntime runtime,
    required String agentId,
    required String ruleId,
    String? originSessionId,
    void Function(OxChatTaskRef)? openChat,
  }) {
    final rule = runtime.store.rule(ruleId, includeDeleted: true);
    final owned = _matchesOwner(rule, agentId, originSessionId) ? rule : null;
    return OxSheet.show<void>(
      context,
      title: owned?.followUp != null
          ? '跟进计划'
          : (owned?.trigger == OxWorkflowTrigger.once ? '提醒详情' : '自动化规则'),
      child: AutomationRulesPage._focused(
        (
          agentId: agentId,
          id: ruleId,
          isRun: false,
          originSessionId: originSessionId,
        ),
        runtime: runtime,
        openChat: openChat,
      ),
    );
  }

  static bool _matchesOwner(
    OxWorkflowRule? rule,
    String agentId,
    String? originSessionId,
  ) =>
      rule != null &&
      rule.agent == agentId &&
      (originSessionId == null ||
          (rule.followUp != null && rule.session == originSessionId));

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

  Future<void> _createRule(BuildContext context) async {
    final kind = await OxSheet.show<String>(
      context,
      title: '新建自动化规则',
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            OxListTile(
              title: '自定义规则',
              leading: const Icon(Icons.tune_rounded),
              onTap: () => Navigator.pop(sheet, 'custom'),
            ),
            OxListTile(
              title: '主动联系',
              leading: const Icon(Icons.chat_bubble_outline_rounded),
              onTap: () => Navigator.pop(sheet, 'contact'),
            ),
            OxListTile(
              title: _leisureReadingName,
              leading: const Icon(Icons.auto_stories_outlined),
              showDivider: false,
              onTap: () => Navigator.pop(sheet, 'reading'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted || kind == null) return;
    if (kind == 'contact') {
      final chat = runtime.chat;
      final agents = {
        for (final s in chat.sessions)
          if (!s.usesDesktopSettings && chat.appProviders?.activeAgentById(s.agentId) != null)
            s.agentId: chat.appProviders!.activeAgentById(s.agentId)!.name,
      };
      final id = agents.length == 1 ? agents.keys.single :
          await showOxSearchPicker(context, title: '谁来联系我', choices: agents,
            selectedId: chat.activeSession.agentId, showIdentifiers: false,
            searchHint: '搜索 Agent', emptyLabel: '请先创建会话');
      if (context.mounted && id != null) await _contact(context, agentId: id);
    } else if (kind == 'reading') {
      await showLeisureReadingPreset(context, runtime: runtime);
    } else {
      await _edit(context);
    }
  }

  bool _canScheduleReading(OxChatSessionMeta session, String? agentId) {
    final providers = runtime.chat.appProviders;
    final agent = providers?.activeAgentById(session.agentId);
    if (providers == null ||
        agent == null ||
        (agentId != null && agentId != session.agentId) ||
        session.usesDesktopSettings ||
        providers.agentUsesHarness(agent) ||
        !agent.allowsAppToolCalls) {
      return false;
    }
    final provider = providers.resolveProviderForAgent(agent);
    final model = providers.resolveEffectiveModel(
      agentId: agent.id,
      modelOverride: session.modelOverride,
    );
    return provider != null &&
        provider.isConfigured &&
        model.isNotEmpty &&
        provider.toolChoice.trim().toLowerCase() != 'none' &&
        provider.capabilitiesForModel(model).supportsTools &&
        providers
            .toolsForAgent(agent, sessionId: session.id)
            .any(
              (tool) =>
                  tool.name == OxAgentReadingTool.name &&
                  tool.availableToWorkflow,
            );
  }

  Future<void> _edit(
    BuildContext context, {
    OxWorkflowRule? original,
    bool leisureReading = false,
    String? readingAgentId,
  }) async {
    final chat = runtime.chat;
    if (original?.trigger == OxWorkflowTrigger.idle) {
      await _contact(context, existing: original);
      return;
    }
    final followUp = original?.followUp;
    final title = followUp != null
        ? '编辑跟进'
        : leisureReading
        ? '安排闲暇阅读'
        : (original == null ? '新建自动化规则' : '编辑自动化规则');
    final choices = {
      for (final s in chat.sessions)
        if (leisureReading
            ? _canScheduleReading(s, readingAgentId)
            : (chat.appProviders?.activeAgentById(s.agentId) != null &&
                  (original == null ||
                      original.agent.isEmpty ||
                      original.agent == s.agentId)))
          s.id: s.agentId,
    };
    if (leisureReading && choices.isEmpty) {
      await OxSheet.show<void>(
        context,
        title: title,
        child: const Text('请先为 Agent 配置支持工具调用的 API 会话，并启用阅读工具。'),
      );
      return;
    }
    var session = leisureReading
        ? null
        : (original == null ? chat.activeSessionId : original.session);
    if (!choices.containsKey(session)) session = null;
    var trigger =
        original?.trigger ??
        (leisureReading ? OxWorkflowTrigger.daily : OxWorkflowTrigger.manual);
    final initialMinutes = original?.minutes ?? 0;
    final defaultClock = leisureReading ? '20:00' : '09:00';
    var enabled = original?.enabled ?? true;
    var publicationEnabled =
        trigger == OxWorkflowTrigger.artifactPublished && enabled;
    DateTime? reminderDay;
    TimeOfDay? reminderTime;
    var reminderSaved = false;
    String? error;
    await OxSheet.show<void>(
      context,
      title: title,
      child: OxModalControllers(
        create: () => [
          TextEditingController(
            text:
                original?.name ?? (leisureReading ? _leisureReadingName : null),
          ),
          TextEditingController(
            text:
                original?.prompt ??
                (leisureReading ? _leisureReadingPrompt : null),
          ),
          TextEditingController(
            text: original?.trigger == OxWorkflowTrigger.daily
                ? '${(initialMinutes ~/ 60).toString().padLeft(2, '0')}:${(initialMinutes % 60).toString().padLeft(2, '0')}'
                : defaultClock,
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
            final isReminder = trigger == OxWorkflowTrigger.once;
            final sessionLabel = isReminder ? '提醒会话' : '执行会话';
            final sessionAgent = choices[session];
            final nameLabel = followUp != null
                ? '跟进名称'
                : (isReminder ? '提醒名称' : '规则名称');
            final day = reminderDay;
            final time = reminderTime;
            String? scheduleIssue;
            if (isReminder ||
                (leisureReading && enabled && trigger == OxWorkflowTrigger.daily)) {
              final policy = runtime.automation.policy;
              scheduleIssue = policy.enabled && policy.allowChat
                  ? runtime.automation.scheduleError
                  : '请开启自动运行并允许自动写入会话。';
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OxTextField(
                  label: nameLabel,
                  controller: ctrls[0],
                ),
                SizedBox(height: sp.md),
                if (followUp != null) ...[
                  Text(_owner(original!.agent, original.session)),
                  SizedBox(height: sp.sm),
                  _followUpSourceDetails(ctx, followUp),
                ] else ...[
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: OxListTile(
                      title: sessionLabel,
                      subtitle: sessionAgent == null
                          ? '选择所属会话'
                          : _owner(sessionAgent, session),
                      showDivider: false,
                      showChevron: true,
                      onTap: () async {
                        final selected = await showOxSearchPicker(
                          ctx,
                          title: '选择$sessionLabel',
                          choices: {
                            for (final choice in choices.entries)
                              choice.key: _owner(choice.value, choice.key),
                          },
                          selectedId: session ?? '',
                          searchHint: '搜索会话',
                          emptyLabel: '没有匹配的会话',
                          showIdentifiers: false,
                        );
                        if (!ctx.mounted || selected == null) return;
                        update(() {
                          session = selected;
                          error = null;
                        });
                      },
                    ),
                  ),
                ],
                SizedBox(height: sp.md),
                Text(
                  followUp == null ? '触发时机' : '检查频率',
                  style: OxThemeScope.of(ctx).typography.label,
                ),
                SizedBox(height: sp.xs),
                OxChoiceChipGroup<OxWorkflowTrigger>(
                  compact: true,
                  scrollable: false,
                  items: [
                    if (followUp == null)
                      const OxSegmentItem(
                        value: OxWorkflowTrigger.manual,
                        label: '手动',
                      ),
                    if (!leisureReading && followUp == null)
                      const OxSegmentItem(
                        value: OxWorkflowTrigger.startup,
                        label: '启动时',
                      ),
                    const OxSegmentItem(
                      value: OxWorkflowTrigger.daily,
                      label: '每天',
                    ),
                    if (!leisureReading)
                      const OxSegmentItem(
                        value: OxWorkflowTrigger.interval,
                        label: '间隔',
                      ),
                    if (!leisureReading && followUp == null) ...[
                      if (original == null)
                        const OxSegmentItem(
                          value: OxWorkflowTrigger.once,
                          label: '一次性提醒',
                        ),
                      const OxSegmentItem(
                        value: OxWorkflowTrigger.artifactPublished,
                        label: '作品发布',
                      ),
                    ],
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
                if (isReminder) ...[
                  SizedBox(height: sp.sm),
                  OxListTile(
                    title: '提醒日期',
                    subtitle: day == null
                        ? '选择本地日期'
                        : '${day.year}年${day.month}月${day.day}日',
                    leading: const Icon(
                      Icons.calendar_today_outlined,
                      size: 18,
                    ),
                    showChevron: true,
                    onTap: () async {
                      final today = DateUtils.dateOnly(DateTime.now());
                      final selectedDay = await showDatePicker(
                        context: ctx,
                        firstDate: today,
                        lastDate: DateTime(9999, 12, 31),
                        initialDate: day == null || day.isBefore(today)
                            ? today
                            : day,
                        useRootNavigator: false,
                        helpText: '选择提醒日期',
                        cancelText: '取消',
                        confirmText: '确定',
                        fieldLabelText: '提醒日期',
                        errorFormatText: '请输入有效日期。',
                        errorInvalidText: '请选择今天或更晚的日期。',
                      );
                      if (ctx.mounted && selectedDay != null) {
                        update(() {
                          reminderDay = selectedDay;
                          error = null;
                        });
                      }
                    },
                  ),
                  OxListTile(
                    title: '提醒时间',
                    subtitle: time == null
                        ? '选择本地时间'
                        : MaterialLocalizations.of(
                            ctx,
                          ).formatTimeOfDay(time, alwaysUse24HourFormat: true),
                    leading: const Icon(Icons.schedule_rounded, size: 18),
                    showDivider: false,
                    showChevron: true,
                    onTap: () async {
                      final selectedTime = await showTimePicker(
                        context: ctx,
                        initialTime: time ?? TimeOfDay.now(),
                        useRootNavigator: false,
                        helpText: '选择提醒时间',
                        cancelText: '取消',
                        confirmText: '确定',
                        hourLabelText: '小时',
                        minuteLabelText: '分钟',
                        errorInvalidText: '请输入有效时间。',
                        builder: (picker, child) => MediaQuery(
                          data: MediaQuery.of(picker)
                              .copyWith(alwaysUse24HourFormat: true),
                          child: child!,
                        ),
                      );
                      if (ctx.mounted && selectedTime != null) {
                        update(() {
                          reminderTime = selectedTime;
                          error = null;
                        });
                      }
                    },
                  ),
                ],
                if (trigger == OxWorkflowTrigger.daily ||
                    trigger == OxWorkflowTrigger.interval) ...[
                  SizedBox(height: sp.sm),
                  if (trigger == OxWorkflowTrigger.daily)
                    OxTextField(
                      label: '本地时间',
                      hint: defaultClock,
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
                if (followUp == null &&
                    !isReminder &&
                    trigger != OxWorkflowTrigger.manual)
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
                if (scheduleIssue != null)
                  OxListTile(
                    title: '自动运行设置',
                    subtitle: scheduleIssue,
                    showDivider: false,
                    showChevron: true,
                    onTap: () async {
                      FocusManager.instance.primaryFocus?.unfocus();
                      await showWorkflowPolicy(ctx, runtime);
                      if (ctx.mounted) update(() {});
                    },
                  ),
                if (followUp == null) ...[
                  SizedBox(height: sp.md),
                  OxTextField(
                    label: isReminder ? '提醒内容' : '执行指令',
                    controller: ctrls[1],
                    maxLines: 3,
                  ),
                ],
                if (error != null) ...[
                  SizedBox(height: sp.sm),
                  Text(
                    error!,
                    style: TextStyle(
                      color: OxThemeScope.of(ctx).colors.statusError,
                    ),
                  ),
                ],
                SizedBox(height: sp.md),
                OxButton(
                  label: followUp != null
                      ? '保存跟进'
                      : (isReminder ? '安排提醒' : '保存规则'),
                  tone: OxButtonTone.tintedCapsule,
                  expanded: true,
                  onPressed: () {
                    if (isReminder && reminderSaved) return;
                    final selected = followUp == null
                        ? session
                        : original!.session;
                    final agentId = followUp == null
                        ? choices[selected]
                        : original!.agent;
                    final prompt = followUp == null
                        ? ctrls[1].text
                        : original!.prompt;
                    if (selected == null ||
                        agentId == null ||
                        (followUp == null && prompt.trim().isEmpty)) {
                      update(
                        () => error = followUp != null
                            ? '所属会话已不可用。'
                            : isReminder
                            ? '请选择提醒会话并填写提醒内容。'
                            : '请选择执行会话并填写指令。',
                      );
                      return;
                    }
                    if (leisureReading &&
                        !chat.sessions.any(
                          (s) =>
                              s.id == selected &&
                              s.agentId == agentId &&
                              _canScheduleReading(s, readingAgentId),
                        )) {
                      update(() => error = '会话配置已变化，请检查 API 模型和阅读工具权限。');
                      return;
                    }
                    try {
                      if (isReminder) {
                        if (day == null || time == null) {
                          update(() => error = '请选择提醒日期和时间。');
                          return;
                        }
                        final at = DateTime(
                          day.year,
                          day.month,
                          day.day,
                          time.hour,
                          time.minute,
                        );
                        if (at.day != day.day ||
                            at.hour != time.hour ||
                            at.minute != time.minute) {
                          update(() => error = '所选本地时间不存在，请重新选择。');
                          return;
                        }
                        if (!at.isAfter(DateTime.now())) {
                          update(() => error = '提醒时间需要晚于当前时间。');
                          return;
                        }
                        runtime.scheduleOnce(
                          name: ctrls[0].text,
                          agent: agentId,
                          session: selected,
                          prompt: prompt,
                          at: at,
                        );
                        reminderSaved = true;
                        Navigator.of(ctx).pop();
                        return;
                      }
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
                        if (followUp != null &&
                            value > OxScheduleFollowUpTool.maxIntervalMinutes) {
                          update(
                            () => error =
                                '请输入 1 至 ${OxScheduleFollowUpTool.maxIntervalMinutes} 之间的分钟数。',
                          );
                          return;
                        }
                        minutes = value;
                      }
                      runtime.save(
                        original: original,
                        name: ctrls[0].text,
                        agent: agentId,
                        session: selected,
                        prompt: prompt,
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
    final isFollowUp = rule?.followUp != null;
    return OxSheet.show<void>(
      context,
      title: rule == null
          ? '全部运行记录'
          : '${isFollowUp ? '检查记录' : '运行记录'} · ${rule.name}',
      child: StatefulBuilder(
        builder: (ctx, update) => ListenableBuilder(
          listenable: runtime,
          builder: (ctx, _) {
            final page = runtime.store.history(rule?.id, limit: limit + 1);
            final runs = page.take(limit).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (runs.isEmpty) Text(isFollowUp ? '尚无检查记录。' : '尚无运行记录。'),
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
                    label: isFollowUp ? '更早的检查记录' : '更早的运行记录',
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
  }) {
    final isReminder = run.trigger == OxWorkflowTrigger.once.name;
    final followUp = run.followUp;
    final status = followUp == null
        ? run.status.label
        : oxFollowUpCheckStatusLabel(run.status);
    final storedRule = isReminder
        ? runtime.store.rule(run.rule, includeDeleted: true)
        : null;
    final rule = storedRule?.agent == run.agent ? storedRule : null;
    final canCancelReminder =
        rule != null && run.status == OxWorkflowStatus.queued;
    return Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        key: PageStorageKey(run.id),
        initiallyExpanded: expanded,
        title: Text(showName ? '${run.name} · $status' : status),
        subtitle: Text(_time(run.endedMs ?? run.startedMs ?? run.createdMs)),
        childrenPadding: const EdgeInsets.all(12),
        expandedAlignment: Alignment.centerLeft,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            run.session == null ? '旧版会话未记录' : _owner(run.agent, run.session),
          ),
          Text(switch ((run.trigger, followUp != null)) {
            ('manual', true) => '手动检查',
            ('daily', true) => '每日检查',
            ('interval', true) => '间隔检查',
            ('manual', _) => '手动运行',
            ('startup', _) => '启动触发',
            ('daily', _) => '每日定时',
            ('interval', _) => '间隔定时',
            ('artifactPublished', _) => '作品发布触发',
            ('once', _) => '一次性提醒',
            _ => '旧版记录',
          }),
          if (followUp != null) _followUpSourceDetails(context, followUp),
          if (rule?.onceAtMs case final original?)
            Text('原定时间 ${_reminderTime(original)}'),
          if (_reminderDeferral(rule) case final deferral?) Text(deferral),
          if (isReminder && run.startedMs != null)
            Text('实际开始时间 ${_reminderTime(run.startedMs)}'),
          if (run.publication case final event?)
            Text('作品「${event.name}」 · ${_time(event.publishedAtMs)}'),
          if (isReminder && run.prompt != null) const Text('提醒内容'),
          if (followUp == null && run.prompt != null)
            SelectableText(run.prompt!),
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
              label: canCancelReminder
                  ? '取消提醒'
                  : (followUp == null ? '取消运行' : '取消检查'),
              tone: OxButtonTone.secondary,
              onPressed: canCancelReminder
                  ? () => _confirmRemoval(context, rule)
                  : () => _action(context, () => runtime.cancel(run.id)),
            ),
        ],
      ),
    );
  }

  Future<void> _ruleActions(
    BuildContext context,
    OxWorkflowRule rule, {
    bool canEdit = true,
  }) async {
    final isFollowUp = rule.followUp != null;
    final action = await OxSheet.show<String>(
      context,
      title: rule.name.isEmpty ? '规则操作' : rule.name,
      trigger: context,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canEdit)
              OxListTile(
                leading: const Icon(Icons.edit_outlined),
                title: isFollowUp ? '编辑跟进' : '编辑规则',
                onTap: () => Navigator.pop(sheet, 'edit'),
              ),
            OxListTile(
              leading: const Icon(Icons.delete_outline),
              title: isFollowUp ? '删除跟进' : '删除规则',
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
      await _edit(context, original: rule);
      return;
    }
    await _confirmRemoval(context, rule);
  }

  Future<void> _confirmRemoval(
    BuildContext context,
    OxWorkflowRule rule,
  ) async {
    final isReminder = rule.trigger == OxWorkflowTrigger.once;
    final isFollowUp = rule.followUp != null;
    final confirmed = await OxDialog.confirm(
      context,
      title: isReminder ? '取消提醒' : (isFollowUp ? '删除跟进' : '删除规则'),
      message: isFollowUp
          ? '删除「${rule.name}」并停止定时检查？'
          : (isReminder ? '取消「${rule.name}」？' : '删除「${rule.name}」？'),
      confirmLabel: isReminder ? '取消提醒' : (isFollowUp ? '删除跟进' : '删除'),
      cancelLabel: isReminder ? '保留提醒' : '取消',
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    _action(context, () {
      if (!isReminder) {
        runtime.remove(rule);
        return;
      }
      final current = runtime.store.rule(rule.id);
      if (current == null) return;
      final latest = runtime.store.history(rule.id, limit: 1).firstOrNull;
      if (latest != null && latest.status != OxWorkflowStatus.queued) {
        throw StateError('提醒状态已变化，请查看运行记录。');
      }
      runtime.remove(current);
      OxToast.show(context, '提醒已取消。');
    });
  }

  Widget _followUpSourceDetails(BuildContext context, OxFollowUpSource source) {
    final theme = OxThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          source.url == null ? '共享工作区' : '网页',
          style: theme.typography.label,
        ),
        SelectableText(source.display, style: theme.typography.body),
        SizedBox(height: theme.spacing.xs),
        if (source.contains case final keyword?)
          SelectableText('检查含「$keyword」的行（区分大小写）', style: theme.typography.body)
        else
          Text('检查正文变化', style: theme.typography.body),
      ],
    );
  }

  bool get _canAutoRun =>
      runtime.automation.policy.enabled && runtime.automation.policy.allowChat;

  String _followUpNextCheck(OxWorkflowRule rule) {
    if (!rule.enabled) return '已暂停';
    if (!_canAutoRun) return '自动运行已关闭';
    final next = rule.nextMs;
    if (next == null || next <= DateTime.now().millisecondsSinceEpoch) {
      return '等待调度';
    }
    return '下次检查 ${_reminderTime(next)}';
  }

  Widget _followUpListEntry(
    BuildContext context,
    OxWorkflowRule rule,
    OxWorkflowRun? active,
  ) => OxCard(
    key: ValueKey(rule.id),
    padding: EdgeInsets.zero,
    child: OxListTile(
      title: rule.name,
      wrapTitle: true,
      subtitle: active == null
          ? _followUpNextCheck(rule)
          : oxFollowUpCheckStatusLabel(active.status),
      leading: const Icon(Icons.update_rounded),
      subtitleMaxLines: null,
      showDivider: false,
      showChevron: true,
      onTap: () => showRuleDetails(
        context,
        runtime: runtime,
        agentId: rule.agent,
        ruleId: rule.id,
        openChat: openChat,
      ),
    ),
  );

  Widget _followUpRuleCard(
    BuildContext context,
    OxWorkflowRule rule,
    OxFollowUpSource source,
    OxWorkflowRun? active, {
    required bool deleted,
  }) {
    final theme = OxThemeScope.of(context);
    final sp = theme.spacing;
    final canChange =
        !deleted &&
        runtime.chat.appProviders?.activeAgentById(rule.agent) != null &&
        runtime.chat.sessions.any(
          (session) =>
              session.id == rule.session && session.agentId == rule.agent,
        );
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
                    Text(rule.name, style: theme.typography.cardTitle),
                    SizedBox(height: sp.xs),
                    Text(
                      _owner(rule.agent, rule.session),
                      style: theme.typography.bodyMuted,
                    ),
                  ],
                ),
              ),
              if (!deleted)
                Builder(
                  builder: (anchor) => OxIconButton(
                    icon: Icons.more_horiz,
                    semanticLabel: '跟进计划操作',
                    tooltip: '跟进计划操作',
                    onPressed: () =>
                        _ruleActions(anchor, rule, canEdit: canChange),
                  ),
                ),
            ],
          ),
          SizedBox(height: sp.md),
          _followUpSourceDetails(context, source),
          SizedBox(height: sp.md),
          Text(rule.schedule, style: theme.typography.bodyMuted),
          Text(
            deleted ? '已删除' : _followUpNextCheck(rule),
            style: theme.typography.bodyMuted,
          ),
          if (active != null)
            Semantics(
              liveRegion: true,
              child: Text(
                oxFollowUpCheckStatusLabel(active.status),
                style: theme.typography.body,
              ),
            ),
          SizedBox(height: sp.sm),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.xs,
            children: [
              if (active != null)
                OxButton(
                  label: '取消检查',
                  icon: Icons.stop_rounded,
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: () =>
                      _action(context, () => runtime.cancel(active.id)),
                )
              else if (canChange && rule.enabled)
                OxButton(
                  label: '立即检查',
                  icon: Icons.play_arrow_rounded,
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: () =>
                      _action(context, () => runtime.start(rule.id)),
                ),
              if (canChange)
                OxButton(
                  label: rule.enabled ? '暂停跟进' : '恢复跟进',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () => _action(
                    context,
                    () => runtime.save(
                      original: rule,
                      name: rule.name,
                      agent: rule.agent,
                      session: rule.session,
                      prompt: rule.prompt,
                      trigger: rule.trigger,
                      minutes: rule.minutes,
                      enabled: !rule.enabled,
                    ),
                  ),
                ),
              OxButton(
                label: '检查记录',
                icon: Icons.history_rounded,
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: () => _history(context, rule),
              ),
              if (canChange && rule.enabled && !_canAutoRun)
                OxButton(
                  label: '自动运行设置',
                  tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed: () => showWorkflowPolicy(context, runtime),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _ruleCard(
    BuildContext context,
    OxWorkflowRule rule,
    OxWorkflowRun? active,
    OxWorkflowStatus? last,
  ) {
    final theme = OxThemeScope.of(context);
    final sp = theme.spacing;
    final isReminder = rule.trigger == OxWorkflowTrigger.once;
    final canCancelReminder =
        isReminder &&
        last == null &&
        (active == null || active.status == OxWorkflowStatus.queued);
    final canBind =
        rule.agent.isEmpty ||
        runtime.chat.appProviders?.activeAgentById(rule.agent) != null;
    final schedule = isReminder
        ? '原定时间 ${_reminderTime(rule.onceAtMs)}'
        : rule.enabled || rule.trigger == OxWorkflowTrigger.manual
        ? rule.schedule
        : '${rule.schedule} · 已暂停';
    final deferral = isReminder ? _reminderDeferral(rule)
        : rule.trigger == OxWorkflowTrigger.idle && rule.enabled && active == null
        ? _contactNext(rule) : null;
    final status = active?.status ?? last;
    final statusLabel = switch (status) {
      final status? when isReminder || active != null => status.label,
      final status? => '上次运行 · ${status.label}',
      null when isReminder => _reminderScheduleStatus(rule),
      null => '',
    };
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
              if (!isReminder)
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
          if (isReminder) Text('提醒内容', style: theme.typography.label),
          if (isReminder && _focus != null)
            SelectableText(rule.prompt, style: theme.typography.body)
          else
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
                  child: statusLabel.isEmpty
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
          if (deferral != null)
            Text(deferral, style: theme.typography.bodyMuted),
          SizedBox(height: sp.sm),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.xs,
            children: [
              if (canCancelReminder)
                OxButton(
                  label: '取消提醒',
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: () => _confirmRemoval(context, rule),
                )
              else if (active != null)
                OxButton(
                  label: '取消运行',
                  icon: Icons.stop_rounded,
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: () =>
                      _action(context, () => runtime.cancel(active.id)),
                )
              else if (rule.trigger == OxWorkflowTrigger.idle)
                OxButton(
                  label: '联系设置',
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: () => _contact(context, existing: rule),
                )
              else if (!isReminder)
                OxButton(
                  label: rule.session == null ? '绑定会话' : '立即运行',
                  icon: rule.session == null
                      ? Icons.link_rounded
                      : Icons.play_arrow_rounded,
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: canBind
                      ? () => rule.session == null
                            ? _edit(context, original: rule)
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

  String _reminderScheduleStatus(OxWorkflowRule rule) {
    final policy = runtime.automation.policy;
    if (!rule.enabled ||
        rule.nextMs == null ||
        !policy.enabled ||
        !policy.allowChat) {
      return '已暂停';
    }
    return rule.nextMs == rule.onceExpiresMs ? '等待调度' : '已安排';
  }

  String? _reminderDeferral(OxWorkflowRule? rule) {
    final next = rule?.nextMs;
    if (next == null || next == rule?.onceAtMs) return null;
    final time = _reminderTime(next);
    return next == rule?.onceExpiresMs ? '提醒有效至 $time' : '顺延至 $time';
  }

  String _reminderTime(int? ms) => ms == null
      ? '时间未记录'
      : oxReminderTimeLabel(DateTime.fromMillisecondsSinceEpoch(ms));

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
        if (focus.originSessionId case final origin?) {
          if (!runtime.chat.sessions.any(
            (session) =>
                session.id == origin && session.agentId == focus.agentId,
          )) {
            return const Text('跟进计划不可用。');
          }
        }
        final live = runtime.store.rule(focus.id);
        final saved =
            live ?? runtime.store.rule(focus.id, includeDeleted: true);
        if (saved != null &&
            _matchesOwner(saved, focus.agentId, focus.originSessionId)) {
          if (saved.followUp case final source?) {
            return _followUpRuleCard(
              ctx,
              saved,
              source,
              open[saved.id],
              deleted: live == null,
            );
          }
          if (live != null) {
            return _ruleCard(ctx, live, open[live.id], latest[live.id]);
          }
        }
        if (live == null && focus.originSessionId == null) {
          final run = runtime.store.history(focus.id, limit: 1).firstOrNull;
          if (run != null &&
              run.agent == focus.agentId &&
              run.trigger == OxWorkflowTrigger.once.name) {
            return _runRecord(ctx, run, showName: true, expanded: true);
          }
        }
        return Text(focus.originSessionId == null ? '规则不可用。' : '跟进计划不可用。');
      }
      final rules = runtime.store.rules();
      final sp = OxThemeScope.of(ctx).spacing;
      return OxPageScaffold(
        title: '自动化规则',
        trailing: OxButton(
          label: '新建',
          icon: Icons.add_rounded,
          tone: OxButtonTone.tintedCapsule,
          size: OxButtonSize.compact,
          onPressed: () => _createRule(ctx),
        ),
        children: [
          if (runtime.storageError case final String error) Text(error),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: '自动运行设置',
                  subtitle:
                      runtime.automation.policy.enabled &&
                          runtime.automation.policy.allowChat
                      ? (Platform.isAndroid
                            ? '已启用 · 系统调度'
                            : '已启用 · 应用运行时')
                      : runtime.store.scopedContacts > 0
                      ? '仅限单独开启的主动联系'
                      : '已关闭',
                  showDivider: runtime.store.hasHistory,
                  showChevron: true,
                  onTap: () => showWorkflowPolicy(ctx, runtime),
                ),
                if (runtime.store.hasHistory)
                  OxListTile(
                    title: '全部运行记录',
                    showChevron: true,
                    showDivider: false,
                    onTap: () => _history(ctx),
                  ),
              ],
            ),
          ),
          SizedBox(height: sp.md),
          if (runtime.automation.scheduleError case final String error) ...[
            OxListTile(
              title: error,
              wrapTitle: true,
              showDivider: false,
              trailing: OxButton(
                label: '重试调度',
                onPressed: () => runtime.automation.rearm(force: true),
              ),
            ),
            SizedBox(height: sp.md),
          ],
          if (rules.isEmpty) const OxCard(child: Text('暂无自动化规则')),
          for (final rule in rules) ...[
            if (rule.followUp != null)
              _followUpListEntry(ctx, rule, open[rule.id])
            else
              _ruleCard(ctx, rule, open[rule.id], latest[rule.id]),
            if (rule != rules.last) SizedBox(height: sp.sm),
          ],
        ],
      );
    },
  );
}
