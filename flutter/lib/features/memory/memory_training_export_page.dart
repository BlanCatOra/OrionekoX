import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/memory/ox_memory_training_export.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

import 'memory_labels.dart';
import 'memory_library_rows.dart';

const _closedScope = '当前记忆库已切换，请重新打开训练样本。';
const _changedExcerpt = '所选记忆的正文或来源已更改，请重新选择片段。';

class MemoryTrainingExportPage extends StatefulWidget {
  const MemoryTrainingExportPage({
    super.key,
    required this.agentName,
    required this.scopeChanges,
    required this.canRead,
    required this.readRecords,
    required this.readTitles,
  });

  final String agentName;
  final Listenable scopeChanges;
  final bool Function() canRead;
  final List<OxMemoryRecord> Function() readRecords;
  final Map<String, String> Function() readTitles;

  @override
  State<MemoryTrainingExportPage> createState() =>
      _MemoryTrainingExportPageState();
}

class _MemoryTrainingExportPageState extends State<MemoryTrainingExportPage> {
  final _question = TextEditingController();
  final _scroll = ScrollController();
  final _samples = <OxMemoryTrainingSample>[];
  OxMemoryTrainingExcerpt? _positive, _negative;
  int? _editing;
  String? _error;
  bool _saved = false;

  bool get _draft =>
      _editing != null ||
      _question.text.isNotEmpty ||
      _positive != null ||
      _negative != null;

  @override
  void dispose() {
    _question.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<OxMemoryRecord> _readCurrent() {
    if (!widget.canRead()) throw const FormatException(_closedScope);
    return widget.readRecords();
  }

  void _checkExcerpts(Iterable<OxMemoryTrainingExcerpt> excerpts) {
    if (!OxMemoryTrainingExport.containsExcerpts(_readCurrent(), excerpts)) {
      throw const FormatException(_changedExcerpt);
    }
  }

  Future<void> _choose({required bool negative}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final records = _readCurrent();
      final picked = await Navigator.of(context).push<OxMemoryTrainingExcerpt>(
        MaterialPageRoute(
          builder: (_) => _TrainingRecordPicker(
            title: negative ? '选择易混淆片段' : '选择正确片段',
            records: records,
            titles: widget.readTitles(),
            scopeChanges: widget.scopeChanges,
            canRead: widget.canRead,
          ),
        ),
      );
      if (!mounted || picked == null) return;
      _checkExcerpts([picked]);
      setState(() {
        if (negative) {
          _negative = picked;
        } else {
          _positive = picked;
        }
        _error = null;
      });
    } on OxMemoryStorageException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  void _clearDraft() {
    _question.clear();
    _positive = null;
    _negative = null;
    _editing = null;
    _error = null;
  }

  void _add() {
    final positive = _positive;
    if (positive == null) return;
    try {
      final row = OxMemoryTrainingSample(
        anchor: _question.text,
        positive: positive,
        negative: _negative,
      );
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        final index = _editing;
        if (index == null) {
          _samples.add(row);
        } else {
          _samples[index] = row;
        }
        _saved = false;
        _clearDraft();
      });
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  void _edit(int index) {
    final row = _samples[index];
    setState(() {
      _editing = index;
      _question.text = row.anchor;
      _positive = row.positive;
      _negative = row.negative;
      _error = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _preview() async {
    try {
      final document = OxMemoryTrainingExport(_samples);
      void validate() =>
          _checkExcerpts(document.samples.expand((row) => row.excerpts));
      validate();
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => _TrainingPreview(
            document: document,
            validate: validate,
            scopeChanges: widget.scopeChanges,
            canRead: widget.canRead,
          ),
        ),
      );
      if (!mounted || saved != true) return;
      setState(() => _saved = true);
      OxToast.show(context, '已保存训练样本', tone: OxToastTone.success);
    } on OxMemoryStorageException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.scopeChanges,
    builder: (context, _) {
      if (!widget.canRead()) return _closedPage('导出训练样本');
      final t = OxThemeScope.of(context);
      return OxUnsavedChangesGuard(
        hasUnsavedChanges: _draft || (!_saved && _samples.isNotEmpty),
        title: '放弃未保存的训练样本？',
        message: '离开后，当前页面未保存的样本将被丢弃。',
        child: OxPageScaffold(
          title: '导出训练样本',
          subtitle: widget.agentName,
          showSubtitle: true,
          scrollController: _scroll,
          children: [
            OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OxTextField(
                    label: '问法',
                    hint: '你会怎样问这条记忆？',
                    controller: _question,
                    minLines: 2,
                    maxLines: 4,
                    onChanged: (_) => setState(() => _error = null),
                  ),
                  SizedBox(height: t.spacing.sm),
                  OxListTile(
                    title: '正确片段',
                    subtitle: _positive == null
                        ? '选择能回答问法的记忆'
                        : OxSearchText.snippet(_positive!.text),
                    showChevron: true,
                    onTap: () => _choose(negative: false),
                  ),
                  OxListTile(
                    title: '易混淆片段（可选）',
                    subtitle: _negative == null
                        ? '选择主题相近的其他正文'
                        : OxSearchText.snippet(_negative!.text),
                    showChevron: true,
                    showDivider: false,
                    onTap: () => _choose(negative: true),
                    trailing: _negative == null
                        ? null
                        : IconButton(
                            tooltip: '移除易混淆片段',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => setState(() {
                              _negative = null;
                              _error = null;
                            }),
                          ),
                  ),
                  SizedBox(height: t.spacing.sm),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: t.spacing.sm,
                    runSpacing: t.spacing.sm,
                    children: [
                      if (_draft)
                        OxButton(
                          label: _editing == null ? '清除本条' : '取消修改',
                          tone: OxButtonTone.ghost,
                          onPressed: () => setState(_clearDraft),
                        ),
                      OxButton(
                        label: _editing == null ? '添加样本' : '更新样本',
                        onPressed:
                            _positive != null &&
                                _question.text.trim().isNotEmpty
                            ? _add
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_error case final error?) ...[
              SizedBox(height: t.spacing.sm),
              _TrainingError(error),
            ],
            if (_samples.isNotEmpty) ...[
              SizedBox(height: t.spacing.md),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                spacing: t.spacing.sm,
                runSpacing: t.spacing.sm,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      '已添加 ${_samples.length} 条样本',
                      style: t.typography.sectionTitle,
                    ),
                  ),
                  OxButton(
                    label: '预览 JSONL',
                    tone: OxButtonTone.secondary,
                    onPressed: _draft ? null : _preview,
                  ),
                ],
              ),
              SizedBox(height: t.spacing.sm),
              OxCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final (index, row) in _samples.indexed)
                      OxListTile(
                        title: row.anchor,
                        subtitle: OxSearchText.snippet(row.positive.text),
                        showDivider: index < _samples.length - 1,
                        onTap: _draft ? null : () => _edit(index),
                        trailing: IconButton(
                          tooltip: '移除样本 ${index + 1}',
                          icon: const Icon(Icons.remove_circle_outline_rounded),
                          onPressed: _draft
                              ? null
                              : () => setState(() {
                                  _samples.removeAt(index);
                                  _saved = false;
                                  _error = null;
                                }),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _TrainingRecordPicker extends StatefulWidget {
  const _TrainingRecordPicker({
    required this.title,
    required this.records,
    required this.titles,
    required this.scopeChanges,
    required this.canRead,
  });

  final String title;
  final List<OxMemoryRecord> records;
  final Map<String, String> titles;
  final Listenable scopeChanges;
  final bool Function() canRead;

  @override
  State<_TrainingRecordPicker> createState() => _TrainingRecordPickerState();
}

class _TrainingRecordPickerState extends State<_TrainingRecordPicker> {
  static const _pageSize = 30;
  int _limit = _pageSize;
  String _query = '';
  OxMemoryLayer? _layer;

  Future<void> _open(OxMemoryRecord record) async {
    if (!widget.canRead()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final source =
        record.javaSource?.file ??
        (record.sourceSession.isEmpty
            ? ''
            : memorySourceLabel(record.sourceSession, widget.titles));
    final excerpt = await OxSheet.show<OxMemoryTrainingExcerpt>(
      context,
      title: '选择正文片段',
      bodyHandlesScroll: true,
      child: ListenableBuilder(
        listenable: widget.scopeChanges,
        builder: (context, _) => widget.canRead()
            ? _TrainingExcerptReader(
                record: record,
                source: source,
                query:
                    _query.isNotEmpty &&
                        OxSearchText.literal(_query).hasMatch(record.content)
                    ? _query
                    : '',
              )
            : const _TrainingError(_closedScope),
      ),
    );
    if (mounted && excerpt != null && widget.canRead()) {
      Navigator.of(context).pop(excerpt);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.scopeChanges,
    builder: (context, _) {
      if (!widget.canRead()) return _closedPage(widget.title);
      final t = OxThemeScope.of(context);
      final records = widget.records;
      final layer = _layer;
      return OxPageScaffold(
        title: widget.title,
        children: records.isEmpty
            ? [
                OxCard(
                  child: Text('当前记忆库暂无可选正文。', style: t.typography.bodyMuted),
                ),
              ]
            : [
                OxTextField(
                  hint: '查找正文或来源',
                  semanticLabel: '查找正文或来源',
                  prefixIcon: Icons.search_rounded,
                  showClearButton: true,
                  onChanged: (value) => setState(() {
                    _query = value.trim();
                    _limit = _pageSize;
                  }),
                ),
                SizedBox(height: t.spacing.sm),
                OxChoiceChipGroup<OxMemoryLayer?>(
                  compact: true,
                  items: [
                    const OxSegmentItem(value: null, label: '全部'),
                    for (final layer in OxMemoryLayer.values)
                      OxSegmentItem(value: layer, label: layer.key),
                  ],
                  selectedValue: layer,
                  onChanged: (value) => setState(() {
                    _layer = value;
                    _limit = _pageSize;
                  }),
                ),
                SizedBox(height: t.spacing.sm),
                MemoryLibraryRows(
                  records: layer == null
                      ? records
                      : records
                            .where((record) => record.layer == layer)
                            .toList(),
                  titles: widget.titles,
                  revision: 0,
                  query: _query,
                  layer: layer?.key ?? 'all',
                  limit: _limit,
                  layerLabel: (layer) => layer.key,
                  onEdit: _open,
                  onShowMore: () => setState(() => _limit += _pageSize),
                ),
              ],
      );
    },
  );
}

class _TrainingExcerptReader extends StatefulWidget {
  const _TrainingExcerptReader({
    required this.record,
    required this.source,
    required this.query,
  });

  final OxMemoryRecord record;
  final String source, query;

  @override
  State<_TrainingExcerptReader> createState() => _TrainingExcerptReaderState();
}

class _TrainingExcerptReaderState extends State<_TrainingExcerptReader> {
  String? _selected;
  String? _error;

  void _use(String text) {
    try {
      final excerpt = OxMemoryTrainingExcerpt(widget.record, text);
      Navigator.of(context).pop(excerpt);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final selected = _selected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          [
            widget.record.layer.key,
            if (widget.source.isNotEmpty) widget.source,
          ].join(' · '),
          style: t.typography.bodyMuted,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        Text('长按或拖选正文，可只使用选中的片段。', style: t.typography.bodyMuted),
        SizedBox(height: t.spacing.sm),
        Flexible(
          child: OxExcerptReader(
            text: widget.record.content,
            style: t.typography.body,
            initialQuery: widget.query,
            searchLabel: '查找所选记忆的原文',
            onSelection: (value) {
              if (mounted && value != _selected) {
                setState(() => _selected = value);
              }
            },
          ),
        ),
        SizedBox(height: t.spacing.sm),
        if (_error case final error?) _TrainingError(error),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: t.spacing.sm,
          runSpacing: t.spacing.sm,
          children: [
            OxButton(
              label: '使用整条',
              tone: OxButtonTone.secondary,
              onPressed: () => _use(widget.record.content),
            ),
            OxButton(
              label: '使用选中片段',
              onPressed: selected == null || selected.trim().isEmpty
                  ? null
                  : () => _use(selected),
            ),
          ],
        ),
      ],
    );
  }
}

class _TrainingPreview extends StatefulWidget {
  const _TrainingPreview({
    required this.document,
    required this.validate,
    required this.scopeChanges,
    required this.canRead,
  });

  final OxMemoryTrainingExport document;
  final VoidCallback validate;
  final Listenable scopeChanges;
  final bool Function() canRead;

  @override
  State<_TrainingPreview> createState() => _TrainingPreviewState();
}

class _TrainingPreviewState extends State<_TrainingPreview> {
  String? _error;
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      widget.validate();
      final saved = await widget.document.save();
      if (mounted && saved) Navigator.of(context).pop(true);
    } on OxMemoryStorageException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = '文件未保存，请重新选择位置。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.scopeChanges,
    builder: (context, _) {
      if (!widget.canRead()) {
        return PopScope(canPop: !_saving, child: _closedPage('预览 JSONL'));
      }
      final t = OxThemeScope.of(context);
      final lines = widget.document.lines;
      return PopScope(
        canPop: !_saving,
        child: OxPageScaffold(
          title: '预览 JSONL',
          listDelegate: SliverChildBuilderDelegate((context, index) {
            if (index == 0) {
              return Padding(
                padding: EdgeInsets.only(bottom: t.spacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${lines.length} 条样本 · UTF-8',
                      style: t.typography.sectionTitle,
                    ),
                    Text(
                      OxMemoryTrainingExport.filename,
                      style: t.typography.bodyMuted,
                    ),
                    SizedBox(height: t.spacing.sm),
                    OxButton(
                      label: '保存 JSONL',
                      busy: _saving,
                      onPressed: _saving ? null : _save,
                    ),
                    if (_error case final error?) ...[
                      SizedBox(height: t.spacing.sm),
                      _TrainingError(error),
                    ],
                  ],
                ),
              );
            }
            final line = lines[index - 1];
            return Padding(
              padding: EdgeInsets.only(bottom: t.spacing.sm),
              child: OxCard(
                child: line.length > OxTextPassage.pageLength
                    ? OxTextPassage(
                        text: line,
                        query: '',
                        style: t.typography.mono,
                      )
                    : SelectableText(line, style: t.typography.mono),
              ),
            );
          }, childCount: lines.length + 1),
        ),
      );
    },
  );
}

OxPageScaffold _closedPage(String title) => OxPageScaffold(
  title: title,
  children: const [_TrainingError(_closedScope)],
);

class _TrainingError extends StatelessWidget {
  const _TrainingError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: t.typography.body.copyWith(color: t.colors.danger),
      ),
    );
  }
}
