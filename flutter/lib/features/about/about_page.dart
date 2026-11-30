import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/update_check_page.dart';
import 'package:url_launcher/url_launcher.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  Future<void> _copyDiagnosticSummary(BuildContext context) async {
    final report = [
      'OrionekoX $oxAppVersionLabel',
      'License: AGPL-3.0-or-later',
    ].join('\n');
    try {
      await Clipboard.setData(ClipboardData(text: report));
      if (context.mounted) OxToast.show(context, '已复制诊断摘要');
    } on PlatformException {
      if (context.mounted) OxToast.show(context, '无法复制诊断摘要');
    }
  }

  Future<void> _openSource(BuildContext context) async {
    try {
      if (await launchUrl(
        Uri.https('github.com', '/BlanCatOra/OrionekoX'),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } on PlatformException {
      // 浏览器不可用时留在关于页。
    }
    if (context.mounted) OxToast.show(context, '无法打开项目仓库');
  }

  Future<void> _showLicense(BuildContext context) async {
    final text = await rootBundle.loadString('LICENSE');
    if (!context.mounted) return;
    await OxSheet.show<void>(
      context,
      title: 'AGPL-3.0-or-later',
      bodyHandlesScroll: true,
      child: OxExcerptReader(
        text: text,
        style: OxThemeScope.of(context).typography.body,
        searchLabel: '查找许可证',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final iconColor = t.colors.contentSecondary;

    return OxPageScaffold(
      title: '关于',
      children: [
        Padding(
          padding: EdgeInsets.only(top: sp.sm, bottom: sp.xl),
          child: Column(
            children: [
              const OxBrandIcon(size: 64),
              SizedBox(height: sp.md),
              Text('OrionekoX', style: t.typography.resolvedPageTitle),
              SizedBox(height: sp.xs),
              Text(oxAppVersionLabel, style: t.typography.mono),
            ],
          ),
        ),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(Icons.system_update_outlined, size: 20, color: iconColor),
                title: '检查更新',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  OxPageRoute<void>(builder: (_) => const UpdateCheckPage()),
                ),
              ),
              OxListTile(
                leading: Icon(Icons.code_rounded, size: 20, color: iconColor),
                title: '项目仓库',
                showChevron: true,
                showDivider: false,
                onTap: () => _openSource(context),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(Icons.description_outlined, size: 20, color: iconColor),
                title: '开源许可证',
                subtitle: 'AGPL-3.0-or-later',
                showChevron: true,
                onTap: () => _showLicense(context),
              ),
              OxListTile(
                leading: Icon(Icons.inventory_2_outlined, size: 20, color: iconColor),
                title: '第三方许可证',
                showChevron: true,
                showDivider: false,
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'OrionekoX',
                  applicationVersion: oxAppVersionLabel,
                  applicationIcon: const OxBrandIcon(size: 40),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: OxListTile(
            leading: Icon(Icons.content_copy_outlined, size: 20, color: iconColor),
            title: '复制诊断摘要',
            showDivider: false,
            onTap: () => _copyDiagnosticSummary(context),
          ),
        ),
      ],
    );
  }
}
