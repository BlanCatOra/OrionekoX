import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/services/settings/ox_release_check.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/settings/tutorial_page.dart'
    show openOxHelpLink;

class UpdateCheckPage extends StatefulWidget {
  const UpdateCheckPage({super.key, this.check});
  final Future<OxPublishedVersion?> Function()? check;
  @override
  State<UpdateCheckPage> createState() => _UpdateCheckPageState();
}

class _UpdateCheckPageState extends State<UpdateCheckPage> {
  bool _checking = false;
  OxPublishedVersion? _release;
  String _status = '';

  Future<void> _check() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _release = null;
      _status = '';
    });
    OxPublishedVersion? release;
    String status;
    try {
      release = await (widget.check ?? OxReleaseCheck().latest)();
      status = switch (release?.compareWith(oxAppVersion)) {
        null => '本平台尚无正式版本',
        > 0 => '可更新至 v${release!.version}',
        0 => '当前已是最新版本',
        _ => '正式发布版本为 v${release!.version}',
      };
    } on Exception {
      status = '暂时无法读取发布列表';
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _release = release;
      _status = status;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    final upgrade = _release != null && _release!.compareWith(oxAppVersion) > 0;
    return OxPageScaffold(
      title: '检查更新',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '当前版本 $oxAppVersionLabel',
                style: theme.typography.cardTitle,
              ),
              if (_status.isNotEmpty) ...[
                SizedBox(height: theme.spacing.sm),
                Semantics(
                  liveRegion: true,
                  child: Text(_status, style: theme.typography.body),
                ),
              ],
              SizedBox(height: theme.spacing.lg),
              OxButton(
                label: _checking
                    ? '检查中…'
                    : upgrade
                    ? '查看新版'
                    : '立即检查',
                icon: upgrade
                    ? Icons.open_in_new_rounded
                    : Icons.refresh_rounded,
                expanded: true,
                onPressed: _checking
                    ? null
                    : upgrade
                    ? () => openOxHelpLink(context, _release!.pageUrl)
                    : _check,
              ),
            ],
          ),
        ),
        SizedBox(height: theme.spacing.md),
        OxListTile(
          title: '所有版本',
          leading: const Icon(Icons.history_rounded),
          showDivider: false,
          showChevron: true,
          onTap: () => openOxHelpLink(context, oxReleasesWebUrl),
        ),
      ],
    );
  }
}
