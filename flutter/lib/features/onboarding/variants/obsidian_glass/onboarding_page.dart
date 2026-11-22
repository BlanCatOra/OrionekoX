import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/onboarding/onboarding_state.dart';
import 'package:ox_glass/ox_glass.dart';

class ObsidianGlassOnboardingPage extends StatefulWidget {
  const ObsidianGlassOnboardingPage({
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
  State<ObsidianGlassOnboardingPage> createState() =>
      _ObsidianGlassOnboardingPageState();
}

class _ObsidianGlassOnboardingPageState
    extends State<ObsidianGlassOnboardingPage> {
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
        return '开源协议与 AI 说明';
      case OnboardingStep.legalDisclaimer:
        return '数据留存与风险边界';
      case OnboardingStep.connectionMode:
        return '选择接入方式';
      case OnboardingStep.credentials:
        return '填写连接凭据';
      case OnboardingStep.firstAgent:
        return '初始化首个 Agent';
      case OnboardingStep.ready:
        return '准备进入首页';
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
          body: Stack(
            children: [
              Positioned(
                top: -90,
                left: -70,
                child: IgnorePointer(
                  child: Container(
                    width: 300,
                    height: 300,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: <Color>[
                          c.accent.withValues(alpha: 0.22),
                          c.accent.withValues(alpha: 0.06),
                          const Color(0x00000000),
                        ],
                        stops: const <double>[0.0, 0.52, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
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
                          _buildStepContent(t, draft),
                          SizedBox(height: sp.xl),
                        ],
                      ),
                    ),
                    _buildBottomBar(t, draft),
                  ],
                ),
              ),
            ],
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
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.glassBorder, width: 0.8)),
      ),
      child: OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: BorderRadius.zero,
        tintColor: c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: const Color(0x00000000),
        borderWidth: 0,
        innerHighlightColor: const Color(0x00000000),
        tier: OxGlassBlurTier.live,
        padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
        child: SizedBox(
          height: sp.topBarHeight,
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
                      '欢迎使用',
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
        ),
      ),
    );
  }

  Widget _buildResumeBanner(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal, vertical: sp.sm),
      color: c.accentSoft,
      child: Text(
        '已恢复上次未完成的引导进度',
        style: t.typography.label.copyWith(color: c.accent),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildStepContent(OxThemeTokens t, OnboardingDraft draft) {
    final sp = t.spacing;

    switch (draft.currentStep) {
      case OnboardingStep.openSourceNotice:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildGlassPanel(
              t,
              title: '开源与 AI 声明',
              tier: OxGlassBlurTier.live,
              child: Text(
                '遵循 AGPL-3.0-or-later 开源协议发布。界面与部分工程模块包含 AI 辅助编写代码，核心逻辑均经过本地校验。',
                style: t.typography.body,
              ),
            ),
            SizedBox(height: sp.md),
            _buildCheckGlass(
              t,
              label: '我已阅读并同意开源与 AI 声明',
              checked: draft.acceptedOpenSource,
              onTap: () => _controller.update(
                (d) => d.copyWith(acceptedOpenSource: !d.acceptedOpenSource),
              ),
            ),
          ],
        );
      case OnboardingStep.legalDisclaimer:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildGlassPanel(
              t,
              title: '数据与权限免责',
              tier: OxGlassBlurTier.live,
              child: Text(
                '凭据与记录仅存留于本地设备。授权 Agent 使用联网、文件或容器能力时，外部操作风险由使用者自行评估承担。',
                style: t.typography.body,
              ),
            ),
            SizedBox(height: sp.md),
            _buildCheckGlass(
              t,
              label: '我已知悉数据留存与权限风险',
              checked: draft.acceptedLegal,
              onTap: () => _controller.update(
                (d) => d.copyWith(acceptedLegal: !d.acceptedLegal),
              ),
            ),
          ],
        );
      case OnboardingStep.connectionMode:
        return Column(
          children: [
            _buildModeGlass(t, ConnectionMode.apiKeyDirect, 'API Key 直连', '直连官方或兼容接口', draft.connectionMode),
            SizedBox(height: sp.sm),
            _buildModeGlass(t, ConnectionMode.localContainer, '本地容器', '连接本机容器运行时', draft.connectionMode),
            SizedBox(height: sp.sm),
            _buildModeGlass(t, ConnectionMode.lanService, '局域网服务', '连接内网自建节点', draft.connectionMode),
          ],
        );
      case OnboardingStep.credentials:
        return _buildGlassPanel(
          t,
          title: '连接凭据',
          tier: OxGlassBlurTier.staticBlur,
          child: switch (draft.connectionMode) {
            ConnectionMode.apiKeyDirect => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildInput(t, '服务商', draft.apiProvider, (v) => _controller.update((d) => d.copyWith(apiProvider: v))),
                  SizedBox(height: sp.md),
                  _buildInput(t, 'API Key', draft.apiKey, (v) => _controller.update((d) => d.copyWith(apiKey: v)), obscureText: true),
                  SizedBox(height: sp.md),
                  _buildInput(t, 'Base URL（可选）', draft.apiBaseUrl, (v) => _controller.update((d) => d.copyWith(apiBaseUrl: v))),
                ],
              ),
            ConnectionMode.localContainer => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildInput(t, '容器套接字', draft.containerEndpoint, (v) => _controller.update((d) => d.copyWith(containerEndpoint: v))),
                  SizedBox(height: sp.md),
                  _buildInput(t, '镜像地址', draft.containerImage, (v) => _controller.update((d) => d.copyWith(containerImage: v))),
                ],
              ),
            ConnectionMode.lanService => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildInput(t, '局域网地址', draft.lanHost, (v) => _controller.update((d) => d.copyWith(lanHost: v))),
                  SizedBox(height: sp.md),
                  _buildInput(t, '访问令牌（可选）', draft.lanToken, (v) => _controller.update((d) => d.copyWith(lanToken: v)), obscureText: true),
                ],
              ),
          },
        );
      case OnboardingStep.firstAgent:
        return _buildGlassPanel(
          t,
          title: '创建首个 Agent',
          tier: OxGlassBlurTier.staticBlur,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildInput(t, 'Agent 名称', draft.agentName, (v) => _controller.update((d) => d.copyWith(agentName: v))),
              SizedBox(height: sp.md),
              _buildInput(t, '系统提示词', draft.agentPrompt, (v) => _controller.update((d) => d.copyWith(agentPrompt: v)), maxLines: 4),
            ],
          ),
        );
      case OnboardingStep.ready:
        return _buildGlassPanel(
          t,
          title: '配置完成',
          tier: OxGlassBlurTier.live,
          child: Text(
            '接入方式：${draft.connectionMode.name}\n默认 Agent：${draft.agentName}',
            style: t.typography.body,
          ),
        );
    }
  }

  Widget _buildGlassPanel(
    OxThemeTokens t, {
    required String title,
    required OxGlassBlurTier tier,
    required Widget child,
  }) {
    final c = t.colors;
    return OxGlassSurface(
      blurSigma: t.glass.blurSigma,
      saturation: t.glass.saturation,
      borderRadius: t.radius.cardBorderRadius,
      tintColor: c.glassTint,
      fallbackColor: c.glassFallback,
      borderColor: c.glassBorder,
      borderWidth: t.glass.borderWidth,
      innerHighlightColor: c.glassHighlight,
      tier: tier,
      padding: EdgeInsets.all(t.spacing.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.typography.sectionTitle),
          SizedBox(height: t.spacing.md),
          child,
        ],
      ),
    );
  }

  Widget _buildCheckGlass(
    OxThemeTokens t, {
    required String label,
    required bool checked,
    required VoidCallback onTap,
  }) {
    final c = t.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: t.radius.cardBorderRadius,
        tintColor: checked ? c.accentSoft : c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: checked ? c.accent : c.glassBorder,
        borderWidth: t.glass.borderWidth,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.staticBlur,
        padding: EdgeInsets.all(t.spacing.cardPadding),
        child: Row(
          children: [
            Icon(
              checked ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 20,
              color: checked ? c.accent : c.inkMuted,
            ),
            SizedBox(width: t.spacing.sm),
            Expanded(child: Text(label, style: t.typography.body)),
          ],
        ),
      ),
    );
  }

  Widget _buildModeGlass(
    OxThemeTokens t,
    ConnectionMode mode,
    String title,
    String subtitle,
    ConnectionMode current,
  ) {
    final selected = mode == current;
    final c = t.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _controller.update((d) => d.copyWith(connectionMode: mode)),
      child: OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: t.radius.cardBorderRadius,
        tintColor: selected ? c.accentSoft : c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: selected ? c.accent : c.glassBorder,
        borderWidth: t.glass.borderWidth,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.staticBlur,
        padding: EdgeInsets.all(t.spacing.cardPadding),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              size: 20,
              color: selected ? c.accent : c.inkMuted,
            ),
            SizedBox(width: t.spacing.sm),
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
                  Text(subtitle, style: t.typography.bodyMuted),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInput(
    OxThemeTokens t,
    String label,
    String initialValue,
    ValueChanged<String> onChanged, {
    bool obscureText = false,
    int maxLines = 1,
  }) {
    final c = t.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.typography.label),
        SizedBox(height: t.spacing.xs),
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
            fillColor: c.surfaceSubtle,
            contentPadding: EdgeInsets.all(t.spacing.md),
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
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.glassBorder, width: 0.8)),
      ),
      child: OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: BorderRadius.zero,
        tintColor: c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: const Color(0x00000000),
        borderWidth: 0,
        innerHighlightColor: const Color(0x00000000),
        tier: OxGlassBlurTier.live,
        padding: EdgeInsets.symmetric(
          horizontal: sp.pageHorizontal,
          vertical: sp.md,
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
                  isLast ? '进入首页' : '继续',
                  style: t.typography.label.copyWith(
                    color: enabled ? c.accentOn : c.inkMuted,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
