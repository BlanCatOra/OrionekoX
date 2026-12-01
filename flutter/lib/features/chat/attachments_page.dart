import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_attachment_preview.dart';
import 'package:path/path.dart' as p;

class AttachmentsPage extends StatefulWidget {
  const AttachmentsPage({
    super.key,
    this.runtime,
    this.sessionId,
    this.agentId,
    this.onOpenMessage,
    this.editorDraft,
    this.onDraftChanged,
    this.onBack,
  });

  final OxChatRuntimeController? runtime;
  final String? sessionId, agentId;
  final void Function(String agent, String session, String message)?
  onOpenMessage;
  final VoidCallback? onBack;
  final String? Function(String)? editorDraft;
  final ValueChanged<String>? onDraftChanged;

  @override
  State<AttachmentsPage> createState() => _AttachmentsPageState();
}

class _AttachmentsPageState extends State<AttachmentsPage> {
  static const _pageSize = 24;
  static final _extensionLabel = RegExp(r'^\.([A-Za-z0-9]{1,12})$');
  int _shown = _pageSize;
  final _examples = <OxChatAttachment>[
    const OxChatAttachment(
      id: 'note',
      name: '项目资料.md',
      kind: OxAttachmentKind.file,
      sizeLabel: '2.1 KB',
    ),
    const OxChatAttachment(
      id: 'layout',
      name: 'layout_overflow_360dp.png',
      kind: OxAttachmentKind.image,
      sizeLabel: '420 KB',
    ),
    const OxChatAttachment(
      id: 'voice',
      name: 'voice_note_1712.m4a',
      kind: OxAttachmentKind.audio,
      sizeLabel: '00:34',
    ),
  ];

  Widget _page() {
    final t = OxThemeScope.of(context);
    final runtime = widget.runtime;
    final session = runtime?.activeSession;
    final owner = session?.id;
    final valid =
        (widget.sessionId == null || owner == widget.sessionId) &&
        (widget.agentId == null || session?.agentId == widget.agentId);
    final pending = runtime?.pendingAttachments ?? _examples;
    final messages = valid && runtime != null
        ? [
            for (final row in runtime.messages.reversed)
              for (final file in row.attachments) (file: file, message: row.id),
          ]
        : <({OxChatAttachment file, String message})>[];
    void goBack() {
      if (widget.onBack case final back?) {
        back();
      } else {
        Navigator.maybePop(context);
      }
    }

    Widget tile(
      OxChatAttachment file, {
      String? message,
      required bool divider,
    }) {
      final (icon, kind) = switch (file.kind) {
        OxAttachmentKind.image => (Icons.image_outlined, '图片'),
        OxAttachmentKind.audio => (Icons.graphic_eq_rounded, '音频'),
        OxAttachmentKind.file => (Icons.description_outlined, '文件'),
      };
      final format = OxWorkspaceFileKind.archiveSuffix(file.name) ??
          _extensionLabel.firstMatch(p.extension(file.name))?.group(1);
      return OxListTile(
        title: file.name,
        subtitle: [
          format?.toUpperCase() ?? kind,
          if (file.sizeLabel.isNotEmpty) file.sizeLabel,
        ].join(' · '),
        leading: Icon(icon, size: 20, color: t.colors.contentSecondary),
        showDivider: divider,
        showChevron: false,
        onTap: runtime == null
            ? null
            : () {
                if (owner == runtime.activeSessionId) {
                  showChatAttachmentPreview(
                    context,
                    file,
                    runtime: runtime,
                    messageId: message,
                    editorDraft: widget.editorDraft,
                    onDraftChanged: widget.onDraftChanged,
                  );
                }
              },
        trailing: message != null
            ? widget.onOpenMessage == null
                  ? null
                  : IconButton(
                      tooltip: '查看原消息',
                      icon: const Icon(Icons.arrow_outward_rounded),
                      onPressed: () {
                        if (session != null &&
                            owner == runtime?.activeSessionId) {
                          widget.onOpenMessage!(
                            session.agentId,
                            session.id,
                            message,
                          );
                        }
                      },
                    )
            : OxButton(
                label: '删除',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: () {
                  if (runtime == null) {
                    setState(() => _examples.remove(file));
                  } else if (owner == runtime.activeSessionId) {
                    runtime.removePendingAttachment(file.id);
                  }
                },
              ),
      );
    }

    return OxPageScaffold(
      title: '会话附件',
      children: [
        if (!valid)
          OxEmptyState(
            title: '原会话已切换',
            icon: Icons.forum_outlined,
            actionHint: '返回聊天后可打开当前会话的附件。',
            actionLabel: '返回',
            onAction: goBack,
          )
        else if (pending.isEmpty && messages.isEmpty)
          OxEmptyState(
            icon: Icons.attach_file_rounded,
            title: '当前会话暂无附件',
            actionHint: '在聊天输入区点加号选择图片或文件。',
            actionLabel: '返回会话',
            actionTone: OxButtonTone.secondary,
            onAction: goBack,
          )
        else ...[
          if (pending.isNotEmpty) ...[
            OxSectionHeader(title: '待发送', topPadding: 0),
            OxCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, file) in pending.indexed)
                    tile(file, divider: i + 1 < pending.length),
                ],
              ),
            ),
          ],
          if (messages.isNotEmpty) ...[
            OxSectionHeader(
              title: '消息附件',
              topPadding: pending.isEmpty ? 0 : t.spacing.md,
            ),
            OxCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (i, item) in messages.take(_shown).indexed)
                    tile(
                      item.file,
                      message: item.message,
                      divider: i + 1 < messages.length && i + 1 < _shown,
                    ),
                ],
              ),
            ),
            if (_shown < messages.length)
              OxButton(
                label: '显示更多',
                tone: OxButtonTone.ghost,
                onPressed: () => setState(() => _shown += _pageSize),
              ),
          ],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => widget.runtime == null
      ? _page()
      : ListenableBuilder(
          listenable: widget.runtime!,
          builder: (_, _) => _page(),
        );
}
