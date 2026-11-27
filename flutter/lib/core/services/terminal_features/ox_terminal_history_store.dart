/// 一条终端会话历史记录。
class OxTerminalHistoryEntry {
  const OxTerminalHistoryEntry({
    required this.id,
    required this.command,
    required this.output,
    required this.exitCode,
    required this.at,
    this.sessionId = '',
    this.screenTitle,
  });

  /// 稳定标识。
  final String id;

  /// 执行的命令。
  final String command;

  /// 捕获到的输出。
  final String output;

  /// 退出码；未完成时为 -1。
  final int exitCode;

  /// 结束时间，展示用。
  final String at;

  /// 来源会话标识。
  final String sessionId;

  /// 用户保存终端视口时的会话名称；命令回放记录无此字段。
  final String? screenTitle;

  bool get isScreen => screenTitle != null;

  /// 是否成功。
  bool get ok => exitCode == 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        if (isScreen) 'kind': 'screen',
        if (isScreen) 'title': screenTitle,
        if (!isScreen) 'command': command,
        'output': output,
        if (exitCode != -1 || !isScreen) 'exitCode': exitCode,
        'at': at,
        'sessionId': sessionId,
      };

  static OxTerminalHistoryEntry fromJson(Map<String, dynamic> json) {
    return OxTerminalHistoryEntry(
      id: json['id']?.toString() ?? '',
      command: json['command']?.toString() ?? '',
      screenTitle: json['kind'] == 'screen' ? json['title']?.toString() ?? '终端' : null,
      output: json['output']?.toString() ?? '',
      exitCode: (json['exitCode'] as num?)?.toInt() ?? -1,
      at: json['at']?.toString() ?? '',
      sessionId: json['sessionId']?.toString() ?? '',
    );
  }
}

/// 终端历史存储：保留已关闭会话的命令与输出，供回放。
///
/// 只保留最近 [maxEntries] 条，避免无限增长。
class OxTerminalHistoryStore {
  OxTerminalHistoryStore({this.maxEntries = 100});

  /// 最多保留的条目数。
  final int maxEntries;

  final List<OxTerminalHistoryEntry> _entries = <OxTerminalHistoryEntry>[];

  /// 全部记录，最新的在前。
  List<OxTerminalHistoryEntry> get entries =>
      List<OxTerminalHistoryEntry>.unmodifiable(_entries);

  /// 追加一条记录。超出上限时丢弃最旧的。
  void add(OxTerminalHistoryEntry entry) {
    if (entry.id.isEmpty || (entry.isScreen ? entry.output.trim().isEmpty : entry.command.trim().isEmpty)) return;
    _entries.removeWhere((item) => item.id == entry.id);
    _entries.insert(0, entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
  }

  /// 按标识删除。
  void remove(String id) {
    _entries.removeWhere((e) => e.id == id);
  }

  /// 清空。
  void clear() {
    _entries.clear();
  }

  /// 序列化。
  Map<String, dynamic> toJson() => <String, dynamic>{
        'entries': _entries.map((e) => e.toJson()).toList(),
      };

  /// 恢复。损坏条目跳过。
  void restore(Map<String, dynamic> json) {
    _entries.clear();
    final raw = json['entries'];
    if (raw is! List) return;
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        final entry = OxTerminalHistoryEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (entry.id.isNotEmpty) _entries.add(entry);
      } catch (_) {
        // 单条损坏不影响其他记录。
      }
    }
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
  }
}

/// 一次文件传输的状态。
enum OxTransferDirection {
  upload('上传'),
  download('下载');

  const OxTransferDirection(this.label);

  final String label;
}

/// 文件传输记录。
class OxTransferRecord {
  const OxTransferRecord({
    required this.id,
    required this.name,
    required this.direction,
    required this.bytes,
    required this.done,
    this.progress = 0.0,
    this.error = '',
  });

  final String id;
  final String name;
  final OxTransferDirection direction;
  final int bytes;

  /// 是否已完成。
  final bool done;

  /// 进度 0..1。
  final double progress;

  /// 失败原因；空表示没有错误。
  final String error;

  /// 是否失败。
  bool get failed => error.isNotEmpty;

  /// 可读大小。
  String get sizeLabel {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  OxTransferRecord copyWith({
    String? id,
    String? name,
    OxTransferDirection? direction,
    int? bytes,
    bool? done,
    double? progress,
    String? error,
  }) {
    return OxTransferRecord(
      id: id ?? this.id,
      name: name ?? this.name,
      direction: direction ?? this.direction,
      bytes: bytes ?? this.bytes,
      done: done ?? this.done,
      progress: progress ?? this.progress,
      error: error ?? this.error,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'direction': direction.name,
        'bytes': bytes,
        'done': done,
        'progress': progress,
        'error': error,
      };

  static OxTransferRecord fromJson(Map<String, dynamic> json) {
    return OxTransferRecord(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      direction: json['direction']?.toString() == 'download'
          ? OxTransferDirection.download
          : OxTransferDirection.upload,
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      done: json['done'] == true,
      progress: ((json['progress'] as num?) ?? 0).toDouble(),
      error: json['error']?.toString() ?? '',
    );
  }
}

/// 文件传输记录存储。
class OxTransferStore {
  OxTransferStore({this.maxEntries = 50});

  final int maxEntries;

  final List<OxTransferRecord> _records = <OxTransferRecord>[];

  /// 全部记录，最新的在前。
  List<OxTransferRecord> get records =>
      List<OxTransferRecord>.unmodifiable(_records);

  /// 进行中的记录。
  List<OxTransferRecord> get active =>
      _records.where((r) => !r.done && !r.failed).toList();

  /// 写入或更新一条记录。
  void upsert(OxTransferRecord record) {
    if (record.id.isEmpty) return;
    final index = _records.indexWhere((r) => r.id == record.id);
    if (index >= 0) {
      _records[index] = record;
    } else {
      _records.insert(0, record);
      if (_records.length > maxEntries) {
        _records.removeRange(maxEntries, _records.length);
      }
    }
  }

  /// 删除一条记录。
  void remove(String id) {
    _records.removeWhere((r) => r.id == id);
  }

  /// 序列化。
  Map<String, dynamic> toJson() => <String, dynamic>{
        'records': _records.map((r) => r.toJson()).toList(),
      };

  /// 恢复。损坏条目跳过。
  void restore(Map<String, dynamic> json) {
    _records.clear();
    final raw = json['records'];
    if (raw is! List) return;
    for (final item in raw) {
      if (item is! Map) continue;
      try {
        final record = OxTransferRecord.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (record.id.isNotEmpty) _records.add(record);
      } catch (_) {
        // 单条损坏不影响其他记录。
      }
    }
  }
}
