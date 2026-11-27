import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/onboarding/variants/paper_ink/onboarding_page.dart';

class FirstSetupPage extends StatefulWidget {
  const FirstSetupPage({super.key, required this.providers});

  final OxAppProviders providers;

  @override
  State<FirstSetupPage> createState() => _FirstSetupPageState();
}

class _FirstSetupPageState extends State<FirstSetupPage> {
  bool _configuring = false;
  bool _saving = false;
  String? _error;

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
    if (_configuring) {
      return PaperInkOnboardingPage(
        providers: widget.providers,
        onSkip: _finish,
        onComplete: (_) => _finish(),
        saveError: _error,
        onReturnToWelcome: () => setState(() {
          _configuring = false;
          _error = null;
        }),
      );
    }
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
                  Text(
                    'OrionekoX',
                    style: t.typography.display.copyWith(
                      fontFamily: 'Cormorant Garamond',
                      fontFamilyFallback: serifCjkFallback,
                    ),
                  ),
                  SizedBox(height: t.spacing.md),
                  Text('配置模型和 Agent，开始第一次对话。', style: t.typography.body),
                  SizedBox(height: t.spacing.xl),
                  OxButton(
                    label: '现在配置',
                    expanded: true,
                    onPressed: _saving
                        ? null
                        : () => setState(() => _configuring = true),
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
