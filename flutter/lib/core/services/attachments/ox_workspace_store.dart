import 'package:flutter/foundation.dart' show ChangeNotifier;

/// 工作区文件类型。
enum OxWorkspaceFileKind {
  code('代码'),
  image('图片'),
  audio('音频'),
  video('视频'),
  pdf('PDF'),
  html('HTML'),
  document('文档'),
  archive('压缩包');

  const OxWorkspaceFileKind(this.label);

  final String label;

  static OxWorkspaceFileKind fromKey(String? key) {
    for (final k in OxWorkspaceFileKind.values) {
      if (k.name == key) return k;
    }
    return OxWorkspaceFileKind.code;
  }

  bool get isText => this == code || this == html;
  bool get isTimedMedia => this == audio || this == video;

  static const _legacyOfficeExtensions = {'doc', 'ppt', 'xls'};

  static const archiveSuffixes = [
    'zip',
    'tar',
    'tar.gz',
    'tgz',
    'tar.xz',
    'txz',
    'tar.bz2',
    'tbz',
    'tbz2',
    '7z',
    'rar',
  ];

  static String? archiveSuffix(String path) {
    final lower = path.toLowerCase();
    for (final suffix in archiveSuffixes) {
      if (lower.endsWith('.$suffix')) return suffix;
    }
    return null;
  }

  /// 按扩展名推断类型。
  static OxWorkspaceFileKind fromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif')) {
      return OxWorkspaceFileKind.image;
    }
    if (lower.endsWith('.pdf')) return OxWorkspaceFileKind.pdf;
    final extension = lower.contains('.') ? lower.split('.').last : '';
    if (const {'mp4', 'm4v', 'mov', 'mkv', 'webm'}.contains(extension)) {
      return OxWorkspaceFileKind.video;
    }
    if (const {'mp3', 'm4a', 'aac', 'wav', 'flac', 'ogg', 'oga', 'opus'}.contains(extension)) {
      return OxWorkspaceFileKind.audio;
    }
    if (_legacyOfficeExtensions.contains(extension) ||
        const {'docx', 'pptx', 'xlsx', 'odt', 'odp', 'ods'}.contains(extension)) {
      return OxWorkspaceFileKind.document;
    }
    if (archiveSuffix(lower) != null) return OxWorkspaceFileKind.archive;
    if (lower.endsWith('.html') || lower.endsWith('.htm')) {
      return OxWorkspaceFileKind.html;
    }
    return OxWorkspaceFileKind.code;
  }
}

/// 文件来源状态。
enum OxWorkspaceOrigin {
  originalReadOnly('原始只读'),
  agentModified('Agent 已修改'),
  userModified('已编辑副本'),
  snapshotReadOnly('快照只读');

  const OxWorkspaceOrigin(this.label);

  final String label;

  static OxWorkspaceOrigin fromKey(String? key) {
    for (final o in OxWorkspaceOrigin.values) {
      if (o.name == key) return o;
    }
    return OxWorkspaceOrigin.originalReadOnly;
  }
}

/// 附件处理状态。
enum OxWorkspaceStatus {
  selecting('选择中'),
  processing('处理中'),
  ready('就绪'),
  failed('失败'),
  overLimit('超出上限'),
  missingOriginal('原件缺失'),
  noPermission('无权限');

  const OxWorkspaceStatus(this.label);

  final String label;

  /// 是否可用于编辑与发送。
  bool get usable => this == OxWorkspaceStatus.ready;

  static OxWorkspaceStatus fromKey(String? key) {
    for (final s in OxWorkspaceStatus.values) {
      if (s.name == key) return s;
    }
    return OxWorkspaceStatus.ready;
  }
}

typedef OxWorkspaceArtifactSource = ({
  String agentId,
  String sessionId,
  String messageId,
  String digest,
});

/// Agent 首次发布作品时的身份与版本。工作区编辑沿用这份记录。
class OxWorkspacePublication {
  const OxWorkspacePublication({
    required this.id,
    required this.publishedAtMs,
    required this.versionDigest,
  });

  final String id;
  final int publishedAtMs;
  final String versionDigest;

  static final _digest = RegExp(r'^[0-9a-f]{64}$');

  Map<String, Object> toJson() => {
    'id': id,
    'publishedAtMs': publishedAtMs,
    'versionDigest': versionDigest,
  };

  static OxWorkspacePublication? read(Object? raw) {
    if (raw case {
      'id': final String id,
      'publishedAtMs': final int time,
      'versionDigest': final String version,
    } when _digest.hasMatch(id) &&
        time > 0 && time <= 8640000000000000 && _digest.hasMatch(version)) {
      return OxWorkspacePublication(id: id, publishedAtMs: time, versionDigest: version);
    }
    return null;
  }
}

/// 对话回执只保留作品身份。正文由工作区读取。
class OxWorkspaceArtifactLink {
  const OxWorkspaceArtifactLink({required this.id, required this.path});

  final String id;
  final String path;

  Map<String, Object> toJson() => {'id': id, 'path': path};

  static OxWorkspaceArtifactLink? read(Object? raw) {
    if (raw case {'id': final String id, 'path': final String path}
        when OxWorkspacePublication._digest.hasMatch(id) && path.isNotEmpty &&
            !RegExp(r'[\x00-\x1f\x7f/\\]').hasMatch(path) &&
            path != '.' && path != '..') {
      return OxWorkspaceArtifactLink(id: id, path: path);
    }
    return null;
  }
}

/// 旧版应用目录中的只读原件。使用角色标识和相对路径定位文件。
class OxWorkspaceOriginal {
  const OxWorkspaceOriginal({
    required this.sourceAgentId,
    required this.relativePath,
    required this.byteCount,
    this.modifiedAt,
    this.sha256,
    this.fromArchive = false,
    this.imported = false,
  });

  final String sourceAgentId;
  final String relativePath;
  final int byteCount;

  /// 原件最后修改时间，Unix 毫秒。
  final int? modifiedAt;
  final String? sha256;
  final bool fromArchive;
  final bool imported;

  static const archiveDirectory = 'oxworkspace-imports';
  static const archiveFileLimit = 8 * 1024 * 1024;
  static const documentDirectory = 'oxworkspace-documents';
  static const documentFileLimit = 128 * 1024 * 1024;
  static final _archiveOwner = RegExp(r'^oxagent-[a-f0-9]{64}$');

  static bool validArchiveOwner(String value) => _archiveOwner.hasMatch(value);

  static final _unsafeComponent = RegExp(r'[\x00-\x1f\x7f/\\]');
  static const _maxDateTimeMs = 8640000000000000;

  static bool _validComponent(String value) =>
      value.trim().isNotEmpty &&
      value != '.' &&
      value != '..' &&
      !_unsafeComponent.hasMatch(value);

  static bool validRelativePath(String value) =>
      value.split('/').every(_validComponent);

  bool get isValid =>
      OxWorkspaceFile.validOwnerId(sourceAgentId) &&
      validRelativePath(relativePath) &&
      byteCount >= 0 &&
      (imported
          ? !fromArchive &&
                sha256 == relativePath &&
                byteCount > 0 &&
                byteCount <= documentFileLimit &&
                modifiedAt == null
          : sourceAgentId.isNotEmpty) &&
      (!fromArchive ||
          (validArchiveOwner(sourceAgentId) &&
              sha256 != null &&
              byteCount <= archiveFileLimit)) &&
      (modifiedAt == null ||
          (modifiedAt! >= -_maxDateTimeMs && modifiedAt! <= _maxDateTimeMs)) &&
      (sha256 == null || OxWorkspacePublication._digest.hasMatch(sha256!));

  Map<String, Object> toJson() => {
    'sourceAgentId': sourceAgentId,
    'relativePath': relativePath,
    'byteCount': byteCount,
    'modifiedAt': ?modifiedAt,
    'sha256': ?sha256,
    if (fromArchive) 'fromArchive': true,
    if (imported) 'imported': true,
  };

  static OxWorkspaceOriginal? read(Object? raw) {
    if (raw case {
      'sourceAgentId': final String source,
      'relativePath': final String path,
      'byteCount': final int bytes,
    }) {
      final map = raw as Map;
      final modified = map['modifiedAt'];
      final digest = map['sha256'];
      if ((map.containsKey('modifiedAt') && modified is! int) ||
          (map.containsKey('sha256') && digest is! String) ||
          (map.containsKey('fromArchive') && map['fromArchive'] is! bool) ||
          (map.containsKey('imported') && map['imported'] is! bool)) {
        return null;
      }
      final original = OxWorkspaceOriginal(
        sourceAgentId: source,
        relativePath: path,
        byteCount: bytes,
        modifiedAt: modified as int?,
        sha256: digest as String?,
        fromArchive: map['fromArchive'] == true,
        imported: map['imported'] == true,
      );
      if (original.isValid) return original;
    }
    return null;
  }
}

/// 一个工作区文件。
class OxWorkspaceFile {
  const OxWorkspaceFile({
    required this.path,
    this.ownerId = '',
    this.original,
    this.kind = OxWorkspaceFileKind.code,
    OxWorkspaceOrigin origin = OxWorkspaceOrigin.originalReadOnly,
    this.status = OxWorkspaceStatus.ready,
    String content = '',
    String previousVersion = '',
    String selectedExcerpt = '',
    this.sourceName,
    bool utf8Bom = false,
    bool previousUtf8Bom = false,
    bool hasSavedPrevious = false,
    bool isArtifact = false,
    OxWorkspaceArtifactSource? artifactSource,
    OxWorkspacePublication? publication,
  }) : origin = original == null ? origin : OxWorkspaceOrigin.originalReadOnly,
       content = original == null ? content : '',
       previousVersion = original == null ? previousVersion : '',
       selectedExcerpt = original == null ? selectedExcerpt : '',
       utf8Bom = original == null && utf8Bom,
       previousUtf8Bom = original == null && previousUtf8Bom,
       hasSavedPrevious = original == null && hasSavedPrevious,
       isArtifact = original == null && isArtifact,
       artifactSource = original == null ? artifactSource : null,
       publication = original == null ? publication : null;

  final String path;

  /// 空字符串表示共享工作区。
  final String ownerId;
  final OxWorkspaceOriginal? original;

  final OxWorkspaceFileKind kind;
  final OxWorkspaceOrigin origin;
  final OxWorkspaceStatus status;

  final String? sourceName;
  final bool utf8Bom;
  final bool previousUtf8Bom;
  final bool hasSavedPrevious;
  final bool isArtifact;
  final OxWorkspaceArtifactSource? artifactSource;
  final OxWorkspacePublication? publication;
  bool get hasPreviousVersion => hasSavedPrevious || previousVersion.isNotEmpty;
  String get name => sourceName ?? path.split('/').last;

  static bool validOwnerId(String value) =>
      value.isEmpty ||
      (value.trim() == value && OxWorkspaceOriginal._validComponent(value));

  OxWorkspaceFileKind get displayKind {
    if (!kind.isText) return kind;
    if (original == null &&
        name.contains('.') &&
        OxWorkspaceFileKind._legacyOfficeExtensions.contains(
          name.split('.').last.toLowerCase(),
        )) {
      return kind;
    }
    final inferred = OxWorkspaceFileKind.fromPath(name);
    return inferred.isText ? kind : inferred;
  }

  /// 当前内容。
  final String content;

  /// 修改前的版本，用于对比。
  final String previousVersion;

  /// 工作区记录中保存的摘录。
  final String selectedExcerpt;

  OxWorkspaceFile copyWith({
    String? path,
    OxWorkspaceFileKind? kind,
    OxWorkspaceOrigin? origin,
    OxWorkspaceStatus? status,
    String? content,
    String? previousVersion,
    String? selectedExcerpt,
    String? sourceName,
    bool? utf8Bom,
    bool? previousUtf8Bom,
    bool? hasPreviousVersion,
    bool? isArtifact,
    OxWorkspaceArtifactSource? artifactSource,
    OxWorkspacePublication? publication,
    bool clearPublication = false,
  }) {
    return OxWorkspaceFile(
      path: path ?? this.path,
      ownerId: ownerId,
      original: original,
      kind: kind ?? this.kind,
      origin: origin ?? this.origin,
      status: status ?? this.status,
      content: content ?? this.content,
      previousVersion: previousVersion ?? this.previousVersion,
      selectedExcerpt: selectedExcerpt ?? this.selectedExcerpt,
      sourceName: sourceName ?? this.sourceName,
      utf8Bom: utf8Bom ?? this.utf8Bom,
      previousUtf8Bom: previousUtf8Bom ?? this.previousUtf8Bom,
      hasSavedPrevious: hasPreviousVersion ?? hasSavedPrevious,
      isArtifact: isArtifact ?? this.isArtifact,
      artifactSource: artifactSource ?? this.artifactSource,
      publication: clearPublication ? null : publication ?? this.publication,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'path': path,
    if (ownerId.isNotEmpty) 'ownerId': ownerId,
    if (original != null) 'original': original!.toJson(),
    'kind': kind.name,
    'origin': origin.name,
    'status': status.name,
    'content': content,
    'previousVersion': previousVersion,
    'selectedExcerpt': selectedExcerpt,
    if (sourceName != null) 'sourceName': sourceName,
    if (utf8Bom) 'utf8Bom': true,
    if (previousUtf8Bom) 'previousUtf8Bom': true,
    if (hasPreviousVersion) 'hasPreviousVersion': true,
    if (isArtifact) 'artifact': true,
    if (publication != null) 'publication': publication!.toJson(),
    if (artifactSource case final source?)
      'artifactSource': {
        'agentId': source.agentId,
        'sessionId': source.sessionId,
        'messageId': source.messageId,
        'digest': source.digest,
      },
  };

  static OxWorkspaceFile fromJson(Map<String, dynamic> json) {
    final path = json['path']?.toString() ?? '';
    final ownerId = json.containsKey('ownerId') ? json['ownerId'] : '';
    if (ownerId is! String || !validOwnerId(ownerId)) {
      throw const FormatException('工作区文件归属无效。');
    }
    final original = OxWorkspaceOriginal.read(json['original']);
    if (json.containsKey('original') &&
        (original == null ||
            (original.imported ? original.sourceAgentId != ownerId : ownerId.isEmpty))) {
      throw const FormatException('工作区原件记录无效。');
    }
    final isArtifact = json['artifact'] == true;
    final OxWorkspaceArtifactSource? source;
    if (json['artifactSource']
        case {
          'agentId': final String agentId,
          'sessionId': final String sessionId,
          'messageId': final String messageId,
          'digest': final String digest,
        }
        when isArtifact) {
      source = (
        agentId: agentId,
        sessionId: sessionId,
        messageId: messageId,
        digest: digest,
      );
    } else {
      source = null;
    }
    return OxWorkspaceFile(
      path: path,
      ownerId: ownerId,
      original: original,
      kind: json['kind'] == null
          ? OxWorkspaceFileKind.fromPath(path)
          : OxWorkspaceFileKind.fromKey(json['kind']?.toString()),
      origin: OxWorkspaceOrigin.fromKey(json['origin']?.toString()),
      status: OxWorkspaceStatus.fromKey(json['status']?.toString()),
      content: json['content']?.toString() ?? '',
      previousVersion: json['previousVersion']?.toString() ?? '',
      selectedExcerpt: json['selectedExcerpt']?.toString() ?? '',
      sourceName: json['sourceName'] is String
          ? json['sourceName'] as String
          : null,
      utf8Bom: json['utf8Bom'] == true,
      previousUtf8Bom: json['previousUtf8Bom'] == true,
      hasSavedPrevious: json['hasPreviousVersion'] == true,
      isArtifact: isArtifact,
      artifactSource: source,
      publication: source == null
          ? null
          : OxWorkspacePublication.read(json['publication']),
    );
  }
}

class OxWorkspaceConflict implements Exception {
  const OxWorkspaceConflict();
}

/// 工作区存储：保存文件对象、来源状态与选中摘录。
///
/// 同一归属下的同一路径再次登记时更新。原件缺失或无权限时保留记录和状态。
class OxWorkspaceStore extends ChangeNotifier {
  final _files = <(String, String), OxWorkspaceFile>{};

  bool get hasFiles => _files.values.any((file) => file.ownerId.isEmpty);

  /// 共享文件，按登记顺序。
  List<OxWorkspaceFile> get files => filesForOwner('');

  /// 指定归属的文件，按登记顺序。
  List<OxWorkspaceFile> filesForOwner(String ownerId) =>
      List.unmodifiable(_files.values.where((file) => file.ownerId == ownerId));

  /// 持久化用的完整清单，按登记顺序。
  List<OxWorkspaceFile> get allFiles => List.unmodifiable(_files.values);

  /// 可用于编辑与发送的共享文件。
  List<OxWorkspaceFile> get usableFiles => _files.values
      .where((file) => file.ownerId.isEmpty && file.status.usable)
      .toList(growable: false);

  /// 在指定归属下按路径取文件。
  OxWorkspaceFile? byPath(String path, {String ownerId = ''}) =>
      _files[(ownerId, path)];

  OxWorkspaceFile? findArtifactBySource(
    OxWorkspaceArtifactSource source,
    String content, {
    String ownerId = '',
  }) => _files.values.where((file) =>
    file.ownerId == ownerId &&
    file.isArtifact &&
    file.status.usable &&
    file.artifactSource == source &&
    file.content == content,
  ).firstOrNull;

  bool _valid(OxWorkspaceFile file) =>
      file.path.trim().isNotEmpty &&
      OxWorkspaceFile.validOwnerId(file.ownerId) &&
      _validOriginal(file);

  static bool _validOriginal(OxWorkspaceFile file) {
    final original = file.original;
    if (original == null) return true;
    return original.isValid &&
        (original.imported ? original.sourceAgentId == file.ownerId : file.ownerId.isNotEmpty);
  }

  /// 登记或更新一个文件。
  void upsert(OxWorkspaceFile file) {
    if (!_valid(file)) return;
    _files[(file.ownerId, file.path)] = file;
    notifyListeners();
  }

  String availablePath(String name, {String ownerId = ''}) =>
      availableKey(name, (path) => byPath(path, ownerId: ownerId) != null);

  static String availableKey(String name, bool Function(String) occupied) {
    if (!occupied(name)) return name;
    final slash = name.lastIndexOf('/') + 1;
    final dot = name.lastIndexOf('.');
    final split = dot > slash ? dot : name.length;
    final base = name.substring(0, split);
    final extension = name.substring(split);
    for (var suffix = 2;; suffix++) {
      final path = '$base ($suffix)$extension';
      if (!occupied(path)) return path;
    }
  }

  /// 移除一个文件。
  void remove(String path, {String ownerId = ''}) {
    if (_files.remove((ownerId, path)) != null) notifyListeners();
  }

  /// 更新文件内容，并把原内容记入 previousVersion。
  void updateContent(String path, String content, {String ownerId = ''}) {
    final old = byPath(path, ownerId: ownerId);
    if (old == null || old.original != null) return;
    upsert(
      old.copyWith(
        content: content,
        previousVersion: old.content,
        hasPreviousVersion: true,
        previousUtf8Bom: old.utf8Bom,
        origin: OxWorkspaceOrigin.agentModified,
      ),
    );
  }

  /// 设置选中摘录。
  void setExcerpt(String path, String excerpt, {String ownerId = ''}) {
    final old = byPath(path, ownerId: ownerId);
    if (old == null || old.original != null) return;
    upsert(old.copyWith(selectedExcerpt: excerpt));
  }

  /// 设置状态。
  void setStatus(String path, OxWorkspaceStatus status, {String ownerId = ''}) {
    final old = byPath(path, ownerId: ownerId);
    if (old == null) return;
    upsert(old.copyWith(status: status));
  }

  /// 序列化所有归属，可同时暂存一条更新。
  Map<String, dynamic> toJson({OxWorkspaceFile? replacing}) {
    if (replacing != null && !_valid(replacing)) {
      throw const FormatException('工作区文件记录无效。');
    }
    final key = replacing == null ? null : (replacing.ownerId, replacing.path);
    return {
      'files': [
        for (final entry in _files.entries)
          (entry.key == key ? replacing! : entry.value).toJson(),
        if (replacing != null && !_files.containsKey(key)) replacing.toJson(),
      ],
    };
  }

  /// 恢复。损坏条目跳过。
  void restore(Map<String, dynamic> json) {
    _files.clear();
    final raw = json['files'];
    for (final item in raw is List ? raw : const []) {
      if (item is! Map) continue;
      try {
        final file = OxWorkspaceFile.fromJson(Map<String, dynamic>.from(item));
        if (_valid(file)) {
          _files.putIfAbsent((file.ownerId, file.path), () => file);
        }
      } catch (_) {
        // 单条损坏不影响其他文件。
      }
    }
    notifyListeners();
  }
}
