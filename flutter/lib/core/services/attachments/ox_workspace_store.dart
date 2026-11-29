import 'package:flutter/foundation.dart' show ChangeNotifier;

/// 工作区文件类型。
enum OxWorkspaceFileKind {
  code('代码'),
  image('图片'),
  pdf('PDF'),
  html('HTML');

  const OxWorkspaceFileKind(this.label);

  final String label;

  static OxWorkspaceFileKind fromKey(String? key) {
    for (final k in OxWorkspaceFileKind.values) {
      if (k.name == key) return k;
    }
    return OxWorkspaceFileKind.code;
  }

  bool get isText => this == code || this == html;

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

/// 一个工作区文件。
class OxWorkspaceFile {
  const OxWorkspaceFile({
    required this.path,
    this.kind = OxWorkspaceFileKind.code,
    this.origin = OxWorkspaceOrigin.originalReadOnly,
    this.status = OxWorkspaceStatus.ready,
    this.content = '',
    this.previousVersion = '',
    this.selectedExcerpt = '',
    this.sourceName,
    this.utf8Bom = false,
    this.previousUtf8Bom = false,
    this.hasSavedPrevious = false,
    this.isArtifact = false,
    this.artifactSource,
    this.publication,
  });

  final String path;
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

  OxWorkspaceFileKind get displayKind {
    if (!kind.isText) return kind;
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
    final isArtifact = json['artifact'] == true;
    final OxWorkspaceArtifactSource? source;
    if (json['artifactSource'] case {
      'agentId': final String agentId,
      'sessionId': final String sessionId,
      'messageId': final String messageId,
      'digest': final String digest,
    } when isArtifact) {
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
      kind: json['kind'] == null
          ? OxWorkspaceFileKind.fromPath(path)
          : OxWorkspaceFileKind.fromKey(json['kind']?.toString()),
      origin: OxWorkspaceOrigin.fromKey(json['origin']?.toString()),
      status: OxWorkspaceStatus.fromKey(json['status']?.toString()),
      content: json['content']?.toString() ?? '',
      previousVersion: json['previousVersion']?.toString() ?? '',
      selectedExcerpt: json['selectedExcerpt']?.toString() ?? '',
      sourceName: json['sourceName'] is String ? json['sourceName'] as String : null,
      utf8Bom: json['utf8Bom'] == true,
      previousUtf8Bom: json['previousUtf8Bom'] == true,
      hasSavedPrevious: json['hasPreviousVersion'] == true,
      isArtifact: isArtifact,
      artifactSource: source,
      publication: source == null ? null : OxWorkspacePublication.read(json['publication']),
    );
  }
}

class OxWorkspaceConflict implements Exception {
  const OxWorkspaceConflict();
}

/// 工作区存储：保存文件对象、来源状态与选中摘录。
///
/// 路径是唯一键：同一路径再次登记视为更新。原件缺失或无权限时保留记录，
/// 由状态字段表达，不静默丢弃。
class OxWorkspaceStore extends ChangeNotifier {
  final List<OxWorkspaceFile> _files = <OxWorkspaceFile>[];

  bool get hasFiles => _files.isNotEmpty;

  /// 全部文件，按登记顺序。
  List<OxWorkspaceFile> get files =>
      List<OxWorkspaceFile>.unmodifiable(_files);

  /// 可用于编辑与发送的文件。
  List<OxWorkspaceFile> get usableFiles =>
      _files.where((f) => f.status.usable).toList(growable: false);

  /// 按路径取文件；不存在时为 null。
  OxWorkspaceFile? byPath(String path) {
    final index = _files.indexWhere((f) => f.path == path);
    return index < 0 ? null : _files[index];
  }

  /// 登记或更新一个文件。
  void upsert(OxWorkspaceFile file) {
    if (file.path.trim().isEmpty) return;
    final index = _files.indexWhere((f) => f.path == file.path);
    if (index >= 0) {
      _files[index] = file;
    } else {
      _files.add(file);
    }
    notifyListeners();
  }

  String availablePath(String name) => availableKey(name, (path) => byPath(path) != null);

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
  void remove(String path) {
    final length = _files.length;
    _files.removeWhere((f) => f.path == path);
    if (_files.length != length) notifyListeners();
  }

  /// 更新文件内容，并把原内容记入 previousVersion。
  void updateContent(String path, String content) {
    final index = _files.indexWhere((f) => f.path == path);
    if (index < 0) return;
    final old = _files[index];
    _files[index] = old.copyWith(
      content: content,
      previousVersion: old.content,
      hasPreviousVersion: true,
      previousUtf8Bom: old.utf8Bom,
      origin: OxWorkspaceOrigin.agentModified,
    );
    notifyListeners();
  }

  /// 设置选中摘录。
  void setExcerpt(String path, String excerpt) {
    final index = _files.indexWhere((f) => f.path == path);
    if (index < 0) return;
    _files[index] = _files[index].copyWith(selectedExcerpt: excerpt);
    notifyListeners();
  }

  /// 设置状态。
  void setStatus(String path, OxWorkspaceStatus status) {
    final index = _files.indexWhere((f) => f.path == path);
    if (index < 0) return;
    _files[index] = _files[index].copyWith(status: status);
    notifyListeners();
  }

  /// 序列化。
  Map<String, dynamic> toJson({OxWorkspaceFile? replacing}) => <String, dynamic>{
        'files': [
          for (final file in _files)
            (replacing?.path == file.path ? replacing! : file).toJson(),
          if (replacing != null && byPath(replacing.path) == null) replacing.toJson(),
        ],
      };

  /// 恢复。损坏条目跳过。
  void restore(Map<String, dynamic> json) {
    _files.clear();
    final raw = json['files'];
    for (final item in raw is List ? raw : const []) {
      if (item is! Map) continue;
      try {
        final file = OxWorkspaceFile.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (file.path.isNotEmpty) _files.add(file);
      } catch (_) {
        // 单条损坏不影响其他文件。
      }
    }
    notifyListeners();
  }
}
