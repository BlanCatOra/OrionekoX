import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_palette.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/onboarding/onboarding_state.dart';
import 'package:orionekox/features/onboarding/variants/obsidian_glass/onboarding_page.dart';
import 'package:orionekox/features/onboarding/variants/paper_ink/onboarding_page.dart';
import 'package:orionekox/features/onboarding/variants/terminal_mono/onboarding_page.dart';

/// 首用引导的三个视觉变体入口。
///
/// 三个变体页各自是完整实现，但此前只有浅色纸墨接了路由，
/// 另两个无法进入。这里统一入口，完成或跳过后写回同一份状态。
class OnboardingVariantsPage extends StatefulWidget {
  const OnboardingVariantsPage({super.key, this.providers});

  /// 共享状态；为空时只展示变体，不写回。
  final OxAppProviders? providers;

  @override
  State<OnboardingVariantsPage> createState() => _OnboardingVariantsPageState();
}

class _OnboardingVariantsPageState extends State<OnboardingVariantsPage> {
  OxAppProviders? get _providers => widget.providers;

  /// 完成引导：把用户填的凭据写进 Agent，并标记已完成。
  ///
  /// 三种连接方式各自映射到真实字段：
  /// - API Key 直连 → providerId + apiKey 存到 provider 配置
  /// - 本地容器 → harness=oxlinux，endpoint 存容器地址
  /// - 局域网服务 → harness=generic，endpoint + token
  ///
  /// 之前的实现只写 name 与 systemPrompt，用户填的凭据全丢——
  /// 首装完看着成功，实际发不出请求。
  Future<void> _complete(OnboardingDraft draft) async {
    final providers = _providers;
    if (providers == null) {
      Navigator.of(context).maybePop();
      return;
    }
    final name = draft.agentName.trim().isEmpty ? '默认助手' : draft.agentName;
    final prompt = draft.agentPrompt;

    var ok = true;
    switch (draft.connectionMode) {
      case ConnectionMode.apiKeyDirect:
        final providerId = _providerIdFor(draft.apiProvider);
        final existing = providers.providers
            .where((p) => p.id == providerId)
            .toList();
        if (existing.isNotEmpty) {
          final base = existing.first;
          ok = await providers.saveProvider(
            base.copyWith(
              apiKey: draft.apiKey,
              endpoint: draft.apiBaseUrl.trim().isEmpty
                  ? base.endpoint
                  : draft.apiBaseUrl.trim(),
            ),
          );
        }
        if (ok) {
          ok = await providers.saveAgent(
            OxAgentSummary(
              id: 'ox',
              name: name,
              systemPrompt: prompt,
              providerId: providerId,
            ),
          );
        }
      case ConnectionMode.localContainer:
        ok = await providers.saveAgent(
          OxAgentSummary(
            id: 'ox',
            name: name,
            systemPrompt: prompt,
            harness: 'oxlinux',
            harnessEndpoint: draft.containerEndpoint,
            harnessModel: draft.containerImage,
          ),
        );
      case ConnectionMode.lanService:
        ok = await providers.saveAgent(
          OxAgentSummary(
            id: 'ox',
            name: name,
            systemPrompt: prompt,
            harness: 'generic',
            harnessEndpoint: draft.lanHost,
            harnessToken: draft.lanToken,
            harnessAuthType: draft.lanToken.trim().isEmpty ? 'none' : 'bearer',
          ),
        );
    }

    if (!ok) {
      if (!mounted) return;
      await OxDialog.confirm(
        context,
        title: '凭据加密保存失败',
        message: providers.lastCredentialError ?? '无法将凭据写入安全存储，请重试。',
        confirmLabel: '返回检查',
        cancelLabel: '关闭',
      );
      return;
    }

    final completed = await providers.completeOnboardingAsync();
    if (!completed || !mounted) return;
    Navigator.of(context).maybePop();
  }

  /// 服务商名映射到内置 provider id。
  ///
  /// 认不出的一律落到 openai_compatible——它支持自定义 baseUrl，
  /// 用户填什么兼容接口都能用。
  static String _providerIdFor(String provider) {
    switch (provider.trim().toLowerCase()) {
      case 'anthropic':
      case 'claude':
        return 'anthropic';
      case 'ollama':
      case 'local':
        return 'ollama_local';
      default:
        return 'openai_compatible';
    }
  }

  /// 跳过引导：只标记已完成，不写 Agent。
  void _skip() {
    _providers?.completeOnboarding();
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final done = _providers?.onboardingCompleted ?? false;

    return OxPageScaffold(
      title: '首用引导',
      subtitle: done ? '已完成 · 可重新运行' : '未完成 · 选择引导样式',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('三种引导样式', style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text(
                '同一套引导步骤，提供三种主题样式预览。完成或跳过后都会标记引导已完成。',
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        _VariantTile(
          title: '浅色纸墨',
          subtitle: '暖白底色与衬线标题',
          swatchBg: OxPalette.paperCanvas,
          swatchDot: OxPalette.paperAccent,
          onTap: () => _open(
            PaperInkOnboardingPage(onComplete: _complete, onSkip: _skip),
            OxThemeVariant.paperInk,
          ),
        ),
        SizedBox(height: sp.sm),
        _VariantTile(
          title: '深色玻璃',
          subtitle: '深色半透明毛玻璃面板',
          swatchBg: OxPalette.obsidianCanvas,
          swatchDot: OxPalette.obsidianAccent,
          onTap: () => _open(
            ObsidianGlassOnboardingPage(onComplete: _complete, onSkip: _skip),
            OxThemeVariant.obsidianGlass,
          ),
        ),
        SizedBox(height: sp.sm),
        _VariantTile(
          title: '深色终端',
          subtitle: '纯黑底色与等宽字体',
          swatchBg: OxPalette.terminalCanvas,
          swatchDot: OxPalette.terminalAccent,
          onTap: () => _open(
            TerminalMonoOnboardingPage(onComplete: _complete, onSkip: _skip),
            OxThemeVariant.terminalMono,
          ),
        ),
      ],
    );
  }

  void _open(Widget page, OxThemeVariant variant) {
    final tokens = OxThemes.of(variant);
    final isDark = tokens.brightness == Brightness.dark;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: isDark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          child: Theme(
            data: Theme.of(ctx).copyWith(
              brightness: tokens.brightness,
              scaffoldBackgroundColor: tokens.colors.canvas,
              extensions: <ThemeExtension<dynamic>>[tokens],
            ),
            child: OxThemeScope(tokens: tokens, child: page),
          ),
        ),
      ),
    );
  }
}

/// 单个引导变体入口。
class _VariantTile extends StatelessWidget {
  const _VariantTile({
    required this.title,
    required this.subtitle,
    required this.swatchBg,
    required this.swatchDot,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Color swatchBg;
  final Color swatchDot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxCard(
      padding: EdgeInsets.zero,
      child: OxListTile(
        leading: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: swatchBg,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: t.colors.borderStrong.withValues(alpha: 0.45)),
          ),
          alignment: Alignment.center,
          child: Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: swatchDot,
            ),
          ),
        ),
        title: title,
        subtitle: subtitle,
        showChevron: true,
        showDivider: false,
        onTap: onTap,
      ),
    );
  }
}
