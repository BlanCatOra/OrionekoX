import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/phone_display/ox_phone_display_capture_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<void> showPhoneDisplayCaptures(
  BuildContext context,
  OxPhoneDisplayCaptureStore store,
) => OxSheet.show<void>(
  context,
  title: '副屏截图',
  bodyHandlesScroll: true,
  child: _CaptureList(store: store),
);

class _CaptureList extends StatefulWidget {
  const _CaptureList({required this.store});

  final OxPhoneDisplayCaptureStore store;

  @override
  State<_CaptureList> createState() => _CaptureListState();
}

class _CaptureListState extends State<_CaptureList> {
  late Future<List<OxPhoneDisplayCapture>> _listing = widget.store.list();
  bool _deleting = false;
  String? _error;

  void _reload() {
    final listing = widget.store.list();
    setState(() {
      _listing = listing;
    });
  }

  Future<void> _delete(Future<void> Function() action) async {
    if (_deleting) return;
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await action();
    } on Exception {
      if (mounted) _error = '无法删除副屏截图，请检查存储后重试。';
    } finally {
      if (mounted) {
        _deleting = false;
        _reload();
      }
    }
  }

  Future<void> _clear() async {
    final confirmed = await OxDialog.confirm(
      context,
      title: '清空副屏截图？',
      message: '将永久删除工作区中保存的全部副屏截图。',
      confirmLabel: '清空截图',
      destructive: true,
    );
    if (confirmed && mounted) await _delete(widget.store.clear);
  }

  String _date(OxPhoneDisplayCapture capture) => capture.savedAt
      .toLocal()
      .toIso8601String()
      .substring(0, 19)
      .replaceFirst('T', ' ');

  Future<void> _view(OxPhoneDisplayCapture capture) async {
    final remove = await OxSheet.show<bool>(
      context,
      title: _date(capture),
      bodyHandlesScroll: true,
      child: Builder(
        builder: (preview) {
          final t = OxThemeScope.of(preview);
          return Column(
            children: [
              Expanded(
                child: InteractiveViewer(
                  child: Image.file(
                    capture.file,
                    fit: BoxFit.contain,
                    semanticLabel: '副屏截图',
                    errorBuilder: (_, _, _) => Center(
                      child: Text('无法读取这张截图。', style: t.typography.bodyMuted),
                    ),
                  ),
                ),
              ),
              SizedBox(height: t.spacing.md),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: OxButton(
                  label: '删除截图',
                  tone: OxButtonTone.danger,
                  size: OxButtonSize.compact,
                  onPressed: () async {
                    final confirmed = await OxDialog.confirm(
                      preview,
                      title: '删除这张截图？',
                      message: '将永久删除这张副屏截图。',
                      confirmLabel: '删除截图',
                      destructive: true,
                    );
                    if (confirmed && preview.mounted) {
                      Navigator.pop(preview, true);
                    }
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
    if (remove == true && mounted) {
      await _delete(() => widget.store.remove(capture.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return FutureBuilder<List<OxPhoneDisplayCapture>>(
      future: _listing,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return OxErrorState(
            whatHappened: '无法读取副屏截图。',
            howToFix: '请检查应用存储后重试。',
            onRetry: _reload,
          );
        }
        final captures = snapshot.data;
        if (captures == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return Column(
          children: [
            if (_error case final error?)
              Text(
                error,
                style: t.typography.body.copyWith(color: t.colors.danger),
              ),
            Expanded(
              child: captures.isEmpty
                  ? Center(child: Text('暂无副屏截图', style: t.typography.bodyMuted))
                  : ListView.builder(
                      itemCount: captures.length,
                      itemBuilder: (context, index) {
                        final capture = captures[index];
                        return OxListTile(
                          title: _date(capture),
                          subtitle:
                              '${(capture.size / 1024).toStringAsFixed(1)} KiB',
                          leading: Image.file(
                            capture.file,
                            cacheWidth: 72,
                            fit: BoxFit.cover,
                            excludeFromSemantics: true,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.image_outlined),
                          ),
                          showChevron: true,
                          showDivider: index < captures.length - 1,
                          onTap: _deleting ? null : () => _view(capture),
                        );
                      },
                    ),
            ),
            if (captures.isNotEmpty) ...[
              SizedBox(height: t.spacing.md),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: OxButton(
                  label: '清空截图',
                  icon: Icons.delete_sweep_outlined,
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.danger,
                  onPressed: _deleting ? null : _clear,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
