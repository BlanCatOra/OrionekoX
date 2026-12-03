import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/widgets/ox_live_markdown.dart';
import 'package:ox_chat/ox_chat.dart';

enum _ReplyTextView { formatted, source }

class OxReplySelection extends StatefulWidget {
  const OxReplySelection({super.key, required this.text});

  final String text;

  @override
  State<OxReplySelection> createState() => _OxReplySelectionState();
}

class _OxReplySelectionState extends State<OxReplySelection> {
  final _readingPositions = PageStorageBucket();
  final _renderedSelection = GlobalKey<SelectionAreaState>();
  final _excerpt = ValueNotifier<String?>(null);
  _ReplyTextView _view = _ReplyTextView.formatted;
  String? _code;

  void _choose(String? selection) {
    if (mounted) _excerpt.value = selection;
  }

  void _clearSelection() {
    _renderedSelection.currentState?.selectableRegion.clearSelection();
    _choose(null);
  }

  void _switchView(_ReplyTextView view) {
    if (_view == view) return;
    _clearSelection();
    setState(() => _view = view);
  }

  void _showCode(String? code) {
    _clearSelection();
    setState(() => _code = code);
  }

  Future<void> _copy(String content) async {
    try {
      await Clipboard.setData(ClipboardData(text: content));
    } on Exception {
      if (mounted) OxToast.show(context, '复制失败，请重试');
      return;
    }
    if (mounted) OxToast.show(context, '已复制');
  }

  @override
  void dispose() {
    _excerpt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final code = _code;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (code == null)
          OxSegmentedControl<_ReplyTextView>(
            items: const [
              OxSegmentItem(value: _ReplyTextView.formatted, label: '排版'),
              OxSegmentItem(value: _ReplyTextView.source, label: '原文'),
            ],
            selectedValue: _view,
            onChanged: _switchView,
          )
        else
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: t.spacing.sm,
            children: [
              OxButton(
                label: '返回排版',
                icon: Icons.arrow_back,
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: () => _showCode(null),
              ),
              Text('代码原文', style: t.typography.sectionTitle),
            ],
          ),
        SizedBox(height: t.spacing.sm),
        Expanded(
          child: PageStorage(
            bucket: _readingPositions,
            child: code != null || _view == _ReplyTextView.source
                ? OxExcerptReader(
                    key: ValueKey(
                      code == null ? 'markdown-source' : 'code-source',
                    ),
                    text: code ?? widget.text,
                    style: code == null
                        ? t.typography.resolvedBodyReading
                        : t.typography.mono,
                    searchLabel: code == null ? '查找 Markdown 原文' : '查找代码原文',
                    onSelection: _choose,
                  )
                : SelectionArea(
                    key: _renderedSelection,
                    onSelectionChanged: (selection) =>
                        _choose(selection?.plainText),
                    child: OxEditorialMarkdown(
                      key: const PageStorageKey('reply-selection-formatted'),
                      text: widget.text,
                      theme: buildOxReplyMarkdownTheme(t),
                      lazyReading: true,
                      onReadingPageChanged: _clearSelection,
                      onOpenCode: (_, code) => _showCode(code),
                    ),
                  ),
          ),
        ),
        SizedBox(height: t.spacing.md),
        ValueListenableBuilder<String?>(
          valueListenable: _excerpt,
          builder: (context, excerpt, _) => Row(
            children: [
              Expanded(
                child: OxButton(
                  label: excerpt != null
                      ? '复制选区'
                      : code == null
                      ? '复制原文'
                      : '复制代码',
                  tone: OxButtonTone.secondary,
                  onPressed: () => _copy(excerpt ?? code ?? widget.text),
                ),
              ),
              SizedBox(width: t.spacing.sm),
              Expanded(
                child: OxButton(
                  label: '引用选区',
                  onPressed: excerpt?.trim().isNotEmpty == true
                      ? () => Navigator.of(context).pop(excerpt)
                      : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return code == null
        ? content
        : OxSheetBackStep(onBack: () => _showCode(null), child: content);
  }
}
