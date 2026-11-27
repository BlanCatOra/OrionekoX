import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

typedef _Preview = ({int bytes, String? text, bool truncated});

Future<_Preview> _readLocal(OxChatAttachment attachment) async {
  if (!attachment.hasLocalFile) throw const FileSystemException();
  final file = File(attachment.path);
  final stat = await file.stat();
  if (stat.type != FileSystemEntityType.file) throw const FileSystemException();
  const previewBytes = 8192;
  final textFile =
      attachment.mime.startsWith('text/') ||
      RegExp(
        r'\.(?:txt|md|jsonl?|ya?ml|toml|ini|log|csv|tsv|xml|html?|dart|js|ts|py|sh)$',
        caseSensitive: false,
      ).hasMatch(attachment.name);
  if (!textFile || attachment.kind != OxAttachmentKind.file) {
    return (bytes: stat.size, text: null, truncated: false);
  }
  final handle = await file.open();
  try {
    final bytes = await handle.read(previewBytes + 1);
    final truncated = bytes.length > previewBytes;
    var end = math.min(bytes.length, previewBytes);
    while (truncated && end > 0 && bytes[end] & 0xc0 == 0x80) {
      end--;
    }
    final text = utf8.decode(bytes.sublist(0, end));
    if (!text.contains(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'))) {
      return (bytes: stat.size, text: text, truncated: truncated);
    }
  } on FormatException {
    // 二进制文件和其他编码仍可查看文件信息。
  } finally {
    await handle.close();
  }
  return (bytes: stat.size, text: null, truncated: false);
}

Future<void> showChatAttachmentPreview(
  BuildContext context,
  OxChatAttachment attachment,
) {
  final t = OxThemeScope.of(context);
  final local = _readLocal(attachment).then<_Preview?>(
    (preview) => preview,
    onError: (Object error, StackTrace stack) {
      if (error is FileSystemException) return null;
      Error.throwWithStackTrace(error, stack);
    },
  );
  return OxSheet.show<void>(
    context,
    title: '附件预览 · ${attachment.name}',
    child: FutureBuilder<_Preview?>(
      future: local,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        final preview = snapshot.data;
        if (preview == null) {
          return Text('本机找不到可预览的文件。', style: t.typography.body);
        }
        final detail = [
          '${preview.bytes} 字节',
          if (attachment.mime.isNotEmpty) attachment.mime,
          if (attachment.durationLabel?.isNotEmpty == true)
            attachment.durationLabel!,
        ].join(' · ');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(detail, style: t.typography.bodyMuted),
            if (attachment.kind == OxAttachmentKind.image) ...[
              SizedBox(height: t.spacing.md),
              OxExpandableImage(
                title: attachment.name,
                imagePath: attachment.path,
                width: 180,
                height: 128,
              ),
            ] else if (preview.text case final text?) ...[
              SizedBox(height: t.spacing.md),
              SelectableText(
                text.isEmpty ? '空文件' : text,
                style: t.typography.body,
              ),
              if (preview.truncated)
                Text('显示前 8 KiB', style: t.typography.label),
            ],
          ],
        );
      },
    ),
  );
}
