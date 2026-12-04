import 'dart:convert';
import 'dart:isolate';

import 'harness_types.dart';

/// 接续问答中的一份附件。只有原会话的 owner 记录可以携带项目内路径。
class OxHarnessContinuationAttachment {
  const OxHarnessContinuationAttachment._({
    required this.id,
    required this.name,
    required this.kind,
    required this.mime,
    required this.bytes,
    required this.sha256,
    required this.localFile,
  });

  final String id, name, kind, mime, sha256;
  final int bytes;
  final String? localFile;

  static const _maxBytes = 16 * 1024 * 1024;
  static final _digest = RegExp(r'^[0-9a-f]{64}$');
  static final _unsafeName = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u2028\u2029\ud800-\udfff/\\]',
    unicode: true,
  );
  static final _mime = RegExp(r'^[ -~]{1,120}$');
  static final _bridge = RegExp(r'^oxs_[0-9a-f]{16}$');
  static final _extension = RegExp(r'^[a-z0-9]{1,12}$');

  static OxHarnessContinuationAttachment? _read(
    Object? raw, {
    required String? localBridge,
  }) {
    if (raw case {
      'id': final String id,
      'name': final String name,
      'kind': final String kind,
      'mime': final String mime,
      'bytes': final int bytes,
      'sha256': final String sha256,
    }
        when id.length == 64 &&
            _digest.hasMatch(id) &&
            sha256.length == 64 &&
            _digest.hasMatch(sha256) &&
            (kind == 'image' || kind == 'file') &&
            bytes > 0 &&
            bytes <= _maxBytes &&
            _mime.hasMatch(mime) &&
            name.trim().isNotEmpty &&
            name != '.' &&
            name != '..' &&
            name.length <= 4096 &&
            !_unsafeName.hasMatch(name) &&
            utf8.encode(name).length <= 4096) {
      return OxHarnessContinuationAttachment._(
        id: id,
        name: name,
        kind: kind,
        mime: mime,
        bytes: bytes,
        sha256: sha256,
        localFile: _readLocalFile(raw['file'], localBridge, id),
      );
    }
    return null;
  }

  static String? _readLocalFile(Object? raw, String? bridge, String id) {
    if (raw is! String || bridge == null || !_bridge.hasMatch(bridge)) {
      return null;
    }
    final prefix = '.ox-attachments/$bridge/$id/input.';
    if (!raw.startsWith(prefix)) return null;
    return _extension.hasMatch(raw.substring(prefix.length)) ? raw : null;
  }
}

enum OxHarnessContinuationActivityStatus {
  completed,
  failed,
  approved,
  denied,
  expired,
  unconfirmed,
}

/// 从电脑接收的已结束活动，只包含工具名与确认到的结果。
class OxHarnessContinuationActivity {
  const OxHarnessContinuationActivity._(this.toolName, this.status);

  final String? toolName;
  final OxHarnessContinuationActivityStatus status;

  bool get isApproval => toolName == null;

  static final _toolName = RegExp(r'^[A-Za-z0-9_.:-]{1,96}$');
  static final _statuses = {
    for (final status in OxHarnessContinuationActivityStatus.values)
      status.name: status,
  };

  static List<OxHarnessContinuationActivity> read(
    Object? raw, {
    bool confirmedToolsOnly = false,
  }) {
    if (raw is! List) return const [];
    final activity = <OxHarnessContinuationActivity>[];
    for (final row in raw.take(32)) {
      if (row is! Map) continue;
      final status = _statuses[row['status']];
      if (status == null) continue;
      if (confirmedToolsOnly &&
          (row['kind'] != 'tool' ||
              (status != OxHarnessContinuationActivityStatus.completed &&
                  status != OxHarnessContinuationActivityStatus.failed))) {
        continue;
      }
      final name = row['name'];
      switch (row['kind']) {
        case 'tool'
            when name is String &&
                _toolName.matchAsPrefix(name)?.end == name.length &&
                const {
                  OxHarnessContinuationActivityStatus.completed,
                  OxHarnessContinuationActivityStatus.failed,
                  OxHarnessContinuationActivityStatus.unconfirmed,
                }.contains(status):
          activity.add(OxHarnessContinuationActivity._(name, status));
        case 'approval'
            when const {
              OxHarnessContinuationActivityStatus.approved,
              OxHarnessContinuationActivityStatus.denied,
              OxHarnessContinuationActivityStatus.expired,
              OxHarnessContinuationActivityStatus.unconfirmed,
            }.contains(status):
          activity.add(OxHarnessContinuationActivity._(null, status));
      }
    }
    return List.unmodifiable(activity);
  }

  Map<String, String> toJson() => {
    'kind': isApproval ? 'approval' : 'tool',
    'name': ?toolName,
    'status': status.name,
  };
}

/// 在同一原生会话中登记的一轮问答。
class OxHarnessContinuation {
  const OxHarnessContinuation._(
    this.seq,
    this.turnId,
    this.status,
    this.createdAtMs,
    this.finishedAtMs,
    this.userText,
    this.assistantText,
    this.liveView,
    this.attachment,
    this.activity, [
    this.source = 'phone',
  ]);

  final int seq, createdAtMs;
  final int? finishedAtMs;
  final String turnId, status, userText, assistantText, source;
  final String? liveView;
  final OxHarnessContinuationAttachment? attachment;
  final List<OxHarnessContinuationActivity> activity;
  bool get isTerminal => status != 'running';
  bool get isCli => source == 'cli';
}

/// 本机原会话中已经接收过正文的一轮的附件回执。
typedef OxHarnessReceivedAttachment = ({
  int seq,
  String turnId,
  String userDigest,
  OxHarnessContinuationAttachment attachment,
});

class OxHarnessContinuationPage {
  OxHarnessContinuationPage._(
    this._owner,
    this._binding,
    this._digests, {
    required this.bridge,
    required this.nativeSession,
    required this.after,
    required this.retainedAfter,
    required this.nextAfter,
    required this.hasMore,
    required this.supportsSync,
    this.supportsLiveView = false,
    this.localProjectDirectory,
    this.receivedAttachments = const [],
    required this.turns,
  });

  final String bridge, nativeSession;
  final int after, retainedAfter, nextAfter;
  final bool hasMore, supportsSync, supportsLiveView;
  final List<OxHarnessContinuation> turns;
  final List<OxHarnessReceivedAttachment> receivedAttachments;

  /// 本机 Host 的同一会话校验回执中报告的目录。
  final String? localProjectDirectory;
  final String _owner, _binding;
  final Map<String, int> _digests;

  bool get hasGap => retainedAfter > after;
  bool belongsTo(String owner, String binding) =>
      owner == _owner && binding == _binding;

  /// 只接受本页已结束轮次实际留存的正文摘要。
  bool acceptsRows(Map<String, String> rows) {
    final remaining = Map.of(_digests);
    for (final entry in rows.entries) {
      final count = remaining[entry.value] ?? 0;
      if (entry.key.isEmpty || entry.key.length > 1024 || count == 0) {
        return false;
      }
      remaining[entry.value] = count - 1;
    }
    return true;
  }

  factory OxHarnessContinuationPage.unsupported({
    required String owner,
    required String binding,
    required String bridge,
    required String nativeSession,
    required int after,
  }) => OxHarnessContinuationPage._(
    owner,
    binding,
    const {},
    bridge: bridge,
    nativeSession: nativeSession,
    after: after,
    retainedAfter: 0,
    nextAfter: after,
    hasMore: false,
    supportsSync: false,
    turns: const [],
  );

  static const maxCursor = 9007199254740991;
  static const _maxUtcSeconds = 8640000000000;
  static final _turnId = RegExp(r'^[0-9a-f]{32}$');
  static const _statuses = {
    'running',
    'completed',
    'failed',
    'stopped',
    'interrupted',
    'overflow',
  };

  static Future<OxHarnessContinuationPage> decode(
    String raw, {
    required String owner,
    required String binding,
    required String bridge,
    required String nativeSession,
    required String harness,
    required int after,
    String? localProjectDirectory,
  }) => Isolate.run(
    () => OxHarnessContinuationPage.fromJson(
      jsonDecode(raw),
      owner: owner,
      binding: binding,
      bridge: bridge,
      nativeSession: nativeSession,
      harness: harness,
      after: after,
      localProjectDirectory: localProjectDirectory,
    ),
  );

  factory OxHarnessContinuationPage.fromJson(
    Object? json, {
    required String owner,
    required String binding,
    required String bridge,
    required String nativeSession,
    required String harness,
    required int after,
    bool allowSequenceGaps = false,
    String? localProjectDirectory,
  }) {
    if (json is! Map ||
        json['ok'] != true ||
        json['session_id'] != bridge ||
        json['harness'] != harness ||
        (json.containsKey('native_session') &&
            json['native_session'] != nativeSession) ||
        (json.containsKey('after') &&
            (json['after'] is! int || json['after'] != after))) {
      throw OxHarnessException('电脑接续记录的会话或后端不匹配。');
    }
    final retained = json['retained_after'], next = json['next_after'];
    final more = json['has_more'], list = json['continuations'];
    if (after < 0 ||
        after > maxCursor ||
        retained is! int ||
        retained < 0 ||
        retained > maxCursor ||
        next is! int ||
        next < 0 ||
        next > maxCursor ||
        more is! bool ||
        list is! List ||
        list.length > 8) {
      throw OxHarnessException('电脑接续记录的分页信息无效。');
    }
    var cursor = retained > after ? retained : after;
    final ids = <String>{};
    final turns = <OxHarnessContinuation>[];
    final digests = <String, int>{};
    void track(String role, String text) {
      if (text.trim().isEmpty) return;
      final digest = OxHarnessHistoryRow(
        id: '',
        role: role,
        content: text,
      ).digest;
      digests[digest] = (digests[digest] ?? 0) + 1;
    }

    for (final item in list) {
      if (item is! Map) throw OxHarnessException('电脑接续轮次格式无效。');
      final seq = item['seq'], id = item['turn_id'], status = item['status'];
      final created = item['created_at'], finished = item['finished_at'];
      final user = item['user_text'], assistant = item['assistant_text'];
      if (seq is! int ||
          seq <= cursor ||
          (!allowSequenceGaps && seq != cursor + 1) ||
          seq > maxCursor ||
          id is! String ||
          id.length != 32 ||
          !_turnId.hasMatch(id) ||
          !ids.add(id) ||
          status is! String ||
          !_statuses.contains(status) ||
          created is! int ||
          created < 0 ||
          created > _maxUtcSeconds ||
          !item.containsKey('finished_at') ||
          (status == 'running'
              ? finished != null || turns.length != list.length - 1 || more
              : finished is! int ||
                    finished < created ||
                    finished > _maxUtcSeconds) ||
          user is! String ||
          assistant is! String ||
          (status != 'completed' && assistant.isNotEmpty) ||
          !_fitsText(user) ||
          !_fitsText(assistant)) {
        throw OxHarnessException('电脑接续轮次的顺序、状态、时间或正文无效。');
      }
      final view = item['live_view'];
      final liveView = status == 'running' && json['supports_live_view'] == true &&
              view is String && view.length == 12 && RegExp(r'^[A-Z2-7]{12}$').hasMatch(view)
          ? view
          : null;
      final turn = OxHarnessContinuation._(
        seq,
        id,
        status,
        created * 1000,
        finished == null ? null : (finished as int) * 1000,
        user,
        assistant,
        liveView,
        OxHarnessContinuationAttachment._read(
          item['attachment'],
          localBridge: nativeSession.isEmpty ? null : bridge,
        ),
        (status == 'completed' || status == 'failed') &&
                nativeSession.isNotEmpty &&
                (user.isNotEmpty || assistant.isNotEmpty)
            ? OxHarnessContinuationActivity.read(
                item['activity'], confirmedToolsOnly: status == 'failed',
              )
            : const [],
        item['source'] == 'cli' ? 'cli' : 'phone',
      );
      turns.add(turn);
      if (turn.isTerminal) {
        cursor = seq;
        track('user', user);
        track('assistant', assistant);
      }
    }
    if (next != cursor || (more && turns.isEmpty)) {
      throw OxHarnessException('电脑接续记录的下一页游标无效。');
    }
    return OxHarnessContinuationPage._(
      owner,
      binding,
      digests,
      bridge: bridge,
      nativeSession: nativeSession,
      after: after,
      retainedAfter: retained,
      nextAfter: next,
      hasMore: more,
      supportsSync: true,
      supportsLiveView: json['supports_live_view'] == true,
      localProjectDirectory: localProjectDirectory,
      receivedAttachments:
          localProjectDirectory?.startsWith('/') == true &&
              nativeSession.isNotEmpty &&
              !allowSequenceGaps
          ? _readReceivedAttachments(
              json['received_attachments'],
              bridge,
              after,
            )
          : const [],
      turns: List.unmodifiable(turns),
    );
  }

  static bool _fitsText(String text) =>
      text.length <= 512 * 1024 &&
      utf8.encode(jsonEncode(text)).length <= 512 * 1024;

  static List<OxHarnessReceivedAttachment> _readReceivedAttachments(
    Object? raw,
    String bridge,
    int after,
  ) {
    if (raw is! List || raw.length > 32) return const [];
    var previous = 0;
    final ids = <String>{};
    final out = <OxHarnessReceivedAttachment>[];
    for (final item in raw) {
      if (item
          case {
            'seq': final int seq,
            'turn_id': final String id,
            'user_digest': final String digest,
            'attachment': final Object? rawAttachment,
          }
          when seq > previous &&
              seq <= after &&
              id.length == 32 &&
              _turnId.hasMatch(id) &&
              ids.add(id) &&
              digest.length == 64 &&
              OxHarnessContinuationAttachment._digest.hasMatch(digest)) {
        previous = seq;
        final attachment = OxHarnessContinuationAttachment._read(
          rawAttachment,
          localBridge: bridge,
        );
        if (attachment != null) {
          out.add((
            seq: seq,
            turnId: id,
            userDigest: digest,
            attachment: attachment,
          ));
        }
      } else {
        return const [];
      }
    }
    return List.unmodifiable(out);
  }
}
