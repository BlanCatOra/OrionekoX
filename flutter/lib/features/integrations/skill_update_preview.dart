part of 'skills_manage_page.dart';

class _SkillUpdatePreview extends StatelessWidget {
  const _SkillUpdatePreview({
    required this.app,
    required this.previous,
    required this.incoming,
  });

  final OxAppProviders app;
  final OxSkillEntry previous, incoming;

  String _transition(String before, String after) =>
      before == after ? before : '$before → $after';

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    Widget compare(String label, String oldText, String newText) => OxListTile(
      title: '对照 $label',
      showChevron: true,
      onTap: () => OxSheet.show<void>(
        context,
        title: '对照 $label',
        bodyHandlesScroll: true,
        child: _SkillTextComparison(
          section: label,
          before: oldText,
          after: newText,
        ),
      ),
    );
    String version(OxSkillEntry skill) =>
        skill.version.isEmpty ? '未填写' : skill.version;
    final oldBom = previous.utf8Bom
        ? '有'
        : previous.frontmatter.isEmpty
        ? '未记录'
        : '无';
    final changedHeader = previous.frontmatter != incoming.frontmatter;
    final changedBody = previous.body != incoming.body;
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final current = identical(
          app.skillStore.byName(incoming.name),
          previous,
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  SelectableText(incoming.name, style: t.typography.cardTitle),
                  SizedBox(height: t.spacing.sm),
                  Text(
                    '版本  ${_transition(version(previous), version(incoming))}',
                  ),
                  Text(
                    'UTF-8 BOM  ${_transition(oldBom, incoming.utf8Bom ? '有' : '无')}',
                  ),
                  if (previous.source != incoming.source)
                    Text(
                      '来源  ${_transition(previous.source.label, incoming.source.label)}',
                    ),
                  if (previous.description != incoming.description) ...[
                    if (previous.description.isNotEmpty)
                      Text('本机说明  ${previous.description}'),
                    Text('导入说明  ${incoming.description}'),
                  ],
                  if (previous.frontmatter.isEmpty)
                    Text('本机未保存原始 YAML 文件头。', style: t.typography.bodyMuted),
                  SizedBox(height: t.spacing.sm),
                  if (changedHeader)
                    compare(
                      'YAML 文件头',
                      previous.frontmatter,
                      incoming.frontmatter,
                    ),
                  if (changedBody)
                    compare('Markdown 正文', previous.body, incoming.body),
                  if (!changedHeader && !changedBody)
                    Text('YAML 文件头与正文一致', style: t.typography.bodyMuted),
                  SizedBox(height: t.spacing.sm),
                  if (current)
                    Text(
                      '更新同名技能，保留当前${previous.enabled ? '启用' : '停用'}状态。',
                      style: t.typography.bodyMuted,
                    )
                  else
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        '本机技能已变更，请重新导入。',
                        style: t.typography.bodyMuted,
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(height: t.spacing.sm),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: t.spacing.sm,
              runSpacing: t.spacing.xs,
              children: [
                OxButton(
                  label: '取消',
                  tone: OxButtonTone.ghost,
                  onPressed: () => Navigator.pop(context),
                ),
                OxButton(
                  label: '确认更新',
                  onPressed: current
                      ? () => Navigator.pop(context, _SkillAction.install)
                      : null,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

enum _SkillReading { changes, previous, incoming }

typedef _SkillDelta = ({String? diff, int offset, String? lineEndings});

String _lineEndings(String text) {
  final types = <String>{};
  for (final match in RegExp(r'\r\n?|\n').allMatches(text)) {
    types.add(switch (match[0]) {
      '\r\n' => 'CRLF',
      '\r' => 'CR',
      _ => 'LF',
    });
    if (types.length == 3) break;
  }
  if (types.isEmpty) return '无换行';
  return (types.toList()..sort()).join(' / ');
}

_SkillDelta _compareSkillText(({String before, String after}) texts) {
  final diff = oxUnifiedTextDiff(texts.before, texts.after);
  var first = 0;
  while (first < texts.before.length &&
      first < texts.after.length &&
      texts.before.codeUnitAt(first) == texts.after.codeUnitAt(first)) {
    first++;
  }
  final before = _lineEndings(texts.before), after = _lineEndings(texts.after);
  final wide =
      diff != null &&
      diff.split('\n').any((line) => line.length > OxTextPassage.pageLength);
  return (
    diff: wide ? null : diff,
    offset: first,
    lineEndings: before == after ? null : '换行  $before → $after',
  );
}

class _SkillTextComparison extends StatefulWidget {
  const _SkillTextComparison({
    required this.section,
    required this.before,
    required this.after,
  });
  final String section, before, after;

  @override
  State<_SkillTextComparison> createState() => _SkillTextComparisonState();
}

class _SkillTextComparisonState extends State<_SkillTextComparison> {
  late final Future<_SkillDelta> _comparison;
  _SkillReading? _selected;

  @override
  void initState() {
    super.initState();
    final texts = (before: widget.before, after: widget.after);
    _comparison = texts.before.length + texts.after.length > 65536
        ? compute(_compareSkillText, texts)
        : Future.value(_compareSkillText(texts));
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return FutureBuilder(
      future: _comparison,
      builder: (context, snap) {
        if (snap.hasError) return const Text('无法读取文件差异，请重新打开。');
        final result = snap.data;
        if (result == null) {
          return const LinearProgressIndicator(semanticsLabel: '正在对照');
        }
        final diff = result.diff;
        final hasDiff = diff != null && diff.isNotEmpty;
        final mode =
            _selected ??
            (hasDiff ? _SkillReading.changes : _SkillReading.incoming);
        final old = mode == _SkillReading.previous;
        final text = old ? widget.before : widget.after;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OxSegmentedControl<_SkillReading>(
              items: [
                if (hasDiff)
                  const OxSegmentItem(
                    value: _SkillReading.changes,
                    label: '差异',
                  ),
                const OxSegmentItem(
                  value: _SkillReading.previous,
                  label: '本机原文',
                ),
                const OxSegmentItem(
                  value: _SkillReading.incoming,
                  label: '导入原文',
                ),
              ],
              selectedValue: mode,
              onChanged: (value) => setState(() => _selected = value),
            ),
            SizedBox(height: t.spacing.sm),
            if (result.lineEndings case final endings?)
              Text(endings, style: t.typography.bodyMuted),
            Flexible(
              child: mode == _SkillReading.changes
                  ? SingleChildScrollView(
                      child: OxCodeDiffView.fromUnified(
                        diff!,
                        fileLabel: widget.section,
                        palette: OxCodeDiffPalette.resolve(
                          themeId: t.id,
                          brightness: t.brightness,
                        ),
                      ),
                    )
                  : text.isEmpty
                  ? const Text('本机没有这段原文。')
                  : OxExcerptReader(
                      key: ValueKey(mode),
                      text: text,
                      style: t.typography.mono,
                      initialOffset: result.offset,
                      searchLabel: old ? '查找本机原文' : '查找导入原文',
                    ),
            ),
          ],
        );
      },
    );
  }
}
