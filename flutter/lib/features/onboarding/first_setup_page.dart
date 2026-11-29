import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/services/ox_first_setup_progress.dart';
import 'package:orionekox/features/onboarding/onboarding_step_transition.dart';
import 'package:orionekox/features/onboarding/variants/paper_ink/onboarding_page.dart';

class FirstSetupPage extends StatefulWidget {
  const FirstSetupPage({super.key, required this.providers});

  final OxAppProviders providers;

  @override
  State<FirstSetupPage> createState() => _FirstSetupPageState();
}

class _FirstSetupPageState extends State<FirstSetupPage> {
  late bool _configuring;
  Map<String, dynamic>? _initialSnapshot;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initialSnapshot = widget.providers.firstSetupProgress?.toJson();
    _configuring = _initialSnapshot != null;
  }

  void _remember(OxFirstSetupProgress? progress) {
    final saved = widget.providers.saveFirstSetupProgress(progress);
    setState(() => _error = saved ? null : '引导进度未保存，请检查存储空间。');
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final saved = await widget.providers.completeOnboardingAsync();
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (!saved) _error = '无法保存首次配置，请重试。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return ColoredBox(
      color: t.colors.canvas,
      child: OnboardingStepTransition(
        step: _configuring ? 1 : 0,
        child: _configuring
            ? PaperInkOnboardingPage(
                providers: widget.providers,
                initialSnapshot: _initialSnapshot,
                onPersist: (value) =>
                    _remember(OxFirstSetupProgress.fromJson(value)),
                onSkip: _finish,
                onComplete: (_) => _finish(),
                saveError: _error,
                onReturnToWelcome: () {
                  _initialSnapshot = null;
                  _configuring = false;
                  _remember(null);
                },
              )
            : _welcome(context),
      ),
    );
  }

  Widget _welcome(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Scaffold(
      backgroundColor: t.colors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(t.spacing.pageHorizontal),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: t.radius.cardBorderRadius,
                      child: SizedBox(
                        height: 96,
                        child: ColoredBox(
                          color: t.colors.surfaceTinted,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              OxFlutedTexture(
                                highlight: t.colors.rimHighlight.withValues(
                                  alpha: 0.32,
                                ),
                                shadow: t.colors.borderSubtle.withValues(
                                  alpha: 0.35,
                                ),
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  for (final glyph in const [
                                    Icons.key_rounded,
                                    Icons.terminal_rounded,
                                    Icons.devices_rounded,
                                  ])
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: t.colors.surfaceElevated
                                            .withValues(alpha: 0.82),
                                        borderRadius:
                                            t.radius.controlBorderRadius,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Icon(
                                          glyph,
                                          size: 28,
                                          color: t.colors.accentInk,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: t.spacing.xl),
                  Row(
                    children: [
                      const OxBrandIcon(),
                      SizedBox(width: t.spacing.md),
                      Expanded(
                        child: Text(
                          'OrionekoX',
                          style: t.typography.display.copyWith(
                            fontFamily: 'Cormorant Garamond',
                            fontFamilyFallback: serifCjkFallback,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: t.spacing.md),
                  Text('了解权限，连接模型，开始第一次对话。', style: t.typography.body),
                  SizedBox(height: t.spacing.xl),
                  OxButton(
                    label: '现在配置',
                    expanded: true,
                    onPressed: _saving
                        ? null
                        : () {
                            _configuring = true;
                            _remember(const OxFirstSetupProgress());
                          },
                  ),
                  SizedBox(height: t.spacing.sm),
                  OxButton(
                    label: '稍后',
                    expanded: true,
                    tone: OxButtonTone.secondary,
                    onPressed: _saving ? null : _finish,
                  ),
                  if (_error != null) Text(_error!, style: t.typography.body),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
