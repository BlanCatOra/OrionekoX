import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/voice_profile_sheet.dart';
import 'package:orionekox/features/settings/assistant_wake_controls.dart';

class SystemAssistantPage extends StatefulWidget {
  const SystemAssistantPage({
    super.key,
    required this.providers,
    required this.chat,
  });

  static const title = 'Android 助手';
  final OxAppProviders providers;
  final OxChatRuntimeController chat;

  @override
  State<SystemAssistantPage> createState() => _SystemAssistantPageState();
}

class _SystemAssistantPageState extends State<SystemAssistantPage>
    with WidgetsBindingObserver {
  OxSystemAssistantStatus? _status;
  bool _loading = true;
  bool _actionPending = false;
  int _query = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshStatus());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refreshStatus());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    final query = ++_query;
    final result = await OxSystemAssistant.getStatus();
    if (!mounted || query != _query) return;
    setState(() {
      _status = result;
      _loading = false;
    });
  }

  Future<void> _openSystemSettings({required bool requestRole}) async {
    if (_actionPending) return;
    setState(() => _actionPending = true);
    final opened = await (requestRole
        ? OxSystemAssistant.requestDefault()
        : OxSystemAssistant.openSettings());
    if (!mounted) return;
    setState(() => _actionPending = false);
    if (!opened) OxToast.show(context, '无法打开 Android 助手设置。');
    await _refreshStatus();
  }

  Future<void> _addTile() async {
    if (_actionPending) return;
    setState(() => _actionPending = true);
    final result = await OxSystemAssistant.requestAddTile();
    if (!mounted) return;
    setState(() => _actionPending = false);
    final message = switch (result) {
      OxAssistantTileResult.added => '已添加 OrionekoX 快捷设置磁贴。',
      OxAssistantTileResult.alreadyAdded => '快捷设置中已有 OrionekoX 磁贴。',
      OxAssistantTileResult.notAdded => null,
      OxAssistantTileResult.manual => '请展开 Android 快捷设置，点击编辑并添加 OrionekoX 磁贴。',
      OxAssistantTileResult.unavailable => '无法添加 OrionekoX 快捷设置磁贴。',
    };
    if (message != null) OxToast.show(context, message);
  }

  Iterable<OxChatSessionMeta> _sessionsFor(String agent) =>
      widget.chat.sessions.where(
        (session) => session.agentId == agent && !session.usesDesktopSettings,
      );

  void _save(OxSystemAssistantBinding? binding) {
    try {
      widget.providers.setSystemAssistantBinding(binding);
    } on Exception {
      OxToast.show(context, '无法保存 Android 助手的会话绑定。', tone: OxToastTone.error);
    }
  }

  Future<void> _chooseAgent() async {
    final binding = widget.providers.systemAssistantBinding;
    final selected = await _choose('选择 Agent', [
      (id: '', label: '跟随当前聊天'),
      for (final agent in widget.providers.agents)
        (id: agent.id, label: agent.name),
    ], binding?.agent ?? '');
    if (!mounted ||
        selected == null ||
        binding != widget.providers.systemAssistantBinding) {
      return;
    }
    if (selected.isEmpty) {
      _save(null);
      return;
    }
    if (widget.providers.activeAgentById(selected) == null) {
      OxToast.show(context, '此 Agent 已不可用，请重新选择。');
      return;
    }
    if (selected == binding?.agent) return;
    final sessions = _sessionsFor(selected);
    final active = widget.chat.activeSession;
    _save((
      agent: selected,
      session: sessions.contains(active) ? active.id : sessions.firstOrNull?.id,
    ));
  }

  Future<void> _chooseSession(String agent) async {
    final binding = widget.providers.systemAssistantBinding;
    final selected = await _choose('选择会话', [
      for (final session in _sessionsFor(agent))
        (id: session.id, label: session.title),
      (id: '', label: '自动选择会话'),
    ], binding == null ? widget.chat.activeSessionId : binding.session ?? '');
    if (!mounted ||
        selected == null ||
        binding != widget.providers.systemAssistantBinding) {
      return;
    }
    if (widget.providers.activeAgentById(agent) == null ||
        (selected.isNotEmpty &&
            !_sessionsFor(agent).any((session) => session.id == selected))) {
      OxToast.show(context, '此会话或 Agent 已不可用，请重新选择。');
      return;
    }
    _save((agent: agent, session: selected.isEmpty ? null : selected));
  }

  Future<String?> _choose(
    String title,
    List<({String id, String label})> choices,
    String selected,
  ) => OxSheet.show<String>(
    context,
    title: title,
    bodyHandlesScroll: true,
    child: ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: choices.length,
      itemBuilder: (context, index) {
        final choice = choices[index];
        return OxListTile(
          title: choice.label,
          selected: selected == choice.id,
          onTap: () => Navigator.of(context).pop(choice.id),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    final chat = widget.chat;
    final providers = widget.providers;
    final status = _status;
    final settingsEntry = status?.settingsEntry;
    final requestRole =
        settingsEntry == null &&
        status?.isDefault == false &&
        status?.canRequestRole == true &&
        status?.roleRequestAvailable != false;
    final entryLabel = switch (settingsEntry) {
      OxAssistantSettingsEntry.assistant => '打开语音与助理设置',
      OxAssistantSettingsEntry.defaultApps => '打开默认应用设置',
      null when requestRole => '申请默认助手角色',
      _ => null,
    };
    final statusText = switch (status) {
      null when _loading => '正在读取系统状态',
      null when !OxSystemAssistant.isAndroid => 'Android 设备可使用此功能',
      null => '无法读取系统状态，下拉重试',
      final current when current.isDefault => '已设为默认助手',
      _ when entryLabel != null => '尚未设为默认助手',
      _ => '当前无法打开系统助手设置',
    };
    return ListenableBuilder(
      listenable: Listenable.merge([chat, providers]),
      builder: (context, _) {
        final binding = providers.systemAssistantBinding;
        final agent = providers.activeAgentById(
          binding?.agent ?? chat.activeSession.agentId,
        );
        final session = agent == null
            ? null
            : _sessionsFor(agent.id)
                  .where(
                    (session) =>
                        session.id ==
                        (binding == null
                            ? chat.activeSessionId
                            : binding.session),
                  )
                  .firstOrNull;
        final sessionLabel = switch ((binding, session)) {
          (_, final session?) => session.title,
          ((session: null, agent: _), _) => '自动选择会话，暂无会话时新建',
          (null, _) => '当前会话不可用',
          _ => '绑定的会话已不可用，请重新选择',
        };
        return OxPageScaffold(
          title: SystemAssistantPage.title,
          onRefresh: _refreshStatus,
          children: [
            OxCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  OxListTile(
                    title: '默认数字助理',
                    subtitle: statusText,
                    showDivider: entryLabel != null,
                  ),
                  if (entryLabel != null)
                    OxListTile(
                      title: entryLabel,
                      subtitle:
                          settingsEntry == OxAssistantSettingsEntry.defaultApps
                          ? '在列表中查找「数字助理」'
                          : null,
                      showChevron: true,
                      showDivider: false,
                      onTap: _actionPending
                          ? null
                          : () => _openSystemSettings(requestRole: requestRole),
                    ),
                ],
              ),
            ),
            if (OxSystemAssistant.isAndroid) ...[
              SizedBox(height: theme.spacing.lg),
              OxCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    OxListTile(
                      title: '绑定 Agent',
                      subtitle: binding == null
                          ? '跟随当前聊天'
                          : agent?.name ?? '绑定的 Agent 已不可用，请重新选择',
                      showChevron: true,
                      onTap: _chooseAgent,
                    ),
                    OxListTile(
                      title: '绑定会话',
                      subtitle: sessionLabel,
                      showChevron: agent != null,
                      onTap: agent == null
                          ? null
                          : () => _chooseSession(agent.id),
                    ),
                    OxListTile(
                      title: '语音档案',
                      subtitle: agent?.name,
                      showChevron: agent != null,
                      showDivider: false,
                      onTap: agent == null
                          ? null
                          : () => showOxVoiceProfile(
                              context,
                              providers,
                              agent.id,
                            ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: theme.spacing.lg),
              OxCard(
                padding: EdgeInsets.zero,
                child: OxListTile(
                  title: '添加快捷设置磁贴',
                  subtitle: '点按 OrionekoX 磁贴可发起语音对话',
                  showChevron: true,
                  showDivider: false,
                  onTap: _actionPending ? null : _addTile,
                ),
              ),
              const OxAssistantWakeControls(),
            ],
          ],
        );
      },
    );
  }
}
