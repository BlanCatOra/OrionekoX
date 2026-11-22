import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/update_check_page.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  void _copyDiagnosticSummary(BuildContext context) {
    final report = <String>[
      'App: OrionekoX $oxAppVersionLabel',
      'License: AGPL-3.0-or-later',
      'Runtime: Flutter 3.50 / Dart 3.14',
      'Time: ${DateTime.now().toIso8601String()}',
    ].join('\n');
    Clipboard.setData(ClipboardData(text: report));
    OxToast.show(context, '已复制脱敏诊断摘要到剪贴板', tone: OxToastTone.success);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    return OxPageScaffold(
      title: '关于',
      children: [
        OxCard(
          highlighted: true,
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: c.accent.withValues(alpha: 0.28),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  'OX',
                  style: t.typography.mono.copyWith(
                    fontWeight: FontWeight.w700,
                    color: c.accentInk,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'OrionekoX',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.cardTitle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        OxBadge(
                          label: oxAppVersionLabel,
                          tone: OxBadgeTone.accent,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '本机优先 · 多模型 · 多主题智能工作台',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.bodyMuted,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.lg),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.system_update_outlined,
                  size: 18,
                  color: c.inkMuted,
                ),
                title: '检查更新',
                trailing: Text(
                  oxAppVersionLabel,
                  style: t.typography.mono.copyWith(
                    color: c.contentSecondary,
                  ),
                ),
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  OxPageRoute<void>(
                    builder: (_) => const UpdateCheckPage(),
                  ),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.copy_all_rounded,
                  size: 18,
                  color: c.inkMuted,
                ),
                title: '复制脱敏诊断信息',
                onTap: () => _copyDiagnosticSummary(context),
              ),
              OxListTile(
                leading: Icon(
                  Icons.verified_user_outlined,
                  size: 18,
                  color: c.inkMuted,
                ),
                title: '开源协议',
                showDivider: false,
                trailing: Text(
                  'AGPL-3.0-or-later',
                  style: t.typography.mono.copyWith(
                    color: c.contentSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.lg),
        const OxSectionHeader(title: '第三方组件与致谢'),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'material_ui · sqlite3 · cached_network_image',
                style: t.typography.mono.copyWith(
                  height: 1.5,
                  color: c.contentPrimary,
                ),
              ),
              SizedBox(height: sp.sm),
              Text(
                '感谢开源社区与所有参与测试和反馈的贡献者。',
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
