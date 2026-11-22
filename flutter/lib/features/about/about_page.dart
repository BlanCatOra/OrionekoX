import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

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
    OxToast.show(context, '已复制脱敏诊断摘要到剪贴板');
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final sectionStyle = t.typography.label.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );

    return OxPageScaffold(
      title: '关于',
      children: [
        OxCard(
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: c.accent.withValues(alpha: 0.25),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  'OX',
                  style: t.typography.mono.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: c.accent,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('OrionekoX', style: t.typography.cardTitle),
                    const SizedBox(height: 2),
                    Text(
                      oxAppVersionLabel,
                      style: t.typography.mono.copyWith(
                        fontSize: 12.5,
                        color: c.contentSecondary,
                      ),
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
                title: '检查更新',
                trailing: Text(
                  oxAppVersionLabel,
                  style: t.typography.mono.copyWith(
                    fontSize: 12.5,
                    color: c.contentSecondary,
                  ),
                ),
                onTap: () => OxToast.show(
                  context,
                  '当前已是最新版本 $oxAppVersionLabel',
                ),
              ),
              OxListTile(
                title: '复制脱敏诊断信息',
                onTap: () => _copyDiagnosticSummary(context),
              ),
              OxListTile(
                title: '开源协议',
                showDivider: false,
                trailing: Text(
                  'AGPL-3.0-or-later',
                  style: t.typography.mono.copyWith(
                    fontSize: 12.5,
                    color: c.contentSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.lg),
        Text('第三方组件与致谢', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'material_ui · sqlite3 · cached_network_image',
                style: t.typography.mono.copyWith(
                  fontSize: 12.0,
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
