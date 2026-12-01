import 'dart:async';

import 'package:flutter/services.dart';

enum OxPhoneDisplayConnection { unavailable, permission, connecting, ready }

enum OxPhoneDisplayOwner { user, agent }

typedef OxPhoneDisplayContacts = ({Offset first, Offset second});
typedef OxPhoneDisplayConversation = ({String agentId, String sessionId});
typedef OxPhoneDisplayAgentGesture = ({
  String sessionId,
  int controlEpoch,
  int foregroundEpoch,
  int operationId,
  String kind,
  String phase,
  List<Offset> points,
});

enum OxPhoneDisplayKey {
  left('左方向键'),
  right('右方向键'),
  up('上方向键'),
  down('下方向键'),
  backspace('退格'),
  enter('回车');

  const OxPhoneDisplayKey(this.label);

  final String label;
}

class OxPhoneDisplayApp {
  const OxPhoneDisplayApp({
    required this.component,
    required this.label,
    this.id,
    this.index = '',
  });

  final String component;
  final String label;
  final String? id;
  final String index;

  String get packageName => component.split('/').first;

  factory OxPhoneDisplayApp._fromPlatform(Object? value) {
    if (value
        case {'component': final String component, 'label': final String label}
        when component.contains('/') && label.isNotEmpty) {
      return OxPhoneDisplayApp(
        component: component,
        label: label,
        id: value['id'] as String?,
        index: value['index'] is String ? value['index'] as String : '',
      );
    }
    throw const FormatException('副屏应用条目格式无效。');
  }
}

class OxPhoneDisplaySession {
  const OxPhoneDisplaySession({
    required this.id,
    required this.displayId,
    required this.width,
    required this.height,
    required this.owner,
    required this.controlEpoch,
    required this.label,
    this.agentId,
    this.chatSessionId,
    this.component,
    this.ownerEpoch,
    this.openedApps = const [],
    this.agentCanSwitchApps = false,
    this.changing = false,
    this.foregroundEpoch,
    this.hasForegroundApp = true,
  });

  final String id;
  final int displayId;
  final int width;
  final int height;
  final OxPhoneDisplayOwner owner;
  final int controlEpoch;
  final String label;
  final String? agentId;
  final String? chatSessionId;
  final String? component;
  final int? ownerEpoch;
  final List<OxPhoneDisplayApp> openedApps;
  final bool agentCanSwitchApps;
  final bool changing;
  final int? foregroundEpoch;
  final bool hasForegroundApp;

  bool get landscape => width > height;

  bool isGrantedTo(OxPhoneDisplayConversation conversation) =>
      owner == OxPhoneDisplayOwner.agent &&
      agentId == conversation.agentId &&
      chatSessionId == conversation.sessionId;

  factory OxPhoneDisplaySession._fromPlatform(Object? value) {
    if (value
        case {
          'id': final String id,
          'displayId': final int displayId,
          'width': final int width,
          'height': final int height,
          'owner': final String owner,
          'controlEpoch': final int controlEpoch,
          'label': final String label,
        }
        when id.isNotEmpty &&
            displayId > 0 &&
            width > 0 &&
            height > 0 &&
            controlEpoch >= 0) {
      final agentId = value['agentId'] as String?;
      final parsedOwner = OxPhoneDisplayOwner.values.byName(owner);
      if (parsedOwner == OxPhoneDisplayOwner.agent &&
          (agentId == null || agentId.isEmpty)) {
        throw const FormatException('副屏接管状态缺少 Agent 标识。');
      }
      return OxPhoneDisplaySession(
        id: id,
        displayId: displayId,
        width: width,
        height: height,
        owner: parsedOwner,
        controlEpoch: controlEpoch,
        label: label,
        agentId: agentId,
        chatSessionId: value['chatSessionId'] as String?,
        component: value['component'] as String?,
        ownerEpoch: value['ownerEpoch'] as int?,
        openedApps: List.unmodifiable(
          (value['openedApps'] as List<Object?>? ?? const []).map(
            OxPhoneDisplayApp._fromPlatform,
          ),
        ),
        agentCanSwitchApps: value['agentCanSwitchApps'] == true,
        changing: value['changing'] == true,
        foregroundEpoch: value['foregroundEpoch'] as int?,
        hasForegroundApp: value['hasForegroundApp'] != false,
      );
    }
    throw const FormatException('副屏会话格式无效。');
  }
}

class OxPhoneDisplayStatus {
  const OxPhoneDisplayStatus({
    required this.supported,
    required this.connection,
    this.session,
    this.message,
    this.textInputAvailable = false,
    this.monitorAvailable = false,
    this.switchAppAvailable = false,
  });

  final bool supported;
  final OxPhoneDisplayConnection connection;
  final OxPhoneDisplaySession? session;
  final String? message;
  final bool textInputAvailable;
  final bool monitorAvailable;
  final bool switchAppAvailable;

  factory OxPhoneDisplayStatus._fromPlatform(Object? value) {
    if (value case {
      'supported': final bool supported,
      'connection': final String connection,
    }) {
      final session = value['session'];
      return OxPhoneDisplayStatus(
        supported: supported,
        connection: OxPhoneDisplayConnection.values.byName(connection),
        session: session == null
            ? null
            : OxPhoneDisplaySession._fromPlatform(session),
        message: value['message'] as String?,
        textInputAvailable: value['textInputAvailable'] == true,
        monitorAvailable: value['monitorAvailable'] == true,
        switchAppAvailable: value['switchAppAvailable'] == true,
      );
    }
    throw const FormatException('副屏连接状态格式无效。');
  }
}

class OxPhoneDisplayService {
  const OxPhoneDisplayService({
    this.channel = const MethodChannel(channelName),
  });

  static const channelName = 'orionekox/secondary_display';
  static const maxTextLength = 512;
  static final _agentGestures =
      StreamController<OxPhoneDisplayAgentGesture>.broadcast();
  static final _shizukuStateChanges = StreamController<void>.broadcast();

  static String? textInputProblem(String text) {
    if (text.isEmpty) return '请输入要送到副屏的文字。';
    if (text.length > maxTextLength * 2 || text.runes.length > maxTextLength) {
      return '一次最多输入 $maxTextLength 个 Unicode 码点。请分段输入。';
    }
    for (final rune in text.runes) {
      if (rune >= 0xD800 && rune <= 0xDFFF) return '文字包含无效的 Unicode 字符。';
      if (rune < 0x20 ||
          rune >= 0x7F && rune <= 0x9F ||
          rune == 0x2028 ||
          rune == 0x2029) {
        return '请输入单行文字。换行或确认可使用副屏回车键。';
      }
    }
    return null;
  }

  final MethodChannel channel;

  Stream<OxPhoneDisplayAgentGesture> get agentGestures => _agentGestures.stream;
  Stream<void> get shizukuStateChanges => _shizukuStateChanges.stream;

  Future<OxPhoneDisplayStatus> status() async {
    try {
      return await _readStatus('status');
    } on MissingPluginException {
      return const OxPhoneDisplayStatus(
        supported: false,
        connection: OxPhoneDisplayConnection.unavailable,
        message: '此设备不支持手机副屏。',
      );
    }
  }

  Future<void> requestPermission() =>
      channel.invokeMethod<void>('requestPermission');

  Future<List<OxPhoneDisplayApp>> listApps() async {
    final apps = await channel.invokeListMethod<Object?>('listApps');
    if (apps == null) throw const FormatException('副屏应用列表格式无效。');
    return List.unmodifiable(apps.map(OxPhoneDisplayApp._fromPlatform));
  }

  Future<Uint8List?> appIcon(String component) async {
    try {
      return await channel.invokeMethod<Uint8List>('appIcon', {'component': component});
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<OxPhoneDisplayStatus> start(String component) =>
      _readStatus('start', {'component': component});

  Future<OxPhoneDisplayStatus> setOwner(
    String sessionId,
    OxPhoneDisplayOwner owner, {
    required int controlEpoch,
    OxPhoneDisplayConversation? conversation,
    bool allowAppSwitch = false,
  }) => _readStatus('setOwner', {
    ..._sessionArguments(sessionId, conversation, controlEpoch: controlEpoch),
    'owner': owner.name,
    if (allowAppSwitch) 'allowAppSwitch': true,
  });

  Future<OxPhoneDisplayStatus> rotate(
    String sessionId, {
    required int controlEpoch,
  }) => _readStatus(
    'rotate',
    _sessionArguments(sessionId, null, controlEpoch: controlEpoch),
  );

  Future<OxPhoneDisplayStatus> switchApp(
    String sessionId, {
    required int controlEpoch,
    required String component,
  }) => _readStatus('switchApp', {
    ..._sessionArguments(sessionId, null, controlEpoch: controlEpoch),
    'component': component,
  });

  Future<OxPhoneDisplayStatus> switchOpenedApp(
    String sessionId, {
    required int controlEpoch,
    required OxPhoneDisplayConversation conversation,
    required String appId,
    int? operationId,
  }) => _readStatus('switchApp', {
    ..._sessionArguments(
      sessionId,
      conversation,
      controlEpoch: controlEpoch,
      operationId: operationId,
    ),
    'appId': appId,
  });

  Future<void> openMonitor(String sessionId) => channel.invokeMethod<void>(
    'openMonitor',
    _sessionArguments(sessionId, null),
  );

  void setPreviewRequestHandler(void Function()? onRequest) {
    channel.setMethodCallHandler(
      onRequest == null
          ? null
          : (call) async {
              if (call.method == 'previewRequested') {
                onRequest();
              } else if (call.method == 'shizukuStateChanged') {
                _shizukuStateChanges.add(null);
              } else if (call.method == 'agentGesture' &&
                  _agentGestures.hasListener) {
                _publishAgentGesture(call.arguments);
              }
            },
    );
  }

  void _publishAgentGesture(Object? value) {
    if (value case {
      'sessionId': final String sessionId,
      'controlEpoch': final int controlEpoch,
      'foregroundEpoch': final int foregroundEpoch,
      'operationId': final int operationId,
      'kind': final String kind,
      'phase': final String phase,
      'points': final List<Object?> coordinates,
    }) {
      final count = switch (kind) {
        'tap' || 'longPress' => 2,
        'swipe' => phase == 'active' ? 2 : 4,
        'pinch' => phase == 'active' && coordinates.length == 2 ? 2 : 4,
        _ => 0,
      };
      if (count == 0 ||
          operationId <= 0 ||
          (phase != 'active' && phase != 'completed' && phase != 'cancelled') ||
          (phase == 'cancelled'
              ? coordinates.isNotEmpty
              : coordinates.length != count) ||
          coordinates.any((v) => v is! num || !v.isFinite || v < 0 || v > 1)) {
        return;
      }
      _agentGestures.add((
        sessionId: sessionId,
        controlEpoch: controlEpoch,
        foregroundEpoch: foregroundEpoch,
        operationId: operationId,
        kind: kind,
        phase: phase,
        points: [
          for (var i = 0; i < coordinates.length; i += 2)
            Offset(
              (coordinates[i] as num).toDouble(),
              (coordinates[i + 1] as num).toDouble(),
            ),
        ],
      ));
    }
  }

  Future<bool> takePendingPreview() async {
    try {
      return await channel.invokeMethod<bool>('takePendingPreview') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<Uint8List?> capture(
    String sessionId, {
    OxPhoneDisplayConversation? conversation,
    int? controlEpoch,
    int? foregroundEpoch,
    int? operationId,
  }) => channel.invokeMethod<Uint8List>(
    'capture',
    _sessionArguments(
      sessionId,
      conversation,
      controlEpoch: controlEpoch,
      foregroundEpoch: foregroundEpoch,
      operationId: operationId,
    ),
  );

  Future<Uint8List?> watchFrame(
    String sessionId, {
    required OxPhoneDisplayConversation conversation,
    required int controlEpoch,
    required Uint8List reference,
    required int waitMillis,
    int? foregroundEpoch,
    int? operationId,
    Rect? region,
  }) => channel.invokeMethod<Uint8List>('watchFrame', {
    ..._sessionArguments(
      sessionId,
      conversation,
      controlEpoch: controlEpoch,
      foregroundEpoch: foregroundEpoch,
      operationId: operationId,
    ),
    'viewFrame': reference,
    'waitMillis': waitMillis,
    if (region != null)
      'watchRegion': [region.left, region.top, region.right, region.bottom],
  });

  Future<Uint8List?> tap(
    String sessionId, {
    required double x,
    required double y,
    OxPhoneDisplayConversation? conversation,
    int? controlEpoch,
    int? foregroundEpoch,
    int? operationId,
    bool observeAfter = false,
    Uint8List? viewFrame,
  }) => channel.invokeMethod<Uint8List>('tap', {
    ..._sessionArguments(
      sessionId,
      conversation,
      controlEpoch: controlEpoch,
      foregroundEpoch: foregroundEpoch,
      operationId: operationId,
      observeAfter: observeAfter,
      viewFrame: viewFrame,
    ),
    'x': x,
    'y': y,
  });

  Future<Uint8List?> longPress(
    String sessionId, {
    required double x,
    required double y,
    required int controlEpoch,
    OxPhoneDisplayConversation? conversation,
    int? foregroundEpoch,
    int? operationId,
    bool observeAfter = false,
    Uint8List? viewFrame,
  }) => channel.invokeMethod<Uint8List>('longPress', {
    ..._sessionArguments(
      sessionId,
      conversation,
      controlEpoch: controlEpoch,
      foregroundEpoch: foregroundEpoch,
      operationId: operationId,
      observeAfter: observeAfter,
      viewFrame: viewFrame,
    ),
    'x': x,
    'y': y,
  });

  Future<Uint8List?> swipe(
    String sessionId, {
    required double x,
    required double y,
    required double toX,
    required double toY,
    OxPhoneDisplayConversation? conversation,
    int? controlEpoch,
    int? foregroundEpoch,
    int? operationId,
    bool observeAfter = false,
    Uint8List? viewFrame,
  }) => channel.invokeMethod<Uint8List>('swipe', {
    ..._sessionArguments(
      sessionId,
      conversation,
      controlEpoch: controlEpoch,
      foregroundEpoch: foregroundEpoch,
      operationId: operationId,
      observeAfter: observeAfter,
      viewFrame: viewFrame,
    ),
    'x': x,
    'y': y,
    'toX': toX,
    'toY': toY,
  });

  Future<Uint8List?> pinch(
    String sessionId, {
    required OxPhoneDisplayContacts from,
    required OxPhoneDisplayContacts to,
    required int controlEpoch,
    OxPhoneDisplayConversation? conversation,
    int? foregroundEpoch,
    int? operationId,
    bool observeAfter = false,
    Uint8List? viewFrame,
  }) => channel.invokeMethod<Uint8List>('pinch', {
    ..._sessionArguments(
      sessionId,
      conversation,
      controlEpoch: controlEpoch,
      foregroundEpoch: foregroundEpoch,
      operationId: operationId,
      observeAfter: observeAfter,
      viewFrame: viewFrame,
    ),
    'from': [from.first.dx, from.first.dy, from.second.dx, from.second.dy],
    'to': [to.first.dx, to.first.dy, to.second.dx, to.second.dy],
  });

  Future<Uint8List?> pressBack(
    String sessionId, {
    OxPhoneDisplayConversation? conversation,
    int? controlEpoch,
    int? foregroundEpoch,
    int? operationId,
    bool observeAfter = false,
  }) => channel.invokeMethod<Uint8List>(
    'pressBack',
    _sessionArguments(
      sessionId,
      conversation,
      controlEpoch: controlEpoch,
      foregroundEpoch: foregroundEpoch,
      operationId: operationId,
      observeAfter: observeAfter,
    ),
  );

  Future<Uint8List?> pressKey(
    String sessionId, {
    required OxPhoneDisplayKey key,
    required int controlEpoch,
    OxPhoneDisplayConversation? conversation,
    int? foregroundEpoch,
    int? operationId,
    bool observeAfter = false,
  }) => channel.invokeMethod<Uint8List>('pressKey', {
    ..._sessionArguments(
      sessionId,
      conversation,
      controlEpoch: controlEpoch,
      foregroundEpoch: foregroundEpoch,
      operationId: operationId,
      observeAfter: observeAfter,
    ),
    'key': key.name,
  });

  Future<Uint8List?> typeText(
    String sessionId, {
    required String text,
    required int controlEpoch,
    OxPhoneDisplayConversation? conversation,
    int? foregroundEpoch,
    int? operationId,
    bool observeAfter = false,
  }) {
    if (textInputProblem(text) case final problem?) {
      throw FormatException(problem);
    }
    return channel.invokeMethod<Uint8List>('typeText', {
      ..._sessionArguments(
        sessionId,
        conversation,
        controlEpoch: controlEpoch,
        foregroundEpoch: foregroundEpoch,
        operationId: operationId,
        observeAfter: observeAfter,
      ),
      'text': text,
    });
  }

  Future<void> cancelOperation(
    String sessionId, {
    required OxPhoneDisplayConversation conversation,
    required int controlEpoch,
    required int operationId,
  }) async {
    try {
      await channel.invokeMethod<void>(
        'cancelOperation',
        _sessionArguments(
          sessionId,
          conversation,
          controlEpoch: controlEpoch,
          operationId: operationId,
        ),
      );
    } on PlatformException {
      // 授权或连接已失效时，副屏服务会结束旧操作。
    } on MissingPluginException {
      // Flutter 引擎正在退出。
    }
  }

  Future<void> stop(String sessionId) =>
      channel.invokeMethod<void>('stop', _sessionArguments(sessionId, null));

  Future<OxPhoneDisplayStatus> _readStatus(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    final value = await channel.invokeMethod<Object?>(method, arguments);
    return OxPhoneDisplayStatus._fromPlatform(value);
  }

  Map<String, Object?> _sessionArguments(
    String sessionId,
    OxPhoneDisplayConversation? conversation, {
    int? controlEpoch,
    int? foregroundEpoch,
    int? operationId,
    bool observeAfter = false,
    Uint8List? viewFrame,
  }) => {
    'sessionId': sessionId,
    if (conversation != null) ...{
      'agentId': conversation.agentId,
      'chatSessionId': conversation.sessionId,
    },
    'controlEpoch': ?controlEpoch,
    'foregroundEpoch': ?foregroundEpoch,
    'operationId': ?operationId,
    if (observeAfter) 'observeAfter': true,
    'viewFrame': ?viewFrame,
  };
}
