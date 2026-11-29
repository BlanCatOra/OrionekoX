import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import '../chat_features/ox_search_text.dart';
import '../memory/ox_core_memory_receipt.dart';
import '../memory/ox_memory_record.dart';
import 'ox_memory_tool_sources.dart';
import 'ox_local_tool_output.dart';

/// 为模型提供有界摘录，并按当前 Agent 的记录读取同一版原文。
abstract final class OxMemoryToolReader {
  static const _previewSize = 240;
  static const _pageSize = 4096;
  static final _pageSources = Expando<OxMemoryToolSources>();

  static OxLocalToolOutput recent(
    List<OxMemoryRecord> records,
    int limit, {
    required bool Function(OxMemoryRecord) canRead,
  }) {
    final sorted = OxMemoryRecord.newestFirst(records.reversed)
        .where(canRead).take(limit).toList();
    if (sorted.isEmpty) {
      return (text: '当前记忆库为空。', memorySources: null, image: null);
    }
    return (
      image: null,
      memorySources: OxMemoryToolSources.versioned(
        sorted.first.agentId,
        sorted.map(OxCoreMemorySource.capture),
      ),
      text: jsonEncode([
        for (final record in sorted)
          {
            'id': record.id,
            'layer': record.layer.key,
            'content': record.content.length > _previewSize
                ? record.content.substring(
                    0,
                    OxSearchText.codePointBoundary(
                      record.content,
                      _previewSize,
                    ),
                  )
                : record.content,
            'updatedAt': record.updatedAt,
            if (record.content.length > _previewSize) 'truncated': true,
          },
      ]),
    );
  }

  static OxLocalToolOutput page(
    Iterable<OxMemoryRecord> records,
    Map<String, dynamic> args, {
    required bool Function(OxMemoryRecord) canRead,
  }) {
    final id = args['record_id'];
    final layer = args['layer'];
    if (id is! String ||
        id.isEmpty ||
        layer is! String ||
        !OxMemoryLayer.values.any((value) => value.key == layer)) {
      throw const FormatException('请提供搜索结果中的 record_id 和 layer。');
    }
    final record = records
        .where((r) => r.id == id && r.layer.key == layer)
        .firstOrNull;
    if (record == null || !canRead(record)) {
      throw const FormatException('当前 Agent 的记忆库中找不到这条记录。');
    }
    final text = record.content;
    final cursor = args['cursor'];
    final sources = _pageSources[record] ??= OxMemoryToolSources.versioned(
      record.agentId,
      [OxCoreMemorySource.capture(record)],
    );
    String revision() =>
        sha256.convert(utf8.encode(jsonEncode(sources.toJson()))).toString();
    var offset = 0;
    if (cursor != null) {
      if (cursor is! String || cursor.length > 85) {
        throw const FormatException('续读位置无效，请重新读取首页。');
      }
      final parts = cursor.split('.');
      if (parts.length != 2 || parts.first != revision()) {
        throw const FormatException('续读位置与当前记忆版本不符，请重新读取首页。');
      }
      final next = int.tryParse(parts.last);
      if (next == null ||
          next <= 0 ||
          next >= text.length ||
          OxSearchText.codePointBoundary(text, next) != next) {
        throw const FormatException('续读位置无效，请重新读取首页。');
      }
      offset = next;
    }
    final end = OxSearchText.codePointBoundary(
      text,
      math.min(offset + _pageSize, text.length),
    );
    return (
      image: null,
      memorySources: sources,
      text: jsonEncode({
        'id': id,
        'layer': layer,
        'content': text.substring(offset, end),
        if (end < text.length) 'next_cursor': '${revision()}.$end',
      }),
    );
  }
}
