import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/terminal_features/ox_container_exchange.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 容器管理和终端可通过独立导航页打开文件列表，共用当前应用的聊天草稿。
class OxContainerDraftScope extends InheritedWidget {
  const OxContainerDraftScope({
    super.key,
    required this.attach,
    required super.child,
  });
  final Future<String?> Function(BuildContext, OxExchangeFile) attach;

  static OxContainerDraftScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OxContainerDraftScope>();

  @override
  bool updateShouldNotify(OxContainerDraftScope oldWidget) =>
      oldWidget.attach != attach;
}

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

  Future<void> _chooseFile({bool attach = false}) async {
    setState(() {
      _reading = true;
      _feedback = null;
    });
    try {
      final files = await OxContainerExchange.listFiles();
      if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
      final selection = await OxSheet.show<OxExchangeFile>(
        context,
        title: OxContainerExchange.directory,
        child: files.isEmpty
            ? const Text('将文件放入 /mnt/ox 后可在这里选择。')
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final file in files)
                    OxListTile(
                      title: file.name,
                      showChevron: true,
                      onTap: () => Navigator.of(context).pop(file),
                    ),
                ],
              ),
      );
      if (selection == null ||
          !mounted ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      if (attach) {
        final error = await OxContainerDraftScope.of(context)
            ?.attach(context, selection);
        if (mounted && error != null) setState(() => _feedback = error);
      } else {
        await _transfer(selection.name);
      }
    } on PlatformException catch (error) {
      if (mounted) setState(() => _feedback = error.message ?? '无法读取这个文件，请重试。');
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
                      onPressed: busy ? null : () => _chooseFile(),
                    ),
                    if (OxContainerDraftScope.of(context) != null)
                      OxButton(
                        label: '加入聊天附件',
                        icon: Icons.attach_file_rounded,
                        tone: OxButtonTone.secondary,
                        onPressed: busy
                            ? null
                            : () => _chooseFile(attach: true),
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
