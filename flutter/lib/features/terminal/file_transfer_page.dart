import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class FileTransferPage extends StatefulWidget {
  const FileTransferPage({super.key, this.providers});

  /// 全局状态容器；传入后显示真实传输记录。
  final OxAppProviders? providers;

  @override
  State<FileTransferPage> createState() => _FileTransferPageState();
}

class _FileTransferPageState extends State<FileTransferPage> {
  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 真实传输记录；没有 providers 时为空。
  List<OxTransferRecord> get _records =>
      widget.providers?.transferStore.records ?? const <OxTransferRecord>[];

  /// 删除一条记录。
  void _remove(String id) {
    final providers = widget.providers;
    if (providers == null) return;
    providers.transferStore.remove(id);
    providers.persistNow();
    if (mounted) setState(() {});
  }

  OxBadgeTone _tone(OxTransferRecord r) {
    if (r.failed) return OxBadgeTone.danger;
    if (r.done) return OxBadgeTone.success;
    return OxBadgeTone.warning;
  }

  String _statusLabel(OxTransferRecord r) {
    if (r.failed) return '失败';
    if (r.done) return '完成';
    return '传输中';
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final providers = widget.providers;
    final records = _records;

    return OxPageScaffold(
      title: '容器文件传输',
      subtitle: providers == null
          ? '手机 <-> /workspace'
          : '共 ${records.length} 条记录',
      children: [
        if (providers == null) ...[
          // 演示数据：仅在没有 providers 时使用。
          const OxLoadingState(
            title: '上传 ox_tokens.dart 到容器',
            progress: 0.78,
            leadingIcon: Icons.upload_rounded,
          ),
          SizedBox(height: sp.md),
          Text(
            '近期完成',
            style: t.typography.label.copyWith(
              fontSize: t.typography.sp(12.5, max: 17.2),
              fontWeight: FontWeight.w600,
              color: c.contentSecondary,
            ),
          ),
          SizedBox(height: sp.xs),
          OxCard(
            padding: EdgeInsets.zero,
            child: OxListTile(
              leading: Icon(
                Icons.download_rounded,
                size: 20,
                color: c.contentSecondary,
              ),
              title: '下载 render_report.json',
              subtitle: '已完成 · 184 KB',
              showDivider: false,
              trailing: const OxBadge(
                label: '完成',
                tone: OxBadgeTone.success,
              ),
              onTap: () {},
            ),
          ),
        ] else if (records.isEmpty)
          OxEmptyState(
            icon: Icons.swap_horiz_rounded,
            title: '暂无传输记录',
            actionHint: '在容器里上传或下载文件后，进度会显示在这里。',
            actionLabel: '返回',
            actionTone: OxButtonTone.secondary,
            onAction: () => Navigator.of(context).maybePop(),
          )
        else ...[
          Text(
            '传输队列与历史',
            style: t.typography.label.copyWith(
              fontSize: t.typography.sp(12.5, max: 17.2),
              fontWeight: FontWeight.w600,
              color: c.contentSecondary,
            ),
          ),
          SizedBox(height: sp.xs),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < records.length; i++)
                  OxListTile(
                    leading: Icon(
                      records[i].direction == OxTransferDirection.upload
                          ? Icons.upload_rounded
                          : Icons.download_rounded,
                      size: 20,
                      color: records[i].failed ? c.danger : c.contentSecondary,
                    ),
                    title: '${records[i].direction.label} ${records[i].name}',
                    subtitle: records[i].failed
                        ? '失败 · ${records[i].error}'
                        : records[i].done
                            ? '已完成 · ${records[i].sizeLabel}'
                            : '${(records[i].progress * 100).round()}% · ${records[i].sizeLabel}',
                    showDivider: i < records.length - 1,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OxBadge(
                          label: _statusLabel(records[i]),
                          tone: _tone(records[i]),
                        ),
                        SizedBox(width: sp.xs),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _remove(records[i].id),
                          child: Padding(
                            padding: EdgeInsets.all(sp.xs),
                            child: Icon(
                              Icons.close,
                              size: 14,
                              color: c.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
