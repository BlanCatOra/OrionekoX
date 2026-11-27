import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class OxChatExportSheet extends StatefulWidget {
  const OxChatExportSheet({super.key, required this.transcript});

  final OxChatTranscript transcript;

  static Future<void> show(
    BuildContext context,
    OxChatTranscript snapshot, {
    bool selectedOnly = false,
  }) async {
    if (snapshot.messages.isEmpty) {
      OxToast.show(context, '没有可导出的消息', tone: OxToastTone.info);
      return;
    }
    final result = await OxSheet.show<String>(
      context,
      title: selectedOnly ? '导出所选消息' : '导出当前会话',
      child: OxChatExportSheet(transcript: snapshot),
    );
    if (context.mounted && result != null) {
      OxToast.show(context, result, tone: OxToastTone.success);
    }
  }

  @override
  State<OxChatExportSheet> createState() => _OxChatExportSheetState();
}

class _OxChatExportSheetState extends State<OxChatExportSheet> {
  OxExportFormat _format = OxExportFormat.markdown;
  bool _busy = false;
  String? _error;

  Future<void> _export({required bool toFile}) async {
    if (_busy) return;
    final format = _format;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (toFile) {
        if (!await widget.transcript.save(format)) return;
      } else {
        await Clipboard.setData(
          ClipboardData(text: widget.transcript.chunks(format).join()),
        );
      }
      if (mounted) Navigator.of(context).pop(toFile ? '已保存对话文件' : '已复制对话');
    } on MissingPluginException {
      if (mounted) setState(() => _error = '当前平台无法打开文件窗口，可复制对话。');
    } catch (_) {
      if (mounted) {
        setState(() => _error = toFile ? '文件未保存，请重新选择位置。' : '复制失败，请重试。');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxSegmentedControl<OxExportFormat>(
          items: const [
            OxSegmentItem(value: OxExportFormat.markdown, label: 'Markdown'),
            OxSegmentItem(value: OxExportFormat.json, label: 'JSON'),
          ],
          selectedValue: _format,
          onChanged: (next) {
            if (!_busy) setState(() => _format = next);
          },
        ),
        SizedBox(height: theme.spacing.md),
        Text(
          widget.transcript.preview(_format),
          style: theme.typography.mono,
          maxLines: 6,
          overflow: TextOverflow.ellipsis,
        ),
        if (_error != null) ...[
          SizedBox(height: theme.spacing.sm),
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              style: theme.typography.body.copyWith(color: theme.colors.danger),
            ),
          ),
        ],
        SizedBox(height: theme.spacing.md),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: theme.spacing.sm,
          runSpacing: theme.spacing.sm,
          children: [
            OxButton(
              label: '复制',
              tone: OxButtonTone.secondary,
              onPressed: _busy ? null : () => _export(toFile: false),
            ),
            OxButton(
              label: '保存文件',
              tone: OxButtonTone.primary,
              onPressed: _busy ? null : () => _export(toFile: true),
            ),
          ],
        ),
      ],
    );
  }
}
