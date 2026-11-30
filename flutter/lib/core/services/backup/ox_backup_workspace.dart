import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';

typedef _Versions = (String, bool, String?, bool, bool);

class OxWorkspaceBackupChanged extends FormatException {
  const OxWorkspaceBackupChanged() : super('工作区已更改，请核对最新预检后再导入。');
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
    '工作区将新增 $added 份文件',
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

  static String? displayName(OxWorkspaceFile file) =>
      OxWorkspaceDocuments.displayName(file);

  static bool eligible(OxWorkspaceFile file) {
    final name = displayName(file);
    return file.status.usable &&
        file.original == null &&
        file.kind.isText &&
        name != null &&
        OxWorkspaceFileKind.fromPath(name).isText;
  }

  static _Versions _versions(OxWorkspaceFile f) => (
    f.content,
    f.utf8Bom,
    f.hasPreviousVersion ? f.previousVersion : null,
    f.hasPreviousVersion && f.previousUtf8Bom,
    f.isArtifact,
  );

  static Map<String, dynamic> exportSelected(
    dynamic local,
    List<OxWorkspaceFile> selected,
  ) {
    final paths = selected.map((file) => (file.ownerId, file.path)).toSet();
    final stored = <(String, String), List<OxWorkspaceFile>>{};
    if (local is Map && local['files'] is List) {
      for (final row
          in (local['files'] as List).whereType<Map<String, dynamic>>()) {
        final owner = row.containsKey('ownerId') ? row['ownerId'] : '';
        final path = row['path'];
        if (owner is! String ||
            !OxWorkspaceFile.validOwnerId(owner) ||
            path is! String ||
            !paths.contains((owner, path))) {
          continue;
        }
        try {
          final file = OxWorkspaceFile.fromJson(row);
          (stored[(file.ownerId, file.path)] ??= []).add(file);
        } on FormatException {
          continue;
        }
      }
    }
    final rows = <Map<String, dynamic>>[];
    for (final selection in selected) {
      final file = stored[(selection.ownerId, selection.path)]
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
        if (file.ownerId.isNotEmpty) ...{
          'ownerId': file.ownerId,
          'path': _validatePath(file.path),
        },
        'content': file.content,
        'utf8Bom': file.utf8Bom,
        if (file.isArtifact) 'artifact': true,
        if (file.hasPreviousVersion)
          'previous': {
            'content': file.previousVersion,
            'utf8Bom': file.previousUtf8Bom,
          },
      });
    }
    return {
      'version': selected.any((file) => file.ownerId.isNotEmpty) ? 2 : 1,
      'files': rows,
    };
  }

  static OxBackupWorkspace? inspect(
    Map envelope,
    Map data, {
    List<OxWorkspaceFile> originals = const [],
  }) {
    if (!data.containsKey(key) && !data.containsKey(localKey)) {
      return originals.isEmpty ? null : OxBackupWorkspace._(originals, 0);
    }
    final legacy = data.containsKey(localKey);
    final section = data[legacy ? localKey : key];
    final scoped = !legacy && section is Map && section['version'] == 2;
    final agentScope = envelope['scope'] == 'selectedAgent';
    if ((legacy && data.containsKey(key)) ||
        (envelope['scope'] != 'all' &&
            !(scoped && agentScope) &&
            !(legacy &&
                envelope['scope'] == null &&
                !envelope.containsKey('agentId')))) {
      throw const FormatException('工作区文件与备份范围不匹配。');
    }
    if (section is! Map ||
        section['files'] is! List ||
        (!legacy && !scoped && section['version'] != 1)) {
      throw const FormatException('备份中的工作区文本清单无效。');
    }
    final files = <OxWorkspaceFile>[...originals];
    final profiles = data['agents'];
    final owners = {
      if (profiles is List)
        for (final profile in profiles.whereType<Map>())
          if (profile['id'] is String) profile['id'] as String,
    };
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
          if (!eligible(original) || original.ownerId.isNotEmpty) {
            throw const FormatException();
          }
          files.add(
            _portable(
              displayName(original)!,
              original.content,
              original.utf8Bom,
              original.hasPreviousVersion ? original.previousVersion : null,
              original.previousUtf8Bom,
              original.isArtifact,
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
        final owner = row['ownerId'];
        final owned =
            owner is String &&
            owner.isNotEmpty &&
            OxWorkspaceFile.validOwnerId(owner);
        if ((row.containsKey('ownerId') &&
                (!scoped || !owned || !owners.contains(owner))) ||
            (agentScope && (!owned || owner != envelope['agentId'])) ||
            (row.containsKey('path') && (!owned || row['path'] is! String))) {
          throw const FormatException('备份中的工作区文件缺少有效的 Agent 归属。');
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
            row['artifact'] == true,
            ownerId: owned ? owner : '',
            path: row['path'] is String
                ? _validatePath(row['path'] as String)
                : null,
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
    bool isArtifact, {
    String ownerId = '',
    String? path,
  }) {
    OxWorkspaceDocuments.validateVersion(name, content, bom: bom);
    if (previous != null) {
      OxWorkspaceDocuments.validateVersion(name, previous, bom: previousBom);
    }
    return OxWorkspaceFile(
      path: path ?? name,
      ownerId: ownerId,
      sourceName: name,
      kind: OxWorkspaceFileKind.fromPath(name),
      content: content,
      utf8Bom: bom,
      previousVersion: previous ?? '',
      previousUtf8Bom: previous != null && previousBom,
      hasSavedPrevious: previous != null,
      origin: OxWorkspaceOrigin.snapshotReadOnly,
      isArtifact: isArtifact,
    );
  }

  static String _validatePath(String path) {
    for (final segment in path.split('/')) {
      OxWorkspaceDocuments.filename(segment);
    }
    return path;
  }

  static String _documentName(OxWorkspaceFile file, String display) {
    final slash = file.ownerId.isEmpty ? -1 : file.path.lastIndexOf('/');
    return slash < 0 ? display : '${file.path.substring(0, slash + 1)}$display';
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
    final known = <(String, String), Set<_Versions>>{};
    final occupied = <String, Set<String>>{};
    for (final row in rows.whereType<Map<String, dynamic>>()) {
      final OxWorkspaceFile file;
      try {
        file = OxWorkspaceFile.fromJson(row);
      } on FormatException {
        continue;
      }
      final name = displayName(file);
      final paths = occupied.putIfAbsent(file.ownerId, () => <String>{});
      paths.add(file.path);
      if (name == null) continue;
      final documentName = _documentName(file, name);
      paths.add(documentName);
      if (eligible(file)) {
        (known[(file.ownerId, documentName)] ??= {}).add(_versions(file));
      }
    }
    var added = 0, copies = 0, duplicates = 0;
    for (final file in files) {
      final name = _documentName(file, file.name);
      if (file.original == null &&
          !(known[(file.ownerId, name)] ??= {}).add(_versions(file))) {
        duplicates++;
        continue;
      }
      final requested = file.ownerId.isEmpty ? name : file.path;
      final paths = occupied.putIfAbsent(file.ownerId, () => <String>{});
      final path = OxWorkspaceStore.availableKey(requested, paths.contains);
      if (path != requested) copies++;
      paths.add(path);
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
