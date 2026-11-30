import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../attachments/ox_attachment_bytes.dart';
import '../home_apps/ox_home_apps_store.dart';
import '../life/ox_life_store.dart';
import 'ox_legacy_conversations.dart' show oxLegacyRegularFile;

const _legacyModules = {
  'todo': OxLifeModule.todos,
  'notes': OxLifeModule.notes,
  'diary': OxLifeModule.journal,
  'anniversary': OxLifeModule.anniversary,
  'week': OxLifeModule.thisWeek,
  'record': OxLifeModule.records,
  'letter': OxLifeModule.letters,
};

final oxLegacyLifeFiles = Set<String>.unmodifiable(
  _legacyModules.keys.map(_pathFor),
);

const _maxFileBytes = 8 * 1024 * 1024;
const _maxTotalBytes = 32 * 1024 * 1024;
final _instanceId = RegExp(r'^[a-z]+(?:@[a-zA-Z0-9_-]{1,128})?$');
final _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

String _pathFor(String module) => 'oxcards/$module.json';

/// 读取旧版各生活列表。空值表示文件确认不存在，缺键表示仍可重试。
Future<Map<String, Object?>> oxReadLegacyLifeDocuments(
  Directory files, {
  Set<String> completedFiles = const {},
}) async {
  final documents = <String, Object?>{};
  final pending = oxLegacyLifeFiles.difference(completedFiles);
  if (pending.isEmpty) return documents;
  late final String root;
  try {
    root =
        '${await files.resolveSymbolicLinks()}${Platform.pathSeparator}oxcards';
    final type = await FileSystemEntity.type(root, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      return {for (final path in pending) path: null};
    }
    if (type != FileSystemEntityType.directory ||
        await Directory(root).resolveSymbolicLinks() != root) {
      return documents;
    }
  } on FileSystemException {
    return documents;
  }

  var remaining = _maxTotalBytes;
  for (final name in pending) {
    final file = File('$root${Platform.pathSeparator}${name.split('/').last}');
    try {
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        documents[name] = null;
        continue;
      }
      final stat = await oxLegacyRegularFile(file.path);
      if (stat == null || await file.resolveSymbolicLinks() != file.path) {
        continue;
      }
      final bytes = BytesBuilder(copy: false);
      await readAttachmentDigest(
        path: file.path,
        expectedBytes: stat.size,
        checkSize: (size) {
          if (size > _maxFileBytes || size > remaining) {
            throw const FormatException('旧版生活条目文件超过读取上限。');
          }
        },
        onChunk: bytes.add,
      );
      if (await file.resolveSymbolicLinks() != file.path) continue;
      final data = bytes.takeBytes();
      final value = data.length > 32768
          ? await Isolate.run(() => jsonDecode(utf8.decode(data)))
          : jsonDecode(utf8.decode(data));
      if (value is List) documents[name] = value;
      remaining -= data.length;
    } on FileSystemException {
      continue;
    } on FormatException {
      continue;
    }
  }
  return documents;
}

typedef OxLegacyLifePlan = ({
  Map<String, dynamic> state,
  Set<String> completedFiles,
  bool layoutCompleted,
  bool hasSource,
});

/// 合并同包升级或旧备份中实际带有的生活条目与桌面排布。
/// 调用方可提交完成记录，避免重启时还原用户后来移除的项目。
OxLegacyLifePlan oxPlanLegacyLife({
  required Map<String, dynamic> current,
  Map<String, Object?> documents = const {},
  Map<String, Object?> preferences = const {},
  Set<String> completedFiles = const {},
  bool layoutCompleted = false,
  bool layoutAvailable = true,
}) {
  final next = {...current};
  final completed = {...completedFiles};
  final additions = <OxLifeEntry>[];
  final completeOnMerge = <String>{};
  final previews = <OxLifeModule, OxLifeEntry>{};
  var hasSource = false;
  for (final item in _legacyModules.entries) {
    final path = _pathFor(item.key);
    if (!documents.containsKey(path)) continue;
    final source = documents[path];
    final rows = _list(source);
    if (source != null && rows == null) continue;
    if (rows != null) {
      hasSource = true;
      final converted = _convertEntries(item.value, rows);
      if (converted.preview case final preview?) previews[item.value] = preview;
      if (!completed.contains(path)) additions.addAll(converted.entries);
    }
    completeOnMerge.add(path);
  }
  if (_appendRows(
    next,
    'lifeStore',
    'entries',
    additions.map((row) => row.toJson()),
  )) {
    completed.addAll(completeOnMerge);
  }

  var layoutDone = layoutCompleted;
  if (!layoutDone && layoutAvailable) {
    final sourceLayout = preferences['layout'];
    final rows = _list(sourceLayout);
    layoutDone = sourceLayout == null || rows != null;
    if (rows != null) {
      hasSource = true;
      final apps = _convertLayout(rows, previews, preferences['start_date']);
      layoutDone = _appendRows(
        next,
        'homeAppsStore',
        'apps',
        apps.map((app) => app.toJson()),
      );
    }
  }
  return (
    state: next,
    completedFiles: completed,
    layoutCompleted: layoutDone,
    hasSource: hasSource,
  );
}

List? _list(Object? value) {
  if (value is List) return value;
  if (value is! String || value.length > _maxFileBytes) return null;
  try {
    final json = jsonDecode(value);
    return json is List ? json : null;
  } on FormatException {
    return null;
  }
}

bool _appendRows(
  Map<String, dynamic> state,
  String store,
  String field,
  Iterable<Map<String, dynamic>> additions,
) {
  if (additions.isEmpty) return true;
  final original = state[store];
  if (original != null && original is! Map) return false;
  final current = original as Map? ?? const {};
  final rows = current[field];
  if (rows != null && rows is! List) return false;
  final existing = rows as List? ?? const [];
  final ids = existing.whereType<Map>().map((row) => row['id']).toSet();
  final imported = additions.where((row) => ids.add(row['id'])).toList();
  if (imported.isNotEmpty) {
    state[store] = {
      ...current,
      field: [...existing, ...imported],
    };
  }
  return true;
}

int? _time(Object? value) =>
    value is int && value > 0 && value <= 8640000000000000 ? value : null;

String _text(Object? value) => value is String ? value : '';

String _stableId(String scope, Object value) {
  final hash = sha256.convert(utf8.encode(jsonEncode(value)));
  return 'legacy-ox-$scope-$hash';
}

({List<OxLifeEntry> entries, OxLifeEntry? preview}) _convertEntries(
  OxLifeModule module,
  List rows,
) {
  final results = <OxLifeEntry>[];
  final occurrences = <String, int>{};
  OxLifeEntry? preview;
  for (final row in rows.whereType<Map>()) {
    final title = _text(row['t']);
    final detail = _text(row['s']);
    if (title.trim().isEmpty && detail.trim().isEmpty) continue;
    final at = _time(row['at']);
    final created = _time(row['c']);
    final edited = _time(row['e']);
    final sourceId = _text(row['id']);
    final identity = sourceId.isNotEmpty
        ? sourceId
        : created == null
        ? jsonEncode([title, detail, at])
        : 'created:$created';
    final occurrence = occurrences.update(
      identity,
      (n) => n + 1,
      ifAbsent: () => 0,
    );
    final entry = OxLifeEntry(
      id: _stableId('life', [module.name, identity, occurrence]),
      module: module,
      title: title.trim().isEmpty ? detail.trim().split('\n').first : title,
      detail: detail,
      done: row['d'] == true,
      eventAtMs: at,
      createdAtMs: created,
      editedAtMs: edited,
      timestampLabel: _timestamp(module, at ?? edited ?? created),
      metaTag: _metadata(module, row),
    );
    results.add(entry);
    if ((module == OxLifeModule.notes && row['ar'] != true) ||
        (module == OxLifeModule.anniversary && at != null)) {
      preview ??= entry;
    }
  }
  return (entries: results, preview: preview);
}

String _timestamp(OxLifeModule module, int? millis) {
  if (millis == null) return '';
  final date = DateTime.fromMillisecondsSinceEpoch(millis);
  final day = _dateLabel(date);
  if (const {OxLifeModule.todos, OxLifeModule.thisWeek}.contains(module) &&
      (date.hour != 0 || date.minute != 0)) {
    return '$day ${_twoDigits(date.hour)}:${_twoDigits(date.minute)}';
  }
  return day;
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');
String _dateLabel(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${_twoDigits(date.month)}-${_twoDigits(date.day)}';

String _metadata(OxLifeModule module, Map row) {
  final tags = _text(row['tg']).trim();
  final status = module == OxLifeModule.letters
      ? const {
          'draft': '草稿',
          'queued': '待寄',
          'sent': '已寄',
          'received': '已收到',
        }[row['st']]
      : null;
  final repeat = const {
    'daily': '每天重复',
    'weekly': '每周重复',
    'monthly': '每月重复',
    'yearly': '每年重复',
  }[row['rp']];
  return [
    if (tags.isNotEmpty) tags,
    if (module == OxLifeModule.notes && row['p'] == true) '置顶',
    if (module == OxLifeModule.notes && row['ar'] == true) '已归档',
    ?status,
    ?repeat,
  ].join(' · ');
}

const _desktopCards = {
  'messages': OxHomeAppType.sessionPortal,
  'memory': OxHomeAppType.memoryPortal,
  'terminal': OxHomeAppType.terminalPortal,
  'todo': OxHomeAppType.todo,
  'notes': OxHomeAppType.note,
  'anniversary': OxHomeAppType.countdown,
  'together': OxHomeAppType.countdown,
  'week': OxHomeAppType.calendar,
  'weather': OxHomeAppType.weather,
};

Iterable<OxHomeApp> _convertLayout(
  List rows,
  Map<OxLifeModule, OxLifeEntry> source,
  Object? rawStartDate,
) sync* {
  final used = <String>{};
  final anniversary = source[OxLifeModule.anniversary];
  final note = source[OxLifeModule.notes];
  final startDate = _text(rawStartDate);
  final start = _isoDay.hasMatch(startDate)
      ? DateTime.tryParse(startDate)
      : null;
  final actualStart = start != null && _dateLabel(start) == startDate
      ? startDate
      : '';
  for (final row in rows.whereType<Map>()) {
    final id = _text(row['id']);
    if (!_instanceId.hasMatch(id) || !used.add(id) || row['hidden'] == true) {
      continue;
    }
    final kind = id.split('@').first;
    final type = _desktopCards[kind];
    if (type == null || (kind == 'together' && actualStart.isEmpty)) continue;
    final title = switch (kind) {
      'messages' => '消息',
      'memory' => '记忆',
      'terminal' => '终端',
      'notes' => '便笺',
      'anniversary' => anniversary?.title ?? '纪念日',
      'together' => '在一起',
      _ => type.label,
    };
    final date = switch (kind) {
      'anniversary' when anniversary != null => _dateLabel(
        anniversary.eventDate!,
      ),
      'together' => actualStart,
      _ => '',
    };
    yield OxHomeApp(
      id: _stableId('home', id),
      type: type,
      title: title,
      span: const {'2x1', '2x2'}.contains(row['size']) ? 2 : 1,
      content: kind == 'notes' && note != null
          ? [note.title, if (note.detail.isNotEmpty) note.detail].join('\n')
          : '',
      mood: date.isNotEmpty ? '$date|anniversary' : '',
    );
  }
}
