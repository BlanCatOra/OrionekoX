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
import 'package:orionekox/features/settings/phone_system_approval_sheet.dart';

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
  OxAssistantPresentation? _presentation;
  bool? _listenOnOpen;
  bool _navigationConnected = false;
  bool _brightnessWritable = false;
  bool _loading = true;
  bool _actionPending = false;
  ({OxAssistantVolumeKey key, bool enabled})? _shortcut;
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
    final (result, shortcut, presentation, system, listenOnOpen) = await (
      OxSystemAssistant.getStatus(),
      OxSystemAssistant.getVolumeShortcut(),
      OxSystemAssistant.getPresentation(),
      OxSystemAssistant.phoneSystem('status'),
      OxSystemAssistant.getListenOnOpen(),
    ).wait;
    if (!mounted || query != _query) return;
    setState(() {
      _status = result;
      _shortcut = shortcut;
      _presentation = presentation;
      _listenOnOpen = listenOnOpen;
      _navigationConnected = system['navigation_connected'] == true;
      _brightnessWritable = system['brightness_writable'] == true;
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

  void _chooseAgent(String selected, OxSystemAssistantBinding? binding) {
    if (!mounted || binding != widget.providers.systemAssistantBinding) return;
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

  void _chooseSession(
    String agent,
    String selected,
    OxSystemAssistantBinding? binding,
  ) {
    if (!mounted || binding != widget.providers.systemAssistantBinding) return;
    if (widget.providers.activeAgentById(agent) == null ||
        (selected.isNotEmpty &&
            !_sessionsFor(agent).any((session) => session.id == selected))) {
      OxToast.show(context, '此会话或 Agent 已不可用，请重新选择。');
      return;
    }
    _save((agent: agent, session: selected.isEmpty ? null : selected));
  }

  Future<void> _setVolumeShortcut(String option) async {
    if (_actionPending) return;
    final key = OxAssistantVolumeKey.values.byName(option);
    setState(() => _actionPending = true);
    final saved = await OxSystemAssistant.setVolumeShortcut(key);
    if (!mounted) return;
    setState(() => _actionPending = false);
    if (!saved) OxToast.show(context, '音量键设置保存失败。');
    await _refreshStatus();
  }

  Future<void> _openShortcutSettings() async {
    final opened = await OxSystemAssistant.openVolumeShortcutSettings();
    if (!opened && mounted) OxToast.show(context, '无法打开 Android 无障碍设置。');
  }

  Future<void> _changePresentation(OxAssistantPresentation value) async {
    if (_actionPending || value == _presentation) return;
    setState(() => _actionPending = true);
    final saved = await OxSystemAssistant.setPresentation(value);
    if (!mounted) return;
    setState(() {
      _actionPending = false;
      if (saved) _presentation = value;
    });
    if (!saved) OxToast.show(context, '无法保存唤出界面');
  }

  Future<void> _previewPresentation() async {
    if (!await OxSystemAssistant.previewPresentation() && mounted) {
      OxToast.show(context, '无法预览助手界面');
    }
  }

  Future<void> _changeListenOnOpen(bool value) async {
    if (_actionPending || value == _listenOnOpen) return;
    setState(() => _actionPending = true);
    final saved = await OxSystemAssistant.setListenOnOpen(value);
    if (!mounted) return;
    setState(() {
      _actionPending = false;
      if (saved) _listenOnOpen = value;
    });
    if (!saved) OxToast.show(context, '录音设置保存失败');
  }

  Future<void> _openBrightnessAccess() async {
    final result = await OxSystemAssistant.phoneSystem('brightness_access');
    if (result['status'] != 'opened' && mounted) {
      OxToast.show(context, '无法打开屏幕亮度授权');
    }
  }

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
        final sessions = agent == null
            ? const <OxChatSessionMeta>[]
            : _sessionsFor(agent.id).toList();
        final canUseSystemTools = agent != null && !providers.agentUsesHarness(agent);
        final selectedSession = binding == null
            ? chat.activeSessionId
            : binding.session ?? '';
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
              if (_presentation case final presentation?) ...[
                OxCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: theme.spacing.sm,
                    children: [
                      Text('唤出界面', style: theme.typography.label),
                      OxSegmentedControl<OxAssistantPresentation>(
                        items: const [
                          OxSegmentItem(
                            value: OxAssistantPresentation.floating,
                            label: '悬浮',
                          ),
                          OxSegmentItem(
                            value: OxAssistantPresentation.fullscreen,
                            label: '全屏',
                          ),
                        ],
                        selectedValue: presentation,
                        onChanged: _changePresentation,
                      ),
                      if (_listenOnOpen case final enabled?)
                        OxListTile(
                          title: '唤起时开始录音',
                          horizontalPadding: 0,
                          trailing: OxSwitch(
                            value: enabled,
                            semanticLabel: '唤起时开始录音',
                            onChanged: _actionPending ? null : _changeListenOnOpen,
                          ),
                        ),
                      OxListTile(
                        title: '预览助手',
                        horizontalPadding: 0,
                        showDivider: false,
                        onTap: _previewPresentation,
                      ),
                    ],
                  ),
                ),
                SizedBox(height: theme.spacing.lg),
              ],
              OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OxSelectField(
                      label: '绑定 Agent',
                      options: {
                        '': '跟随当前聊天',
                        for (final row in providers.agents)
                          if (!row.archived) row.id: row.name,
                      },
                      value: binding?.agent ?? '',
                      placeholder: '选择 Agent',
                      searchHint: providers.agents.length > 6
                          ? '搜索 Agent'
                          : null,
                      onChanged: (id) => _chooseAgent(id, binding),
                    ),
                    SizedBox(height: theme.spacing.md),
                    OxSelectField(
                      label: '绑定会话',
                      options: {
                        '': '自动选择会话',
                        for (final row in sessions) row.id: row.title,
                      },
                      value:
                          sessions.any((row) => row.id == selectedSession) ||
                              selectedSession.isEmpty
                          ? selectedSession
                          : null,
                      placeholder: '选择会话',
                      searchHint: sessions.length > 6 ? '搜索会话' : null,
                      onChanged: agent == null
                          ? null
                          : (id) => _chooseSession(agent.id, id, binding),
                    ),
                    SizedBox(height: theme.spacing.sm),
                    OxListTile(
                      title: '语音档案',
                      subtitle: agent?.name,
                      horizontalPadding: 0,
                      showChevron: agent != null,
                      showDivider: canUseSystemTools,
                      onTap: agent == null
                          ? null
                          : () => showOxVoiceProfile(
                              context,
                              providers,
                              agent.id,
                            ),
                    ),
                    if (canUseSystemTools)
                      OxListTile(
                        title: '系统操作审批',
                        horizontalPadding: 0,
                        showChevron: true,
                        showDivider: false,
                        onTap: () => showPhoneSystemApprovals(
                          context,
                          providers,
                          agent.id,
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(height: theme.spacing.lg),
              if (_shortcut case final shortcut?) ...[
                OxCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OxSelectField(
                        label: '音量键快捷方式',
                        options: const {
                          'off': '关闭',
                          'up': '长按音量加键',
                          'down': '长按音量减键',
                        },
                        value: shortcut.key.name,
                        onChanged: _actionPending ? null : _setVolumeShortcut,
                      ),
                      if (shortcut.key != OxAssistantVolumeKey.off &&
                          !shortcut.enabled) ...[
                        SizedBox(height: theme.spacing.sm),
                        OxListTile(
                          title: '启用助手快捷操作',
                          showChevron: true,
                          showDivider: false,
                          horizontalPadding: 0,
                          onTap: _openShortcutSettings,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const OxAssistantWakeControls(),
              SizedBox(height: theme.spacing.lg),
              OxCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    OxListTile(
                      title: '系统导航',
                      subtitle: _navigationConnected
                          ? '已连接'
                          : '启用 Android 无障碍服务',
                      showChevron: true,
                      onTap: _openShortcutSettings,
                    ),
                    OxListTile(
                      title: '屏幕亮度',
                      subtitle: _brightnessWritable ? '已授权' : '允许修改系统设置',
                      showChevron: true,
                      onTap: _openBrightnessAccess,
                    ),
                    OxListTile(
                      title: '添加快捷设置磁贴',
                      showChevron: true,
                      showDivider: false,
                      onTap: _actionPending ? null : _addTile,
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
