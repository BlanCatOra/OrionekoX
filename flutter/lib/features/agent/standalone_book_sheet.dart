import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_standalone_character_book.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

enum _Action { replace, export, remove }

OxStandaloneBookSource _read(({String name, String text, bool bom}) file) =>
    OxStandaloneBookSource.read(file.name, file.text, bom: file.bom);

Future<void> manageStandaloneBook(
  BuildContext context,
  OxAppProviders app,
  OxAgentSummary owner, {
  required bool Function() stillHere,
}) async {
  final attachment = owner.standaloneBook;
  bool here() =>
      context.mounted &&
      stillHere() &&
      ModalRoute.of(context)?.isCurrent != false;
  try {
    final action = attachment == null
        ? _Action.replace
        : await OxSheet.show<_Action>(
            context,
            title: attachment.source.book?.name ?? attachment.source.fileName,
            child: Builder(
              builder: (sheet) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OxListTile(
                    title: '更换独立角色书',
                    leading: const Icon(Icons.file_open_outlined),
                    onTap: () => Navigator.pop(sheet, _Action.replace),
                  ),
                  OxListTile(
                    title: '导出独立角色书',
                    subtitle: attachment.source.fileName,
                    leading: const Icon(Icons.ios_share_outlined),
                    onTap: () => Navigator.pop(sheet, _Action.export),
                  ),
                  OxListTile(
                    title: '移除独立角色书',
                    leading: const Icon(Icons.remove_circle_outline),
                    onTap: () => Navigator.pop(sheet, _Action.remove),
                  ),
                ],
              ),
            ),
          );
    if (!context.mounted || !here() || action == null) return;
    final file = attachment?.source;
    if (action == _Action.export && file != null) {
      final saved = await OxWorkspaceDocuments.save(
        file.fileName,
        file.text,
        bom: file.bom,
      );
      if (saved && context.mounted && here()) OxToast.show(context, '已导出独立角色书');
      return;
    }
    final OxStandaloneBookSource? next;
    final String title, message, confirm;
    if (action == _Action.remove) {
      next = null;
      title = '移除独立角色书';
      final embedded = owner.copyWith(removeStandaloneBook: true).characterBook;
      final after = embedded == null
          ? '此 Agent 将不再使用角色书。'
          : '将恢复卡内《${embedded.name}》及原来的开关设置。';
      message =
          '从「${owner.name}」移除《${file?.book?.name ?? file?.fileName}》。$after';
      confirm = '移除';
    } else {
      final document = await OxWorkspaceDocuments.open(
        extensions: const ['json'],
      );
      if (document == null || !context.mounted || !here()) return;
      final candidate = await compute(_read, (
        name: document.sourceName ?? document.path,
        text: document.content,
        bom: document.utf8Bom,
      ));
      if (!context.mounted || !here()) return;
      next = candidate;
      if (file?.sameFile(candidate) == true) {
        OxToast.show(context, '此 Agent 已挂载这份角色书，已保留现有开关');
        return;
      }
      final book = candidate.book!;
      final usable = book.entries.where((e) => e.inactiveReason == null).length;
      final before = owner.characterBook;
      final impact = attachment != null
          ? '将替换「${owner.name}」当前的独立角色书，原独立书的词条开关将清除。'
          : before == null
          ? '将挂载到「${owner.name}」。'
          : '将优先于「${owner.name}」的卡内《${before.name}》。移除后恢复卡内角色书及其开关。';
      title = '导入独立角色书';
      message =
          '《${book.name}》 · ${candidate.format}\n${candidate.fileName}\n\n$usable 条可用于聊天，${book.entries.length - usable} 条仅保留。\n$impact';
      confirm = book.canUse ? '导入并启用' : '导入供查阅';
    }
    if (!context.mounted || !here()) return;
    final accepted = await OxDialog.confirm(
      context,
      title: title,
      message: message,
      confirmLabel: confirm,
    );
    if (!accepted || !context.mounted || !here()) return;
    final saved = await app.replaceStandaloneBook(owner, next);
    if (context.mounted && here()) {
      OxToast.show(
        context,
        saved
            ? (next == null ? '已移除独立角色书' : '已导入独立角色书')
            : '角色书未保存，请重新打开核对当前资料。',
      );
    }
  } on Exception catch (error) {
    if (!context.mounted || !here()) return;
    final text = switch (error) {
      FormatException e => e.message,
      PlatformException e => e.message ?? '系统无法处理所选文件',
      FileSystemException e => e.message,
      _ => '角色书未保存，请检查文件后重试',
    };
    OxToast.show(context, text);
  }
}
