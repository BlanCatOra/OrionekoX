part of 'automation_rules_page.dart';

const _contactPrompt =
    '想想我们上次聊到哪里了，挑一件还值得关心的小事，用你平时的口吻主动和我聊一两句。'
    '没有合适的话题就简单问候。别催我回复，也别猜测我正在做什么。';

class OxContactTile extends StatelessWidget {
  const OxContactTile({
    super.key,
    required this.runtime,
    required this.agentId,
  });
  final OxWorkflowRuntime runtime;
  final String agentId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: runtime,
    builder: (ctx, _) {
      final page = AutomationRulesPage(
        runtime: runtime,
        openChat: runtime.automation.openChat,
      );
      final rule = page._contactFor(agentId);
      return OxListTile(
        title: '主动联系',
        subtitle: rule == null
            ? '未开启'
            : rule.session != runtime.chat.activeSessionId
            ? page._owner(rule.agent, rule.session)
            : page._contactNext(rule),
        subtitleMaxLines: null,
        showChevron: true,
        showDivider: false,
        onTap: () => page._contact(ctx, agentId: agentId),
      );
    },
  );
}

extension _ContactSettings on AutomationRulesPage {
  OxWorkflowRule? _contactFor(String agent) {
    final matches = runtime.store.rules().where(
      (r) => r.trigger == OxWorkflowTrigger.idle && r.agent == agent,
    );
    return matches.where((r) => r.enabled).firstOrNull ?? matches.firstOrNull;
  }

  String _contactNext(OxWorkflowRule rule) {
    if (!rule.enabled) return '已暂停';
    if (!_canAutoRun) return '自动运行已关闭';
    if (runtime.automation.scheduleError != null) return '调度失败，请检查自动运行设置';
    final active = runtime.store
        .openRuns()
        .where((r) => r.rule == rule.id)
        .firstOrNull;
    if (active != null) return active.status.label;
    if (rule.nextMs == null) return '下次聊天后重新计时';
    final date = DateTime.fromMillisecondsSinceEpoch(rule.nextMs!);
    final p = runtime.automation.policy;
    if (p.quiet(date.hour)) {
      final later = DateTime(date.year, date.month,
          date.day + (date.hour >= p.quietEnd ? 1 : 0), p.quietEnd);
      return '免打扰后 · ${_reminderTime(later.millisecondsSinceEpoch)}';
    }
    final chat = runtime.chat;
    if (rule.session == chat.activeSessionId &&
        (chat.currentDraft.isNotEmpty || chat.pendingAttachments.isNotEmpty ||
            chat.currentQuote != null)) {
      return '正在编辑消息 · 联系会顺延';
    }
    return '预计 ${_reminderTime(rule.nextMs)}';
  }

  Future<void> _contact(
    BuildContext context, {
    OxWorkflowRule? existing,
    String? agentId,
  }) async {
    final chat = runtime.chat;
    final app = chat.appProviders;
    if (app == null) return;
    final agent = agentId ?? existing?.agent ?? chat.activeSession.agentId;
    final original = existing ?? _contactFor(agent);
    final choices = {
      for (final s in chat.sessions)
        if (s.agentId == agent && !s.usesDesktopSettings)
          s.id: _owner(agent, s.id),
    };
    var session =
        original?.session ??
        (choices.containsKey(chat.activeSessionId)
            ? chat.activeSessionId
            : choices.keys.firstOrNull ?? '');
    var enabled = original?.enabled ?? true;
    var minutes = original?.minutes ?? 240;
    const presets = {60: '1 小时', 240: '4 小时', 720: '12 小时', 1440: '1 天'};
    var custom = !presets.containsKey(minutes);
    String? error;
    final saved = await OxSheet.show<bool>(
      context,
      title: '主动联系',
      child: OxModalControllers(
        create: () => [
          TextEditingController(text: original?.prompt ?? _contactPrompt),
          TextEditingController(text: '$minutes'),
        ],
        builder: (_, fields) => StatefulBuilder(
          builder: (ctx, update) {
            final t = OxThemeScope.of(ctx);
            final sp = t.spacing;
            final p = runtime.automation.policy;
            final quiet = p.quietStart == p.quietEnd
                ? '全天可联系'
                : '${p.quietStart}:00–${p.quietEnd}:00 免打扰';
            final last = original == null
                ? null
                : runtime.store.history(original.id, limit: 1).firstOrNull;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OxCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      OxListTile(
                        title: '收件会话',
                        leading: const Icon(Icons.chat_bubble_outline_rounded),
                        subtitle: choices[session] ?? '请选择会话',
                        subtitleMaxLines: null,
                        showChevron: true,
                        onTap: () async {
                          final selected = await showOxSearchPicker(
                            ctx,
                            title: '收件会话',
                            choices: choices,
                            selectedId: session,
                            showIdentifiers: false,
                            searchHint: '搜索会话',
                            emptyLabel: '没有可用的会话',
                          );
                          if (ctx.mounted && selected != null) {
                            update(() => session = selected);
                          }
                        },
                      ),
                      OxListTile(
                        title: '允许主动联系',
                        subtitleMaxLines: null,
                        subtitle: !enabled
                            ? (original?.enabled == true ? '保存后暂停' : '已暂停')
                            : original == null || !original.enabled ||
                                original.session != session || original.minutes != minutes
                            ? '保存后开始计时'
                            : _contactNext(original),
                        trailing: OxSwitch(
                          value: enabled,
                          semanticLabel: '允许主动联系',
                          onChanged: (v) => update(() => enabled = v),
                        ),
                        showDivider: false,
                      ),
                    ],
                  ),
                ),
                SizedBox(height: sp.md),
                Text('多久没聊天时联系我', style: t.typography.label),
                SizedBox(height: sp.xs),
                OxChoiceChipGroup<int>(
                  compact: true,
                  selectedValue: custom ? 0 : minutes,
                  items: [
                    for (final item in presets.entries)
                      OxSegmentItem(value: item.key, label: item.value),
                    const OxSegmentItem(value: 0, label: '自定'),
                  ],
                  onChanged: (v) => update(() {
                    custom = v == 0;
                    if (!custom) minutes = v;
                  }),
                ),
                if (custom)
                  OxTextField(
                    label: '等待分钟数',
                    controller: fields[1],
                    keyboardType: TextInputType.number,
                  ),
                SizedBox(height: sp.xs),
                Text(
                  '只联系一次。你再给这个 Agent 发消息时重新计时。',
                  style: t.typography.bodyMuted,
                ),
                SizedBox(height: sp.md),
                OxTextField(label: '话题和语气', controller: fields[0], maxLines: 3),
                SizedBox(height: sp.sm),
                OxListTile(
                  title: '自动运行设置',
                  subtitle: _canAutoRun
                      ? '$quiet · ${Platform.isAndroid ? '系统调度' : '应用运行时联系'}'
                      : '已关闭 · 开启后才能联系',
                  subtitleMaxLines: null,
                  showDivider: false,
                  showChevron: true,
                  onTap: () async {
                    await showWorkflowPolicy(ctx, runtime);
                    if (ctx.mounted) update(() {});
                  },
                ),
                if (last != null)
                  OxListTile(
                    title: '上次联系',
                    subtitle: last.status == OxWorkflowStatus.succeeded
                        ? '消息已保存到会话'
                        : last.status.label,
                    showDivider: false,
                    showChevron: true,
                    onTap: () => _history(ctx, original),
                  ),
                if (error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error!,
                      style: t.typography.body.copyWith(
                        color: t.colors.statusError,
                      ),
                    ),
                  ),
                SizedBox(height: sp.sm),
                OxButton(
                  label: '保存设置',
                  expanded: true,
                  onPressed: () {
                    final owner = app.activeAgentById(agent);
                    final selected = chat.sessions
                        .where(
                          (s) =>
                              s.id == session &&
                              s.agentId == agent &&
                              !s.usesDesktopSettings,
                        )
                        .firstOrNull;
                    if (owner == null || selected == null) {
                      update(() => error = '请选择可用的收件会话。');
                      return;
                    }
                    if (enabled &&
                        (app.agentUsesHarness(owner) ||
                            app.resolveProviderForAgent(owner)?.isConfigured !=
                                true ||
                            app
                                .resolveEffectiveModel(
                                  agentId: agent,
                                  modelOverride: selected.modelOverride,
                                )
                                .isEmpty)) {
                      update(() => error = '请先为这个会话选择可用的 API 模型。');
                      return;
                    }
                    if (enabled && !_canAutoRun) {
                      update(() => error = '请先允许自动运行和写入会话。');
                      return;
                    }
                    try {
                      runtime.save(
                        original: original,
                        name: '主动联系',
                        agent: agent,
                        session: session,
                        prompt: fields[0].text,
                        trigger: OxWorkflowTrigger.idle,
                        enabled: enabled,
                        minutes: custom
                            ? int.tryParse(fields[1].text.trim()) ?? 0
                            : minutes,
                      );
                      Navigator.pop(ctx, true);
                    } catch (e) {
                      update(
                        () => error = e is FormatException
                            ? e.message
                            : e is StateError
                            ? e.message
                            : '无法保存，请重试。',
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
    if (context.mounted && saved == true) {
      OxToast.show(
        context,
        enabled ? '已保存主动联系' : '已暂停主动联系',
        tone: OxToastTone.success,
      );
    }
  }
}
