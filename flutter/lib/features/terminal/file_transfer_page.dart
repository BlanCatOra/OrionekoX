import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/terminal_features/ox_container_exchange.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class FileTransferPage extends StatefulWidget {
  const FileTransferPage({super.key, this.providers});
  final OxAppProviders? providers;

  @override
  State<FileTransferPage> createState() => _FileTransferPageState();
}

class _FileTransferPageState extends State<FileTransferPage> {
  bool _reading = false;
  String? _feedback;

  Future<void> _transfer([String? name]) async {
    final providers = widget.providers;
    if (providers == null) return;
    setState(() => _feedback = null);
    try {
      final result = await providers.transferContainerFile(sourceName: name);
      if (mounted && result != null) {
        OxToast.show(
          context,
          name == null ? '已传入 ${result.name}' : '已保存 ${result.name}',
          tone: OxToastTone.success,
        );
      }
    } on PlatformException catch (error) {
      if (mounted) setState(() => _feedback = error.message ?? '文件传输失败，请重试。');
    } catch (_) {
      if (mounted) setState(() => _feedback = '文件传输未完成，请重试。');
    }
  }

  Future<void> _chooseFile() async {
    setState(() {
      _reading = true;
      _feedback = null;
    });
    try {
      final files = await OxContainerExchange.listFiles();
      if (!mounted) return;
      final name = await OxSheet.show<String>(
        context,
        title: OxContainerExchange.directory,
        child: files.isEmpty
            ? const Text('将文件放入 /mnt/ox 后，就可以保存到手机。')
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final file in files)
                    OxListTile(
                      title: file.name,
                      showChevron: true,
                      onTap: () => Navigator.of(context).pop(file.name),
                    ),
                ],
              ),
      );
      if (name != null && mounted) await _transfer(name);
    } catch (_) {
      if (mounted) setState(() => _feedback = '无法读取交换目录，请重试。');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final providers = widget.providers;
    if (providers == null) return _page(null);
    return ListenableBuilder(
      listenable: providers,
      builder: (context, _) => _page(providers),
    );
  }

  Widget _page(OxAppProviders? providers) {
    final theme = OxThemeScope.of(context);
    final supported =
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        providers != null;
    final busy = _reading || providers?.transferringContainerFile == true;
    final records =
        providers?.transferStore.records ?? const <OxTransferRecord>[];
    return OxPageScaffold(
      title: '容器文件传输',
      children: [
        if (supported) ...[
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  OxContainerExchange.directory,
                  style: theme.typography.mono,
                ),
                SizedBox(height: theme.spacing.md),
                Wrap(
                  spacing: theme.spacing.sm,
                  runSpacing: theme.spacing.sm,
                  children: [
                    OxButton(
                      label: '从手机传入',
                      icon: Icons.upload_rounded,
                      onPressed: busy ? null : () => _transfer(),
                    ),
                    OxButton(
                      label: '保存到手机',
                      icon: Icons.download_rounded,
                      tone: OxButtonTone.secondary,
                      onPressed: busy ? null : _chooseFile,
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (providers.transferringContainerFile) ...[
            SizedBox(height: theme.spacing.sm),
            const LinearProgressIndicator(semanticsLabel: '正在传输文件'),
          ],
          if (_feedback != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _feedback!,
                style: theme.typography.body.copyWith(
                  color: theme.colors.danger,
                ),
              ),
            ),
          SizedBox(height: theme.spacing.lg),
        ],
        if (records.isEmpty)
          Text('暂无传输记录', style: theme.typography.bodyMuted)
        else ...[
          Text('传输记录', style: theme.typography.sectionTitle),
          SizedBox(height: theme.spacing.sm),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < records.length; i++)
                  _record(records[i], providers!, i < records.length - 1),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _record(
    OxTransferRecord record,
    OxAppProviders providers,
    bool divider,
  ) {
    final incoming = record.direction == OxTransferDirection.upload;
    final status = record.failed
        ? record.error
        : record.done
        ? record.sizeLabel
        : '${(record.progress * 100).round()}%';
    return OxListTile(
      title: record.name,
      subtitle: '${incoming ? '传入 Ubuntu' : '保存到手机'} · $status',
      leading: Icon(
        incoming ? Icons.upload_rounded : Icons.download_rounded,
        size: 20,
      ),
      showDivider: divider,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (record.failed) const OxBadge(label: '失败', tone: OxBadgeTone.danger),
          IconButton(
            tooltip: '移除 ${record.name} 的记录',
            icon: const Icon(Icons.close, size: 17),
            onPressed: () {
              providers.transferStore.remove(record.id);
              providers.persistNow();
              setState(() {});
            },
          ),
        ],
      ),
    );
  }
}
