import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import '../attachments/ox_workspace_document_index.dart';
import '../attachments/ox_workspace_documents.dart';
import '../attachments/ox_workspace_search.dart';
import '../attachments/ox_workspace_store.dart';
import '../chat_features/ox_search_text.dart';
import 'ox_tool_executor.dart';

typedef OxWorkspaceToolSource = ({
  OxWorkspaceFile file,
  int? transcriptRevision,
});

/// 工作区检索和原件正文的模型工具参数及返回格式。
abstract final class OxWorkspaceDocumentTools {
  static const searchName = 'workspace_search';
  static const readNames = {searchName, 'workspace_read'};
  static const unavailable = '工作区文件或工具授权已变更，请重新检索。';
  static const cursorUnavailable = '续读位置与当前原件不符，请重新读取。';
  static const _defaultHits = 10;
  static const _maxHits = 20;
  static const _defaultSections = 4;
  static const _maxSections = 8;
  static const _textUnits = 4096;
  static const _unavailable = '原件正文暂不可读取。请在工作区打开原件检查。';
  static final _driveRoot = RegExp(r'^[a-zA-Z]:/');
  static final _privateError = RegExp(r'[/\\\x00-\x1f\x7f]');

  static const searchProperties = {
    'query': {'type': 'string', 'description': '检索文件名和当前正文的字面关键词，最多 512 个字符。'},
    'limit': {
      'type': 'integer',
      'minimum': 1,
      'maximum': _maxHits,
      'description': '最多返回命中数，默认 $_defaultHits。',
    },
  };

  static const readProperties = {
    'section': {
      'type': 'integer',
      'minimum': 0,
      'description': '原件段号，从 0 开始。可沿用 workspace_search 返回的 section。',
    },
    'page': {
      'type': 'integer',
      'minimum': 1,
      'description': '原件页码或幻灯片编号，从 1 开始。',
    },
    'member': {'type': 'string', 'description': '原件为压缩包时，传入命中的完整 member。'},
    'location': {
      'type': 'string',
      'description': '传入原件命中的准确 location，可与 page 或 member 合用。',
    },
    'limit': {
      'type': 'integer',
      'minimum': 1,
      'maximum': _maxSections,
      'description': '原件每次最多返回正文段数，默认 $_defaultSections。',
    },
    'cursor': {
      'type': 'string',
      'description': '原件续读时原样传回 next_cursor，并沿用相同文件、范围和定位参数。',
    },
  };

  static bool isRelativePath(String path) =>
      OxWorkspaceOriginal.validRelativePath(path) && !_driveRoot.hasMatch(path);

  static String _scope(OxWorkspaceFile file) =>
      file.ownerId.isEmpty ? 'shared' : 'agent';

  static Future<({String text, List<OxWorkspaceToolSource> sources})> search({
    required Map<String, dynamic> arguments,
    required List<OxWorkspaceFile> files,
    required OxWorkspaceDocumentIndex? index,
    required void Function() checkCurrent,
    required bool Function(OxWorkspaceFile) isCurrent,
  }) async {
    final query = switch (arguments['query']) {
      final String value => value.trim(),
      _ => '',
    };
    if (query.isEmpty || query.length > 512 || query.contains('\u0000')) {
      throw const OxToolExecutionError('请提供 1 到 512 个字符的检索关键词。');
    }
    final limit =
        _integer(arguments, 'limit', min: 1, max: _maxHits) ?? _defaultHits;
    final visible = files
        .where((file) => isCurrent(file) && isRelativePath(file.path))
        .toList();
    final literal = await searchWorkspaceText(query, [
      for (final file in visible)
        (
          name: OxWorkspaceDocuments.displayName(file) ?? '',
          keyName: file.path,
          text:
              file.original == null &&
                  file.status.usable &&
                  file.displayKind.isText
              ? file.content
              : null,
        ),
    ]);
    checkCurrent();

    final originals = visible
        .where(
          (file) =>
              isCurrent(file) &&
              file.status.usable &&
              OxWorkspaceDocumentIndex.supports(file),
        )
        .toList();
    final revisions = {
      for (final file in originals) file: index?.transcriptRevision(file),
    };
    var indexed = const <OxWorkspaceDocumentHit>[];
    var originalSearchFailed = false;
    if (originals.isNotEmpty) {
      if (index == null) {
        originalSearchFailed = true;
      } else {
        try {
          indexed = await index.search(originals, query);
        } catch (_) {
          originalSearchFailed = true;
        }
      }
      checkCurrent();
    }

    final hits = <Map<String, Object>>[];
    final withIndexedHits = <OxWorkspaceFile>{};
    final sources = <OxWorkspaceFile, int?>{};
    for (final hit in indexed) {
      if (hits.length == limit) break;
      final file = hit.file;
      final revision = revisions[file];
      if (!isCurrent(file) || index?.transcriptRevision(file) != revision)
        continue;
      withIndexedHits.add(file);
      sources[file] = revision;
      hits.add({
        'path': file.path,
        'scope': _scope(file),
        'source': 'original',
        'section': hit.section,
        'location': hit.location,
        'page': ?hit.sourcePage,
        'member': ?hit.memberPath,
        'readable': hit.hasText,
        'snippet': hit.snippet,
      });
    }
    for (final hit in literal) {
      if (hits.length == limit) break;
      final file = visible[hit.index];
      if (!isCurrent(file) || withIndexedHits.contains(file)) continue;
      sources[file] = null;
      final start = hit.start;
      hits.add({
        'path': file.path,
        'scope': _scope(file),
        'source': start == null ? 'filename' : 'text',
        'offset': ?start,
        'snippet': start == null
            ? OxSearchText.snippet(
                OxWorkspaceDocuments.displayName(file) ?? file.path,
              )
            : hit.snippet,
      });
    }
    return (
      text: jsonEncode({
        'hits': hits,
        if (originalSearchFailed) 'warning': '原件正文索引暂不可用。',
      }),
      sources: List<OxWorkspaceToolSource>.unmodifiable([
        for (final entry in sources.entries)
          (file: entry.key, transcriptRevision: entry.value),
      ]),
    );
  }

  static Future<({String text, OxWorkspaceToolSource source})> readOriginal({
    required Map<String, dynamic> arguments,
    required OxWorkspaceFile file,
    required OxWorkspaceDocumentIndex? index,
    required void Function() checkCurrent,
    required bool Function(OxWorkspaceFile) isCurrent,
  }) async {
    if (!isRelativePath(file.path)) {
      throw const OxToolExecutionError('请使用工作区清单中的相对路径。');
    }
    if (!OxWorkspaceDocumentIndex.supports(file)) {
      throw OxToolExecutionError(
        '该条目仅有原件（${file.original!.byteCount} 字节），没有可读取的文本版本。',
      );
    }
    if (!file.status.usable || !isCurrent(file)) {
      throw const OxToolExecutionError('工作区原件不可读取，请重新检查文件。');
    }
    if (index == null) {
      throw const OxToolExecutionError('当前工作区的原件预览服务尚未就绪。');
    }

    final section = _integer(arguments, 'section', min: 0);
    final page = _integer(arguments, 'page', min: 1);
    final location = _string(arguments, 'location');
    final member = _string(arguments, 'member');
    final cursor = _string(arguments, 'cursor', max: 100);
    final limit =
        _integer(arguments, 'limit', min: 1, max: _maxSections) ??
        _defaultSections;
    final transcriptRevision = index.transcriptRevision(file);
    final OxWorkspaceDocumentPreview preview;
    try {
      preview = await index.preview(file);
    } catch (_) {
      checkCurrent();
      throw const OxToolExecutionError(_unavailable);
    }

    checkCurrent();
    if (!isCurrent(file)) {
      throw const OxToolExecutionError('工作区原件已移除或更改，请重新列出文件。');
    }
    if (transcriptRevision != index.transcriptRevision(file)) {
      throw const OxToolExecutionError(unavailable);
    }
    if (preview.error case final message?) {
      throw OxToolExecutionError(
        message.isEmpty ||
                message.length > 300 ||
                _privateError.hasMatch(message)
            ? _unavailable
            : message,
      );
    }
    if (preview.sections.isEmpty) {
      throw OxToolExecutionError(
        file.displayKind.isTimedMedia ? '原件暂无已保存的字幕或转写正文。' : '原件暂无可读取的正文。',
      );
    }

    final selected = [
      for (final (i, item) in preview.sections.indexed)
        if ((section == null || section == i) &&
            (page == null || page == item.page) &&
            (member == null || member == item.memberPath) &&
            (location == null ||
                location == OxWorkspaceDocumentIndex.sectionLocation(item)))
          (i, item),
    ];
    if (selected.isEmpty) {
      throw const OxToolExecutionError('未找到指定的段、页或位置，请核对检索结果。');
    }
    if (selected.every((entry) => entry.$2.text.trim().isEmpty)) {
      throw const OxToolExecutionError('该位置没有可读取的正文。');
    }

    String readRevision() {
      Digest? digest;
      final input = utf8.encoder.startChunkedConversion(
        sha256.startChunkedConversion(
          ChunkedConversionSink<Digest>.withCallback(
            (values) => digest = values.single,
          ),
        ),
      );
      input.add(
        jsonEncode([
          file.ownerId,
          file.path,
          file.original!.sha256,
          section,
          page,
          member,
          location,
        ]),
      );
      for (final (i, item) in selected) {
        input.add(
          jsonEncode([i, item.page, item.memberPath, item.location, item.text]),
        );
      }
      input.close();
      return digest!.toString();
    }

    late final revision = readRevision();

    var position = 0;
    var offset = 0;
    if (cursor != null) {
      final parts = cursor.split('.');
      final nextPosition = parts.length == 3 ? int.tryParse(parts[1]) : null;
      final nextOffset = parts.length == 3 ? int.tryParse(parts[2]) : null;
      if (nextPosition == null ||
          nextOffset == null ||
          parts.first != revision ||
          nextPosition < 0 ||
          nextPosition >= selected.length ||
          nextOffset < 0 ||
          (nextOffset > 0 &&
              (nextOffset >= selected[nextPosition].$2.text.length ||
                  OxSearchText.codePointBoundary(
                        selected[nextPosition].$2.text,
                        nextOffset,
                      ) !=
                      nextOffset))) {
        throw const OxToolExecutionError(cursorUnavailable);
      }
      position = nextPosition;
      offset = nextOffset;
    }

    var available = _textUnits;
    final sections = <Map<String, Object>>[];
    while (position < selected.length &&
        available > 0 &&
        sections.length < limit) {
      final (i, item) = selected[position];
      final text = item.text;
      final end = OxSearchText.codePointBoundary(
        text,
        math.min(offset + available, text.length),
      );
      if (end == offset && end < text.length) break;
      sections.add({
        'section': i,
        'location': OxWorkspaceDocumentIndex.sectionLocation(item),
        'page': ?item.page,
        'member': ?item.memberPath,
        if (offset != 0) 'text_offset': offset,
        'text': text.substring(offset, end),
      });
      available -= end - offset;
      if (end < text.length) {
        offset = end;
        break;
      }
      position++;
      offset = 0;
    }

    return (
      text: jsonEncode({
        'path': file.path,
        'scope': _scope(file),
        'partial': preview.partial,
        'sections': sections,
        if (position < selected.length)
          'next_cursor': '$revision.$position.$offset',
      }),
      source: (file: file, transcriptRevision: transcriptRevision),
    );
  }

  static int? _integer(
    Map<String, dynamic> args,
    String name, {
    required int min,
    int? max,
  }) {
    final value = args[name];
    if (value == null) return null;
    if (value is int && value >= min && (max == null || value <= max)) {
      return value;
    }
    throw OxToolExecutionError(
      max == null ? '$name 必须为不小于 $min 的整数。' : '$name 必须为 $min 到 $max 的整数。',
    );
  }

  static String? _string(
    Map<String, dynamic> args,
    String name, {
    int max = 2048,
  }) {
    final value = args[name];
    if (value == null) return null;
    if (value is String &&
        value.isNotEmpty &&
        value.length <= max &&
        !value.contains('\u0000')) {
      return value;
    }
    throw OxToolExecutionError('$name 必须为有效的非空字符串。');
  }
}
