import 'ox_companion_art.dart';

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
  desktopPet('陪伴');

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
  hold('hold'),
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

enum OxPetDeliveryStatus {
  recorded('已记录'),
  sending('发送中'),
  awaitingApproval('待审批'),
  delivered('已送达'),
  failed('发送失败'),
  unconfirmed('发送未确认'),
  pendingNoAgent('未绑定 Agent'),
  localOnly('仅本地记录');

  const OxPetDeliveryStatus(this.label);
  final String label;
}

/// 只在本次运行和当前绑定内有效。撤回后旧手势与待审批调用一同失效。
class OxPetBinding {
  OxPetBinding._(this.appId, this.agentId);
  final String appId;
  final String agentId;
  bool _active = true;
  bool get active => _active;
  void Function()? onRevoked;

  void _revoke() {
    _active = false;
    final cancel = onRevoked;
    onRevoked = null;
    cancel?.call();
  }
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
    this.petProvider = '',
    this.petInteractionCount = 0,
    this.petCountPartial = false,
    this.regions = const [],
    this.portraitVersion = 0,
  });

  final String id;
  final OxHomeAppType type;
  final String title;
  final List<OxCompanionRegion> regions;
  final int portraitVersion;

  String get displayTitle => type == OxHomeAppType.desktopPet &&
      (title.trim().isEmpty || const {'桌宠', '自定义桌宠', '奶牛猫桌宠'}.contains(title))
      ? '陪伴' : title;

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
  final String petProvider;
  final int? petInteractionCount;
  final bool petCountPartial;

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
    String? petProvider,
    int? petInteractionCount,
    bool? petCountPartial,
    List<OxCompanionRegion>? regions,
    int? portraitVersion,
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
      petProvider: petProvider ?? this.petProvider,
      petInteractionCount: petInteractionCount ?? this.petInteractionCount,
      petCountPartial: petCountPartial ?? this.petCountPartial,
      regions: regions ?? this.regions,
      portraitVersion: portraitVersion ?? this.portraitVersion,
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
    if (petProvider.isNotEmpty) 'petProvider': petProvider,
    if (type == OxHomeAppType.desktopPet)
      'petInteractionCount': petInteractionCount,
    if (petCountPartial) 'petCountPartial': true,
    if (regions.isNotEmpty) 'regions': regions.map((r) => r.toJson()).toList(),
    if (portraitVersion != 0) 'portraitVersion': portraitVersion,
  };

  static OxHomeApp fromJson(Map<String, dynamic> json) {
    return OxHomeApp(
      id: json['id']?.toString() ?? '',
      petProvider: json['petProvider'] is String ? json['petProvider'] as String : '',
      type: OxHomeAppType.fromKey(json['type']?.toString()),
      regions: OxCompanionRegion.restore(json['regions']),
      portraitVersion: switch (json['portraitVersion']) {
        int version when version >= 0 => version,
        _ => 0,
      },
      title: json['title']?.toString() ?? '',
      preset: json['preset']?.toString() ?? '',
      span: (json['span'] as num?)?.toInt() ?? 1,
      content: json['content']?.toString() ?? '',
      mood: json['mood']?.toString() ?? '',
      targetDays: (json['targetDays'] as num?)?.toInt() ?? 0,
      linkedAgentId: json['linkedAgentId']?.toString() ?? '',
      deliverToAgent: json['deliverToAgent'] == true,
      petInteractionCount: switch (json['petInteractionCount']) {
        int n when n >= 0 => n,
        _ => null,
      },
      petCountPartial: json['petCountPartial'] == true,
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
    this.binding,
    this.deliveryNote = '',
    this.region = '',
    this.relative = false,
    this.portraitVersion = 0,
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
  final OxPetBinding? binding;
  final String deliveryNote;
  final String region;
  final bool relative;
  final int portraitVersion;

  String get action {
    if (region.isEmpty && relative) {
      return switch (type) {
        OxPetEventType.hold => '按住了形象',
        OxPetEventType.dragEnd => '轻抚了形象',
        OxPetEventType.tap => '轻触了形象',
      };
    }
    final place = region.isNotEmpty ? region : switch (part) {
      OxPetPart.head => '头',
      OxPetPart.leftHand => '左手',
      OxPetPart.rightHand => '右手',
      OxPetPart.body => '身体',
    };
    return switch (type) {
      OxPetEventType.hold => '轻轻按住了$place',
      OxPetEventType.dragEnd => relative ? '轻抚了$place' : '拖动了形象',
      OxPetEventType.tap => region.isEmpty && part == OxPetPart.head ? '摸了摸头' : '碰了碰$place',
    };
  }

  OxPetEvent withStatus(OxPetDeliveryStatus status, [String note = '']) =>
      OxPetEvent(
        eventId: eventId,
        appId: appId,
        type: type,
        part: part,
        agentId: agentId,
        deliveryStatus: status,
        timeLabel: timeLabel,
        deliveryNote: note,
        region: region,
        relative: relative,
        portraitVersion: portraitVersion,
        fromX: fromX,
        fromY: fromY,
        toX: toX,
        toY: toY,
      );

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
    if (region.isNotEmpty) 'region': region,
    if (relative) 'coordinateSpace': 'artwork_1000',
    if (portraitVersion != 0) 'portraitVersion': portraitVersion,
    'agentId': agentId,
    'deliveryStatus': deliveryStatus.name,
    if (deliveryNote.isNotEmpty) 'deliveryNote': deliveryNote,
    if (deliveryStatus == OxPetDeliveryStatus.delivered) 'acknowledged': true,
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
    if (status == OxPetDeliveryStatus.sending || status == OxPetDeliveryStatus.awaitingApproval ||
        (status == OxPetDeliveryStatus.delivered &&
            json['acknowledged'] != true)) {
      status = OxPetDeliveryStatus.unconfirmed;
    }
    return OxPetEvent(
      eventId: json['eventId']?.toString() ?? '',
      appId: json['appId']?.toString() ?? '',
      type: OxPetEventType.fromWire(json['type']?.toString()),
      part: OxPetPart.fromWire(json['part']?.toString()),
      region: json['region'] is String ? json['region'] as String : '',
      relative: json['coordinateSpace'] == 'artwork_1000',
      portraitVersion: switch (json['portraitVersion']) {
        int version when version >= 0 => version,
        _ => 0,
      },
      agentId: json['agentId']?.toString() ?? '',
      deliveryStatus: status,
      deliveryNote: json['deliveryNote']?.toString() ?? '',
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
  final _bindings = <String, OxPetBinding>{};

  final _replacedPhotos = <String>{};

  void _retirePhoto(String content) {
    if (content.startsWith('image:')) _replacedPhotos.add(content.substring(6));
  }

  Iterable<String> takeUnusedPhotos() {
    if (_isEditing) return const [];
    final live = _apps.where((a) => a.type == OxHomeAppType.desktopPet)
        .map((a) => a.content).toSet();
    final unused = _replacedPhotos.where((path) => !live.contains('image:$path')).toList();
    _replacedPhotos.clear();
    return unused;
  }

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
      for (final id in _bindings.keys.toList()) {
        final saved = snap.where((a) => a.id == id).firstOrNull;
        if (saved == null ||
            !saved.deliverToAgent ||
            saved.linkedAgentId != _bindings[id]!.agentId) {
          _bindings.remove(id)?._revoke();
        }
      }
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
    for (final app in _apps.where((a) => a.id == id && a.type == OxHomeAppType.desktopPet)) {
      _retirePhoto(app.content);
    }
    _apps.removeWhere((a) => a.id == id);
    _bindings.remove(id)?._revoke();
  }

  /// 按 id 原位更新卡片内容、尺寸或标题。
  void updateApp(OxHomeApp updated) {
    final i = _apps.indexWhere((a) => a.id == updated.id);
    if (i < 0) return;
    final old = _apps[i];
    if (old.type == OxHomeAppType.desktopPet && old.content != updated.content) _retirePhoto(old.content);
    _apps[i] = updated;
    if (old.linkedAgentId != updated.linkedAgentId ||
        old.deliverToAgent != updated.deliverToAgent ||
        old.petProvider != updated.petProvider ||
        old.portraitVersion != updated.portraitVersion ||
        updated.type != old.type) {
      _bindings.remove(updated.id)?._revoke();
    }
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
    updateApp(
      _apps[i].copyWith(linkedAgentId: agentId, deliverToAgent: deliver,
        petProvider: _apps[i].linkedAgentId == agentId ? _apps[i].petProvider : ''),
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
    String region = '',
    bool relative = false,
    int fromX = 0,
    int fromY = 0,
    int toX = 0,
    int toY = 0,
  }) {
    final i = _apps.indexWhere((a) => a.id == appId);
    final app = i >= 0 ? _apps[i] : null;

    final agentId = app?.linkedAgentId ?? '';
    final deliver = app?.deliverToAgent ?? false;

    final OxPetDeliveryStatus status;
    if (agentId.isEmpty) {
      status = OxPetDeliveryStatus.pendingNoAgent;
    } else if (!deliver) {
      status = OxPetDeliveryStatus.localOnly;
    } else {
      status = OxPetDeliveryStatus.recorded;
    }

    final now = DateTime.now();
    final evt = OxPetEvent(
      eventId: 'evt_${now.microsecondsSinceEpoch}_${++_eventSequence}',
      binding:
          status == OxPetDeliveryStatus.recorded &&
              app?.type == OxHomeAppType.desktopPet
          ? _bindings.putIfAbsent(appId, () => OxPetBinding._(appId, agentId))
          : null,
      appId: appId,
      type: type,
      part: part,
      region: region,
      relative: relative,
      portraitVersion: app?.portraitVersion ?? 0,
      agentId: agentId,
      deliveryStatus: status,
      timeLabel:
          '${now.hour.toString().padLeft(2, '0')}:'
          '${now.minute.toString().padLeft(2, '0')}:'
          '${now.second.toString().padLeft(2, '0')}',
      fromX: fromX,
      fromY: fromY,
      toX: toX,
      toY: toY,
    );

    final previous = eventsFor(appId).firstOrNull;
    _petEvents.insert(0, evt);
    while (_petEvents.length > maxPetEvents) {
      final oldestFinished = _petEvents.lastIndexWhere(
        (event) =>
            event.deliveryStatus != OxPetDeliveryStatus.sending &&
            event.deliveryStatus != OxPetDeliveryStatus.awaitingApproval,
      );
      _petEvents.removeAt(oldestFinished < 0 ? _petEvents.length - 1 : oldestFinished);
    }

    if (i >= 0) {
      final old = _apps[i];
      _apps[i] = old.copyWith(
        mood: old.mood.isEmpty || old.mood == previous?.action
            ? evt.action
            : old.mood,
        petInteractionCount: (old.petInteractionCount ?? 0) + 1,
      );
    }

    return evt;
  }

  static int _eventSequence = 0;
  static final _legacyGestureMood = RegExp(
    r'^(摸了摸头|互动) · (已投递给 Agent|仅本地记录|待处理（未连接 model）)$',
  );

  Iterable<OxPetEvent> eventsFor(String appId) =>
      _petEvents.where((event) => event.appId == appId);

  /// 消耗本次手势。磁盘恢复、重复分发和旧绑定均没有发送资格。
  OxPetBinding? beginPetDelivery(OxPetEvent event) {
    final binding = event.binding;
    if (binding == null ||
        !binding.active ||
        !identical(_bindings[event.appId], binding)) {
      return null;
    }
    final index = _petEvents.indexWhere((row) => identical(row, event));
    if (index < 0) return null;
    _petEvents[index] = event.withStatus(OxPetDeliveryStatus.sending);
    return binding;
  }

  void finishPetDelivery(
    OxPetEvent event,
    OxPetDeliveryStatus status, [
    String note = '',
  ]) {
    final index = _petEvents.indexWhere(
      (row) => row.eventId == event.eventId && row.appId == event.appId,
    );
    if (index >= 0 &&
        const {OxPetDeliveryStatus.sending, OxPetDeliveryStatus.awaitingApproval}.contains(_petEvents[index].deliveryStatus)) {
      _petEvents[index] = event.withStatus(status, note);
    }
  }

  void revokeUnavailablePetBindings(bool Function(String, String) available) {
    for (final b
        in _bindings.values.where((b) => !available(b.agentId, b.appId)).toList()) {
      _bindings.remove(b.appId)?._revoke();
    }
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
    final old = _bindings.values.toList();
    _bindings.clear();
    for (final binding in old) {
      binding._revoke();
    }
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
    // 旧数据只保留最近二十条详情；已满时，按仍可查证的数量给出下限。
    for (var i = 0; i < _apps.length; i++) {
      final app = _apps[i];
      if (app.type != OxHomeAppType.desktopPet ||
          app.petInteractionCount != null) {
        continue;
      }
      final rows = eventsFor(app.id);
      _apps[i] = app.copyWith(
        petInteractionCount: rows.length,
        petCountPartial: _petEvents.length >= maxPetEvents,
        mood: _legacyGestureMood.hasMatch(app.mood)
            ? rows.firstOrNull?.action ?? ''
            : app.mood,
      );
    }
  }
}
