part of 'ox_chat_transcript_import.dart';

bool _tavernHeader(Map row) =>
    !row.containsKey('mes') &&
    !row.containsKey('is_user') &&
    ((row['user_name'] is String && row['character_name'] is String) ||
        row['chat_metadata'] is Map);

bool _legacyTavernMessage(Map row) =>
    row['name'] is String &&
    row['mes'] is String &&
    row['is_user'] is bool &&
    row['is_system'] is bool &&
    (row['send_date'] is String || row['send_date'] is num);

// Most ordinary JSON exports start with a distinct top-level key. Avoid
// decoding a large single-line export before its own reader handles it.
final _tavernPrefix = RegExp(
  r'^\s*\{\s*"(?:chat_metadata|user_name|character_name|create_date|name|mes|is_user|is_system|send_date|extra|original_avatar)"\s*:',
);

OxImportedTranscript? _trySillyTavern(RandomAccessFile file, int length) {
  final probe = utf8.decode(
    file.readSync(length.clamp(0, 4096)),
    allowMalformed: true,
  );
  file.setPositionSync(0);
  final start = probe.trimLeft();
  if (start.isNotEmpty && !start.startsWith('{')) return null;
  if (start.contains('\n') || length <= 4096) {
    try {
      final first = jsonDecode(start.split('\n').first);
      if (first is! Map ||
          (!_tavernHeader(first) && !_legacyTavernMessage(first))) {
        return null;
      }
    } on FormatException {
      return null;
    }
  } else if (start.isNotEmpty && !_tavernPrefix.hasMatch(start)) {
    return null;
  }
  try {
    if (length > OxImportedTranscript.maxBackupBytes) {
      throw const FormatException('会话文件超过 64 MiB。');
    }
    return _readTavernRecords(file, length);
  } finally {
    file.setPositionSync(0);
  }
}

OxImportedTranscript? _readTavernRecords(RandomAccessFile file, int length) {
  Map header = const {};
  final rows = <OxImportedTranscriptRow>[];
  var lineNumber = 0, messages = 0, hidden = 0, empty = 0, alternatives = 0;
  var identified = false;
  var needsMessageSignature = false;
  for (final line in _sessionLogLines(file, length)) {
    ++lineNumber;
    final bom =
        lineNumber == 1 &&
        line.length >= 3 &&
        line[0] == 0xef &&
        line[1] == 0xbb &&
        line[2] == 0xbf;
    final bytes = bom ? Uint8List.sublistView(line, 3) : line;
    if (bytes.every((c) => c == 32 || c == 9 || c == 13)) continue;
    FormatException invalid() =>
        FormatException('SillyTavern 会话第 $lineNumber 行无效。');
    OxImportedTranscript._checkStructure(bytes);
    final Object? data;
    try {
      data = utf8.decoder.fuse(json.decoder).convert(bytes);
    } on FormatException {
      if (!identified) return null;
      throw invalid();
    }
    if (data is! Map) {
      if (!identified) return null;
      throw invalid();
    }
    if (!identified) {
      final isHeader = _tavernHeader(data);
      if (!isHeader && !_legacyTavernMessage(data)) return null;
      identified = true;
      if (isHeader) {
        header = data;
        needsMessageSignature =
            header['character_name'] is! String ||
            header['user_name'] is! String;
        if (header.containsKey('chat_metadata') &&
            header['chat_metadata'] is! Map) {
          throw invalid();
        }
        continue;
      }
    }
    if (needsMessageSignature && !_legacyTavernMessage(data)) return null;
    needsMessageSignature = false;
    if (++messages > OxImportedTranscript.maxRows) {
      throw const FormatException('单次最多读取 10000 条 SillyTavern 消息。');
    }
    if (_tavernHeader(data)) throw invalid();
    final extra = data['extra'];
    if ((data['is_system'] != null && data['is_system'] is! bool) ||
        (extra != null && extra is! Map)) {
      throw invalid();
    }
    final details = extra is Map ? extra : const {};
    if (data['is_system'] == true ||
        details['tool_invocations'] is List ||
        details['type'] == 'comment') {
      hidden++;
      continue;
    }
    final user = data['is_user'];
    if (user is! bool) throw invalid();
    final swipes = data['swipes'];
    final selection = data['swipe_id'];
    if (swipes != null && swipes is! List) throw invalid();
    if (swipes is List && swipes.length > 1) alternatives += swipes.length - 1;

    // SillyTavern renders the current message, including unsynchronized edits.
    // Consult only the selected swipe if the current text was not saved.
    Map visibleDetails = details;
    Object? body = data['mes'];
    Object? time = data['send_date'];
    if (swipes is List && swipes.isNotEmpty) {
      final validSelection =
          selection is int && selection >= 0 && selection < swipes.length;
      if (body == null && !validSelection) throw invalid();
      if (validSelection && (body == null || body == swipes[selection])) {
        final info = data['swipe_info'];
        final selected = info is List && selection < info.length
            ? info[selection]
            : null;
        if (selected is Map) {
          time ??= selected['send_date'];
          if (body == null && selected['extra'] is Map) {
            visibleDetails = selected['extra'];
          }
        }
        body ??= swipes[selection];
      }
    }
    if (visibleDetails['tool_invocations'] is List ||
        visibleDetails['type'] == 'comment') {
      hidden++;
      continue;
    }
    if (visibleDetails.containsKey('display_text') &&
        visibleDetails['display_text'] != null) {
      body = visibleDetails['display_text'];
    }
    if (body != null && body is! String) throw invalid();
    if (body is! String || body.trim().isEmpty) {
      empty++;
      continue;
    }
    final who = data['name'];
    if (who != null && who is! String) throw invalid();
    final name = who is String && who.trim().isNotEmpty
        ? who
        : _tavernName(header[user ? 'user_name' : 'character_name']);
    rows.add((
      user: user,
      summary: false,
      text: body,
      author: name,
      timestampMs: _tavernTime(time),
      greeting: null,
    ));
  }
  if (!identified || needsMessageSignature) return null;
  final first = rows.where((r) => r.user).firstOrNull ?? rows.firstOrNull;
  final character = _tavernName(header['character_name']);
  final title = character.isNotEmpty
      ? character
      : first == null
      ? 'SillyTavern 对话'
      : String.fromCharCodes(first.text.trimLeft().runes.take(48))
            .split('\n')
            .first
            .trimRight();
  return OxImportedTranscript._(
    title,
    UnmodifiableListView(rows),
    _tavernDigest(header, rows),
    previewNote: [
      'SillyTavern 对话保留当前可见正文、署名和时间。附件与思考字段略过。',
      if (hidden > 0) '已略过 $hidden 条系统、工具或隐藏消息。',
    ].join(''),
    alternatives: alternatives,
    emptyMessages: empty,
    unavailable: rows.isEmpty ? '此 SillyTavern 对话没有可导入的可见正文。' : '',
  );
}

String _tavernName(Object? value) =>
    value is String && value != 'unused' ? value : '';

final _tavernUuid = RegExp(
  r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
);

String _tavernDigest(Map header, List<OxImportedTranscriptRow> rows) {
  final metadata = header['chat_metadata'];
  final id = metadata is Map ? metadata['integrity'] : null;
  // Older checkpoints could copy their parent's integrity slug. Compute a
  // visible snapshot for branches and legacy files that lack a stable ID.
  final Object key;
  if (id is String &&
      _tavernUuid.hasMatch(id) &&
      metadata['main_chat'] == null) {
    key = ['id', id.toLowerCase()];
  } else {
    key = [
      'snapshot',
      _tavernName(header['user_name']),
      _tavernName(header['character_name']),
      _tavernTime(header['create_date']),
      if (id is String && _tavernUuid.hasMatch(id)) id.toLowerCase(),
      for (final row in rows)
        sha256
            .convert(
              utf8.encode(
                jsonEncode([row.user, row.author, row.timestampMs, row.text]),
              ),
            )
            .toString(),
    ];
  }
  return sha256
      .convert(utf8.encode(jsonEncode(['sillytavern', key])))
      .toString();
}

final _tavernClock = RegExp(
  r'^(\d{4})-(\d{1,2})-(\d{1,2})\s*@\s*(\d{1,2})h\s*(\d{1,2})m\s*(\d{1,2})s(?:\s*(\d{1,3})ms)?$',
);
final _tavernMeridiem = RegExp(
  r'^([A-Za-z]+)\s+(\d{1,2}),\s+(\d{4})\s+(\d{1,2}):(\d{1,2})\s*(am|pm)$',
  caseSensitive: false,
);

int _tavernTime(Object? value) {
  if (value is int) return value >= 0 && value <= 8640000000000000 ? value : 0;
  if (value is! String || value.length > 80) return 0;
  final text = value.trim();
  if (RegExp(r'^\d+$').hasMatch(text)) return _tavernTime(int.tryParse(text));
  final human = _tavernClock.firstMatch(text);
  if (human != null) {
    int n(int group) => int.parse(human[group]!);
    return _tavernDate(
      n(1),
      n(2),
      n(3),
      n(4),
      n(5),
      n(6),
      int.parse(human[7] ?? '0'),
      utc: true,
    );
  }
  final named = _tavernMeridiem.firstMatch(text);
  if (named != null) {
    const months = [
      'january',
      'february',
      'march',
      'april',
      'may',
      'june',
      'july',
      'august',
      'september',
      'october',
      'november',
      'december',
    ];
    final name = named[1]!.toLowerCase();
    final month =
        months.indexWhere((m) => m == name || m.substring(0, 3) == name) + 1;
    final hour = int.parse(named[4]!);
    if (hour < 1 || hour > 12) return 0;
    return _tavernDate(
      int.parse(named[3]!),
      month,
      int.parse(named[2]!),
      hour % 12 + (named[6]!.toLowerCase() == 'pm' ? 12 : 0),
      int.parse(named[5]!),
      0,
      0,
      utc: false,
    );
  }
  final iso = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})(?:[Tt ](\d{2}):(\d{2})(?::(\d{2}))?|$)',
  ).firstMatch(text);
  if (iso == null) return 0;
  final year = int.parse(iso[1]!),
      month = int.parse(iso[2]!),
      day = int.parse(iso[3]!);
  final date = DateTime.utc(year, month, day);
  if (date.year != year ||
      date.month != month ||
      date.day != day ||
      int.parse(iso[4] ?? '0') > 23 ||
      int.parse(iso[5] ?? '0') > 59 ||
      int.parse(iso[6] ?? '0') > 59) {
    return 0;
  }
  return DateTime.tryParse(text)?.millisecondsSinceEpoch ?? 0;
}

int _tavernDate(
  int year,
  int month,
  int day,
  int hour,
  int minute,
  int second,
  int millisecond, {
  required bool utc,
}) {
  final date = utc
      ? DateTime.utc(year, month, day, hour, minute, second, millisecond)
      : DateTime(year, month, day, hour, minute, second, millisecond);
  return date.year == year &&
          date.month == month &&
          date.day == day &&
          date.hour == hour &&
          date.minute == minute &&
          date.second == second
      ? date.millisecondsSinceEpoch
      : 0;
}
