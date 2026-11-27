import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';

typedef _Versions = (String, bool, String?, bool);

class OxWorkspaceBackupChanged extends FormatException {
  const OxWorkspaceBackupChanged() : super('共享工作区已更改，请核对最新预检后再导入。');
}

class OxWorkspaceBackupCounts {
  const OxWorkspaceBackupCounts(
    this.added,
    this.copies,
    this.duplicates,
    this.unavailable,
    this.retainedLocal,
  );
  final int added, copies, duplicates, unavailable, retainedLocal;

  bool matches(OxWorkspaceBackupCounts other) =>
      added == other.added &&
      copies == other.copies &&
      duplicates == other.duplicates &&
      unavailable == other.unavailable &&
      retainedLocal == other.retainedLocal;

  String get summary => [
    '共享工作区文本将新增 $added 份',
    if (copies > 0) '其中 $copies 份重名，另存副本并保留本机版本',
    if (duplicates > 0) '$duplicates 份已有相同版本',
    if (unavailable > 0) '跳过 $unavailable 条缺少可用文本的旧记录',
  ].join('，');
}

class OxBackupWorkspace {
  const OxBackupWorkspace._(this.files, this.skipped);
  static const key = 'workspaceDocuments', localKey = 'workspaceStore';
  final List<OxWorkspaceFile> files;
  final int skipped;

  static String? displayName(OxWorkspaceFile file) {
    final display = file.sourceName;
    var name = display != null && display.trim().isNotEmpty
        ? display
        : file.path;
    try {
      if (name.contains('://')) {
        final uri = Uri.tryParse(name);
        final segments = uri?.pathSegments;
        if (uri == null ||
            !uri.hasScheme ||
            segments == null ||
            segments.isEmpty) {
          return null;
        }
        name = segments.last;
      }
      return OxWorkspaceDocuments.filename(name.split(RegExp(r'[/\\]')).last);
    } on FormatException {
      return null;
    }
  }

  static bool eligible(OxWorkspaceFile file) {
    final name = displayName(file);
    return file.status.usable &&
        file.kind.isText &&
        name != null &&
        OxWorkspaceFileKind.fromPath(name).isText;
  }

  static _Versions _versions(OxWorkspaceFile f) => (
    f.content,
    f.utf8Bom,
    f.hasPreviousVersion ? f.previousVersion : null,
    f.hasPreviousVersion && f.previousUtf8Bom,
  );

  static Map<String, dynamic> exportSelected(
    dynamic local,
    List<OxWorkspaceFile> selected,
  ) {
    final paths = selected.map((file) => file.path).toSet();
    final stored = <String, List<OxWorkspaceFile>>{};
    if (local is Map && local['files'] is List) {
      for (final row
          in (local['files'] as List).whereType<Map<String, dynamic>>()) {
        if (!paths.contains(row['path'])) continue;
        final file = OxWorkspaceFile.fromJson(row);
        (stored[file.path] ??= []).add(file);
      }
    }
    final rows = <Map<String, dynamic>>[];
    for (final selection in selected) {
      final file = stored[selection.path]
          ?.where(
            (candidate) =>
                eligible(candidate) &&
                displayName(candidate) == displayName(selection) &&
                _versions(candidate) == _versions(selection),
          )
          .firstOrNull;
      if (file == null) {
        throw const FormatException('所选工作区文件已更改，请重新选择要备份的文件。');
      }
      rows.add({
        'name': displayName(file),
        'content': file.content,
        'utf8Bom': file.utf8Bom,
        if (file.hasPreviousVersion)
          'previous': {
            'content': file.previousVersion,
            'utf8Bom': file.previousUtf8Bom,
          },
      });
    }
    return {'version': 1, 'files': rows};
  }

  static OxBackupWorkspace? inspect(Map envelope, Map data) {
    if (!data.containsKey(key) && !data.containsKey(localKey)) return null;
    final legacy = data.containsKey(localKey);
    if ((legacy && data.containsKey(key)) ||
        (envelope['scope'] != 'all' &&
            !(legacy &&
                envelope['scope'] == null &&
                !envelope.containsKey('agentId')))) {
      throw const FormatException('共享工作区文本只适用于全部数据备份。');
    }
    final section = data[legacy ? localKey : key];
    if (section is! Map ||
        section['files'] is! List ||
        (!legacy && section['version'] != 1)) {
      throw const FormatException('备份中的共享文本清单无效。');
    }
    final files = <OxWorkspaceFile>[];
    var skipped = 0;
    for (final row in section['files'] as List) {
      if (legacy) {
        try {
          if (row is! Map<String, dynamic> ||
              row['path'] is! String ||
              (row['path'] as String).trim().isEmpty ||
              row['content'] is! String ||
              (row['status'] != null &&
                  row['status'] != OxWorkspaceStatus.ready.name) ||
              (row['kind'] != null &&
                  !OxWorkspaceFileKind.values.any(
                    (k) => k.name == row['kind'],
                  )) ||
              row['previousVersion'] != null &&
                  row['previousVersion'] is! String) {
            throw const FormatException();
          }
          final original = OxWorkspaceFile.fromJson(row);
          if (!eligible(original)) throw const FormatException();
          files.add(
            _portable(
              displayName(original)!,
              original.content,
              original.utf8Bom,
              original.hasPreviousVersion ? original.previousVersion : null,
              original.previousUtf8Bom,
            ),
          );
        } on FormatException {
          skipped++;
        }
      } else {
        if (row is! Map ||
            row['name'] is! String ||
            row['content'] is! String ||
            row['utf8Bom'] is! bool) {
          throw const FormatException('备份中的工作区文本格式无效。');
        }
        final previous = row['previous'];
        if (row.containsKey('previous') &&
            (previous is! Map ||
                previous['content'] is! String ||
                previous['utf8Bom'] is! bool)) {
          throw const FormatException('备份中的工作区上一版格式无效。');
        }
        files.add(
          _portable(
            row['name'] as String,
            row['content'] as String,
            row['utf8Bom'] as bool,
            previous?['content'] as String?,
            previous?['utf8Bom'] as bool? ?? false,
          ),
        );
      }
    }
    return files.isEmpty && skipped == 0
        ? null
        : OxBackupWorkspace._(files, skipped);
  }

  static OxWorkspaceFile _portable(
    String name,
    String content,
    bool bom,
    String? previous,
    bool previousBom,
  ) {
    OxWorkspaceDocuments.validateVersion(name, content, bom: bom);
    if (previous != null) {
      OxWorkspaceDocuments.validateVersion(name, previous, bom: previousBom);
    }
    return OxWorkspaceFile(
      path: name,
      sourceName: name,
      kind: OxWorkspaceFileKind.fromPath(name),
      content: content,
      utf8Bom: bom,
      previousVersion: previous ?? '',
      previousUtf8Bom: previous != null && previousBom,
      hasSavedPrevious: previous != null,
      origin: OxWorkspaceOrigin.snapshotReadOnly,
    );
  }

  ({Map<String, dynamic> state, OxWorkspaceBackupCounts counts}) merge(
    dynamic local,
  ) {
    final state = local is Map
        ? Map<String, dynamic>.from(local)
        : <String, dynamic>{};
    final rows = state['files'] is List
        ? List<dynamic>.of(state['files'] as List)
        : <dynamic>[];
    final retainedLocal = rows.length;
    final known = <String, Set<_Versions>>{}, occupied = <String>{};
    for (final row in rows.whereType<Map<String, dynamic>>()) {
      final file = OxWorkspaceFile.fromJson(row), name = displayName(file);
      occupied.add(file.path);
      if (name == null) continue;
      occupied.add(name);
      if (eligible(file)) (known[name] ??= {}).add(_versions(file));
    }
    var added = 0, copies = 0, duplicates = 0;
    for (final file in files) {
      final name = file.name;
      if (!(known[name] ??= {}).add(_versions(file))) {
        duplicates++;
        continue;
      }
      final path = OxWorkspaceStore.availableKey(name, occupied.contains);
      if (path != name) copies++;
      occupied.add(path);
      rows.add(file.copyWith(path: path).toJson());
      added++;
    }
    state['files'] = rows;
    return (
      state: state,
      counts: OxWorkspaceBackupCounts(
        added,
        copies,
        duplicates,
        skipped,
        retainedLocal,
      ),
    );
  }
}
