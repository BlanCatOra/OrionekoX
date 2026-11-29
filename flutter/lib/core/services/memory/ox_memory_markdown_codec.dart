import 'dart:convert';

import 'ox_memory_deleted_lineages.dart';
import 'ox_memory_record.dart';
import 'ox_memory_dreaming.dart';

/// 记忆 Markdown 的导出和索引重建共用同一套记录格式。
abstract final class OxMemoryMarkdownCodec {
  static const _header = '<!-- OrionekoX memory v2 -->';
  static const _libraryHeader = '<!-- OrionekoX memory library v1 -->';
  static const _libraryFooter = '<!-- End of OrionekoX memory library -->';
  static const _deletionHeader = '<!-- Deleted lineages: ';
  static final _importHeader = RegExp(
    r'^<!-- Applied import: ([a-zA-Z0-9_-]+) -->$',
  );
  static final _legacyLayer = RegExp(r'^L\d+$');

  static String encode(Iterable<OxMemoryRecord> records) {
    if (records.isEmpty) return '';
    final output = StringBuffer()
      ..writeln(_header)
      ..writeln();
    _encodeRecords(output, records, includeAgent: false);
    return output.toString();
  }

  static String encodeLibrary(
    Iterable<OxMemoryRecord> records, {
    String? appliedImportId,
    Map<String, OxDreamingReview> reviews = const {},
    OxDeletedMemoryLineages deleted = const OxDeletedMemoryLineages.empty(),
  }) {
    final output = StringBuffer()..writeln(_libraryHeader);
    if (appliedImportId != null) {
      output.writeln('<!-- Applied import: $appliedImportId -->');
    }
    if (reviews.isNotEmpty) {
      output.writeln('<!-- Dreaming: ${oxEncodeDreaming(reviews)} -->');
    }
    if (!deleted.isEmpty) {
      final payload = base64.encode(utf8.encode(jsonEncode(deleted.toJson())));
      output.writeln('$_deletionHeader$payload -->');
    }
    output.writeln();
    _encodeRecords(output, records, includeAgent: true);
    output.writeln(_libraryFooter);
    return output.toString();
  }

  static void _encodeRecords(
    StringBuffer output,
    Iterable<OxMemoryRecord> records, {
    required bool includeAgent,
  }) {
    for (final record in records) {
      output.writeln('## ${_encodeField(record.id)}');
      if (includeAgent) {
        output.writeln('- Agent: ${_encodeField(record.agentId)}');
      }
      if (record.sourceSession.isNotEmpty) {
        output.writeln('- Source: ${_encodeField(record.sourceSession)}');
      }
      if (record.sourceTurnId.isNotEmpty) {
        output.writeln('- Turn: ${_encodeField(record.sourceTurnId)}');
      }
      if (record.sourceMessageDigest.isNotEmpty) {
        output.writeln('- MessageDigest: ${record.sourceMessageDigest}');
      }
      if (record.updatedAt.isNotEmpty) {
        output.writeln('- Updated: ${_encodeField(record.updatedAt)}');
      }
      if (record.recallPaused) output.writeln('- Recall: paused');
      if (record.section case final section?) {
        output.writeln('- Section: ${section.key}');
      }
      if (record.javaSource != null) {
        output.writeln('- Java: ${jsonEncode(record.javaSource!.toJson())}');
      }
      if (record.dreaming case final provenance?) {
        output.writeln('- Dreaming: ${jsonEncode(provenance.toJson())}');
      }
      if (record.history.isNotEmpty) {
        output.writeln(
          '- History: ${jsonEncode(record.history.map((v) => v.toJson()).toList())}',
        );
      }
      if (record.layerChanges.isNotEmpty) {
        output.writeln('- LayerChanges: ${jsonEncode(record.layerChangesJson)}');
      }
      if (record.lineageAliases.isNotEmpty) {
        output.writeln(
          '- LineageAliases: ${jsonEncode(record.lineageAliasesJson)}',
        );
      }
      output.writeln('- Layer: ${record.layer.key}');
      output.writeln();
      for (final line in record.content.split('\n')) {
        output.writeln('    $line');
      }
      output.writeln();
    }
  }

  static ({
    List<OxMemoryRecord> records,
    String? appliedImportId,
    Map<String, OxDreamingReview> reviews,
    OxDeletedMemoryLineages deleted,
  })
  decodeLibrary(String source, {bool includeDreaming = true}) {
    final normalized = source.startsWith('$_libraryHeader\r\n')
        ? source.replaceAll('\r\n', '\n')
        : source;
    if (!normalized.startsWith('$_libraryHeader\n') ||
        !normalized.endsWith('\n$_libraryFooter\n')) {
      throw const FormatException('记忆文件缺少完整的记录边界');
    }
    final lines = normalized.split('\n');
    return (
      reviews: dreamingFromHeader(lines, include: includeDreaming),
      records: _decodeLines(lines, versioned: true),
      appliedImportId: _importHeader.firstMatch(lines[1])?.group(1),
      deleted: _deletedFromHeader(lines),
    );
  }

  static OxDeletedMemoryLineages _deletedFromHeader(List<String> lines) {
    final headers = lines
        .skip(1)
        .takeWhile((line) => line.isNotEmpty)
        .where((line) => line.startsWith(_deletionHeader))
        .toList();
    if (headers.isEmpty) return const OxDeletedMemoryLineages.empty();
    if (headers.length != 1 ||
        headers.single.length <= _deletionHeader.length + 4 ||
        !headers.single.endsWith(' -->')) {
      throw const FormatException('已删除记忆的标识缺少完整边界。');
    }
    final line = headers.single;
    final payload = line.substring(_deletionHeader.length, line.length - 4);
    return OxDeletedMemoryLineages.fromJson(
      jsonDecode(utf8.decode(base64.decode(payload))),
    );
  }

  /// 读取带缩进正文的记录及旧版单行条目。
  static Map<String, OxDreamingReview> dreamingFromHeader(
    Iterable<String> lines, {
    bool include = true,
  }) {
    final reviewLines = lines
        .skip(1)
        .takeWhile((line) => line.isNotEmpty)
        .where((line) => line.startsWith('<!-- Dreaming: '))
        .toList();
    final reviewLine = reviewLines.firstOrNull;
    if (reviewLines.length > 1 ||
        (reviewLine != null && !reviewLine.endsWith(' -->'))) {
      throw const FormatException('整理进度缺少完整边界。');
    }
    return !include || reviewLine == null
        ? {}
        : oxDecodeDreaming(
            reviewLine.substring(
              '<!-- Dreaming: '.length,
              reviewLine.length - 4,
            ),
          );
  }

  static List<OxMemoryRecord> decode(
    String agentId,
    String source, {
    String fallbackId = '',
    String fallbackSource = '',
  }) {
    final versioned =
        source.startsWith('$_header\n') || source.startsWith('$_header\r\n');
    final lines =
        (!versioned || source.startsWith('$_header\r\n')
                ? source.replaceAll('\r\n', '\n')
                : source)
            .split('\n');
    return _decodeLines(
      lines,
      agentId: agentId,
      versioned: versioned,
      fallbackId: fallbackId,
      fallbackSource: fallbackSource,
    );
  }

  static List<OxMemoryRecord> _decodeLines(
    List<String> lines, {
    String? agentId,
    required bool versioned,
    String fallbackId = '',
    String fallbackSource = '',
  }) {
    final records = <OxMemoryRecord>[];
    final body = <String>[];
    final inline = <(OxMemoryLayer, String)>[];
    var pendingBlankLines = 0;
    var id = versioned ? '' : fallbackId;
    var sourceSession = versioned ? '' : fallbackSource;
    var sourceTurnId = '';
    var sourceMessageDigest = '';
    var updatedAt = '';
    var recallPaused = false;
    OxMemorySection? section;
    List<OxMemoryVersion> history = const [];
    Object? layerChanges;
    OxJavaMemorySource? javaSource;
    OxDreamingProvenance? dreaming;
    List<OxMemoryLineageAlias> lineageAliases = const [];
    var layer = OxMemoryLayer.l1;
    var recordAgent = agentId;
    var hasLayer = false;

    void addRecord(OxMemoryLayer layer, String content) {
      records.add(
        OxMemoryRecord(
          id: id,
          layer: layer,
          content: content,
          sourceSession: sourceSession,
          sourceTurnId: sourceTurnId,
          sourceMessageDigest: sourceMessageDigest,
          agentId: recordAgent!,
          updatedAt: updatedAt,
          recallPaused: recallPaused,
          section: section,
          history: history,
          layerChanges: OxMemoryRecord.decodeLayerChanges(layerChanges, layer),
          javaSource: javaSource,
          dreaming: dreaming,
          lineageAliases: lineageAliases,
        ),
      );
    }

    void flush() {
      if (id.isNotEmpty) {
        if (agentId == null &&
            (recordAgent == null || !hasLayer || body.isEmpty)) {
          throw const FormatException('记忆记录缺少归属、层级或正文');
        }
        for (final (inlineLayer, content) in inline) {
          addRecord(inlineLayer, content);
        }
        final content = body.join('\n');
        if (body.isNotEmpty && (versioned || content.trim().isNotEmpty)) {
          addRecord(layer, content);
        }
      }
      inline.clear();
      body.clear();
      pendingBlankLines = 0;
    }

    for (final raw in lines) {
      if (raw.startsWith('    ')) {
        body.addAll(List<String>.filled(pendingBlankLines, ''));
        body.add(raw.substring(4));
        pendingBlankLines = 0;
        continue;
      }

      final line = raw.trimLeft();
      if (line.startsWith('## ')) {
        flush();
        final heading = line.substring(3).trim();
        id = versioned ? _decodeField(heading) : heading.split(' ').first;
        if (agentId == null && id.isEmpty) {
          throw const FormatException('记忆记录缺少标识');
        }
        sourceSession = versioned ? '' : fallbackSource;
        sourceTurnId = '';
        sourceMessageDigest = '';
        updatedAt = '';
        recallPaused = false;
        section = null;
        history = const [];
        layerChanges = null;
        javaSource = null;
        dreaming = null;
        lineageAliases = const [];
        layer = OxMemoryLayer.l1;
        recordAgent = agentId;
        hasLayer = false;
        continue;
      }
      if (line.isEmpty && !versioned && body.isNotEmpty) {
        // 旧版的正文空行与记录分隔行都未缩进。
        pendingBlankLines++;
        continue;
      }
      if (!line.startsWith('- ')) continue;
      final colon = line.indexOf(':', 2);
      if (colon < 0) continue;
      final key = line.substring(2, colon).trim();
      final rawValue = line.substring(colon + 1).trim();
      final value = versioned ? _decodeField(rawValue) : rawValue;
      switch (key) {
        case 'Agent':
          if (agentId == null) recordAgent = value;
        case 'Source':
          sourceSession = value;
        case 'Turn':
          sourceTurnId = value;
        case 'MessageDigest':
          if (versioned) {
            sourceMessageDigest = OxMemoryRecord.readSourceMessageDigest(value);
          }
        case 'Updated':
          updatedAt = value;
        case 'Recall':
          if (versioned) {
            recallPaused = switch (value) {
              'paused' => true,
              'enabled' => false,
              _ => throw const FormatException('记忆召回状态无效。'),
            };
          }
        case 'Section':
          if (versioned) section = OxMemorySection.read(value);
        case 'Java':
          if (versioned) {
            javaSource = OxJavaMemorySource.decode(jsonDecode(rawValue));
          }
        case 'Dreaming':
          if (versioned) {
            dreaming = OxDreamingProvenance.decode(jsonDecode(rawValue));
          }
        case 'History':
          if (versioned) {
            history = OxMemoryRecord.decodeHistory(jsonDecode(rawValue));
          }
        case 'LayerChanges':
          if (versioned) layerChanges = jsonDecode(rawValue);
        case 'LineageAliases':
          if (versioned) {
            lineageAliases = OxMemoryRecord.decodeLineageAliases(
              jsonDecode(rawValue),
            );
          }
        case 'Layer':
          layer = OxMemoryLayer.fromKey(value);
          hasLayer = layer.key == value;
        default:
          if (!versioned && _legacyLayer.hasMatch(key) && value.isNotEmpty) {
            inline.add((OxMemoryLayer.fromKey(key), value));
          }
      }
    }
    flush();
    return records;
  }

  static String _encodeField(String value) {
    if (value.trim() == value &&
        !value.startsWith('"') &&
        !value.contains('\n') &&
        !value.contains('\r')) {
      return value;
    }
    return jsonEncode(value);
  }

  static String _decodeField(String value) {
    if (value.startsWith('"')) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is String) return decoded;
      } on FormatException {
        return value;
      }
    }
    return value;
  }
}
