import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness_types.dart'
    show oxContainerHarnessEndpoint, oxDesktopHarnessEndpoint;
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/chat/chat_task_notifications.dart';
import 'package:orionekox/features/data_security/permissions_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';
import 'package:orionekox/features/settings/tutorial_page.dart';
import 'package:orionekox/features/settings/user_profile_sheet.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/onboarding/onboarding_state.dart';
import 'package:orionekox/features/onboarding/onboarding_step_transition.dart';

class PaperInkOnboardingPage extends StatefulWidget {
  const PaperInkOnboardingPage({
    super.key,
    this.initialSnapshot,
    this.onPersist,
    this.onComplete,
    this.onSkip,
    this.providers,
    this.saveError,
    this.onReturnToWelcome,
  });

  final Map<String, dynamic>? initialSnapshot;
  final void Function(Map<String, dynamic> snapshot)? onPersist;
  final FutureOr<void> Function(OnboardingDraft draft)? onComplete;
  final VoidCallback? onSkip;
  final OxAppProviders? providers;
  final String? saveError;
  final VoidCallback? onReturnToWelcome;

  @override
  State<PaperInkOnboardingPage> createState() => _PaperInkOnboardingPageState();
}

class _PaperInkOnboardingPageState extends State<PaperInkOnboardingPage>
    with WidgetsBindingObserver {
  late final OnboardingController _controller;
  bool _submitting = false;
  bool _opening = false;
  bool _requestingNotification = false;
  String? _notificationPermission;

  bool get _desktopLocal => oxAvailableLocalHarness == oxDesktopHarnessEndpoint;
  bool get _guided => widget.providers != null;
  bool get _androidPermissions => _guided && OxSystemAssistant.isAndroid;
  int get _sectionCount => _guided ? 5 : _controller.steps.length;
  int get _sectionNumber => !_guided
      ? _controller.stepIndex + 1
      : switch (_controller.draft.currentStep) {
          OnboardingStep.openSourceNotice ||
          OnboardingStep.legalDisclaimer => 1,
          OnboardingStep.permissions => 2,
          OnboardingStep.connectionMode || OnboardingStep.credentials => 3,
          OnboardingStep.firstAgent => 4,
          OnboardingStep.ready => 5,
        };

  @override
  void initState() {
    super.initState();
    _controller = OnboardingController(
      initialSnapshot: widget.initialSnapshot,
      onPersist: widget.onPersist,
      guided: _guided,
    );
    if (_androidPermissions) {
      WidgetsBinding.instance.addObserver(this);
      _controller.addListener(_readPermissionOnEntry);
      _readPermissionOnEntry();
    }
  }

  @override
  void dispose() {
    if (_androidPermissions) WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _controller.draft.currentStep == OnboardingStep.permissions) {
      unawaited(_readNotificationPermission());
    }
  }

  TextStyle _heading(OxThemeTokens t) => widget.providers == null
      ? t.typography.display
      : t.typography.display.copyWith(
          fontFamily: 'Cormorant Garamond',
          fontFamilyFallback: serifCjkFallback,
        );

  void _back() {
    if (_controller.canGoBack) {
      _controller.back();
    } else {
      widget.onReturnToWelcome?.call();
    }
  }

  Future<void> _openSettings(Widget page) async {
    if (_opening) return;
    _opening = true;
    try {
      await Navigator.of(context)
          .push(OxSwipeBackRoute<Object?>(builder: (_) => page));
    } finally {
      _opening = false;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final draft = _controller.draft;
        return PopScope(
          canPop: widget.providers == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: Scaffold(
            backgroundColor: c.canvas,
            body: SafeArea(
              child: Column(
                children: [
                  _buildTopBar(t),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      sp.pageHorizontal,
                      10,
                      sp.pageHorizontal,
                      2,
                    ),
                    child: OxSpringProgressBar(
                      value: _sectionNumber / _sectionCount,
                      height: 3.5,
                      segments: _sectionCount,
                      trackColor: c.surfaceMuted,
                      fillColor: c.accent,
                    ),
                  ),
                  OxCollapsible(
                    expanded: draft.resumedFromDisk,
                    child: ExcludeSemantics(
                      excluding: !draft.resumedFromDisk,
                      child: _buildResumeBanner(t),
                    ),
                  ),
                  Expanded(
                    child: OnboardingStepTransition(
                      step: _controller.stepIndex,
                      onBack:
                          _controller.canGoBack ||
                              widget.onReturnToWelcome != null
                          ? _back
                          : null,
                      child: ListView(
                        padding: EdgeInsets.all(sp.pageHorizontal),
                        children: [
                          _buildStepBody(t, draft),
                          if (widget.saveError != null)
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                widget.saveError!,
                                style: t.typography.body,
                              ),
                            ),
                          SizedBox(height: sp.xl),
                        ],
                      ),
                    ),
                  ),
                  _buildBottomBar(t, draft),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return Container(
      constraints: BoxConstraints(minHeight: sp.topBarHeight),
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          if (_controller.canGoBack || widget.onReturnToWelcome != null)
            OxTopBarBackAction(onBack: _back),
          Expanded(
            child: Text(
              widget.providers == null ? '首次配置引导' : '首次配置',
              style: ty.topBarTitle.copyWith(
                fontFamily: 'Cormorant Garamond',
                fontFamilyFallback: serifCjkFallback,
              ),
              maxLines: 2,
            ),
          ),
          SizedBox(width: sp.xs),
          Text(
            '$_sectionNumber / $_sectionCount',
            style: ty.label,
            semanticsLabel: '第 $_sectionNumber 段，共 $_sectionCount 段',
          ),
          TextButton(
            onPressed: _submitting ? null : widget.onSkip,
            child: Text(widget.providers == null ? '跳过' : '稍后'),
          ),
        ],
      ),
    );
  }

  Widget _buildResumeBanner(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: sp.pageHorizontal,
        vertical: sp.sm,
      ),
      decoration: BoxDecoration(
        color: c.accentSoft,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Icon(Icons.history, size: 16, color: c.accent),
          SizedBox(width: sp.sm),
          Expanded(
            child: Text(
              '已从上次中断位置恢复',
              style: t.typography.label.copyWith(color: c.accent),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepBody(OxThemeTokens t, OnboardingDraft draft) {
    switch (draft.currentStep) {
      case OnboardingStep.openSourceNotice:
        return _guided ? _buildTerms(t, draft) : _buildOpenSourceStep(t, draft);
      case OnboardingStep.legalDisclaimer:
        return _buildLegalStep(t, draft);
      case OnboardingStep.permissions:
        return _buildPermissions(t, widget.providers!);
      case OnboardingStep.connectionMode:
        return _buildConnectionStep(t, draft);
      case OnboardingStep.credentials:
        return widget.providers == null
            ? _buildCredentialsStep(t, draft)
            : _buildConnectionSettings(t, draft);
      case OnboardingStep.firstAgent:
        if (widget.providers case final providers?) {
          return _buildProfile(t, providers);
        }
        return _buildFirstAgentStep(t, draft);
      case OnboardingStep.ready:
        if (widget.providers case final providers?) {
          final agent = providers.currentAgent;
          final model = providers.resolveEffectiveModel(agentId: agent.id);
          final harness = providers.agentUsesHarness(agent);
          final configured = _connectionReady(providers, draft);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('从这里开始', style: _heading(t)),
              SizedBox(height: t.spacing.md),
              Text(
                configured
                    ? [
                        agent.name,
                        if (harness)
                          agent.harness
                        else if (model.isNotEmpty)
                          model,
                      ].join(' · ')
                    : '${agent.name} · 模型待配置',
                style: t.typography.body,
              ),
              SizedBox(height: t.spacing.md),
              OxCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    OxListTile(
                      leading: const Icon(Icons.menu_book_outlined),
                      title: '使用教程',
                      showChevron: true,
                      onTap: () => _openSettings(const OxTutorialPage()),
                    ),
                    OxListTile(
                      leading: const Icon(Icons.open_in_new_rounded),
                      title: '在浏览器阅读教程',
                      showDivider: false,
                      onTap: () => openOxHelpLink(context, oxTutorialUrl),
                    ),
                  ],
                ),
              ),
              if (!configured)
                OxButton(
                  label: '返回连接设置',
                  tone: OxButtonTone.ghost,
                  onPressed: () =>
                      _controller.jumpTo(OnboardingStep.credentials),
                ),
            ],
          );
        }
        return _buildReadyStep(t, draft);
    }
  }

  Widget _buildTerms(OxThemeTokens t, OnboardingDraft draft) {
    final reviewed = draft.acceptedOpenSource && draft.acceptedLegal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('开源与法律声明', style: _heading(t)),
        SizedBox(height: t.spacing.md),
        _buildPaperCard(
          t,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('AGPL-3.0-or-later', style: t.typography.sectionTitle),
              SizedBox(height: t.spacing.xs),
              Text(
                'OrionekoX 采用 GNU Affero General Public License 第 3 版或更高版本。',
                style: t.typography.body,
              ),
              OxButton(
                label: '查看完整许可',
                tone: OxButtonTone.ghost,
                onPressed: () => openOxHelpLink(context, oxLicenseUrl),
              ),
              Divider(color: t.colors.borderSubtle),
              SizedBox(height: t.spacing.sm),
              Text('免责声明', style: t.typography.sectionTitle),
              SizedBox(height: t.spacing.xs),
              Text(
                '软件按现状提供。担保和责任范围见许可协议第 15、16 节。使用模型、工具和外部资料时，请遵守适用法律及相关服务条款。',
                style: t.typography.body,
              ),
              SizedBox(height: t.spacing.md),
              Text('数据与执行', style: t.typography.sectionTitle),
              SizedBox(height: t.spacing.xs),
              Text(
                '对话与配置保存在设备上。发送时，你选用的模型服务或 Host 会接收本轮输入与配置所需的上下文。启用的工具按所授予的权限执行。',
                style: t.typography.body,
              ),
            ],
          ),
        ),
        SizedBox(height: t.spacing.md),
        _buildCheckCard(
          t,
          title: '我已阅读开源协议与法律声明',
          checked: reviewed,
          onToggle: () => _controller.update(
            (d) => d.copyWith(
              acceptedOpenSource: !reviewed,
              acceptedLegal: !reviewed,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _requestNotifications() async {
    if (_requestingNotification) return;
    setState(() => _requestingNotification = true);
    final permission = await OxChatTaskNotifications.permission(request: true);
    if (!mounted) return;
    setState(() {
      _requestingNotification = false;
      _notificationPermission = permission;
    });
  }

  void _readPermissionOnEntry() {
    if (_notificationPermission == null &&
        _controller.draft.currentStep == OnboardingStep.permissions) {
      unawaited(_readNotificationPermission());
    }
  }

  Future<void> _readNotificationPermission() async {
    if (_requestingNotification) return;
    final permission = await OxChatTaskNotifications.permission();
    if (mounted &&
        !_requestingNotification &&
        permission != _notificationPermission) {
      setState(() => _notificationPermission = permission);
    }
  }

  String _permissionLabel(OxToolPermissionMode mode) => switch (mode) {
    OxToolPermissionMode.readOnly => '只读',
    OxToolPermissionMode.workspaceFull => '工作区内完全',
    OxToolPermissionMode.full => '完全',
    OxToolPermissionMode.custom => '自定义',
  };

  Widget _buildPermissions(OxThemeTokens t, OxAppProviders providers) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('权限申请与等级', style: _heading(t)),
        SizedBox(height: t.spacing.md),
        if (OxSystemAssistant.isAndroid) ...[
          _buildPaperCard(
            t,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('通知', style: t.typography.sectionTitle),
                SizedBox(height: t.spacing.xs),
                Text('离开应用后可收到回复完成与待审批提醒。', style: t.typography.body),
                SizedBox(height: t.spacing.sm),
                if (_notificationPermission == 'allowed')
                  Semantics(
                    liveRegion: true,
                    child: Text('通知已允许', style: t.typography.label),
                  )
                else ...[
                  OxButton(
                    label: _notificationPermission == 'settings'
                        ? '打开通知设置'
                        : '申请通知权限',
                    tone: OxButtonTone.secondary,
                    busy: _requestingNotification,
                    onPressed: _requestingNotification
                        ? null
                        : _requestNotifications,
                  ),
                  if (_notificationPermission == 'unavailable')
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        '请在系统的应用通知设置中查看权限。',
                        style: t.typography.bodyMuted,
                      ),
                    ),
                ],
                Divider(height: t.spacing.lg, color: t.colors.borderSubtle),
                Text('麦克风', style: t.typography.sectionTitle),
                SizedBox(height: t.spacing.xs),
                Text('开启语音或录音时，系统会询问麦克风权限。', style: t.typography.body),
              ],
            ),
          ),
          SizedBox(height: t.spacing.md),
        ],
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: const Icon(Icons.shield_outlined),
                title: '工具权限等级',
                subtitle: _permissionLabel(providers.toolPermissionMode),
                showChevron: true,
                showDivider: false,
                onTap: () =>
                    _openSettings(PermissionsPage(providers: providers)),
              ),
            ],
          ),
        ),
        SizedBox(height: t.spacing.sm),
        Text(
          '工具等级决定 Ox 的 Agent 可以读取、写入或执行哪些操作。CLI 的权限在对应的 Harness 中管理。',
          style: t.typography.bodyMuted,
        ),
      ],
    );
  }

  Widget _buildProfile(OxThemeTokens t, OxAppProviders providers) {
    final agent = providers.currentAgent;
    final useHarness = providers.agentUsesHarness(agent);
    final cwd = useHarness
        ? providers.resolveHarnessConfig(agent).cwd.trim()
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('人物资料与工作区', style: _heading(t)),
        SizedBox(height: t.spacing.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: const Icon(Icons.person_outline_rounded),
                title: '个人资料',
                subtitle: providers.userNickname.trim().isEmpty
                    ? null
                    : providers.userNickname,
                showChevron: true,
                onTap: () async {
                  await OxUserProfileSheet.show(context, providers);
                  if (mounted) setState(() {});
                },
              ),
              OxListTile(
                leading: const Icon(Icons.badge_outlined),
                title: 'Agent',
                subtitle: agent.name,
                showChevron: true,
                onTap: () =>
                    _openSettings(AgentWorkspacePage(providers: providers)),
              ),
              OxListTile(
                leading: const Icon(Icons.folder_open_outlined),
                title: '工作区',
                subtitle: useHarness
                    ? (cwd.isEmpty ? '选择运行目录' : cwd)
                    : '新建或导入文档',
                showChevron: true,
                onTap: () => _openSettings(
                  useHarness
                      ? HarnessConnectionPage(
                          providers: providers,
                          agentId: agent.id,
                        )
                      : WorkspacePage(providers: providers),
                ),
              ),
              OxListTile(
                leading: const Icon(Icons.tune_rounded),
                title: '默认权限等级',
                subtitle: _permissionLabel(providers.toolPermissionMode),
                showChevron: true,
                showDivider: false,
                onTap: () =>
                    _openSettings(PermissionsPage(providers: providers)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOpenSourceStep(OxThemeTokens t, OnboardingDraft draft) {
    final c = t.colors;
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('开源协议与 AI 编码说明', style: _heading(t)),
        SizedBox(height: sp.md),
        _buildPaperCard(
          t,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('AGPL-3.0-or-later', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              Text(
                '本客户端依据 GNU Affero General Public License v3.0 或更高版本发布。修改或通过网络提供派生服务时，需保持源码可获取。',
                style: t.typography.body,
              ),
              SizedBox(height: sp.md),
              Divider(color: c.border),
              SizedBox(height: sp.md),
              Text('AI 辅助实现声明', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              Text(
                '部分界面与工具代码在 AI 辅助下完成，并经过人工审阅与测试；关键凭据与权限边界由本地逻辑控制。',
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        _buildCheckCard(
          t,
          title: '我已阅读并理解开源协议与 AI 编码说明',
          checked: draft.acceptedOpenSource,
          onToggle: () => _controller.update(
            (d) => d.copyWith(acceptedOpenSource: !d.acceptedOpenSource),
          ),
        ),
      ],
    );
  }

  Widget _buildLegalStep(OxThemeTokens t, OnboardingDraft draft) {
    final c = t.colors;
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('数据留存与执行边界', style: _heading(t)),
        SizedBox(height: sp.md),
        _buildPaperCard(
          t,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('本地数据留存', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              Text(
                '对话记录、API 凭据与 Agent 配置默认保存于本地存储，不会上传至第三方托管服务器。',
                style: t.typography.body,
              ),
              SizedBox(height: sp.md),
              Divider(color: c.border),
              SizedBox(height: sp.md),
              Text('Agent 权限风险', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              Text(
                '启用联网检索、文件读写或容器执行工具后，模型输出可能触发真实外部请求。请审慎授权并核验高风险操作。',
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        _buildCheckCard(
          t,
          title: widget.providers == null ? '我了解本地留存机制并自行承担工具调用风险' : '我已阅读并同意',
          checked: draft.acceptedLegal,
          onToggle: () => _controller.update(
            (d) => d.copyWith(acceptedLegal: !d.acceptedLegal),
          ),
        ),
      ],
    );
  }

  Widget _buildConnectionStep(OxThemeTokens t, OnboardingDraft draft) {
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('选择模型接入方式', style: _heading(t)),
        if (widget.providers == null) ...[
          SizedBox(height: sp.xs),
          Text('后续可在设置中随时切换或补充。', style: t.typography.bodyMuted),
        ],
        SizedBox(height: sp.md),
        _buildModeOption(
          t,
          mode: ConnectionMode.apiKeyDirect,
          title: _guided ? 'API Key' : 'API Key 直连',
          subtitle: '连接模型服务，选择要用的模型。',
          selected: draft.connectionMode == ConnectionMode.apiKeyDirect,
        ),
        if (oxAvailableLocalHarness != null) ...[
          SizedBox(height: sp.sm),
          _buildModeOption(
            t,
            mode: ConnectionMode.localContainer,
            title: _guided
                ? 'Ox Linux'
                : (_desktopLocal ? '本机 Linux' : '本地容器运行时'),
            subtitle: _desktopLocal
                ? '使用本机已安装的 CLI。'
                : '在手机的 Ubuntu 里安装和运行 CLI。',
            selected: draft.connectionMode == ConnectionMode.localContainer,
          ),
        ],
        SizedBox(height: sp.sm),
        _buildModeOption(
          t,
          mode: ConnectionMode.lanService,
          title: _guided ? '设备' : '局域网服务',
          subtitle: widget.providers == null
              ? '连接同一内网中的自建推理节点或家庭服务器。'
              : '配对另一台设备的 Host，或连接它的模型 API。',
          selected: draft.connectionMode == ConnectionMode.lanService,
        ),
      ],
    );
  }

  Widget _buildConnectionSettings(OxThemeTokens t, OnboardingDraft draft) {
    final providers = widget.providers!;
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        switch (draft.connectionMode) {
          ConnectionMode.apiKeyDirect => Text('配置模型', style: _heading(t)),
          ConnectionMode.localContainer => Text(
            _desktopLocal ? '本机 Linux' : '本机 Ubuntu',
            style: _heading(t),
          ),
          ConnectionMode.lanService => Text('局域网服务', style: _heading(t)),
        },
        SizedBox(height: sp.md),
        if (draft.connectionMode == ConnectionMode.lanService) ...[
          OxSegmentedControl<bool>(
            items: const [
              OxSegmentItem(value: false, label: 'Harness Host'),
              OxSegmentItem(value: true, label: '模型 API'),
            ],
            selectedValue: draft.lanModelApi,
            onChanged: (api) =>
                _controller.update((d) => d.copyWith(lanModelApi: api)),
          ),
          SizedBox(height: sp.md),
        ],
        OnboardingStepTransition(
          step: draft.lanModelApi ? 1 : 0,
          child: _connectionActions(t, draft, providers),
        ),
        if (draft.connectionMode != ConnectionMode.localContainer &&
            !_connectionReady(providers, draft)) ...[
          SizedBox(height: sp.sm),
          OxButton(
            label: '稍后配置模型',
            tone: OxButtonTone.ghost,
            onPressed: () => _controller.jumpTo(OnboardingStep.firstAgent),
          ),
        ],
      ],
    );
  }

  Widget _connectionActions(
    OxThemeTokens t,
    OnboardingDraft draft,
    OxAppProviders providers,
  ) {
    final sp = t.spacing;
    final current = providers.activeProvider;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (draft.usesModelApi) ...[
          OxCard(
            padding: EdgeInsets.zero,
            child: OxListTile(
              title: 'Provider',
              subtitle: providers.hasConfiguredProvider && current != null
                  ? '${current.name} · ${current.selectedModel}'
                  : '添加服务地址并选择模型',
              showChevron: true,
              showDivider: false,
              onTap: () => _openSettings(
                ProvidersPage(
                  providersState: providers,
                  preferCustomEndpoint:
                      draft.connectionMode == ConnectionMode.lanService,
                ),
              ),
            ),
          ),
          if (providers.agentUsesHarness(providers.currentAgent)) ...[
            SizedBox(height: sp.sm),
            OxButton(
              label: '更改 Agent 的接入方式',
              tone: OxButtonTone.secondary,
              onPressed: () => _openSettings(
                HarnessConnectionPage(
                  providers: providers,
                  agentId: providers.currentAgentId,
                ),
              ),
            ),
          ],
        ] else if (draft.connectionMode == ConnectionMode.localContainer) ...[
          if (oxAvailableLocalHarness == oxContainerHarnessEndpoint) ...[
            OxButton(
              label: providers.containerService.state.usable
                  ? '管理 Ubuntu'
                  : '现在安装',
              onPressed: () => _openSettings(
                ContainerManagePage(
                  providers: providers,
                  installIfMissing: true,
                ),
              ),
            ),
            SizedBox(height: sp.sm),
          ],
          OxButton(
            label: '配置 Harness',
            tone: _desktopLocal ? OxButtonTone.primary : OxButtonTone.secondary,
            onPressed: () => _openSettings(
              HarnessConnectionPage(
                preferLocal: true,
                providers: providers,
                agentId: providers.currentAgentId,
              ),
            ),
          ),
          SizedBox(height: sp.sm),
          OxButton(
            label: _desktopLocal || providers.containerService.state.usable
                ? '稍后连接'
                : '稍后到设置安装',
            tone: OxButtonTone.secondary,
            onPressed: () => _controller.jumpTo(OnboardingStep.firstAgent),
          ),
        ] else
          OxButton(
            label: '配置 Host 连接',
            icon: Icons.devices_rounded,
            onPressed: () => _openSettings(
              HarnessConnectionPage(
                providers: providers,
                agentId: providers.currentAgentId,
                remoteEndpointDraft: '',
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCredentialsStep(OxThemeTokens t, OnboardingDraft draft) {
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('填写连接凭据', style: _heading(t)),
        SizedBox(height: sp.md),
        _buildPaperCard(
          t,
          child: switch (draft.connectionMode) {
            ConnectionMode.apiKeyDirect => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildTextInput(
                  t,
                  label: '服务商 (Provider)',
                  initialValue: draft.apiProvider,
                  onChanged: (v) =>
                      _controller.update((d) => d.copyWith(apiProvider: v)),
                ),
                SizedBox(height: sp.md),
                _buildTextInput(
                  t,
                  label: 'API Key',
                  initialValue: draft.apiKey,
                  obscureText: true,
                  onChanged: (v) =>
                      _controller.update((d) => d.copyWith(apiKey: v)),
                ),
                SizedBox(height: sp.md),
                _buildTextInput(
                  t,
                  label: '自定义 Base URL（可选）',
                  initialValue: draft.apiBaseUrl,
                  onChanged: (v) =>
                      _controller.update((d) => d.copyWith(apiBaseUrl: v)),
                ),
              ],
            ),
            ConnectionMode.localContainer => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildTextInput(
                  t,
                  label: '容器套接字 / Endpoint',
                  initialValue: draft.containerEndpoint,
                  onChanged: (v) => _controller.update(
                    (d) => d.copyWith(containerEndpoint: v),
                  ),
                ),
                SizedBox(height: sp.md),
                _buildTextInput(
                  t,
                  label: '运行时镜像',
                  initialValue: draft.containerImage,
                  onChanged: (v) =>
                      _controller.update((d) => d.copyWith(containerImage: v)),
                ),
              ],
            ),
            ConnectionMode.lanService => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildTextInput(
                  t,
                  label: '局域网服务地址',
                  initialValue: draft.lanHost,
                  onChanged: (v) =>
                      _controller.update((d) => d.copyWith(lanHost: v)),
                ),
                SizedBox(height: sp.md),
                _buildTextInput(
                  t,
                  label: '访问令牌（可选）',
                  initialValue: draft.lanToken,
                  obscureText: true,
                  onChanged: (v) =>
                      _controller.update((d) => d.copyWith(lanToken: v)),
                ),
              ],
            ),
          },
        ),
      ],
    );
  }

  Widget _buildFirstAgentStep(OxThemeTokens t, OnboardingDraft draft) {
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('创建第一个 Agent', style: _heading(t)),
        SizedBox(height: sp.md),
        _buildPaperCard(
          t,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildTextInput(
                t,
                label: 'Agent 名称',
                initialValue: draft.agentName,
                onChanged: (v) =>
                    _controller.update((d) => d.copyWith(agentName: v)),
              ),
              SizedBox(height: sp.md),
              _buildTextInput(
                t,
                label: '初始系统指令',
                initialValue: draft.agentPrompt,
                maxLines: 4,
                onChanged: (v) =>
                    _controller.update((d) => d.copyWith(agentPrompt: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReadyStep(OxThemeTokens t, OnboardingDraft draft) {
    final c = t.colors;
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('已就绪', style: _heading(t)),
        SizedBox(height: sp.md),
        _buildPaperCard(
          t,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSummaryRow(t, '接入方式', draft.connectionMode.name),
              Divider(color: c.border, height: sp.lg),
              _buildSummaryRow(t, '首个 Agent', draft.agentName),
              Divider(color: c.border, height: sp.lg),
              _buildSummaryRow(t, '指令摘要', draft.agentPrompt),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryRow(OxThemeTokens t, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 88, child: Text(label, style: t.typography.label)),
        SizedBox(width: t.spacing.sm),
        Expanded(
          child: Text(
            value,
            style: t.typography.body,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildPaperCard(OxThemeTokens t, {required Widget child}) {
    final c = t.colors;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(t.spacing.cardPadding),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(color: c.border),
      ),
      child: child,
    );
  }

  Widget _buildCheckCard(
    OxThemeTokens t, {
    required String title,
    required bool checked,
    required VoidCallback onToggle,
  }) {
    final c = t.colors;
    final sp = t.spacing;

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: title,
      checked: checked,
      onTap: onToggle,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onToggle,
          borderRadius: t.radius.cardBorderRadius,
          child: Ink(
            padding: EdgeInsets.all(sp.cardPadding),
            decoration: BoxDecoration(
              color: checked ? c.accentSoft : c.surfaceElevated,
              borderRadius: t.radius.cardBorderRadius,
              border: Border.all(color: checked ? c.accent : c.border),
            ),
            child: Row(
              children: [
                Icon(
                  checked ? Icons.check_box : Icons.check_box_outline_blank,
                  size: 20,
                  color: checked ? c.accent : c.inkMuted,
                ),
                SizedBox(width: sp.sm),
                Expanded(child: Text(title, style: t.typography.body)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildModeOption(
    OxThemeTokens t, {
    required ConnectionMode mode,
    required String title,
    required String subtitle,
    required bool selected,
  }) {
    final c = t.colors;
    final sp = t.spacing;

    void select() =>
        _controller.update((d) => d.copyWith(connectionMode: mode));
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$title，$subtitle',
      checked: selected,
      inMutuallyExclusiveGroup: true,
      onTap: select,
      child: AnimatedContainer(
        duration: OxMotionScope.of(context).scale(OxMotionSpec.microDuration),
        curve: OxMotionSpec.microCurve,
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.surface,
          borderRadius: t.radius.cardBorderRadius,
          border: Border.all(color: selected ? c.accent : c.border),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: t.radius.cardBorderRadius,
            onTap: select,
            child: Padding(
              padding: EdgeInsets.all(sp.cardPadding),
              child: Row(
                children: [
                  Icon(
                    _guided
                        ? switch (mode) {
                            ConnectionMode.apiKeyDirect => Icons.key_rounded,
                            ConnectionMode.localContainer =>
                              Icons.terminal_rounded,
                            ConnectionMode.lanService => Icons.devices_rounded,
                          }
                        : (selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off),
                    size: 22,
                    color: selected ? c.accentInk : c.inkMuted,
                  ),
                  SizedBox(width: sp.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: t.typography.cardTitle),
                        SizedBox(height: sp.xs),
                        Text(subtitle, style: t.typography.bodyMuted),
                      ],
                    ),
                  ),
                  if (_guided && selected)
                    Icon(Icons.check_rounded, size: 18, color: c.accentInk),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTextInput(
    OxThemeTokens t, {
    required String label,
    required String initialValue,
    required ValueChanged<String> onChanged,
    bool obscureText = false,
    int maxLines = 1,
  }) {
    final c = t.colors;
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.typography.label),
        SizedBox(height: sp.xs),
        TextFormField(
          key: ValueKey<String>(
            '${label}_${_controller.draft.connectionMode.name}',
          ),
          initialValue: initialValue,
          obscureText: obscureText,
          maxLines: obscureText ? 1 : maxLines,
          onChanged: onChanged,
          style: maxLines > 1 ? t.typography.mono : t.typography.body,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: c.surfaceElevated,
            contentPadding: EdgeInsets.all(sp.md),
            enabledBorder: OutlineInputBorder(
              borderRadius: t.radius.controlBorderRadius,
              borderSide: BorderSide(color: c.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: t.radius.controlBorderRadius,
              borderSide: BorderSide(color: c.accent, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }

  bool _connectionReady(OxAppProviders providers, OnboardingDraft draft) {
    final mode = draft.connectionMode;
    final agent = providers.currentAgent;
    final harness = providers.agentUsesHarness(agent);
    if (draft.usesModelApi) {
      final provider = providers.resolveProviderForAgent(agent);
      return !harness &&
          providers.hasConfiguredProvider &&
          provider != null &&
          provider.isConfigured &&
          (mode != ConnectionMode.lanService ||
              provider.protocol == 'openai') &&
          providers.resolveEffectiveModel(agentId: agent.id).isNotEmpty;
    }
    final config = providers.resolveHarnessConfig(agent);
    return harness &&
        config.isConfigured &&
        (mode == ConnectionMode.localContainer
            ? config.endpoint == oxAvailableLocalHarness
            : OxAppProviders.harnessCredentialTarget(config.endpoint) != null);
  }

  Widget _buildBottomBar(OxThemeTokens t, OnboardingDraft draft) {
    final c = t.colors;
    final sp = t.spacing;
    final isLast = draft.currentStep == OnboardingStep.ready;
    final providers = widget.providers;
    final sharedConnection =
        providers != null && draft.currentStep == OnboardingStep.credentials;
    final enabled = sharedConnection
        ? _connectionReady(providers, draft)
        : _controller.canProceed;
    if (providers != null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          sp.pageHorizontal,
          sp.sm,
          sp.pageHorizontal,
          sp.md,
        ),
        child: OxButton(
          label: isLast ? '完成并进入首页' : '继续',
          expanded: true,
          busy: _submitting,
          onPressed: !enabled || _submitting
              ? null
              : () async {
                  if (isLast) {
                    setState(() => _submitting = true);
                    try {
                      await widget.onComplete?.call(draft);
                    } finally {
                      if (mounted) setState(() => _submitting = false);
                    }
                  } else if (sharedConnection) {
                    _controller.jumpTo(OnboardingStep.firstAgent);
                  } else {
                    _controller.next();
                  }
                },
        ),
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: sp.pageHorizontal,
        vertical: sp.md,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          if (_controller.canGoBack)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _controller.back,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: sp.lg,
                  vertical: sp.md,
                ),
                decoration: BoxDecoration(
                  color: c.surfaceSubtle,
                  borderRadius: t.radius.controlBorderRadius,
                  border: Border.all(color: c.border),
                ),
                child: Text('上一步', style: t.typography.label),
              ),
            ),
          if (_controller.canGoBack) SizedBox(width: sp.sm),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: (enabled && !_submitting)
                  ? () async {
                      if (isLast) {
                        setState(() => _submitting = true);
                        try {
                          await widget.onComplete?.call(draft);
                        } finally {
                          if (mounted) setState(() => _submitting = false);
                        }
                      } else {
                        _controller.next();
                      }
                    }
                  : null,
              child: Container(
                alignment: Alignment.center,
                padding: EdgeInsets.symmetric(vertical: sp.md),
                decoration: BoxDecoration(
                  color: enabled ? c.accent : c.surfaceSubtle,
                  borderRadius: t.radius.controlBorderRadius,
                ),
                child: Text(
                  isLast ? '完成并进入首页' : '继续',
                  style: t.typography.label.copyWith(
                    color: enabled ? c.accentOn : c.inkMuted,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
