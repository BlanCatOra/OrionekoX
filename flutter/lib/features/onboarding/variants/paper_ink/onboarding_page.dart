import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/onboarding/onboarding_state.dart';

class PaperInkOnboardingPage extends StatefulWidget {
  const PaperInkOnboardingPage({
    super.key,
    this.initialSnapshot,
    this.onPersist,
    this.onComplete,
    this.onSkip,
  });

  final Map<String, dynamic>? initialSnapshot;
  final void Function(Map<String, dynamic> snapshot)? onPersist;
  final FutureOr<void> Function(OnboardingDraft draft)? onComplete;
  final VoidCallback? onSkip;

  @override
  State<PaperInkOnboardingPage> createState() => _PaperInkOnboardingPageState();
}

class _PaperInkOnboardingPageState extends State<PaperInkOnboardingPage> {
  late final OnboardingController _controller;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _controller = OnboardingController(
      initialSnapshot: widget.initialSnapshot,
      onPersist: widget.onPersist,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _stepSubtitle(OnboardingStep step) {
    switch (step) {
      case OnboardingStep.openSourceNotice:
        return '第 1 项 · 开源与 AI 声明';
      case OnboardingStep.legalDisclaimer:
        return '第 2 项 · 法律与免责';
      case OnboardingStep.connectionMode:
        return '第 3 项 · 接入方式';
      case OnboardingStep.credentials:
        return '第 4 项 · 填写凭据';
      case OnboardingStep.firstAgent:
        return '第 5 项 · 创建首个 Agent';
      case OnboardingStep.ready:
        return '第 6 项 · 准备就绪';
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
        return Scaffold(
          backgroundColor: c.canvas,
          body: SafeArea(
            child: Column(
              children: [
                _buildTopBar(t, draft),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    sp.pageHorizontal,
                    10,
                    sp.pageHorizontal,
                    2,
                  ),
                  child: OxSpringProgressBar(
                    value: (draft.currentStep.index + 1) /
                        OnboardingStep.values.length,
                    height: 3.5,
                    segments: OnboardingStep.values.length,
                    trackColor: c.surfaceMuted,
                    fillColor: c.accent,
                  ),
                ),
                if (draft.resumedFromDisk) _buildResumeBanner(t),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.all(sp.pageHorizontal),
                    children: [
                      _buildStepBody(t, draft),
                      SizedBox(height: sp.xl),
                    ],
                  ),
                ),
                _buildBottomBar(t, draft),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(OxThemeTokens t, OnboardingDraft draft) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return Container(
      height: sp.topBarHeight,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          if (_controller.canGoBack)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _controller.back,
              child: Padding(
                padding: EdgeInsets.only(right: sp.sm, top: sp.xs, bottom: sp.xs),
                child: Icon(Icons.arrow_back, size: 20, color: c.inkPrimary),
              ),
            ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '首次配置引导',
                  style: ty.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  _stepSubtitle(draft.currentStep),
                  style: ty.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(width: sp.sm),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onSkip,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: sp.xs, vertical: sp.xs),
              child: Text(
                '跳过',
                style: ty.label.copyWith(color: c.inkMuted),
              ),
            ),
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
        return _buildOpenSourceStep(t, draft);
      case OnboardingStep.legalDisclaimer:
        return _buildLegalStep(t, draft);
      case OnboardingStep.connectionMode:
        return _buildConnectionStep(t, draft);
      case OnboardingStep.credentials:
        return _buildCredentialsStep(t, draft);
      case OnboardingStep.firstAgent:
        return _buildFirstAgentStep(t, draft);
      case OnboardingStep.ready:
        return _buildReadyStep(t, draft);
    }
  }

  Widget _buildOpenSourceStep(OxThemeTokens t, OnboardingDraft draft) {
    final c = t.colors;
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('开源协议与 AI 编码说明', style: t.typography.display),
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
        Text('数据留存与执行边界', style: t.typography.display),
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
          title: '我了解本地留存机制并自行承担工具调用风险',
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
        Text('选择模型接入方式', style: t.typography.display),
        SizedBox(height: sp.xs),
        Text('后续可在设置中随时切换或补充。', style: t.typography.bodyMuted),
        SizedBox(height: sp.md),
        _buildModeOption(
          t,
          mode: ConnectionMode.apiKeyDirect,
          title: 'API Key 直连',
          subtitle: '直接填写模型服务商密钥，零中间转发。',
          selected: draft.connectionMode == ConnectionMode.apiKeyDirect,
        ),
        SizedBox(height: sp.sm),
        _buildModeOption(
          t,
          mode: ConnectionMode.localContainer,
          title: '本地容器运行时',
          subtitle: '通过本机 Docker / Podman 套接字托管沙箱与模型网关。',
          selected: draft.connectionMode == ConnectionMode.localContainer,
        ),
        SizedBox(height: sp.sm),
        _buildModeOption(
          t,
          mode: ConnectionMode.lanService,
          title: '局域网服务',
          subtitle: '连接同一内网中的自建推理节点或家庭服务器。',
          selected: draft.connectionMode == ConnectionMode.lanService,
        ),
      ],
    );
  }

  Widget _buildCredentialsStep(OxThemeTokens t, OnboardingDraft draft) {
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('填写连接凭据', style: t.typography.display),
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
                    onChanged: (v) => _controller
                        .update((d) => d.copyWith(containerEndpoint: v)),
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
        Text('创建第一个 Agent', style: t.typography.display),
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
        Text('已就绪', style: t.typography.display),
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
        SizedBox(
          width: 88,
          child: Text(label, style: t.typography.label),
        ),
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

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onToggle,
      child: Container(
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
            Expanded(
              child: Text(
                title,
                style: t.typography.body,
              ),
            ),
          ],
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

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: t.radius.cardBorderRadius,
        onTap: () => _controller.update((d) => d.copyWith(connectionMode: mode)),
        child: Container(
          padding: EdgeInsets.all(sp.cardPadding),
          decoration: BoxDecoration(
            color: selected ? c.accentSoft : c.surface,
            borderRadius: t.radius.cardBorderRadius,
            border: Border.all(color: selected ? c.accent : c.border),
          ),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 20,
                color: selected ? c.accent : c.inkMuted,
              ),
              SizedBox(width: sp.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: t.typography.cardTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    SizedBox(height: sp.xs),
                    Text(
                      subtitle,
                      style: t.typography.bodyMuted,
                    ),
                  ],
                ),
              ),
            ],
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
          key: ValueKey<String>('${label}_${_controller.draft.connectionMode.name}'),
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

  Widget _buildBottomBar(OxThemeTokens t, OnboardingDraft draft) {
    final c = t.colors;
    final sp = t.spacing;
    final isLast = draft.currentStep == OnboardingStep.ready;
    final enabled = _controller.canProceed;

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
                padding: EdgeInsets.symmetric(horizontal: sp.lg, vertical: sp.md),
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
