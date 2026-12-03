part of 'automation_rules_page.dart';

const _contactPrompt =
    '想想我们上次聊到哪里了，挑一件还值得关心的小事，用你平时的口吻主动和我聊一两句。'
    '别重复上次的话、催我回复或猜测我正在做什么。';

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

  bool _canPlanContact(String agent, String session) {
    final app = runtime.chat.appProviders!;
    final owner = app.activeAgentById(agent);
    final target = runtime.chat.sessions
        .where((s) => s.id == session)
        .firstOrNull;
    if (target == null || owner == null || !app.canOfferContactTool(owner, session)) return false;
    final provider = runtime.chat.apiProviderOf(target);
    final model = runtime.chat.effectiveModelOf(target);
    return provider != null && provider.isConfigured &&
        !runtime.chat.sessionApiModelNeedsSelection(target) && model.isNotEmpty &&
        provider.toolChoice.trim().toLowerCase() != 'none' &&
        provider.capabilitiesForModel(model).supportsTools;
  }

  String _contactTime(int? millis) {
    if (millis == null) return '时间未记录';
    final date = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final day = DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    final label = switch (day) {
      -1 => '昨天',
      0 => '今天',
      1 => '明天',
      _ => '${date.month}月${date.day}日',
    };
    String two(int n) => n.toString().padLeft(2, '0');
    return '$label ${two(date.hour)}:${two(date.minute)}';
  }

  String _contactNext(OxWorkflowRule rule) {
    if (!rule.enabled) return '已暂停';
    if (!runtime.store.contactEnabled(rule.id)) {
      return runtime.automation.policy.allowChat ? '未授权' : '自动写入会话已关闭';
    }
    if (runtime.automation.scheduleError != null) return '调度失败，请检查自动运行设置';
    final active = runtime.store
        .openRuns()
        .where((r) => r.rule == rule.id)
        .firstOrNull;
    if (active != null) return active.status.label;
    final count = runtime.store.contactCount(rule.id);
    if (rule.nextMs == null) {
      final plan = runtime.store.contactPlan(rule.id);
      if (plan['repeated'] == true) return '与近期回复重复，已跳过';
      final decision = plan['action'];
      if (decision == 'skip') return '本轮已跳过';
      if (decision == 'decline') return '这次没有想发送的消息';
      if (count == 0 &&
          runtime.store.contactMode(rule.id) == OxContactMode.mood) {
        return '等待聊天或互动';
      }
      return count > 0 ? '已联系 $count 次 · 在此会话发言后重新计时' : '在此会话发言后重新计时';
    }
    final date = DateTime.fromMillisecondsSinceEpoch(rule.nextMs!);
    final p = runtime.automation.policy;
    if (p.quiet(date.hour)) {
      final later = DateTime(
        date.year,
        date.month,
        date.day + (date.hour >= p.quietEnd ? 1 : 0),
        p.quietEnd,
      );
      return '免打扰后 · ${_contactTime(later.millisecondsSinceEpoch)}';
    }
    final chat = runtime.chat;
    if (rule.session == chat.activeSessionId &&
        (chat.currentDraft.isNotEmpty ||
            chat.pendingAttachments.isNotEmpty ||
            chat.currentQuote != null)) {
      return '正在编辑消息 · 联系会顺延';
    }
    final label = runtime.store.contactMode(rule.id) == OxContactMode.interval
        ? '预计'
        : '判断是否联系';
    return '$label ${_contactTime(rule.nextMs)}';
  }

  String _intentionText(Map<String, dynamic> item) => [
    if (item['feeling'] is String && item['feeling'] != '') item['feeling'],
    if (item['topic'] is String && item['topic'] != '') item['topic'],
    if (item['interactions'] case final List gestures) ...gestures,
  ].join(' · ');

  Future<bool> _recentContact(
    BuildContext context,
    OxWorkflowRule rule,
    String version,
  ) async {
    final items = runtime.store.contactHistory(rule.id);
    String title(Map<String, dynamic> item) {
      if (item['repeated'] == true) return '跳过重复回复';
      if (item['intent'] == 'ready') return '想续聊';
      if (item['intent'] == 'later') return '再等等';
      return switch (item['action']) {
        'feedback' => '你的互动',
        'plan' => '已择时',
        'send' => switch (item['pace']) {
          'brisk' => '想聊 · 轻快',
          'gentle' => '想聊 · 舒缓',
          _ => '想聊',
        },
        _ => '暂不联系',
      };
    }

    final cleared = await OxSheet.show<bool>(
      context,
      title: '近期意愿与互动',
      child: Builder(
        builder: (ctx) {
          final t = OxThemeScope.of(ctx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '可参考本会话近 7 天最多 8 条记录。暂停或改换会话会清除。',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: t.spacing.sm),
              for (final item in items)
                OxListTile(
                  horizontalPadding: 0,
                  title: title(item),
                  subtitle:
                      '${_intentionText(item)}\n${_contactTime(item['ms'] as int)}',
                  subtitleMaxLines: null,
                  showDivider: true,
                ),
              SizedBox(height: t.spacing.sm),
              OxListTile(
                horizontalPadding: 0,
                title: '清除近期记录',
                leading: const Icon(Icons.delete_outline_rounded),
                showDivider: false,
                showChevron: true,
                onTap: () async {
                  final ok = await OxDialog.confirm(
                    ctx,
                    title: '清除近期记录？',
                    message: '将清除主动联系的意愿与互动记录，并跳过本轮。聊天和运行历史保留。',
                    confirmLabel: '清除并跳过',
                    cancelLabel: '保留',
                    destructive: true,
                  );
                  if (!ok || !ctx.mounted) return;
                  try {
                    runtime.skipContact(rule, version, forget: true);
                    Navigator.pop(ctx, true);
                  } on StateError catch (e) {
                    OxToast.show(ctx, e.message, tone: OxToastTone.error);
                  }
                },
              ),
            ],
          );
        },
      ),
    );
    return cleared == true;
  }

  String _cadence(int limit, int? minutes, OxWorkflowPolicy policy) {
    const reset = '在收件会话发言后重新计时。';
    if (limit == 1 || minutes == null || minutes < 1 || minutes > 43200) {
      return reset;
    }
    String duration(int i) {
      final gap = policy.contactGap(minutes, i);
      return gap % 60 == 0 ? '${gap ~/ 60} 小时' : '$gap 分钟';
    }

    final delays = [for (var i = 1; i < limit; i++) duration(i)].join('、');
    final cap = limit > policy.unansweredLimit
        ? '未回复上限为 ${policy.unansweredLimit} 次。'
        : '';
    return '后续至少间隔 $delays。$cap$reset';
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
    var enabled = true;
    var early = original != null &&
        original.session == session &&
        runtime.store.allowsEarlyContact(original.id);
    var mode = original == null
        ? OxContactMode.both
        : runtime.store.contactMode(original.id);
    var skip = false;
    final version = original == null
        ? null
        : runtime.store.contactVersion(original);
    var maxContacts = original == null
        ? 1
        : runtime.store.contactLimit(original.id);
    final initial = original?.minutes ?? 240;
    var unit = initial % 1440 == 0
        ? 1440
        : initial % 60 == 0
        ? 60
        : 1;
    String? error;
    final saved = await OxSheet.show<bool>(
      context,
      title: '主动联系',
      bodyHandlesScroll: true,
      child: OxModalControllers(
        create: () => [
          TextEditingController(text: original?.prompt ?? _contactPrompt),
          TextEditingController(text: '${initial ~/ unit}'),
        ],
        builder: (_, fields) => StatefulBuilder(
          builder: (ctx, update) {
            final t = OxThemeScope.of(ctx);
            final sp = t.spacing;
            final p = runtime.automation.policy;
            final amount = int.tryParse(fields[1].text.trim()) ?? 0;
            final minutes = amount >= 1 && amount <= 43200 ? amount * unit : 0;
            final active =
                original != null && runtime.store.contactEnabled(original.id);
            Future<void> openPolicy() async {
              await showWorkflowPolicy(ctx, runtime);
              if (ctx.mounted) update(() => error = null);
            }

            final mood = mode != OxContactMode.interval;
            final latest = active && original.session == session
                ? runtime.store.contactHistory(original.id).firstOrNull
                : null;
            final quiet = p.quietStart == p.quietEnd
                ? '全天可联系'
                : '${p.quietStart}:00–${p.quietEnd}:00 免打扰';
            final last = original == null
                ? null
                : runtime.store.history(original.id, limit: 1).firstOrNull;
            final body = <Widget>[
              OxCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    OxListTile(
                      title: '收件会话',
                      showDivider: active,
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
                          update(() {
                            if (session != selected) early = false;
                            session = selected;
                          });
                        }
                      },
                    ),
                    if (active)
                      OxListTile(
                        title: '已开启主动联系',
                        subtitleMaxLines: null,
                        subtitle: !enabled ? '保存后暂停' : _contactNext(original),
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
              OxSelectField(
                asListRow: true,
                showDivider: false,
                label: '联系时机',
                options: const {'mood': '按情绪与互动', 'interval': '按间隔'},
                value: mood ? 'mood' : 'interval',
                onChanged: (v) => update(() {
                  if ((v == 'mood') == mood) return;
                  mode = v == 'interval'
                      ? OxContactMode.interval
                      : OxContactMode.mood;
                  skip = false;
                }),
              ),
              if (mood) ...[
                Text(
                  _canPlanContact(agent, session)
                      ? 'Agent 可按感受安排联系，也可即时回应表情和拍一拍。'
                      : '自主改期需要支持工具的模型及「安排主动联系」权限。',
                  style: t.typography.bodyMuted,
                ),
                OxListTile(
                  horizontalPadding: 0,
                  title: '空闲时也判断',
                  subtitle: '等待期满，由模型决定是否发消息',
                  trailing: OxSwitch(
                    value: mode == OxContactMode.both,
                    semanticLabel: '空闲时也判断',
                    onChanged: (v) => update(
                      () =>
                          mode = v ? OxContactMode.both : OxContactMode.mood,
                    ),
                  ),
                  showDivider: false,
                ),
                if (_canPlanContact(agent, session) || early)
                  OxListTile(
                    horizontalPadding: 0,
                    title: '允许提前联系',
                    subtitle: '有想聊的话题时，第一条可早于等待时间',
                    trailing: OxSwitch(
                      value: early,
                      semanticLabel: '允许提前联系',
                      onChanged: (v) => update(() => early = v),
                    ),
                    showDivider: false,
                  ),
                if (active && latest != null)
                  OxListTile(
                    horizontalPadding: 0,
                    title: '近期意愿与互动',
                    subtitle: _intentionText(latest),
                    subtitleMaxLines: 2,
                    showDivider: false,
                    showChevron: true,
                    onTap: () async {
                      final cleared = await _recentContact(
                        ctx,
                        original,
                        version!,
                      );
                      if (cleared && ctx.mounted) {
                        skip = true;
                        Navigator.pop(ctx, true);
                      }
                    },
                  ),
                if (active &&
                    original.nextMs != null &&
                    original.session == session &&
                    runtime.store.ownedContact(agent, session) != null)
                  OxListTile(
                    horizontalPadding: 0,
                    title: '跳过本轮联系',
                    showDivider: false,
                    showChevron: true,
                    onTap: () {
                      try {
                        runtime.skipContact(original, version!);
                        skip = true;
                        Navigator.pop(ctx, true);
                      } on StateError catch (e) {
                        update(() => error = e.message);
                      }
                    },
                  ),
              ],
              SizedBox(height: sp.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    flex: 3,
                    child: OxTextField(
                      label: '聊天后等待',
                      controller: fields[1],
                      keyboardType: TextInputType.number,
                      onChanged: (_) => update(() => error = null),
                    ),
                  ),
                  SizedBox(width: sp.sm),
                  Expanded(
                    flex: 2,
                    child: OxSelectField(
                      label: '单位',
                      options: const {'1': '分钟', '60': '小时', '1440': '天'},
                      value: '$unit',
                      onChanged: (value) => update(() {
                        unit = int.parse(value);
                        error = null;
                      }),
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.md),
              OxSelectField(
                label: mood ? '未回复上限' : '没有回复时',
                asListRow: true,
                showDivider: false,
                value: '$maxContacts',
                options: mood
                    ? const {'1': '1 次', '2': '2 次', '3': '3 次'}
                    : const {'1': '停止联系', '2': '再发 1 次', '3': '再发 2 次'},
                onChanged: (n) => update(() => maxContacts = int.parse(n)),
              ),
              Text(
                _cadence(maxContacts, minutes, p),
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: sp.md),
              OxTextField(label: '话题和语气', controller: fields[0], maxLines: 3),
              SizedBox(height: sp.sm),
              OxListTile(
                horizontalPadding: 0,
                title: '自动运行设置',
                subtitle: !p.allowChat
                    ? '自动写入会话已关闭'
                    : '$quiet · ${Platform.isAndroid ? '系统调度' : '应用运行时联系'}',
                subtitleMaxLines: null,
                showDivider: false,
                showChevron: true,
                onTap: openPolicy,
              ),
              if (last != null)
                OxListTile(
                  horizontalPadding: 0,
                  title: '上次联系',
                  subtitle: last.status == OxWorkflowStatus.succeeded
                      ? '消息已保存到会话'
                      : last.status.label,
                  showDivider: false,
                  showChevron: true,
                  onTap: () => _history(ctx, original),
                ),
            ];
            final actions = <Widget>[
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
                label: !enabled
                    ? '暂停主动联系'
                    : !p.allowChat
                    ? '前往授权设置'
                    : active
                    ? '保存设置'
                    : !p.enabled
                    ? '仅开启此联系'
                    : '开启主动联系',
                expanded: true,
                onPressed: enabled && !p.allowChat
                    ? openPolicy
                    : () {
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
                            (chat.apiProviderOf(selected)?.isConfigured != true ||
                                chat.sessionApiModelNeedsSelection(selected) ||
                                chat.effectiveModelOf(selected).isEmpty)) {
                          update(() => error = '请先为这个会话选择可用的 API 模型。');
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
                            grantContact: enabled && !p.enabled,
                            maxContacts: maxContacts,
                            mode: mode,
                            earlyContact: mood && early,
                            minutes: minutes,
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
            ];
            return LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                final fixed = box.maxHeight >= (error == null ? 150 : 260) * scale;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [...body, if (!fixed) ...actions],
                        ),
                      ),
                    ),
                    if (fixed) ...actions,
                  ],
                );
              },
            );
          },
        ),
      ),
    );
    if (context.mounted && saved == true) {
      OxToast.show(
        context,
        skip
            ? '已跳过本轮联系'
            : enabled
            ? '已保存主动联系'
            : '已暂停主动联系',
        tone: OxToastTone.success,
      );
    }
  }
}
