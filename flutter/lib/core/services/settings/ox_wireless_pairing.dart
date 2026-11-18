/// 无线调试配对状态。
///
/// 与原生 `OxAdbLevel.Wireless` 一一对应：OFF 表示系统没开无线调试，
/// NOT_PAIRED 表示开了但没配对，PAIRED 表示已配对未连接，
/// CONNECTED 表示已连接。
enum OxWirelessState {
  off('未开启'),
  notPaired('未配对'),
  paired('已配对'),
  connected('已连接');

  const OxWirelessState(this.label);

  /// 可读状态名。
  final String label;

  /// 从持久化键还原；未知值按未配对处理。
  static OxWirelessState fromKey(String? key) {
    switch ((key ?? '').trim().toLowerCase()) {
      case 'off':
        return OxWirelessState.off;
      case 'paired':
        return OxWirelessState.paired;
      case 'connected':
        return OxWirelessState.connected;
      default:
        return OxWirelessState.notPaired;
    }
  }

  /// 持久化键。
  String get key => name;
}

/// 一条无线配对记录。
///
/// 只记录本应用自己的观察结果：用户在系统设置里取消配对时应用不会知道，
/// 因此界面必须说明状态来源，不能让用户以为这是系统权威状态。
class OxWirelessPairingRecord {
  const OxWirelessPairingRecord({
    this.state = OxWirelessState.notPaired,
    this.host = '',
    this.port = 0,
  });

  /// 当前状态。
  final OxWirelessState state;

  /// 配对主机；空串表示没有记录。
  final String host;

  /// 配对端口；0 表示没有记录。
  final int port;

  /// 是否有配对记录。
  bool get hasTarget => host.trim().isNotEmpty;

  /// 目标文本，形如 `host:port`；无记录时为空串。
  String get target => hasTarget ? '$host:$port' : '';

  /// 状态说明；与原生 `OxWirelessPairing.note` 语义一致。
  String get note {
    switch (state) {
      case OxWirelessState.connected:
        return '本应用记录为已连接（$target）。系统层面取消配对时应用不会自动知道。';
      case OxWirelessState.paired:
        return '本应用记录为已配对（$target），尚未建立连接。';
      case OxWirelessState.off:
        return '系统未开启无线调试。到系统设置 › 开发者选项 › 无线调试里开启。';
      case OxWirelessState.notPaired:
        return '还没有配对记录。到系统设置 › 开发者选项 › 无线调试里开启配对，'
            '把配对码填到下面。';
    }
  }

  OxWirelessPairingRecord copyWith({
    OxWirelessState? state,
    String? host,
    int? port,
  }) {
    return OxWirelessPairingRecord(
      state: state ?? this.state,
      host: host ?? this.host,
      port: port ?? this.port,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'state': state.key,
        if (host.isNotEmpty) 'host': host,
        if (port > 0) 'port': port,
      };

  /// 从持久记录还原；字段异常时回退到未配对。
  factory OxWirelessPairingRecord.fromJson(Map<String, dynamic> json) {
    final rawHost = json['host'];
    final rawPort = json['port'];
    return OxWirelessPairingRecord(
      state: OxWirelessState.fromKey(json['state'] as String?),
      host: rawHost is String ? rawHost : '',
      port: rawPort is num ? rawPort.toInt() : 0,
    );
  }
}
