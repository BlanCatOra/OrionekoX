import 'dart:convert';

import '../attachments/ox_workspace_documents.dart';
import 'ox_core_memory.dart';
import 'ox_memory_store.dart';

typedef _RecordKey = (String, OxMemoryLayer, String);

_RecordKey _key(OxMemoryRecord record) =>
    (record.agentId, record.layer, record.id);

class OxMemoryTrainingExcerpt {
  OxMemoryTrainingExcerpt(this.record, this.text) {
    if (!record.canRecall ||
        text.trim().isEmpty ||
        !record.content.contains(text) ||
        !OxWorkspaceDocuments.canEncodeUtf8(text)) {
      throw const FormatException('请选择记忆正文中的有效片段。');
    }
  }

  final OxMemoryRecord record;
  final String text;

  bool _matches(OxMemoryRecord? current) {
    if (current == null ||
        !current.canRecall ||
        current.currentVersion != record.currentVersion) {
      return false;
    }
    final imported = record.javaSource;
    return imported == null
        ? current.javaSource == null
        : imported.sameSource(current.javaSource);
  }
}

class OxMemoryTrainingSample {
  OxMemoryTrainingSample({
    required String anchor,
    required this.positive,
    this.negative,
  }) : anchor = anchor.trim() {
    if (this.anchor.isEmpty ||
        !OxWorkspaceDocuments.canEncodeUtf8(this.anchor)) {
      throw const FormatException('请输入有效的问法。');
    }
    if (positive.text.trim() == negative?.text.trim()) {
      throw const FormatException('正确片段和易混淆片段需要采用不同的正文。');
    }
  }

  final String anchor;
  final OxMemoryTrainingExcerpt positive;
  final OxMemoryTrainingExcerpt? negative;

  Iterable<OxMemoryTrainingExcerpt> get excerpts sync* {
    yield positive;
    if (negative case final excerpt?) yield excerpt;
  }

  String _line() => jsonEncode({
    'anchor': anchor,
    'positive': positive.text,
    if (negative case final excerpt?) 'negative': excerpt.text,
  });
}

/// 预览与保存共用同一份 JSONL 快照。
class OxMemoryTrainingExport {
  factory OxMemoryTrainingExport(Iterable<OxMemoryTrainingSample> samples) {
    final rows = List<OxMemoryTrainingSample>.unmodifiable(samples);
    if (rows.isEmpty) throw const FormatException('请先添加训练样本。');
    final owner = rows.first.positive.record.agentId;
    if (rows
        .expand((row) => row.excerpts)
        .any((excerpt) => excerpt.record.agentId != owner)) {
      throw const FormatException('一份训练文件只使用同一个 Agent 的记忆。');
    }
    final lines = List<String>.unmodifiable(rows.map((row) => row._line()));
    final content = '${lines.join('\n')}\n';
    OxWorkspaceDocuments.encode(content, bom: false);
    return OxMemoryTrainingExport._(rows, lines, content);
  }

  const OxMemoryTrainingExport._(this.samples, this.lines, this.content);

  static const filename = 'orionekox-memory-training.jsonl';

  final List<OxMemoryTrainingSample> samples;
  final List<String> lines;
  final String content;

  Future<bool> save() =>
      OxWorkspaceDocuments.save(filename, content, bom: false);

  static bool containsExcerpts(
    Iterable<OxMemoryRecord> records,
    Iterable<OxMemoryTrainingExcerpt> excerpts,
  ) {
    final current = {for (final record in records) _key(record): record};
    return excerpts.every(
      (excerpt) => excerpt._matches(current[_key(excerpt.record)]),
    );
  }

  static List<OxMemoryRecord> readRecords({
    required OxMemoryStore store,
    required String agentId,
    Iterable<OxMemoryRecord> Function()? conversationRecords,
    bool Function(OxMemoryRecord)? Function(List<OxMemoryRecord>)? sourceCheck,
    OxDreamingChatSource? Function()? chatSource,
  }) {
    final saved = store.readCurrentRecords(agentId);
    final available = sourceCheck?.call(saved);
    late final review = OxDreamingEvidence.recallCheck(
      saved,
      chatSource: chatSource?.call(),
    );
    bool eligible(OxMemoryRecord record) =>
        record.agentId == agentId &&
        record.canRecall &&
        record.content.trim().isNotEmpty &&
        (record.hasImportedSource ||
            (available?.call(record) ??
                (record.requiresSourceReview
                    ? review(record)
                    : OxCoreMemory.hasSource(record, null))));

    // 已保存的原文或摘要覆盖同一来源的会话投影，保留校订与暂停状态。
    final savedKeys = saved.map(_key).toSet();
    final savedTurns = saved.map(_turn).nonNulls.toSet();
    return OxMemoryRecord.newestFirst([
      ...saved.where(eligible),
      for (final record
          in conversationRecords?.call() ?? const <OxMemoryRecord>[])
        if (!savedKeys.contains(_key(record)) &&
            !savedTurns.contains(_turn(record)) &&
            eligible(record))
          record,
    ]);
  }

  static (OxMemoryLayer, String, String)? _turn(OxMemoryRecord record) {
    if ((record.layer != OxMemoryLayer.l0 &&
            record.layer != OxMemoryLayer.l1) ||
        record.sourceSession.isEmpty ||
        record.hasImportedSource) {
      return null;
    }
    final turn = record.sourceTurnId.isNotEmpty
        ? record.sourceTurnId
        : record.layer == OxMemoryLayer.l0 && record.id.startsWith('l0_')
        ? record.id.substring(3)
        : '';
    return turn.isEmpty ? null : (record.layer, record.sourceSession, turn);
  }
}
