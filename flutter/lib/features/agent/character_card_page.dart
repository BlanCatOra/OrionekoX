import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_character_card.dart';
import 'package:orionekox/core/services/agents/ox_character_card_documents.dart';
import 'package:orionekox/core/services/agents/ox_character_card_png.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/character_book_sheet.dart';
import 'package:orionekox/features/agent/character_card_greetings_sheet.dart';

String _message(Object error) => switch (error) {
  FormatException e => e.message,
  PlatformException e => e.message ?? '系统无法处理所选文件',
  FileSystemException e => e.message,
  _ => '无法处理角色卡，请检查文件后重试',
};

enum _ExportFormat { json, png, book }

Future<void> exportCharacterCard(
  BuildContext context,
  OxAppProviders providers,
  String agentId,
) async {
  final owner = providers.activeAgentById(agentId);
  if (owner == null) return;
  final independent = owner.standaloneBook?.source;
  final original = independent == null
      ? owner
      : owner.copyWith(removeStandaloneBook: true);
  final embedded = original.characterBook;
  var useCurrent = independent?.book != null;
  final format = await OxSheet.show<_ExportFormat>(
    context,
    title: '导出角色卡',
    child: StatefulBuilder(
      builder: (sheet, update) {
        final t = OxThemeScope.of(sheet);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (independent != null) ...[
              const OxSectionHeader(title: '随卡角色书'),
              OxListTile(
                title: '当前独立书',
                subtitle: independent.book == null
                    ? '原书无法读取，可单独导出原文件'
                    : [
                        '《${independent.book!.name}》',
                        if (!owner.activeBookEnabled) '本机已停用',
                        if (independent.disabledOnExport > 0)
                          '随卡停用 ${independent.disabledOnExport} 条',
                      ].join(' · '),
                selected: useCurrent,
                leading: Icon(
                  useCurrent
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                onTap: independent.book == null
                    ? null
                    : () => update(() => useCurrent = true),
              ),
              OxListTile(
                title: embedded == null ? '不附独立书' : '原卡内书',
                subtitle: embedded == null ? null : '《${embedded.name}》',
                selected: !useCurrent,
                leading: Icon(
                  !useCurrent
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                onTap: () => update(() => useCurrent = false),
              ),
              OxSectionHeader(title: '角色卡格式', topPadding: t.spacing.md),
            ] else if (embedded != null)
              Text('随卡保存《${embedded.name}》', style: t.typography.bodyMuted),
            for (final item in [
              (_ExportFormat.json, 'JSON 文本', Icons.description_outlined),
              (_ExportFormat.png, '带头像的 PNG', Icons.image_outlined),
            ])
              OxListTile(
                leading: Icon(item.$3),
                title: item.$2,
                onTap: () => Navigator.of(sheet).pop(item.$1),
              ),
            if (independent != null)
              OxListTile(
                title: '导出独立角色书',
                subtitle: '原文件 · ${independent.fileName}',
                leading: const Icon(Icons.menu_book_outlined),
                onTap: () => Navigator.of(sheet).pop(_ExportFormat.book),
              ),
          ],
        );
      },
    ),
  );
  if (format == null || !context.mounted) return;
  final agent = providers.activeAgentById(agentId);
  if (agent == null || !owner.sameBookSource(agent)) {
    OxToast.show(context, '角色资料已变更，请重新选择');
    return;
  }
  try {
    if (format == _ExportFormat.book) {
      final saved = await OxWorkspaceDocuments.save(
        independent!.fileName,
        independent.text,
        bom: independent.bom,
      );
      if (saved && context.mounted) OxToast.show(context, '已导出独立角色书');
      return;
    }
    final png = format == _ExportFormat.png;
    final card = OxCharacterCard.fromAgent(
      agent,
      useStandaloneBook: useCurrent,
    );
    final bytes = png
        ? await OxCharacterCardFile.exportPng(
            card,
            agent,
            providers.persistence?.filePath,
          )
        : card.jsonBytes();
    if (!context.mounted || providers.activeAgentById(agentId) == null) return;
    final saved = await OxCharacterCardDocuments.save(
      agent.name,
      bytes,
      png: png,
    );
    if (saved && context.mounted) OxToast.show(context, '已导出角色卡');
  } on Exception catch (error) {
    if (context.mounted) OxToast.show(context, _message(error));
  }
}

Future<bool> importCharacterCard(
  BuildContext context,
  OxAppProviders providers,
) async {
  try {
    final file = await OxCharacterCardDocuments.open();
    if (file == null || !context.mounted) return false;
    return await Navigator.of(context).push<bool>(
          OxPageRoute<bool>(
            builder: (_) =>
                _CharacterCardPreview(providers: providers, file: file),
          ),
        ) ??
        false;
  } on Exception catch (error) {
    if (context.mounted) OxToast.show(context, _message(error));
    return false;
  }
}

class _CharacterCardPreview extends StatefulWidget {
  const _CharacterCardPreview({required this.providers, required this.file});
  final OxAppProviders providers;
  final OxCharacterCardFile file;
  @override
  State<_CharacterCardPreview> createState() => _CharacterCardPreviewState();
}

class _CharacterCardPreviewState extends State<_CharacterCardPreview> {
  late final _inputs = {
    for (final key in OxCharacterCard.fields.keys)
      key: TextEditingController(text: widget.file.card.field(key)),
  };
  bool _saving = false, _more = false, _useBook = false;
  final _pausedEntries = <int>{};
  String? _error;
  @override
  void dispose() {
    for (final ctrl in _inputs.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final edited = widget.file.card.edited(
        _inputs.map((key, c) => MapEntry(key, c.text)),
      );
      if (await widget.file.install(
        widget.providers,
        edited,
        useCharacterBook: _useBook,
        pausedEntries: _pausedEntries,
      )) {
        if (mounted) Navigator.of(context).pop(true);
        return;
      }
      if (mounted) {
        setState(
          () => _error =
              widget.providers.hasStoredAgent(widget.file.card.sourceId)
              ? '这张角色卡已导入，本地资料已保留'
              : '角色卡未保存，请重试',
        );
      }
    } on Exception catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final card = widget.file.card;
    final greetings = card.alternateGreetings;
    final already = widget.providers.hasStoredAgent(card.sourceId);
    final existing = widget.providers.activeAgentById(card.sourceId);
    final compact =
        MediaQuery.sizeOf(context).width <
        MediaQuery.textScalerOf(context).scale(340);
    Widget field(String key) => Padding(
      padding: EdgeInsets.only(bottom: t.spacing.md),
      child: OxTextField(
        label: key == 'first_mes' ? '新会话开场白' : OxCharacterCard.fields[key]!,
        controller: _inputs[key],
        minLines: key == 'name' ? 1 : 2,
        maxLines: key == 'name' ? 1 : 8,
      ),
    );
    return PopScope(
      canPop: !_saving,
      child: OxPageScaffold(
        title: '角色卡预览',
        onBack: _saving ? null : () => Navigator.of(context).pop(false),
        trailing: OxButton(
          label: _saving
              ? '正在导入'
              : compact
              ? '导入'
              : '导入为新 Agent',
          semanticLabel: _saving ? '正在导入角色卡' : '导入为新 Agent',
          size: OxButtonSize.compact,
          onPressed: already || _saving ? null : _confirm,
        ),
        children: [
          Row(
            children: [
              OxAvatar(
                name: card.field('name'),
                previewBytes: widget.file.avatar,
                size: 50,
                isAssistant: true,
              ),
              SizedBox(width: t.spacing.md),
              Expanded(
                child: Text(card.field('name'), style: t.typography.cardTitle),
              ),
            ],
          ),
          SizedBox(height: t.spacing.md),
          if (already || _error != null)
            Padding(
              padding: EdgeInsets.only(bottom: t.spacing.md),
              child: Text(
                _error ?? '这张角色卡已导入，本地资料已保留',
                style: t.typography.body,
              ),
            ),
          for (final key in ['name', 'description', 'first_mes']) field(key),
          if (greetings.isNotEmpty)
            OxListTile(
              title: '候选开场白',
              subtitle: greetings.first,
              trailing: Text(
                '${greetings.length} 条',
                style: t.typography.label,
              ),
              showChevron: true,
              onTap: () => showCardGreetings(context, greetings: greetings),
            ),
          if (card.book case final book?)
            CharacterBookTile(
              book: book,
              enabled: already
                  ? existing?.characterBookEnabled == true
                  : _useBook,
              pausedEntries: already
                  ? existing?.pausedCharacterBookEntries ?? const {}
                  : _pausedEntries,
              onEntryChanged: already || _saving
                  ? null
                  : (index, enabled) async {
                      setState(() {
                        if (enabled) {
                          _pausedEntries.remove(index);
                        } else {
                          _pausedEntries.add(index);
                        }
                      });
                      return true;
                    },
              onChanged: already || _saving
                  ? null
                  : (value) async {
                      setState(() => _useBook = value);
                      return true;
                    },
            ),
          OxListTile(
            title: '其他角色设定',
            leading: const Icon(Icons.tune),
            trailing: Icon(_more ? Icons.expand_less : Icons.expand_more),
            onTap: () => setState(() => _more = !_more),
          ),
          if (_more)
            for (final key in [
              'personality',
              'scenario',
              'system_prompt',
              'post_history_instructions',
              'mes_example',
            ])
              field(key),
          if (card.author.isNotEmpty ||
              card.tags.isNotEmpty ||
              card.extraSummary.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: t.spacing.md),
              child: Text(
                [
                  if (card.author.isNotEmpty) '作者 ${card.author}',
                  if (card.tags.isNotEmpty) card.tags.join(' · '),
                  ...card.extraSummary,
                ].join('\n'),
                style: t.typography.bodyMuted,
              ),
            ),
        ],
      ),
    );
  }
}
