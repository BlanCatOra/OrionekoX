part of 'prompt_profile_import_sheet.dart';

const _pretty = JsonEncoder.withIndent('  ');

String _profileMetadata(OxPromptProfile? profile) =>
    profile == null ? '' : _pretty.convert(profile.toJson()..remove('blocks'));

String _blockMetadata(OxProfileBlock? block) =>
    block == null ? '' : _pretty.convert(block.toJson()..remove('content'));

bool _sameProfile(OxPromptProfile a, OxPromptProfile b) {
  if (identical(a, b)) return true;
  if (a.blocks.length != b.blocks.length ||
      !mapEquals(a.params, b.params) ||
      !listEquals(a.plugins, b.plugins)) {
    return false;
  }
  Map<String, dynamic> scalarFields(OxPromptProfile profile) => profile.toJson()
    ..remove('blocks')
    ..remove('params')
    ..remove('plugins');
  if (!mapEquals(scalarFields(a), scalarFields(b))) return false;
  for (var i = 0; i < a.blocks.length; i++) {
    if (!mapEquals(a.blocks[i].toJson(), b.blocks[i].toJson())) return false;
  }
  return true;
}

typedef _ProfilePair = ({OxPromptProfile? before, OxPromptProfile? after});

class _ProfileComparison extends StatefulWidget {
  const _ProfileComparison({
    required this.draft,
    required this.bundle,
    required this.merged,
  });
  final OxPromptProfiles draft, bundle;
  final OxPromptProfiles? merged;

  @override
  State<_ProfileComparison> createState() => _ProfileComparisonState();
}

class _ProfileComparisonState extends State<_ProfileComparison> {
  var merge = false;
  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final draft = widget.draft, result = merge ? widget.merged! : widget.bundle;
    final afterLabel = merge ? '合并结果' : '还原结果';
    final before = {for (final p in draft.profiles) p.id: p};
    final after = {for (final p in result.profiles) p.id: p};
    final differences = <_ProfilePair>[];
    for (final id in {...before.keys, ...after.keys}) {
      final old = before[id], next = after[id];
      if (old == null || next == null || !_sameProfile(old, next)) {
        differences.add((before: old, after: next));
      }
    }
    final rulesChanged =
        draft.rules.length != result.rules.length ||
        draft.rules.indexed.any(
          (entry) =>
              !mapEquals(entry.$2.toJson(), result.rules[entry.$1].toJson()),
        );
    String ruleText(List<OxProfileRule> rules) =>
        rules.map((r) => _pretty.convert(r.toJson())).join('\n\n');
    final orderChanged = !listEquals(before.keys.toList(), after.keys.toList());
    final flags = [
      if (draft.enabled != result.enabled)
        '使用匹配规则  ${draft.enabled ? '开启 → 关闭' : '关闭 → 开启'}',
      if (draft.includeRecall != result.includeRecall)
        '允许请求附带召回摘要  ${draft.includeRecall ? '开启 → 关闭' : '关闭 → 开启'}',
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.merged != null)
          OxSegmentedControl<bool>(
            items: const [
              OxSegmentItem(value: false, label: '整套还原'),
              OxSegmentItem(value: true, label: '合并'),
            ],
            selectedValue: merge,
            onChanged: (v) => setState(() => merge = v),
          ),
        Text('当前草稿 → $afterLabel', style: t.typography.bodyMuted),
        Flexible(
          child: CustomScrollView(
            key: PageStorageKey(merge),
            shrinkWrap: true,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final flag in flags)
                      Text(flag, style: t.typography.body),
                    if (rulesChanged)
                      _ReadComparison(
                        title: '匹配规则',
                        afterLabel: afterLabel,
                        before: () => ruleText(draft.rules),
                        after: () => ruleText(result.rules),
                      ),
                    if (orderChanged)
                      _ReadComparison(
                        title: '配置列表顺序',
                        afterLabel: afterLabel,
                        before: () => before.keys.map(jsonEncode).join('\n'),
                        after: () => after.keys.map(jsonEncode).join('\n'),
                      ),
                    if (flags.isEmpty &&
                        !orderChanged &&
                        !rulesChanged &&
                        differences.isEmpty)
                      Text('与当前草稿一致', style: t.typography.body),
                  ],
                ),
              ),
              SliverList.builder(
                itemCount: differences.length,
                itemBuilder: (ctx, i) {
                  final pair = differences[i], p = pair.after ?? pair.before!;
                  final status = pair.before == null
                      ? '新增'
                      : pair.after == null
                      ? '移除'
                      : '修改';
                  return OxListTile(
                    title: p.name,
                    subtitle: '$status · ${p.id}',
                    showChevron: true,
                    onTap: () => OxSheet.show<void>(
                      ctx,
                      title: p.name,
                      bodyHandlesScroll: true,
                      child: _ProfileChanges(
                        pair: pair,
                        afterLabel: afterLabel,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileChanges extends StatelessWidget {
  const _ProfileChanges({required this.pair, required this.afterLabel});
  final _ProfilePair pair;
  final String afterLabel;

  @override
  Widget build(BuildContext context) {
    final old = {
      for (final b in pair.before?.blocks ?? const <OxProfileBlock>[]) b.key: b,
    };
    final next = {
      for (final b in pair.after?.blocks ?? const <OxProfileBlock>[]) b.key: b,
    };
    final beforeMeta = _profileMetadata(pair.before),
        afterMeta = _profileMetadata(pair.after);
    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      children: [
        if (beforeMeta != afterMeta)
          _ReadComparison(
            title: '配置属性',
            afterLabel: afterLabel,
            before: () => beforeMeta,
            after: () => afterMeta,
          ),
        if (old.length == next.length &&
            old.keys.every(next.containsKey) &&
            !listEquals(old.keys.toList(), next.keys.toList()))
          _ReadComparison(
            title: '内容块顺序',
            afterLabel: afterLabel,
            before: () => old.keys.join('\n'),
            after: () => next.keys.join('\n'),
          ),
        for (final key in oxProfileBlockNames.keys)
          if (old.containsKey(key) || next.containsKey(key))
            ..._block(key, old[key], next[key]),
      ],
    );
  }

  List<Widget> _block(String key, OxProfileBlock? old, OxProfileBlock? next) {
    final label = oxProfileBlockNames[key]!;
    final beforeMeta = _blockMetadata(old), afterMeta = _blockMetadata(next);
    final oldText = old?.content ?? '', newText = next?.content ?? '';
    return [
      if (beforeMeta != afterMeta)
        _ReadComparison(
          title: '$label · 块属性',
          subtitle: old == null
              ? '新增块'
              : next == null
              ? '移除块'
              : null,
          afterLabel: afterLabel,
          before: () => beforeMeta,
          after: () => afterMeta,
        ),
      if (oldText != newText)
        _ReadComparison(
          title: '$label · 正文',
          afterLabel: afterLabel,
          before: () => oldText,
          after: () => newText,
        ),
    ];
  }
}

class _ReadComparison extends StatelessWidget {
  const _ReadComparison({
    required this.title,
    this.subtitle,
    required this.afterLabel,
    required this.before,
    required this.after,
  });
  final String title, afterLabel;
  final String? subtitle;
  final String Function() before, after;

  @override
  Widget build(BuildContext context) => OxListTile(
    title: title,
    subtitle: subtitle,
    showChevron: true,
    onTap: () => OxSheet.show<void>(
      context,
      title: title,
      bodyHandlesScroll: true,
      child: OxDocumentComparison(
        section: title,
        beforeLabel: '当前草稿',
        afterLabel: afterLabel,
        before: before(),
        after: after(),
      ),
    ),
  );
}
