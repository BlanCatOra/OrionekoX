import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

/// 检查更新。
///
/// 显示真实构建版本。当前没有远端更新源：Flutter 侧没有可用的发布
/// 清单地址，因此不假装「已是最新」，而是如实说明未接入检查通道。
class UpdateCheckPage extends StatefulWidget {
  const UpdateCheckPage({super.key});

  @override
  State<UpdateCheckPage> createState() => _UpdateCheckPageState();
}

class _UpdateCheckPageState extends State<UpdateCheckPage> {
  /// 是否已点过检查；点过才显示结果说明。
  bool _checked = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    return OxPageScaffold(
      title: '检查更新',
      subtitle: '离线构建校验与版本信息',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      Icons.system_update_alt_rounded,
                      size: 20,
                      color: c.accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '当前版本 $oxAppVersionLabel',
                          style: t.typography.cardTitle,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '本地离线构建 · 无后台静默拉取',
                          style: t.typography.bodyMuted.copyWith(fontSize: t.typography.sp(12.0, max: 16.6)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const OxBadge(
                    label: '本地构建',
                    tone: OxBadgeTone.neutral,
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              Divider(height: 1, color: c.borderDefault.withValues(alpha: 0.6)),
              SizedBox(height: sp.sm),
              Text(
                '尚未接入远端更新源，无法在线比对是否有新版本。'
                '需要更新时请从发布渠道获取新构建。',
                style: t.typography.bodyMuted,
              ),
              OxAnimatedSize(
                duration: OxMotionScope.of(context)
                    .scale(OxMotionSpec.expandCollapseDuration),
                child: _checked
                    ? Padding(
                        padding: EdgeInsets.only(top: sp.sm),
                        child: OxMaterialBevelFrame(
                          backgroundColor: c.surfaceSubtle,
                          borderRadius: 10,
                          isDark: t.brightness == Brightness.dark,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 1),
                                child: Icon(
                                  Icons.info_outline_rounded,
                                  size: 16,
                                  color: c.contentSecondary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '已检查：没有可用的更新源，未做任何网络请求。',
                                  style: t.typography.bodyMuted.copyWith(
                                    color: c.contentPrimary,
                                    fontSize: t.typography.sp(12.5, max: 17.2),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              SizedBox(height: sp.md),
              OxButton(
                label: '立即检查',
                icon: Icons.refresh_rounded,
                expanded: true,
                onPressed: () => setState(() => _checked = true),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
