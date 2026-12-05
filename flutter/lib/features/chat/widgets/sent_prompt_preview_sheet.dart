import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_sent_prompt_snapshot.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

enum _PromptPreviewTab { structured, rawJson }

/// 在消息详情中展示的「查看完整提示词」入口行。
class SentPromptSnapshotTile extends StatelessWidget {
  const SentPromptSnapshotTile(this.snapshot, {super.key});

  final OxSentPromptSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    return Padding(
      padding: EdgeInsets.only(top: sp.sm),
      child: OxCard(
        padding: EdgeInsets.zero,
        child: OxListTile(
          leading: Icon(
            Icons.article_outlined,
            size: 19,
            color: t.colors.brandPrimary,
          ),
          title: '查看完整提示词',
          subtitle:
              '${snapshot.protocol} · 系统 ${snapshot.systemPrompts.length} 段 · '
              '消息 ${snapshot.messages.length} 条 · 工具 ${snapshot.toolSchemaCount} 个 · '
              '${snapshot.totalChars} 字符',
          showChevron: true,
          showDivider: false,
          onTap: () => showOxSentPromptSnapshot(context, snapshot),
        ),
      ),
    );
  }
}

/// 打开「完整提示词预览」弹窗，展示系统提示词、工具目录、全部消息及脱敏后的原始请求 JSON。
Future<void> showOxSentPromptSnapshot(
  BuildContext context,
  OxSentPromptSnapshot snapshot,
) => OxSheet.show<void>(
  context,
  title: '完整发送提示词',
  bodyHandlesScroll: true,
  child: _SentPromptSnapshotBody(snapshot: snapshot),
);

class _SentPromptSnapshotBody extends StatefulWidget {
  const _SentPromptSnapshotBody({required this.snapshot});

  final OxSentPromptSnapshot snapshot;

  @override
  State<_SentPromptSnapshotBody> createState() =>
      _SentPromptSnapshotBodyState();
}

class _SentPromptSnapshotBodyState extends State<_SentPromptSnapshotBody> {
  final _queryCtrl = TextEditingController();
  _PromptPreviewTab _tab = _PromptPreviewTab.structured;

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _copy(String content, String message) async {
    await Clipboard.setData(ClipboardData(text: content));
    if (mounted) OxToast.show(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final c = t.colors;
    final snap = widget.snapshot;
    final query = _queryCtrl.text.trim().toLowerCase();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: sp.xs,
          runSpacing: sp.xs,
          children: [
            OxBadge(label: snap.protocol, tone: OxBadgeTone.accent),
            if (snap.model.isNotEmpty)
              OxBadge(label: snap.model, tone: OxBadgeTone.neutral),
            OxBadge(label: '系统 ${snap.systemPrompts.length} 段'),
            OxBadge(label: '消息 ${snap.messages.length} 条'),
            OxBadge(label: '工具 ${snap.toolSchemaCount} 个'),
            OxBadge(label: '${snap.totalChars} 字符'),
            if (snap.truncated)
              const OxBadge(label: '超长已截断/脱敏', tone: OxBadgeTone.warning),
          ],
        ),
        SizedBox(height: sp.sm),
        OxSegmentedControl<_PromptPreviewTab>(
          items: const [
            OxSegmentItem(
              value: _PromptPreviewTab.structured,
              label: '结构化视图',
            ),
            OxSegmentItem(
              value: _PromptPreviewTab.rawJson,
              label: '原始请求 JSON',
            ),
          ],
          selectedValue: _tab,
          onChanged: (value) => setState(() => _tab = value),
        ),
        SizedBox(height: sp.sm),
        OxTextField(
          controller: _queryCtrl,
          hint: '搜索系统提示词、工具名或消息内容',
          onChanged: (_) => setState(() {}),
        ),
        SizedBox(height: sp.sm),
        Expanded(
          child: SingleChildScrollView(
            child: _tab == _PromptPreviewTab.rawJson
                ? OxCard(
                    child: SelectableText(
                      _filterJson(snap.sanitizedRequestJson, query),
                      style: t.typography.mono.copyWith(
                        color: c.contentPrimary,
                        height: 1.45,
                      ),
                    ),
                  )
                : _buildStructuredView(t, snap, query),
          ),
        ),
        SizedBox(height: sp.sm),
        Row(
          children: [
            Expanded(
              child: OxButton(
                label: '复制全文',
                tone: OxButtonTone.secondary,
                onPressed: () => _copy(snap.toPlainText(), '已复制完整提示词'),
              ),
            ),
            SizedBox(width: sp.sm),
            Expanded(
              child: OxButton(
                label: '复制 JSON',
                tone: OxButtonTone.primary,
                onPressed: () =>
                    _copy(snap.sanitizedRequestJson, '已复制脱敏请求 JSON'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _filterJson(String json, String query) {
    if (query.isEmpty) return json;
    final lines = json
        .split('\n')
        .where((line) => line.toLowerCase().contains(query))
        .toList();
    return lines.isEmpty ? '未匹配到包含「$query」的 JSON 行' : lines.join('\n');
  }

  Widget _buildStructuredView(
    dynamic t,
    OxSentPromptSnapshot snap,
    String query,
  ) {
    final sp = t.spacing;
    final c = t.colors;
    bool matches(String text) =>
        query.isEmpty || text.toLowerCase().contains(query);

    final filteredSystems = [
      for (final (i, s) in snap.systemPrompts.indexed)
        if (matches(s)) (i + 1, s),
    ];
    final filteredTools = snap.toolNames.where(matches).toList();
    final filteredMessages = [
      for (final (i, m) in snap.messages.indexed)
        if (matches('${m.role} ${m.name} ${m.text} ${m.toolCallsSummary.join(' ')}'))
          (i + 1, m),
    ];

    if (filteredSystems.isEmpty &&
        filteredTools.isEmpty &&
        filteredMessages.isEmpty) {
      return OxCard(
        child: Text(
          query.isEmpty ? '暂无可展示的提示词内容' : '未匹配到包含「$query」的内容',
          style: t.typography.bodyMuted,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (filteredSystems.isNotEmpty) ...[
          OxSectionHeader(
            title: '系统提示词 (${filteredSystems.length})',
            topPadding: 0,
          ),
          for (final (idx, text) in filteredSystems) ...[
            OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'System #$idx · ${text.length} 字符',
                    style: t.typography.label.copyWith(color: c.brandPrimary),
                  ),
                  SizedBox(height: sp.xs),
                  SelectableText(
                    text,
                    style: t.typography.mono.copyWith(
                      color: c.contentPrimary,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: sp.sm),
          ],
        ],
        if (filteredTools.isNotEmpty) ...[
          OxSectionHeader(
            title: '工具声明 (${filteredTools.length})',
            topPadding: sp.xs,
          ),
          OxCard(
            child: SelectableText(
              filteredTools.join(', '),
              style: t.typography.mono.copyWith(color: c.contentPrimary),
            ),
          ),
          SizedBox(height: sp.sm),
        ],
        if (filteredMessages.isNotEmpty) ...[
          OxSectionHeader(
            title: '发送给模型的消息 (${filteredMessages.length})',
            topPadding: sp.xs,
          ),
          for (final (idx, msg) in filteredMessages) ...[
            OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: sp.xs,
                    runSpacing: sp.xs,
                    children: [
                      OxBadge(
                        label: '#$idx ${msg.role}',
                        tone: msg.role == 'user'
                            ? OxBadgeTone.accent
                            : OxBadgeTone.neutral,
                      ),
                      if (msg.name.isNotEmpty) OxBadge(label: msg.name),
                      if (msg.toolCallId.isNotEmpty)
                        OxBadge(label: 'call:${msg.toolCallId}'),
                    ],
                  ),
                  if (msg.text.isNotEmpty) ...[
                    SizedBox(height: sp.xs),
                    SelectableText(
                      msg.text,
                      style: t.typography.body.copyWith(
                        color: c.contentPrimary,
                        height: 1.45,
                      ),
                    ),
                  ],
                  if (msg.toolCallsSummary.isNotEmpty) ...[
                    SizedBox(height: sp.xs),
                    SelectableText(
                      '工具调用：${msg.toolCallsSummary.join('\n')}',
                      style: t.typography.mono.copyWith(color: c.contentSecondary),
                    ),
                  ],
                  if (msg.mediaPlaceholders.isNotEmpty) ...[
                    SizedBox(height: sp.xs),
                    Text(
                      '媒体附件：${msg.mediaPlaceholders.join(', ')}',
                      style: t.typography.bodyMuted,
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(height: sp.sm),
          ],
        ],
      ],
    );
  }
}
