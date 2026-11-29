part of 'backup_page.dart';

Future<List<OxWorkspaceFile>?> _chooseWorkspaceFiles(
  BuildContext context,
  List<OxWorkspaceFile> existing,
  List<OxWorkspaceFile> previousSelection,
  String Function(OxWorkspaceFile) scopeLabel,
) {
  final files = existing.where(OxBackupWorkspace.eligible).toList();
  final hasOwned = files.any((file) => file.ownerId.isNotEmpty);
  final selected = previousSelection.where(files.contains).toSet();
  final names = {
    for (final file in files) file: OxBackupWorkspace.displayName(file)!,
  };
  final counts = <String, int>{};
  for (final name in names.values) {
    counts[name] = (counts[name] ?? 0) + 1;
  }
  String detail(OxWorkspaceFile file) {
    final versions = file.hasPreviousVersion ? '当前版和上一版' : '仅当前版';
    final scope = hasOwned ? '${scopeLabel(file)} · ' : '';
    if (counts[names[file]]! == 1) {
      return file.ownerId.isNotEmpty && file.path != names[file]
          ? '$scope${file.path} · $versions'
          : '$scope$versions';
    }
    final firstLine = String.fromCharCodes(
      file.content.runes.take(72).takeWhile((c) => c != 10 && c != 13),
    );
    return '$scope$versions · ${firstLine.isEmpty ? '${file.content.length} 字符' : firstLine}';
  }

  return OxSheet.show<List<OxWorkspaceFile>>(
    context,
    title: hasOwned ? '选择要备份的工作区文本' : '选择要备份的共享文本',
    child: StatefulBuilder(
      builder: (sheet, update) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final file in files)
            OxListTile(
              title: names[file]!,
              subtitle: detail(file),
              selected: selected.contains(file),
              leading: Icon(
                selected.contains(file)
                    ? Icons.check_box_outlined
                    : Icons.check_box_outline_blank,
              ),
              onTap: () => update(() {
                if (!selected.remove(file)) selected.add(file);
              }),
            ),
          OxButton(
            label: '使用所选文件（${selected.length}）',
            onPressed: () => Navigator.pop(sheet, [
              for (final file in files)
                if (selected.contains(file)) file,
            ]),
          ),
        ],
      ),
    ),
  );
}
