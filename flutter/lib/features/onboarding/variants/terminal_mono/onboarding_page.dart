import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/onboarding/onboarding_state.dart';

class TerminalMonoOnboardingPage extends StatefulWidget {
  const TerminalMonoOnboardingPage({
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
  State<TerminalMonoOnboardingPage> createState() =>
      _TerminalMonoOnboardingPageState();
}

class _TerminalMonoOnboardingPageState
    extends State<TerminalMonoOnboardingPage> {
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

  String _stepCode(OnboardingStep step) {
    switch (step) {
      case OnboardingStep.openSourceNotice:
        return 'STEP_01 // LICENSE_AND_AI';
      case OnboardingStep.legalDisclaimer:
      case OnboardingStep.permissions:
        return 'STEP_02 // DATA_AND_RISK';
      case OnboardingStep.connectionMode:
        return 'STEP_03 // TRANSPORT';
      case OnboardingStep.credentials:
        return 'STEP_04 // CREDENTIALS';
      case OnboardingStep.firstAgent:
        return 'STEP_05 // INIT_AGENT';
      case OnboardingStep.ready:
        return 'STEP_06 // COMMIT';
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
                        _controller.steps.length,
                    height: 3.5,
                    segments: _controller.steps.length,
                    trackColor: c.surfaceMuted,
                    fillColor: c.accent,
                  ),
                ),
                if (draft.resumedFromDisk) _buildResumeLine(t),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.all(sp.pageHorizontal),
                    children: [
                      _buildBody(t, draft),
                      SizedBox(height: sp.xl),
                    ],
                  ),
                ),
                _buildFooter(t, draft),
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
        border: Border(bottom: BorderSide(color: c.borderStrong)),
      ),
      child: Row(
        children: [
          if (_controller.canGoBack)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _controller.back,
              child: Padding(
                padding: EdgeInsets.only(right: sp.sm, top: sp.xs, bottom: sp.xs),
                child: Icon(Icons.chevron_left, size: 22, color: c.accent),
              ),
            ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'BOOTSTRAP.SH',
                  style: ty.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  _stepCode(draft.currentStep),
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
            child: Text(
              '[SKIP]',
              style: ty.label.copyWith(color: c.inkMuted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResumeLine(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal, vertical: sp.xs + 2),
      decoration: BoxDecoration(
        color: c.accentSoft,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Text(
        '> SESSION_RESTORED_FROM_CHECKPOINT',
        style: t.typography.label.copyWith(color: c.accent),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildBody(OxThemeTokens t, OnboardingDraft draft) {
    final c = t.colors;
    final sp = t.spacing;

    switch (draft.currentStep) {
      case OnboardingStep.openSourceNotice:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildPanel(
              t,
              title: 'LICENSE: AGPL-3.0-or-later',
              body:
                  'Source obligations apply on modification or network distribution. Core runtime includes AI-assisted code reviewed before merge.',
            ),
            SizedBox(height: sp.md),
            _buildToggleTile(
              t,
              label: '[ACK] ACCEPT_LICENSE_AND_AI_NOTICE',
              checked: draft.acceptedOpenSource,
              onTap: () => _controller.update(
                (d) => d.copyWith(acceptedOpenSource: !d.acceptedOpenSource),
              ),
            ),
          ],
        );
      case OnboardingStep.legalDisclaimer:
      case OnboardingStep.permissions:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildPanel(
              t,
              title: 'DATA_RETENTION & TOOL_RISK',
              body:
                  'Credentials and logs remain local by default. Enabled tools (network/filesystem/container) execute real actions under your authority.',
            ),
            SizedBox(height: sp.md),
            _buildToggleTile(
              t,
              label: '[ACK] ACCEPT_LOCAL_STORAGE_AND_RISK',
              checked: draft.acceptedLegal,
              onTap: () => _controller.update(
                (d) => d.copyWith(acceptedLegal: !d.acceptedLegal),
              ),
            ),
          ],
        );
      case OnboardingStep.connectionMode:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildModeRow(t, ConnectionMode.apiKeyDirect, 'MODE_A // API_KEY_DIRECT', draft.connectionMode),
            SizedBox(height: sp.sm),
            _buildModeRow(t, ConnectionMode.localContainer, 'MODE_B // LOCAL_CONTAINER', draft.connectionMode),
            SizedBox(height: sp.sm),
            _buildModeRow(t, ConnectionMode.lanService, 'MODE_C // LAN_SERVICE', draft.connectionMode),
          ],
        );
      case OnboardingStep.credentials:
        return Container(
          padding: EdgeInsets.all(sp.cardPadding),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: t.radius.cardBorderRadius,
            border: Border.all(color: c.border),
          ),
          child: switch (draft.connectionMode) {
            ConnectionMode.apiKeyDirect => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildInput(t, 'provider', draft.apiProvider, (v) => _controller.update((d) => d.copyWith(apiProvider: v))),
                  SizedBox(height: sp.md),
                  _buildInput(t, 'api_key', draft.apiKey, (v) => _controller.update((d) => d.copyWith(apiKey: v)), obscureText: true),
                  SizedBox(height: sp.md),
                  _buildInput(t, 'base_url (optional)', draft.apiBaseUrl, (v) => _controller.update((d) => d.copyWith(apiBaseUrl: v))),
                ],
              ),
            ConnectionMode.localContainer => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildInput(t, 'socket_endpoint', draft.containerEndpoint, (v) => _controller.update((d) => d.copyWith(containerEndpoint: v))),
                  SizedBox(height: sp.md),
                  _buildInput(t, 'image_ref', draft.containerImage, (v) => _controller.update((d) => d.copyWith(containerImage: v))),
                ],
              ),
            ConnectionMode.lanService => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildInput(t, 'lan_url', draft.lanHost, (v) => _controller.update((d) => d.copyWith(lanHost: v))),
                  SizedBox(height: sp.md),
                  _buildInput(t, 'bearer_token', draft.lanToken, (v) => _controller.update((d) => d.copyWith(lanToken: v)), obscureText: true),
                ],
              ),
          },
        );
      case OnboardingStep.firstAgent:
        return Container(
          padding: EdgeInsets.all(sp.cardPadding),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: t.radius.cardBorderRadius,
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildInput(t, 'agent_id', draft.agentName, (v) => _controller.update((d) => d.copyWith(agentName: v))),
              SizedBox(height: sp.md),
              _buildInput(t, 'system_prompt', draft.agentPrompt, (v) => _controller.update((d) => d.copyWith(agentPrompt: v)), maxLines: 4),
            ],
          ),
        );
      case OnboardingStep.ready:
        return _buildPanel(
          t,
          title: 'READY_TO_BOOT',
          body: 'transport=${draft.connectionMode.name}\nagent=${draft.agentName}',
        );
    }
  }

  Widget _buildPanel(OxThemeTokens t, {required String title, required String body}) {
    final c = t.colors;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(t.spacing.cardPadding),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.typography.sectionTitle.copyWith(color: c.accent)),
          SizedBox(height: t.spacing.sm),
          Text(body, style: t.typography.mono),
        ],
      ),
    );
  }

  Widget _buildToggleTile(
    OxThemeTokens t, {
    required String label,
    required bool checked,
    required VoidCallback onTap,
  }) {
    final c = t.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(t.spacing.cardPadding),
        decoration: BoxDecoration(
          color: checked ? c.accentSoft : c.surface,
          borderRadius: t.radius.cardBorderRadius,
          border: Border.all(color: checked ? c.accent : c.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: t.typography.mono.copyWith(
                  color: checked ? c.accent : c.inkPrimary,
                ),
              ),
            ),
            SizedBox(width: t.spacing.sm),
            Text(
              checked ? '[YES]' : '[NO]',
              style: t.typography.label.copyWith(
                color: checked ? c.accent : c.inkMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModeRow(
    OxThemeTokens t,
    ConnectionMode mode,
    String label,
    ConnectionMode current,
  ) {
    final selected = mode == current;
    final c = t.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _controller.update((d) => d.copyWith(connectionMode: mode)),
      child: Container(
        padding: EdgeInsets.all(t.spacing.cardPadding),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.surface,
          borderRadius: t.radius.cardBorderRadius,
          border: Border.all(color: selected ? c.accent : c.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: t.typography.mono.copyWith(
                  color: selected ? c.accent : c.inkPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            SizedBox(width: t.spacing.sm),
            Text(
              selected ? '<ACTIVE>' : '<IDLE>',
              style: t.typography.label.copyWith(
                color: selected ? c.accent : c.inkMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInput(
    OxThemeTokens t,
    String keyLabel,
    String initialValue,
    ValueChanged<String> onChanged, {
    bool obscureText = false,
    int maxLines = 1,
  }) {
    final c = t.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$keyLabel:', style: t.typography.label),
        SizedBox(height: t.spacing.xs),
        TextFormField(
          key: ValueKey<String>('${keyLabel}_${_controller.draft.connectionMode.name}'),
          initialValue: initialValue,
          obscureText: obscureText,
          maxLines: obscureText ? 1 : maxLines,
          onChanged: onChanged,
          style: t.typography.mono,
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
              borderSide: BorderSide(color: c.accent),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFooter(OxThemeTokens t, OnboardingDraft draft) {
    final c = t.colors;
    final sp = t.spacing;
    final isLast = draft.currentStep == OnboardingStep.ready;
    final enabled = _controller.canProceed;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal, vertical: sp.md),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.borderStrong)),
      ),
      child: Row(
        children: [
          if (_controller.canGoBack)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _controller.back,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: sp.md, vertical: sp.md),
                decoration: BoxDecoration(
                  color: c.surfaceSubtle,
                  borderRadius: t.radius.controlBorderRadius,
                  border: Border.all(color: c.border),
                ),
                child: Text('BACK', style: t.typography.label),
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
                  isLast ? 'LAUNCH_HOME' : 'NEXT >>',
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
