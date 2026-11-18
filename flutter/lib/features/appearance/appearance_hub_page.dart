import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';
import 'package:orionekox/features/appearance/widgets/theme_editor_panel.dart';
import 'package:orionekox/features/appearance/widgets/typography_motion_panel.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_panel.dart';

class AppearanceHubPage extends StatefulWidget {
  const AppearanceHubPage({
    super.key,
    required this.themeController,
    this.onMotionChanged,
  });

  final OxThemeController themeController;
  final void Function(OxMotionConfig next)? onMotionChanged;

  @override
  State<AppearanceHubPage> createState() => _AppearanceHubPageState();
}

class _AppearanceHubPageState extends State<AppearanceHubPage> {
  late OxAppearanceConfig _config = OxAppearanceConfig.forVariant(
    widget.themeController.value,
  );

  void _updateConfig(OxAppearanceConfig next) {
    setState(() => _config = next);
    widget.onMotionChanged?.call(
      OxMotionConfig(
        enabled: next.motionEnabled,
        durationScale: next.motionScale,
        reduceMotion: next.reduceMotion,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final previewTokens = OxSkinProjection.project(
      _config,
      baseVariant: widget.themeController.value,
    );

    return Theme(
      data: OxThemes.toMaterialTheme(previewTokens),
      child: OxThemeScope(
        tokens: previewTokens,
        child: Builder(
          builder: (innerCtx) {
            final t = OxThemeScope.of(innerCtx);
            final sp = t.spacing;
            final exportedDoc = OxSkinProjection.syncConfigToDocument(
              _config,
              baseVariant: widget.themeController.value,
            );

            return OxPageScaffold(
              title: '外观中心',
              subtitle: '预设 · 编辑器 · 壁纸 · 字体 · 玻璃 · 动效',
              trailing: OxButton(
                label: '导出',
                tone: OxButtonTone.ghost,
                onPressed: () {
                  OxSheet.show<void>(
                    innerCtx,
                    title: '导出外观配置 JSON',
                    child: SelectableText(
                      exportedDoc.toJsonString(pretty: true),
                      style: t.typography.mono,
                    ),
                  );
                },
              ),
              children: [
                Text('内置主题变体', style: t.typography.sectionTitle),
                SizedBox(height: sp.sm),
                Wrap(
                  spacing: sp.sm,
                  runSpacing: sp.sm,
                  children: OxThemeVariant.values.map((v) {
                    return OxButton(
                      label: v.name,
                      tone: widget.themeController.value == v
                          ? OxButtonTone.primary
                          : OxButtonTone.secondary,
                      onPressed: () {
                        widget.themeController.select(v);
                        setState(() {
                          _config = OxAppearanceConfig.forVariant(v);
                        });
                      },
                    );
                  }).toList(),
                ),
                SizedBox(height: sp.md),
                ThemeEditorPanel(config: _config, onChanged: _updateConfig),
                SizedBox(height: sp.md),
                WallpaperPanel(config: _config, onChanged: _updateConfig),
                SizedBox(height: sp.md),
                TypographyMotionPanel(
                  config: _config,
                  onChanged: _updateConfig,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
