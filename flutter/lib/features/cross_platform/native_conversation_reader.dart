import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class OxNativeConversationReader extends StatefulWidget {
  const OxNativeConversationReader({
    super.key,
    required this.messages,
    required this.cliName,
    required this.onBack,
    this.initialMessage,
  });

  final List<OxNativeMessage> messages;
  final String cliName;
  final VoidCallback onBack;
  final int? initialMessage;

  @override
  State<OxNativeConversationReader> createState() => _NativeReaderState();
}

class _NativeReaderState extends State<OxNativeConversationReader> {
  final _heading = GlobalKey();
  final _input = TextEditingController();
  final _selectedRow = GlobalKey();
  final _readingFocus = FocusNode(skipTraversal: true);
  double? _resultsOffset;
  int? _lastMessage;
  String _query = '';
  late int? _index = widget.initialMessage;
  late int _visible = (widget.initialMessage ?? 0) >= 12
      ? widget.initialMessage! + 1
      : 12;
  late List<({int index, String excerpt})> _hits = _find('');

  List<({int index, String excerpt})> _find(String query) {
    final pattern = query.isEmpty ? null : OxSearchText.literal(query);
    final hits = <({int index, String excerpt})>[];
    for (var i = 0; i < widget.messages.length; i++) {
      final text = widget.messages[i].text;
      final match = pattern?.firstMatch(text);
      if (pattern != null && match == null) continue;
      hits.add((
        index: i,
        excerpt: match != null
            ? OxSearchText.snippet(text, match)
            : text.characters.take(100).join(),
      ));
    }
    return hits;
  }

  void _select(int? index) {
    final scroll = Scrollable.maybeOf(context)?.position;
    if (index != null) {
      _resultsOffset = scroll?.pixels;
      _lastMessage = index;
    } else {
      _lastMessage ??= _index;
    }
    _readingFocus.requestFocus();
    setState(() => _index = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _index != index) return;
      final position = Scrollable.maybeOf(context)?.position;
      if (index == null && _resultsOffset != null && position != null) {
        position.jumpTo(
          _resultsOffset!.clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
        );
        return;
      }
      final target = (index == null ? _selectedRow : _heading).currentContext;
      if (target != null) Scrollable.ensureVisible(target);
    });
  }

  void _back() => _index == null ? widget.onBack() : _select(null);

  @override
  void dispose() {
    _readingFocus.dispose();
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final index = _index;
    final message = index == null ? null : widget.messages[index];
    return OxSheetBackStep(
      onBack: _back,
      child: Focus(
        focusNode: _readingFocus,
        autofocus: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              key: _heading,
              alignment: Alignment.centerLeft,
              child: OxButton(
                label: message == null ? '返回会话预览' : '返回消息列表',
                icon: Icons.arrow_back,
                size: OxButtonSize.compact,
                tone: OxButtonTone.ghost,
                onPressed: _back,
              ),
            ),
            Text(
              index == null
                  ? '对话原文'
                  : '${message!.isUser ? '用户' : widget.cliName} · ${index + 1} / ${widget.messages.length}',
              style: t.typography.sectionTitle,
            ),
            SizedBox(height: t.spacing.sm),
            if (message == null) ...[
              OxTextField(
                controller: _input,
                hint: '查找对话原文',
                semanticLabel: '查找对话原文',
                prefixIcon: Icons.search,
                showClearButton: true,
                onChanged: (value) {
                  final query = value.trim();
                  if (_query == query) return;
                  setState(() {
                    _query = query;
                    _hits = _find(query);
                    _visible = 12;
                  });
                },
              ),
              SizedBox(height: t.spacing.sm),
              if (_hits.isEmpty) Text('没有匹配的消息', style: t.typography.bodyMuted),
              for (final hit in _hits.take(_visible))
                OxListTile(
                  key: hit.index == _lastMessage ? _selectedRow : null,
                  title:
                      '${widget.messages[hit.index].isUser ? '用户' : widget.cliName} · ${hit.index + 1}',
                  subtitle: hit.excerpt,
                  showChevron: true,
                  onTap: () => _select(hit.index),
                ),
              if (_hits.length > _visible)
                OxButton(
                  label: '显示更多消息',
                  tone: OxButtonTone.secondary,
                  onPressed: () => setState(() => _visible += 12),
                ),
            ] else ...[
              OxTextPassage(
                text: message.text,
                query: _query,
                finding: _query.isNotEmpty,
                style: t.typography.body,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
