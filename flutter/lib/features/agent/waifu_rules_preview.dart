part of 'waifu_rules_page.dart';

class _WaifuLivePreview extends StatelessWidget {
  const _WaifuLivePreview({required this.rules});

  final OxReplyRules rules;
  static const _example = '有空吗？\n我想去河边走走。';

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final parts = _previewReply((
      rules: rules,
      text: _example,
    ), random: Random(7));
    return OxCard(
      padding: EdgeInsets.all(t.spacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            parts.length < 2
                ? '整段显示'
                : '预览 · 间隔 ${parts[1].availableAt} ms',
            style: t.typography.label,
          ),
          SizedBox(height: t.spacing.xs),
          for (final part in parts) ...[
            Padding(
              padding: EdgeInsets.only(bottom: t.spacing.xs),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: t.colors.surfaceTinted,
                  borderRadius: t.radius.controlBorderRadius,
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: t.spacing.md,
                    vertical: t.spacing.xs,
                  ),
                  child: Text(part.text.trimRight(), style: t.typography.body),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

List<OxReplySegment> _previewReply(
  ({OxReplyRules rules, String text}) sample, {
  Random? random,
}) {
  final segments = sample.rules.schedule(sample.text, 0, random: random);
  if (segments.isEmpty) return [OxReplySegment(sample.text, 0)];
  final formatted = formatScheduledReplyParts(
    segments.map((part) => part.text).toList(),
  );
  return [
    for (var i = 0; i < formatted.length; i++)
      if (formatted[i].trim().isNotEmpty)
        OxReplySegment(formatted[i], segments[i].availableAt),
  ];
}

void _showWaifuPreview(
  BuildContext context,
  OxReplyRules rules,
  String initial,
  ValueChanged<String> remember,
) {
  var sample = initial;
  Future<List<OxReplySegment>>? preview;
  OxSheet.show<void>(
    context,
    title: '切句预览',
    child: StatefulBuilder(
      builder: (context, update) => FutureBuilder<List<OxReplySegment>>(
        future: preview,
        builder: (context, snapshot) {
          final t = OxThemeScope.of(context);
          final busy = snapshot.connectionState == ConnectionState.waiting;
          final done = snapshot.connectionState == ConnectionState.done;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '当前草稿 · ${OxReplyMode.fromName(rules.mode).label}',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: t.spacing.sm),
              OxTextField(
                label: '待切回复',
                initialValue: initial,
                minLines: 3,
                maxLines: 6,
                onChanged: (value) {
                  remember(value);
                  update(() {
                    sample = value;
                    preview = null;
                  });
                },
              ),
              SizedBox(height: t.spacing.sm),
              OxButton(
                label: busy ? '正在切分…' : '生成预览',
                onPressed: busy || sample.trim().isEmpty
                    ? null
                    : () {
                        FocusScope.of(context).unfocus();
                        update(() {
                          preview = compute(_previewReply, (
                            rules: rules,
                            text: sample,
                          ));
                        });
                      },
              ),
              if (done && snapshot.hasError)
                Text('无法完成切句预览，请重试。', style: t.typography.bodyMuted),
              if (snapshot.data case final parts? when done) ...[
                SizedBox(height: t.spacing.md),
                Text(
                  parts.length == 1
                      ? '整段显示'
                      : rules.live
                      ? '本次共 ${parts.length} 段 · 从第一段起算'
                      : '本次共 ${parts.length} 段 · 从回复完成时起算',
                  style: t.typography.cardTitle,
                ),
                if (parts.length > 1 && !rules.typing)
                  Text('自然停顿每次略有不同。', style: t.typography.bodyMuted),
                for (final (i, part) in parts.indexed) ...[
                  SizedBox(height: t.spacing.sm),
                  if (parts.length > 1)
                    Text(
                      '第 ${i + 1} 段 · +${part.availableAt} 毫秒',
                      style: t.typography.label,
                    ),
                  SelectableText(part.text, style: t.typography.body),
                ],
              ],
            ],
          );
        },
      ),
    ),
  );
}
