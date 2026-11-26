/// 首页微应用类型。
///
/// 涵盖桌面微应用目录支持的九类功能卡片。
enum OxHomeAppType {
  terminalPortal('工作空间终端'),
  sessionPortal('会话入口'),
  calendar('日历'),
  countdown('倒数日'),
  weather('天气'),
  todo('待办'),
  note('便签'),
  memoryPortal('记忆入口'),
  desktopPet('桌宠');

  const OxHomeAppType(this.label);

  final String label;

  static OxHomeAppType fromKey(String? key) {
    for (final t in OxHomeAppType.values) {
      if (t.name == key) return t;
    }
    return OxHomeAppType.note;
  }
}

/// 桌宠可交互部位。
enum OxPetPart {
  head('head'),
  leftHand('left_hand'),
  rightHand('right_hand'),
  body('body');

  const OxPetPart(this.wireName);

  /// 与原型 `data-part` 一致的线上名称。
  final String wireName;

  static OxPetPart fromWire(String? wire) {
    for (final p in OxPetPart.values) {
      if (p.wireName == wire) return p;
    }
    return OxPetPart.body;
  }
}

/// 桌宠事件类型。
enum OxPetEventType {
  tap('tap'),
  dragEnd('drag_end');

  const OxPetEventType(this.wireName);

  final String wireName;

  static OxPetEventType fromWire(String? wire) {
    for (final t in OxPetEventType.values) {
      if (t.wireName == wire) return t;
    }
    return OxPetEventType.tap;
  }
}

/// 桌宠事件投递状态。
///
/// 三种状态互斥，且必须如实反映：未连接 Agent 时不能假装已投递。
enum OxPetDeliveryStatus {
  /// 已投递给目标 Agent。
  delivered('已投递给 Agent'),

  /// 想投递但没有连接任何 Agent。
  pendingNoAgent('待处理（未连接 model）'),

  /// 用户关闭了投递，只写本地事件队列。
  localOnly('仅本地记录');

  const OxPetDeliveryStatus(this.label);

  final String label;
}

/// 一张首页微应用卡片。
class OxHomeApp {
  const OxHomeApp({
    required this.id,
    required this.type,
    required this.title,
    this.preset = '',
    this.span = 1,
    this.content = '',
    this.mood = '',
    this.targetDays = 0,
    this.linkedAgentId = '',
    this.deliverToAgent = false,
  });

  final String id;
  final OxHomeAppType type;
  final String title;

  /// 外观预设名；空表示用主题默认。
  final String preset;

  /// 占几列；原型里 1 或 2。
  final int span;

  /// 便签正文；仅 note 有意义。
  final String content;

  /// 桌宠心情文案；仅 desktopPet 有意义。
  final String mood;

  /// 倒数日目标天数；仅 countdown 有意义。
  final int targetDays;

  /// 桌宠绑定的 Agent id；空表示未绑定。
  final String linkedAgentId;

  /// 桌宠事件是否投递给 Agent。
  final bool deliverToAgent;

  /// 新建一张卡片。
  ///
  /// [id] 不传时用「毫秒时间戳 + 递增序号」生成，避免同毫秒撞 id。
  factory OxHomeApp.create({
    required OxHomeAppType type,
    required String title,
    String? id,
    String preset = '',
    int span = 1,
    String content = '',
    String mood = '',
    int targetDays = 0,
  }) {
    return OxHomeApp(
      id: id ?? _nextId(),
      type: type,
      title: title,
      preset: preset,
      span: span,
      content: content,
      mood: mood,
      targetDays: targetDays,
    );
  }

  static int _seq = 0;

  static String _nextId() {
    _seq += 1;
    return 'app_${DateTime.now().millisecondsSinceEpoch}_$_seq';
  }

  OxHomeApp copyWith({
    String? id,
    String? title,
    String? preset,
    int? span,
    String? content,
    String? mood,
    int? targetDays,
    String? linkedAgentId,
    bool? deliverToAgent,
  }) {
    return OxHomeApp(
      id: id ?? this.id,
      type: type,
      title: title ?? this.title,
      preset: preset ?? this.preset,
      span: span ?? this.span,
      content: content ?? this.content,
      mood: mood ?? this.mood,
      targetDays: targetDays ?? this.targetDays,
      linkedAgentId: linkedAgentId ?? this.linkedAgentId,
      deliverToAgent: deliverToAgent ?? this.deliverToAgent,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'title': title,
        'preset': preset,
        'span': span,
        'content': content,
        'mood': mood,
        'targetDays': targetDays,
        'linkedAgentId': linkedAgentId,
        'deliverToAgent': deliverToAgent,
      };

  static OxHomeApp fromJson(Map<String, dynamic> json) {
    return OxHomeApp(
      id: json['id']?.toString() ?? '',
      type: OxHomeAppType.fromKey(json['type']?.toString()),
      title: json['title']?.toString() ?? '',
      preset: json['preset']?.toString() ?? '',
      span: (json['span'] as num?)?.toInt() ?? 1,
      content: json['content']?.toString() ?? '',
      mood: json['mood']?.toString() ?? '',
      targetDays: (json['targetDays'] as num?)?.toInt() ?? 0,
      linkedAgentId: json['linkedAgentId']?.toString() ?? '',
      deliverToAgent: json['deliverToAgent'] == true,
    );
  }
}

/// 一条桌宠交互事件。
class OxPetEvent {
  const OxPetEvent({
    required this.eventId,
    required this.appId,
    required this.type,
    required this.part,
    required this.agentId,
    required this.deliveryStatus,
    required this.timeLabel,
    this.fromX = 0,
    this.fromY = 0,
    this.toX = 0,
    this.toY = 0,
  });

  final String eventId;
  final String appId;
  final OxPetEventType type;
  final OxPetPart part;

  /// 目标 Agent id；空表示没有可投递对象。
  final String agentId;

  final OxPetDeliveryStatus deliveryStatus;

  /// `HH:mm:ss` 形式的时间标签。
  final String timeLabel;

  final int fromX;
  final int fromY;
  final int toX;
  final int toY;

  Map<String, dynamic> toJson() => {
        'eventId': eventId,
        'appId': appId,
        'type': type.wireName,
        'part': part.wireName,
        'agentId': agentId,
        'deliveryStatus': deliveryStatus.name,
        'timeLabel': timeLabel,
        'fromX': fromX,
        'fromY': fromY,
        'toX': toX,
        'toY': toY,
      };

  static OxPetEvent fromJson(Map<String, dynamic> json) {
    final statusName = json['deliveryStatus']?.toString() ?? '';
    var status = OxPetDeliveryStatus.localOnly;
    for (final s in OxPetDeliveryStatus.values) {
      if (s.name == statusName) status = s;
    }
    return OxPetEvent(
      eventId: json['eventId']?.toString() ?? '',
      appId: json['appId']?.toString() ?? '',
      type: OxPetEventType.fromWire(json['type']?.toString()),
      part: OxPetPart.fromWire(json['part']?.toString()),
      agentId: json['agentId']?.toString() ?? '',
      deliveryStatus: status,
      timeLabel: json['timeLabel']?.toString() ?? '',
      fromX: (json['fromX'] as num?)?.toInt() ?? 0,
      fromY: (json['fromY'] as num?)?.toInt() ?? 0,
      toX: (json['toX'] as num?)?.toInt() ?? 0,
      toY: (json['toY'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 首页摘要，只统计真实存在的卡片。
class OxHomeAppsSummary {
  const OxHomeAppsSummary({
    required this.appCount,
    required this.hasWeather,
    required this.hasMemory,
  });

  final int appCount;
  final bool hasWeather;
  final bool hasMemory;
}

/// 首页微应用存储。
///
/// 纯内存 + JSON 序列化，持久化由调用方负责（与 [OxLifeStore] 同模式）。
/// 编辑态与快照都在这里管理，保证「取消」能精确回滚。
class OxHomeAppsStore {
  final List<OxHomeApp> _apps = [];
  final List<OxPetEvent> _petEvents = [];

  List<OxHomeApp>? _snapshot;
  bool _isEditing = false;

  /// 事件队列上限，与原型一致。
  static const int maxPetEvents = 20;

  List<OxHomeApp> get apps => List<OxHomeApp>.unmodifiable(_apps);

  List<OxPetEvent> get petEvents => List<OxPetEvent>.unmodifiable(_petEvents);

  bool get isEditing => _isEditing;

  bool get hasSnapshot => _snapshot != null;

  /// 进入编辑态并记录快照。
  void beginEdit() {
    _snapshot = List<OxHomeApp>.from(_apps);
    _isEditing = true;
  }

  /// 保存编辑：丢弃快照，退出编辑态。
  void saveEdit() {
    _snapshot = null;
    _isEditing = false;
  }

  /// 取消编辑：回滚到快照，退出编辑态。
  void cancelEdit() {
    final snap = _snapshot;
    if (snap != null) {
      _apps
        ..clear()
        ..addAll(snap);
    }
    _snapshot = null;
    _isEditing = false;
  }

  /// 添加一张卡片到末尾。
  void add(OxHomeApp app) {
    _apps.add(app);
  }

  /// 按 id 删除卡片；不存在时是空操作。
  void remove(String id) {
    _apps.removeWhere((a) => a.id == id);
  }

  /// 按 id 原位更新卡片内容、尺寸或标题。
  void updateApp(OxHomeApp updated) {
    final i = _apps.indexWhere((a) => a.id == updated.id);
    if (i < 0) return;
    _apps[i] = updated;
  }

  /// 碰撞换位：把 [from] 位置的卡片移到 [to] 位置。
  ///
  /// 只在编辑态生效——非编辑态拖拽不应改变布局。
  /// 索引越界时夹紧到合法范围，不抛异常。
  void moveTo({required int from, required int to}) {
    if (!_isEditing) return;
    if (_apps.length < 2) return;

    final maxIndex = _apps.length - 1;
    final f = from.clamp(0, maxIndex);
    final t = to.clamp(0, maxIndex);
    if (f == t) return;

    final item = _apps.removeAt(f);
    _apps.insert(t, item);
  }

  /// 给桌宠绑定目标 Agent 与投递开关。
  void linkPetAgent({
    required String appId,
    required String agentId,
    required bool deliver,
  }) {
    final i = _apps.indexWhere((a) => a.id == appId);
    if (i < 0) return;
    _apps[i] = _apps[i].copyWith(
      linkedAgentId: agentId,
      deliverToAgent: deliver,
    );
  }

  /// 记录一条桌宠事件。
  ///
  /// 投递状态如实反映：未绑定 Agent 记 [OxPetDeliveryStatus.pendingNoAgent]，
  /// 关闭投递记 [OxPetDeliveryStatus.localOnly]，两者都不假装已投递。
  OxPetEvent recordPetEvent({
    required String appId,
    required OxPetEventType type,
    required OxPetPart part,
    int fromX = 0,
    int fromY = 0,
    int toX = 0,
    int toY = 0,
  }) {
    final i = _apps.indexWhere((a) => a.id == appId);
    final app = i >= 0 ? _apps[i] : null;

    final agentId = app?.linkedAgentId ?? '';
    final deliver = app?.deliverToAgent ?? false;

    // 判断顺序有意义：没有可投递对象时，无论投递开关如何都如实报「待处理」，
    // 不能因为开关关着就记成「仅本地记录」——那是两件不同的事。
    final OxPetDeliveryStatus status;
    if (agentId.isEmpty) {
      status = OxPetDeliveryStatus.pendingNoAgent;
    } else if (!deliver) {
      status = OxPetDeliveryStatus.localOnly;
    } else {
      status = OxPetDeliveryStatus.delivered;
    }

    final now = DateTime.now();
    final evt = OxPetEvent(
      eventId: 'evt_${now.microsecondsSinceEpoch}',
      appId: appId,
      type: type,
      part: part,
      agentId: agentId,
      deliveryStatus: status,
      timeLabel: '${now.hour.toString().padLeft(2, '0')}:'
          '${now.minute.toString().padLeft(2, '0')}:'
          '${now.second.toString().padLeft(2, '0')}',
      fromX: fromX,
      fromY: fromY,
      toX: toX,
      toY: toY,
    );

    _petEvents.insert(0, evt);
    while (_petEvents.length > maxPetEvents) {
      _petEvents.removeLast();
    }

    if (i >= 0) {
      final partLabel = part == OxPetPart.head ? '摸了摸头' : '互动';
      _apps[i] = _apps[i].copyWith(
        mood: '$partLabel · ${status.label}',
      );
    }

    return evt;
  }

  /// 统计真实存在的卡片，不伪造任何内容。
  OxHomeAppsSummary buildSummary() {
    return OxHomeAppsSummary(
      appCount: _apps.length,
      hasWeather: _apps.any((a) => a.type == OxHomeAppType.weather),
      hasMemory: _apps.any((a) => a.type == OxHomeAppType.memoryPortal),
    );
  }

  /// 编辑中的全局写盘继续使用已保存的布局。
  Map<String, dynamic> toJson() => {
        'apps': (_snapshot ?? _apps).map((a) => a.toJson()).toList(),
        'petEvents': _petEvents.map((e) => e.toJson()).toList(),
      };

  /// 从 JSON 恢复；缺字段按空处理，不抛异常。
  void restore(Map<String, dynamic> json) {
    _apps.clear();
    _petEvents.clear();
    _snapshot = null;
    _isEditing = false;

    final rawApps = json['apps'];
    if (rawApps is List) {
      final ids = <String>{};
      for (final item in rawApps) {
        if (item is! Map) continue;
        final app = OxHomeApp.fromJson(Map<String, dynamic>.from(item));
        var id = app.id;
        while (id.isEmpty || !ids.add(id)) {
          id = OxHomeApp._nextId();
        }
        _apps.add(id == app.id ? app : app.copyWith(id: id));
      }
    }

    final rawEvents = json['petEvents'];
    if (rawEvents is List) {
      for (final item in rawEvents) {
        if (item is Map) {
          _petEvents.add(OxPetEvent.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
  }
}
