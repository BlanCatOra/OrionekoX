part of 'harness_transport.dart';

enum OxGuiActivityStatus {
  running,
  waitingForApproval,
  stopping,
  completed,
  failed,
  stopped,
}

enum OxGuiApprovalOrigin {
  desktop,
  phone;

  static OxGuiApprovalOrigin? decode(Object? value) => switch (value) {
    'desktop' => desktop,
    'phone' => phone,
    _ => null,
  };
}

class OxGuiActivityTurn {
  const OxGuiActivityTurn({
    required this.turnId,
    required this.sequence,
    required this.status,
    required this.startedAtMs,
    required this.updatedAtMs,
    required this.canApprove,
    this.stage,
    this.approvalOrigin,
  });

  final String turnId;
  final int sequence;
  final OxGuiActivityStatus status;
  final int startedAtMs;
  final int updatedAtMs;
  final bool canApprove;
  final OxAgentTaskStage? stage;
  final OxGuiApprovalOrigin? approvalOrigin;
}

class OxGuiActivitySnapshot {
  const OxGuiActivitySnapshot({
    required this.sessionId,
    required this.revision,
    required this.turns,
  });

  final String sessionId;
  final String revision;
  final List<OxGuiActivityTurn> turns;
}

class OxGuiActivityUnsupported extends OxHarnessException {
  const OxGuiActivityUnsupported() : super('当前主机版本暂不支持查看对话活动。');
}

final _guiActivityRevision = RegExp(r'^[0-9a-f]{64}$');
const _invalidGuiActivity = OxHarnessException('主机返回的对话活动无效。');
const _guiOwnerTurnHeader = 'x-ox-gui-owner-turn';

OxGuiActivitySnapshot _decodeGuiActivity(Object? data, String sessionId) {
  if (data
      case {
        'ok': true,
        'session_id': String returnedId,
        'revision': String revision,
        'turns': List rows,
      }
      when returnedId == sessionId &&
          _guiActivityRevision.hasMatch(revision) &&
          rows.length <= 8) {
    final turns = <OxGuiActivityTurn>[];
    final turnIds = <String>{};
    final sequences = <int>{};
    for (final row in rows) {
      if (row
          case {
            'turn_id': String turnId,
            'sequence': int sequence,
            'status': String wireStatus,
            'started_at_ms': int startedAtMs,
            'updated_at_ms': int updatedAtMs,
            'can_approve': bool canApprove,
          }
          when OxGuiHandoffTransport._validTurnId(turnId) &&
              _validGuiCursor(sequence) &&
              sequence > 0 &&
              startedAtMs > 0 &&
              updatedAtMs >= startedAtMs &&
              updatedAtMs <= 8640000000000000 &&
              turnIds.add(turnId) &&
              sequences.add(sequence)) {
        final status = switch (wireStatus) {
          'running' => OxGuiActivityStatus.running,
          'waiting_for_approval' => OxGuiActivityStatus.waitingForApproval,
          'stopping' => OxGuiActivityStatus.stopping,
          'completed' => OxGuiActivityStatus.completed,
          'failed' => OxGuiActivityStatus.failed,
          'stopped' => OxGuiActivityStatus.stopped,
          _ => throw _invalidGuiActivity,
        };
        if (canApprove && status != OxGuiActivityStatus.waitingForApproval) {
          throw _invalidGuiActivity;
        }
        final stage = status == OxGuiActivityStatus.running
            ? switch (row['stage']) {
                'thinking' => OxAgentTaskStage.thinking,
                'tool' => OxAgentTaskStage.tool,
                'responding' => OxAgentTaskStage.responding,
                _ => null,
              }
            : null;
        turns.add(
          OxGuiActivityTurn(
            turnId: turnId,
            sequence: sequence,
            status: status,
            startedAtMs: startedAtMs,
            updatedAtMs: updatedAtMs,
            canApprove: canApprove,
            stage: stage,
            approvalOrigin: status == OxGuiActivityStatus.waitingForApproval
                ? OxGuiApprovalOrigin.decode(row['approval_origin'])
                : null,
          ),
        );
      } else {
        throw _invalidGuiActivity;
      }
    }
    return OxGuiActivitySnapshot(
      sessionId: sessionId,
      revision: revision,
      turns: List.unmodifiable(turns),
    );
  }
  throw _invalidGuiActivity;
}

extension OxGuiActivityTransport on OxHarnessTransport {
  Future<OxGuiActivitySnapshot> readGuiActivity(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    String? known,
    Duration wait = Duration.zero,
    OxHarnessCall? call,
  }) async {
    call?.throwIfCancelled();
    OxGuiHandoffTransport(this)._checkGuiReceiver(config, share);
    if (known != null && !_guiActivityRevision.hasMatch(known)) {
      throw const OxHarnessException('请刷新共享对话的活动。');
    }
    if (wait.isNegative || wait > const Duration(seconds: 15)) {
      throw const OxHarnessException('等待对话活动的时长无效。');
    }
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client,
        config,
        '/v1/sessions/${share.id}/gui-activity',
        'POST',
        requestReadTimeout + wait,
        body: {
          'receipt': share.receipt,
          'known': ?known,
          if (wait.inMilliseconds > 0) 'wait_ms': wait.inMilliseconds,
        },
        call: call,
        followRedirects: false,
      );
      final status = response.statusCode;
      if (status == HttpStatus.unauthorized || status == HttpStatus.forbidden) {
        throw OxGuiHandoffTransport._guiError(status, '');
      }
      final raw = await _readAll(
        response,
        requestReadTimeout,
        call: call,
        maxBytes: 8192,
        strict: true,
        sizeError: '主机返回的对话活动超过读取上限。',
      );
      call?.throwIfCancelled();
      if (status != HttpStatus.ok) {
        final error = OxGuiHandoffTransport._guiError(status, raw);
        if (error is OxGuiShareAccessDenied) throw error;
        if (status == HttpStatus.notFound &&
            _isLegacyGuiActivityResponse(raw)) {
          throw const OxGuiActivityUnsupported();
        }
        throw error;
      }
      return _decodeGuiActivity(jsonDecode(raw), share.id);
    } on FormatException {
      throw _invalidGuiActivity;
    } on IOException {
      call?.throwIfCancelled();
      throw const OxGuiConnectionInterrupted('无法连接主机，请检查项目共享。');
    } on TimeoutException {
      call?.throwIfCancelled();
      throw const OxGuiConnectionInterrupted('主机响应超时，请重试。');
    } finally {
      client.close(force: true);
    }
  }
}

bool _isLegacyGuiActivityResponse(String raw) {
  try {
    final data = jsonDecode(raw);
    if (data case {'ok': false, 'error': 'not found'}
        when data['code'] == null) {
      return true;
    }
    return false;
  } on FormatException {
    return false;
  }
}
