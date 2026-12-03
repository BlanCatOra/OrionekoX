import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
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
  static const _pageSize = 12;

  final _heading = GlobalKey();
  final _input = TextEditingController();
  final _selectedRow = GlobalKey();
  final _readingFocus = FocusNode(skipTraversal: true);
  ({double pixels, double? rowInset})? _returnPosition;
  int? _lastMessage;
  String _query = '';
  RegExp? _pattern;
  List<int>? _matches;
  late int? _index = widget.initialMessage;
  late int _page = (widget.initialMessage ?? 0) ~/ _pageSize;

  int get _resultCount => _matches?.length ?? widget.messages.length;

  void _changeQuery(String value) {
    final query = value.trim();
    if (_query == query) return;
    final pattern = query.isEmpty ? null : OxSearchText.literal(query);
    setState(() {
      _query = query;
      _pattern = pattern;
      _matches = pattern == null
          ? null
          : [
              for (var i = 0; i < widget.messages.length; i++)
                if (pattern.hasMatch(widget.messages[i].text)) i,
            ];
      _page = 0;
      _lastMessage = null;
    });
  }

  void _movePage(int page) {
    _readingFocus.requestFocus();
    setState(() => _page = page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _page != page || _index != null) return;
      final position = Scrollable.maybeOf(context)?.position;
      if (position != null && position.hasContentDimensions) {
        position.jumpTo(position.minScrollExtent);
      }
    });
  }

  double? _rowOffset(BuildContext? row) {
    final render = row?.findRenderObject();
    if (render == null || !render.attached) return null;
    return RenderAbstractViewport.maybeOf(render)
        ?.getOffsetToReveal(render, 0)
        .offset;
  }

  void _select(int? index, {BuildContext? row}) {
    if (index != null) {
      final scroll = Scrollable.maybeOf(context)?.position;
      final anchor = _rowOffset(row);
      _returnPosition = scroll == null
          ? null
          : (
              pixels: scroll.pixels,
              rowInset: anchor == null ? null : anchor - scroll.pixels,
            );
      _lastMessage = index;
    } else {
      _lastMessage ??= _index;
    }
    _readingFocus.requestFocus();
    setState(() => _index = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _index != index) return;
      final target = (index == null ? _selectedRow : _heading).currentContext;
      final position = Scrollable.maybeOf(context)?.position;
      final previous = _returnPosition;
      if (index == null &&
          position != null &&
          position.hasContentDimensions &&
          previous != null) {
        final anchor = _rowOffset(target);
        final inset = previous.rowInset;
        final restored = anchor == null || inset == null
            ? previous.pixels
            : anchor - inset;
        position.jumpTo(
          restored.clamp(position.minScrollExtent, position.maxScrollExtent),
        );
        return;
      }
      if (target != null) Scrollable.ensureVisible(target);
    });
  }

  void _back() => _index == null ? widget.onBack() : _select(null);

  Widget _buildResult(int index) {
    final message = widget.messages[index];
    final match = _pattern?.firstMatch(message.text);
    final excerpt = match == null
        ? message.text.characters.take(100).join()
        : OxSearchText.snippet(message.text, match);
    return Builder(
      key: ValueKey(index),
      builder: (row) => OxListTile(
        key: index == _lastMessage ? _selectedRow : null,
        title: '${message.isUser ? '用户' : widget.cliName} · ${index + 1}',
        subtitle: excerpt,
        showChevron: true,
        onTap: () => _select(index, row: row),
      ),
    );
  }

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
    final count = _resultCount;
    final lastPage = math.max(0, count - 1) ~/ _pageSize;
    final start = math.min(_page * _pageSize, math.max(0, count - _pageSize));
    final end = math.min(start + _pageSize, count);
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
                onChanged: _changeQuery,
              ),
              SizedBox(height: t.spacing.sm),
              if (count == 0) Text('没有匹配的消息', style: t.typography.bodyMuted),
              if (lastPage > 0)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${start + 1}–$end / $count 条${_pattern == null ? '消息' : '匹配'}',
                        style: t.typography.bodyMuted,
                      ),
                    ),
                    if (lastPage > 1) ...[
                      IconButton(
                        tooltip: '第一页消息',
                        icon: const Icon(Icons.first_page),
                        onPressed: _page > 0 ? () => _movePage(0) : null,
                      ),
                      IconButton(
                        tooltip: '最后一页消息',
                        icon: const Icon(Icons.last_page),
                        onPressed: _page < lastPage ? () => _movePage(lastPage) : null,
                      ),
                    ],
                  ],
                ),
              for (var slot = start; slot < end; slot++)
                _buildResult(_matches?[slot] ?? slot),
              if (lastPage > 0) ...[
                SizedBox(height: t.spacing.sm),
                Wrap(
                  alignment: _page == 0
                      ? WrapAlignment.end
                      : WrapAlignment.spaceBetween,
                  spacing: t.spacing.sm,
                  runSpacing: t.spacing.xs,
                  children: [
                    if (_page > 0)
                      OxButton(
                        label: '上一页消息',
                        tone: OxButtonTone.secondary,
                        onPressed: () => _movePage(_page - 1),
                      ),
                    if (_page < lastPage)
                      OxButton(
                        label: '下一页消息',
                        tone: OxButtonTone.secondary,
                        onPressed: () => _movePage(_page + 1),
                      ),
                  ],
                ),
              ],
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
