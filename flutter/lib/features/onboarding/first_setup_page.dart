import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/backup/ox_backup_documents.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/services/ox_first_setup_progress.dart';
import 'package:orionekox/features/backup/backup_page.dart';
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

  Future<void> _restoreBackup() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    String? archive;
    String? error;
    try {
      archive = await OxBackupDocuments.open();
      if (archive != null && archive.trim().isEmpty) {
        archive = null;
        error = '备份文件为空，请选择其他文件。';
      }
    } catch (_) {
      error = '无法读取备份文件，请检查文件和读取权限。';
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
    });
    if (archive != null) {
      await oxPushPage<void>(
        context,
        BackupPage.forFirstSetup(providers: widget.providers, archive: archive),
      );
    }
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
                onPersist: (value) => _remember(OxFirstSetupProgress.fromJson(value)),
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
    final usePaperCover = !widget.providers.themeController.hasCommittedSkin;
    final t = OxThemes.forFirstSetup(
      OxThemeScope.of(context),
      usePaperCover: usePaperCover,
    );
    final paper = usePaperCover &&
        (t.id == OxThemes.paperInk.id || t.id == OxThemes.paperInkDark.id);
    return OxThemeScope(
      tokens: t,
      child: Scaffold(
        backgroundColor: t.colors.canvas,
        body: OxPaperBackdrop(
          intensity: paper ? 0.8 : 0,
          baseColor: t.colors.canvas,
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(t.spacing.pageHorizontal),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 344),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const OxBrandIcon(size: 32),
                          SizedBox(width: t.spacing.md),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                'OrionekoX',
                                maxLines: 1,
                                softWrap: false,
                                style: t.typography.resolvedPageTitle,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: t.spacing.lg),
                      Divider(height: 1, thickness: 1, color: t.colors.borderSubtle),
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
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: t.spacing.sm,
                        children: [
                          OxButton(
                            label: '从备份恢复',
                            tone: OxButtonTone.secondary,
                            onPressed: _saving ? null : _restoreBackup,
                          ),
                          OxButton(
                            label: '稍后',
                            tone: OxButtonTone.ghost,
                            onPressed: _saving ? null : _finish,
                          ),
                        ],
                      ),
                      if (_error case final error?) ...[
                        SizedBox(height: t.spacing.sm),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            error,
                            style: t.typography.bodyMuted.copyWith(color: t.colors.statusError),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
