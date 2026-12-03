import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_casual_dictionary.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<void> showCasualDictionary(
  BuildContext context,
  OxAppProviders providers,
) async {
  await OxSheet.show<void>(
    context,
    title: '日常聊天词库',
    bodyHandlesScroll: true,
    child: _Dictionary(providers),
  );
}

class _Dictionary extends StatefulWidget {
  const _Dictionary(this.providers);
  final OxAppProviders providers;

  @override
  State<_Dictionary> createState() => _DictionaryState();
}

class _DictionaryState extends State<_Dictionary> {
  final _query = TextEditingController();
  late OxPromptModule _module;
  List<OxCasualEntry> _entries = const [];
  String? _pending;
  bool _busy = false;
  String? _feedback;
  bool _success = false;

  OxPromptModule get _current => widget.providers.promptModules.singleWhere(
    (m) => m.id == 'mod_casual_chat',
  );

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _reload() {
    _module = _current;
    _feedback = null;
    _pending = null;
    _query.clear();
    try {
      _entries = OxCasualDictionary.read(_module.dictionary).entries;
    } on FormatException {
      _entries = const [];
    }
  }

  void _stage(String raw) {
    final parsed = OxCasualDictionary.read(raw);
    setState(() {
      _feedback = null;
      _pending = raw;
      _entries = parsed.entries;
      _query.clear();
    });
  }

  Future<void> _pick() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _feedback = null;
      _success = false;
    });
    try {
      final result = await OxFilePickerService().pickFiles(
        allowMultiple: false,
      );
      if (result.outcome == OxPickOutcome.cancelled) return;
      if (result.outcome != OxPickOutcome.selected ||
          result.files.length != 1) {
        throw FormatException(switch (result.outcome) {
          OxPickOutcome.permissionDenied => '没有文件读取权限',
          OxPickOutcome.overSizeLimit => '词库超过 512 KiB',
          _ => '请重新选择一个词库文件',
        });
      }
      final file = result.files.single;
      try {
        if (file.sizeBytes > OxCasualDictionary.maxBytes) {
          throw const FormatException('词库超过 512 KiB');
        }
        final String raw;
        try {
          raw = await file.readUtf8();
        } on FormatException {
          throw const FormatException('请选择 UTF-8 编码的 Markdown 文件');
        }
        if (raw.isEmpty) throw const FormatException('所选文件为空');
        if (mounted) _stage(raw);
      } finally {
        await file.releaseAfterRead?.call();
      }
    } catch (e) {
      _feedback = e is FormatException ? e.message : '文件读取失败，请重新选择';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final raw = _pending;
    if (raw == null || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _feedback = null;
      _success = false;
    });
    try {
      final saved = await widget.providers.savePromptModule(
        _module.copyWith(dictionary: raw),
        expected: _module,
      );
      if (!mounted) return;
      if (saved) {
        _reload();
        _success = true;
        _feedback = raw.isEmpty ? '已恢复内置词库' : '已导入 ${_entries.length} 条';
      } else if (!identical(_current, _module)) {
        _reload();
        _feedback = '设置已更新，请核对后重试';
      } else {
        _feedback = '保存失败，请重试';
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _format() {
    final t = OxThemeScope.of(context);
    OxSheet.show<void>(
      context,
      title: 'Markdown 词库格式',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: t.spacing.md,
        children: [
          Text('每条都要有标题和含义。可另写关键词、应用场景、代表情绪和示例。', style: t.typography.body),
          SelectableText(
            '### 分我一口\n含义：开个分享美食的小玩笑。\n关键词：刚烤好，吃到好吃的',
            style: t.typography.body,
          ),
          Text(
            '词库由启用此插件的 Agent 共用。每轮最多提供两条相关说法，示例对话不会发给模型。',
            style: t.typography.bodyMuted,
          ),
          Text('UTF-8 · 最多 1000 条 · 512 KiB', style: t.typography.bodyMuted),
        ],
      ),
    );
  }

  void _open(OxCasualEntry e) {
    FocusScope.of(context).unfocus();
    final t = OxThemeScope.of(context);
    OxSheet.show<void>(
      context,
      title: '词条',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: t.spacing.sm,
        children: [
          Text(
            e.name,
            style: t.typography.body.copyWith(fontWeight: FontWeight.bold),
          ),
          Text(e.meaning, style: t.typography.body),
          for (final field in {
            '应用场景': e.usage,
            '语气': e.mood,
            '关键词': e.keywords.join('、'),
            '示例': e.examples,
          }.entries.where((f) => f.value.isNotEmpty)) ...[
            SizedBox(height: t.spacing.xs),
            Text(field.key, style: t.typography.bodyMuted),
            Text(field.value, style: t.typography.body),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final query = _query.text.trim();
    final matches = query.isEmpty
        ? _entries
        : _entries.where((e) => e.contains(query)).toList();
    final custom = _module.dictionary.isNotEmpty;
    final source = switch (_pending) {
      null => custom ? '自定义词库' : '内置词库',
      '' => '待恢复 · 内置词库',
      _ => '待导入 · 替换共用词库',
    };
    final actions = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: t.spacing.sm,
      children: [
        if (_feedback != null)
          Semantics(
            liveRegion: true,
            child: Text(
              _feedback!,
              style: t.typography.body.copyWith(
                color: _success ? t.colors.statusSuccess : t.colors.statusError,
              ),
            ),
          ),
        OxActionBar(
          children: [
            if (_pending == null) ...[
              if (custom)
                OxButton(
                  label: '恢复内置',
                  tone: OxButtonTone.secondary,
                  onPressed: _busy ? null : () => _stage(''),
                ),
              OxButton(label: '导入 Markdown', busy: _busy, onPressed: _pick),
            ] else ...[
              OxButton(
                label: '取消',
                tone: OxButtonTone.secondary,
                onPressed: _busy ? null : () => setState(_reload),
              ),
              OxButton(
                label: _pending == '' ? '确认恢复' : '确认替换',
                busy: _busy,
                onPressed: _save,
              ),
            ],
          ],
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final small =
            box.maxHeight < MediaQuery.textScalerOf(context).scale(280);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: CustomScrollView(
                key: ObjectKey(_entries),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: t.spacing.sm,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '$source · ${_entries.length} 条'
                                '${query.isEmpty ? '' : ' · 找到 ${matches.length} 条'}',
                                style: t.typography.bodyMuted,
                              ),
                            ),
                            OxIconButton(
                              icon: Icons.help_outline,
                              semanticLabel: 'Markdown 词库格式',
                              tooltip: 'Markdown 词库格式',
                              onPressed: _format,
                            ),
                          ],
                        ),
                        if (small) actions,
                        if (_entries.isNotEmpty)
                          OxTextField(
                            controller: _query,
                            hint: '查找词条、含义或示例',
                            prefixIcon: Icons.search,
                            showClearButton: true,
                            onChanged: (_) => setState(() {}),
                          ),
                        if (matches.isEmpty)
                          Text(
                            _entries.isEmpty
                                ? '词库无法读取，请重新导入或恢复内置词库'
                                : '没有匹配的词条',
                            style: t.typography.bodyMuted,
                          ),
                        SizedBox(height: t.spacing.xs),
                      ],
                    ),
                  ),
                  SliverList.builder(
                    itemCount: matches.length,
                    itemBuilder: (context, i) {
                      final e = matches[i];
                      return OxListTile(
                        title: e.name,
                        wrapTitle: true,
                        matchQuery: query,
                        subtitle: e.meaning,
                        subtitleMaxLines: 2,
                        showChevron: true,
                        horizontalPadding: t.spacing.xs,
                        onTap: () => _open(e),
                      );
                    },
                  ),
                ],
              ),
            ),
            if (!small) ...[SizedBox(height: t.spacing.sm), actions],
          ],
        );
      },
    );
  }
}
