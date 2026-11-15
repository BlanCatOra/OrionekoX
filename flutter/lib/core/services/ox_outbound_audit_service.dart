import 'dart:convert';
import 'dart:io';

enum OxOutboundKind { draft, inAppDelivery, reminder, scheduled, externalSend }

enum OxOutboundStatus { pendingAuth, authorized, delivered, failed, cancelled }

class OxOutboundAuditRecord {
  const OxOutboundAuditRecord({
    required this.recordId,
    required this.kind,
    required this.target,
    required this.authorizationSource,
    required this.timestamp,
    required this.status,
    required this.payload,
    this.errorReason,
    this.isTestTarget = false,
  });

  final String recordId;
  final OxOutboundKind kind;
  final String target;
  final String authorizationSource;
  final DateTime timestamp;
  final OxOutboundStatus status;
  final String payload;
  final String? errorReason;
  final bool isTestTarget;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'recordId': recordId,
        'kind': kind.name,
        'target': target,
        'authorizationSource': authorizationSource,
        'timestamp': timestamp.toIso8601String(),
        'status': status.name,
        'payload': payload,
        'errorReason': errorReason,
        'isTestTarget': isTestTarget,
      };

  static OxOutboundAuditRecord fromJson(Map<String, dynamic> json) {
    return OxOutboundAuditRecord(
      recordId: json['recordId'] as String,
      kind: OxOutboundKind.values.byName(json['kind'] as String),
      target: json['target'] as String,
      authorizationSource: json['authorizationSource'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String),
      status: OxOutboundStatus.values.byName(json['status'] as String),
      payload: json['payload'] as String,
      errorReason: json['errorReason'] as String?,
      isTestTarget: (json['isTestTarget'] as bool?) ?? false,
    );
  }
}

/// 主动与外发审计服务：
/// 区分草稿、应用内送达、提醒、定时与对外发送五类动作，记录授权来源并以落盘回读确认。
class OxOutboundAuditService {
  OxOutboundAuditService({this.auditFile});

  final File? auditFile;
  final List<OxOutboundAuditRecord> _memoryLog = <OxOutboundAuditRecord>[];

  bool _requiresExplicitAuth(OxOutboundKind kind) {
    return kind == OxOutboundKind.externalSend ||
        kind == OxOutboundKind.scheduled ||
        kind == OxOutboundKind.reminder;
  }

  Future<OxOutboundAuditRecord> execute({
    required String recordId,
    required OxOutboundKind kind,
    required String target,
    required String authorizationSource,
    required String payload,
    bool isTestTarget = false,
    bool simulateFailure = false,
    String? failureReason,
  }) async {
    final now = DateTime.now();
    late final OxOutboundAuditRecord record;

    if (_requiresExplicitAuth(kind) && authorizationSource.trim().isEmpty) {
      record = OxOutboundAuditRecord(
        recordId: recordId,
        kind: kind,
        target: target,
        authorizationSource: authorizationSource,
        timestamp: now,
        status: OxOutboundStatus.pendingAuth,
        payload: payload,
        errorReason: '缺少明确授权来源，已保留原稿并阻止外发',
        isTestTarget: isTestTarget,
      );
    } else if (simulateFailure) {
      record = OxOutboundAuditRecord(
        recordId: recordId,
        kind: kind,
        target: target,
        authorizationSource: authorizationSource,
        timestamp: now,
        status: OxOutboundStatus.failed,
        payload: payload,
        errorReason: failureReason ?? '投递失败，已保留原稿',
        isTestTarget: isTestTarget,
      );
    } else {
      record = OxOutboundAuditRecord(
        recordId: recordId,
        kind: kind,
        target: target,
        authorizationSource: authorizationSource,
        timestamp: now,
        status: OxOutboundStatus.delivered,
        payload: payload,
        isTestTarget: isTestTarget,
      );
    }

    _memoryLog.add(record);
    await _persist();
    return record;
  }

  Future<void> _persist() async {
    final file = auditFile;
    if (file == null) return;
    await file.parent.create(recursive: true);
    final encoded = jsonEncode(_memoryLog.map((e) => e.toJson()).toList());
    await file.writeAsString(encoded, flush: true);
  }

  Future<List<OxOutboundAuditRecord>> readBack() async {
    final file = auditFile;
    if (file == null || !await file.exists()) {
      return List<OxOutboundAuditRecord>.unmodifiable(_memoryLog);
    }
    final raw = await file.readAsString();
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => OxOutboundAuditRecord.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
