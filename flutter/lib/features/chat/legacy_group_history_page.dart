import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/migration/ox_legacy_group_history.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class LegacyGroupHistoryPage extends StatefulWidget {
  const LegacyGroupHistoryPage({
    super.key,
    required this.providers,
    required this.history,
    required this.onOpenGroup,
    this.onContinueGroup,
    this.groupId,
    this.initialQuery = '',
  });

  final OxAppProviders providers;
  final PageStorageBucket history;
  final String? groupId;
  final String initialQuery;
  final void Function(String groupId, String query) onOpenGroup;
  final Future<void> Function(BuildContext, OxLegacyGroupHistory)? onContinueGroup;

  @override
  State<LegacyGroupHistoryPage> createState() => _LegacyGroupHistoryPageState();
}

class _LegacyGroupHistoryPageState extends State<LegacyGroupHistoryPage> {
  late final _input = TextEditingController(
    text:
        widget.history.readState(context, identifier: 'query') as String? ??
        widget.initialQuery,
  );
  bool _removing = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _remove(OxLegacyGroupHistory group) async {
    if (_removing) return;
    final confirmed = await OxDialog.confirm(
      context,
      title: '移除旧版群聊',
      message: '从历史列表移除「${group.title}」？',
      confirmLabel: '移除',
      destructive: true,
    );
    if (!mounted || !confirmed) return;
    setState(() => _removing = true);
    try {
      final removed = await widget.providers.removeLegacyGroupHistory(group.id);
      if (!mounted) return;
      if (removed) {
        await OxTopBarBackAction.popContext(context);
      } else {
        OxToast.show(context, '群聊历史未移除，请重试。', tone: OxToastTone.error);
      }
    } catch (_) {
      if (mounted) {
        OxToast.show(context, '群聊历史未移除，请重试。', tone: OxToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  Future<void> _readMessage(
    OxLegacyGroupHistory group,
    OxLegacyGroupMessage message,
    String query,
  ) async {
    final typography = OxThemeScope.of(context).typography;
    final meta = _messageMeta(context, message);
    final navigator = Navigator.of(context);
    final quote = group.messages
        .where((row) => message.quoteId.isNotEmpty && row.id == message.quoteId)
        .firstOrNull;
    final openQuote = await OxSheet.show<bool>(
      context,
      title: message.author,
      child: SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (meta.isNotEmpty) Text(meta, style: typography.bodyMuted),
            if (quote != null || message.quoteText.isNotEmpty)
              OxListTile(
                title: message.quoteSender.isEmpty
                    ? '引用消息'
                    : message.quoteSender,
                subtitle: message.quoteText.isEmpty
                    ? quote?.text
                    : message.quoteText,
                leading: const Icon(Icons.format_quote_outlined),
                showChevron: quote != null,
                onTap: quote == null ? null : () => navigator.pop(true),
              ),
            if (message.text.isNotEmpty)
              OxTextPassage(
                text: message.text,
                query: query,
                style: typography.body,
              ),
            if (message.stateDetail.isNotEmpty)
              Text(message.stateDetail, style: typography.bodyMuted),
            for (final member in message.memberStates)
              if (_stateLabel(member['state']) case final state?)
                OxListTile(
                  title: '${member['name'] ?? member['sourceId']} · $state',
                  wrapTitle: true,
                  subtitle: member['error'] is String
                      ? member['error'] as String
                      : null,
                  leading: const Icon(Icons.person_outline_rounded),
                ),
            if (message.toolText.isNotEmpty && message.toolText != message.text)
              OxTextPassage(
                text: message.toolText,
                query: query,
                style: typography.body,
              ),
            if (message.attachmentName.isNotEmpty)
              _LegacyGroupAttachment(
                groupId: group.id,
                message: message,
                filesPath: widget.providers.persistence?.filePath,
              ),
          ],
        ),
      ),
    );
    if (openQuote == true && quote != null && mounted) {
      await _readMessage(group, quote, query);
    }
  }

  String _messageMeta(BuildContext context, OxLegacyGroupMessage message) {
    final labels = MaterialLocalizations.of(context);
    return [
      if (message.createdAt case final at?)
        '${labels.formatCompactDate(at)} ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(at), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}',
      if (message.toolName.isNotEmpty) message.toolName,
      ?_stateLabel(message.state.isEmpty ? message.toolState : message.state),
    ].join(' · ');
  }

  Widget _searchField(String label) => OxTextField(
    controller: _input,
    hint: label,
    semanticLabel: label,
    prefixIcon: Icons.search_rounded,
    showClearButton: true,
    onChanged: (value) {
      widget.history.writeState(context, value, identifier: 'query');
      setState(() {});
    },
  );

  SliverChildBuilderDelegate _rows(
    List<Widget> header,
    int length,
    IndexedWidgetBuilder buildRow,
  ) => SliverChildBuilderDelegate(
    (context, index) => index < header.length
        ? header[index]
        : buildRow(context, index - header.length),
    childCount: header.length + length,
  );

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final query = _input.text.trim();
    final pattern = query.isEmpty ? null : OxSearchText.literal(query);
    return ListenableBuilder(
      listenable: widget.providers,
      builder: (context, _) {
        final groups = widget.providers.legacyGroupHistory;
        final groupId = widget.groupId;
        if (groupId == null) {
          final countByTitle = <String, int>{};
          for (final group in groups) {
            countByTitle.update(
              group.title,
              (count) => count + 1,
              ifAbsent: () => 1,
            );
          }
          final results = [
            for (final group in groups)
              if (pattern == null ||
                  group.matchesMetadata(pattern) ||
                  group.messages.any((row) => row.matches(pattern)))
                group,
          ];
          return OxPageScaffold(
            title: '旧版群聊',
            listDelegate: _rows(
              [
                if (groups.isNotEmpty) _searchField('搜索旧版群聊'),
                if (results.isEmpty)
                  Text(
                    groups.isEmpty ? '暂无旧版群聊' : '没有匹配的群聊',
                    style: t.typography.bodyMuted,
                  ),
              ],
              results.length,
              (context, index) {
                final group = results[index];
                final containsMetadata =
                    pattern != null && group.matchesMetadata(pattern);
                final matched = pattern == null || containsMetadata
                    ? null
                    : group.messages
                          .where((row) => row.matches(pattern))
                          .firstOrNull;
                final matchedText = matched?.text;
                final hit = matchedText == null
                    ? null
                    : pattern?.firstMatch(matchedText);
                final lastMessage = group.messages.lastOrNull?.text;
                return OxListTile(
                  key: ValueKey(group.id),
                  title: group.title,
                  wrapTitle: true,
                  subtitle: [
                    if (group.members.isNotEmpty) group.members.join('、'),
                    if (matchedText != null && hit != null)
                      OxSearchText.snippet(matchedText, hit),
                    if (hit == null &&
                        lastMessage != null &&
                        lastMessage.isNotEmpty)
                      OxSearchText.snippet(lastMessage),
                    [
                      if (group.updatedAt case final at?)
                        MaterialLocalizations.of(context).formatCompactDate(at),
                      if (countByTitle[group.title]! > 1) '群号 ${group.id}',
                    ].join(' · '),
                  ].join('\n'),
                  matchQuery: query,
                  leading: const Icon(Icons.groups_outlined),
                  showChevron: true,
                  onTap: () => widget.onOpenGroup(
                    group.id,
                    containsMetadata ? '' : query,
                  ),
                );
              },
            ),
          );
        }
        final group = groups.where((entry) => entry.id == groupId).firstOrNull;
        if (group == null) {
          return OxPageScaffold(
            title: '旧版群聊',
            children: [Text('群聊历史不可用', style: t.typography.bodyMuted)],
          );
        }
        final messages = pattern == null
            ? group.messages
            : group.messages.where((row) => row.matches(pattern)).toList();
        return OxPageScaffold(
          title: group.title,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onContinueGroup case final open?)
                OxIconButton(
                  icon: Icons.chat_bubble_outline_rounded,
                  semanticLabel: '继续群聊',
                  onPressed: () => open(context, group),
                ),
              OxIconButton(
                icon: Icons.delete_outline_rounded,
                semanticLabel: '移除旧版群聊',
                onPressed: _removing ? null : () => _remove(group),
              ),
            ],
          ),
          listDelegate: _rows(
            [
              if (group.members.isNotEmpty)
                Text(group.members.join('、'), style: t.typography.bodyMuted),
              if (group.messages.isNotEmpty) _searchField('搜索群内消息'),
              if (messages.isEmpty)
                Text(
                  group.messages.isEmpty ? '暂无群聊消息' : '没有匹配的消息',
                  style: t.typography.bodyMuted,
                ),
            ],
            messages.length,
            (context, index) {
              final message = messages[index];
              final text = message.text;
              final hit = pattern?.firstMatch(text);
              final meta = _messageMeta(context, message);
              return OxListTile(
                key: ObjectKey(message),
                title: message.author,
                wrapTitle: true,
                subtitle: [
                  if (meta.isNotEmpty) meta,
                  if (hit != null)
                    OxSearchText.snippet(text, hit)
                  else if (text.isNotEmpty)
                    text.characters.take(110).join(),
                  if (message.attachmentName.isNotEmpty) message.attachmentName,
                ].join('\n'),
                matchQuery: query,
                leading: Icon(switch (message.role) {
                  'user' => Icons.person_outline_rounded,
                  'tool' => Icons.build_outlined,
                  'system' => Icons.info_outline_rounded,
                  _ => Icons.chat_bubble_outline_rounded,
                }),
                showChevron: true,
                onTap: () => _readMessage(group, message, query),
              );
            },
          ),
        );
      },
    );
  }
}

String? _stateLabel(Object? state) => switch (state) {
  'interrupted' || 'queued' || 'sending' || 'streaming' || 'pending' => '已中断',
  'failed' || 'error' => '失败',
  'stopped' || 'cancelled' => '已取消',
  'completed' || 'succeeded' => '已完成',
  _ => null,
};

class _LegacyGroupAttachment extends StatefulWidget {
  const _LegacyGroupAttachment({
    required this.groupId,
    required this.message,
    required this.filesPath,
  });

  final String groupId;
  final OxLegacyGroupMessage message;
  final String? filesPath;

  @override
  State<_LegacyGroupAttachment> createState() => _LegacyGroupAttachmentState();
}

class _LegacyGroupAttachmentState extends State<_LegacyGroupAttachment> {
  bool _saving = false;
  Future<Uint8List?>? _preview;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (await widget.message.exportAttachment(widget.groupId) && mounted) {
        OxToast.show(context, '副本已保存。', tone: OxToastTone.success);
      }
    } on Exception {
      if (mounted) {
        OxToast.show(context, '无法保存附件副本。', tone: OxToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final file = widget.message.attachment!;
    final available = widget.filesPath != null && file['fileName'] is String;
    final mime = file['mime'];
    final image = mime is String && mime.startsWith('image/');
    final text = mime is String && mime.startsWith('text/');
    final size = file['bytes'];
    final previewable =
        available &&
        size is int &&
        (image && size <= 16 * 1024 * 1024 || text && size <= 1024 * 1024);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxListTile(
          title: widget.message.attachmentName,
          wrapTitle: true,
          leading: const Icon(Icons.attach_file_rounded),
          subtitle: available ? null : '原件不可用',
          showDivider: false,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (previewable && _preview == null)
              OxButton(
                label: '预览附件',
                tone: OxButtonTone.secondary,
                onPressed: () => setState(() {
                  _preview = widget.message.previewAttachment(
                    widget.filesPath!,
                    widget.groupId,
                  );
                }),
              ),
            if (available)
              OxButton(
                label: '保存副本',
                icon: Icons.download_outlined,
                onPressed: _saving ? null : _save,
              ),
          ],
        ),
        if (_preview case final preview?)
          FutureBuilder<Uint8List?>(
            future: preview,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              final bytes = snapshot.data;
              if (bytes == null) {
                return Text('原件不可用', style: t.typography.bodyMuted);
              }
              if (image) {
                return ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: Image.memory(
                    bytes,
                    cacheWidth: 1600,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Text('无法预览这张图片'),
                  ),
                );
              }
              return OxTextPassage(
                text: utf8.decode(bytes, allowMalformed: true),
                query: '',
                style: t.typography.body,
              );
            },
          ),
      ],
    );
  }
}
