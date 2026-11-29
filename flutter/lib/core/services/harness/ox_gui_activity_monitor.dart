import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'harness.dart';

enum OxGuiActivitySourceState {
  connecting,
  live,
  offline,
  unavailable,
  unsupported,
}

class OxGuiActivitySource {
  const OxGuiActivitySource({
    required this.agentId,
    required this.shareId,
    required this.title,
    required this.state,
    this.lastSyncedAt,
    this.turns = const [],
  });

  final String agentId, shareId, title;
  final OxGuiActivitySourceState state;
  final DateTime? lastSyncedAt;
  final List<OxGuiActivityTurn> turns;
}

typedef _WatchKey = ({String agentId, String shareId});

class _GuiActivityWatch {
  _GuiActivityWatch(this.key, this.binding, String title)
    : source = OxGuiActivitySource(
        agentId: key.agentId,
        shareId: key.shareId,
        title: title,
        state: OxGuiActivitySourceState.connecting,
      );

  final _WatchKey key;
  final String binding;
  OxGuiActivitySource source;
  OxGuiShare? share;
  DateTime? expiresAt;
  String? revision;
  OxHarnessCall? call;
  Timer? timer;
  int failures = 0;
  bool ended = false;

  void cancel() {
    final pending = call;
    call = null;
    pending?.cancel();
    timer?.cancel();
    timer = null;
  }

  Map<String, String> toJson() => {
    'agentId': key.agentId,
    'shareId': key.shareId,
    'binding': binding,
    'title': source.title,
  };
}

/// 每项关注绑定一个已配对的项目及分享。回执和活动快照仅在内存保留。
class OxGuiActivityMonitor extends ChangeNotifier {
  OxGuiActivityMonitor({
    required this.service,
    required this.configurationOf,
    required this.persist,
    DateTime Function()? clock,
    this.pollWait = const Duration(seconds: 12),
    this.minimumInterval = const Duration(milliseconds: 700),
  }) : _clock = clock ?? DateTime.now;

  final OxHarnessService Function() service;
  final OxHarnessConnectionConfig? Function(String agentId) configurationOf;
  final VoidCallback persist;
  final DateTime Function() _clock;
  final Duration pollWait, minimumInterval;
  final _watches = <_WatchKey, _GuiActivityWatch>{};
  bool _foreground = false, _disposed = false;

  static final _alias = RegExp(r'^oxg_[a-f0-9]{32}$');
  static final _digest = RegExp(r'^[a-f0-9]{64}$');
  static final _receipt = RegExp(r'^[A-Za-z0-9_-]{43}$');

  static String? _binding(OxHarnessConnectionConfig? config) {
    final token = config?.pairedDeviceToken;
    if (config == null || token == null) return null;
    final base = Uri.tryParse(config.normalizedEndpoint);
    if (base == null ||
        !base.hasAuthority ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        (base.scheme != 'http' && base.scheme != 'https')) {
      return null;
    }
    return OxHarnessDigest.sha256Hex(jsonEncode([base.toString(), token]));
  }

  List<OxGuiActivitySource> sourcesFor(String agentId) => [
    for (final row in _watches.values)
      if (row.key.agentId == agentId) row.source,
  ];

  bool follows(
    String agentId,
    OxHarnessConnectionConfig config,
    String shareId,
  ) {
    final pair = _binding(config);
    return pair != null &&
        _watches[(agentId: agentId, shareId: shareId)]?.binding == pair;
  }

  Future<bool> setFollowing(
    String agentId,
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required bool enabled,
    bool Function()? stillCurrent,
  }) async {
    if (_disposed || stillCurrent?.call() == false) return false;
    final key = (agentId: agentId, shareId: share.id);
    final previous = _watches[key];
    final binding = _binding(config);
    if (binding == null || binding != _binding(configurationOf(agentId))) {
      return false;
    }
    if (!enabled) {
      return previous == null ||
          (previous.binding == binding && await remove(agentId, share.id));
    }
    if (!_alias.hasMatch(share.id) ||
        !_receipt.hasMatch(share.receipt) ||
        share.expiresIn <= 0 ||
        share.expiresIn > 900 ||
        share.title.length > 240) {
      return false;
    }
    if (previous?.binding == binding) return true;
    final entry = _GuiActivityWatch(key, binding, share.title)
      ..share = share
      ..expiresAt = _clock().add(Duration(seconds: share.expiresIn));
    _watches[key] = entry;
    try {
      persist();
    } on Exception {
      if (previous == null) {
        _watches.remove(key);
      } else {
        _watches[key] = previous;
      }
      return false;
    }
    previous?.cancel();
    if (_foreground) _schedule(entry, Duration.zero);
    notifyListeners();
    return true;
  }

  Future<bool> remove(String agentId, String shareId) async {
    if (_disposed) return false;
    final key = (agentId: agentId, shareId: shareId);
    final entry = _watches.remove(key);
    if (entry == null) return true;
    try {
      persist();
    } on Exception {
      _watches[key] = entry;
      return false;
    }
    entry.cancel();
    notifyListeners();
    return true;
  }

  List<Map<String, String>> toJson() => [
    for (final entry in _watches.values) entry.toJson(),
  ];

  void restore(Object? data) {
    if (_disposed) return;
    final next = <_WatchKey, _GuiActivityWatch>{};
    if (data is List) {
      for (final raw in data) {
        if (raw
            case {
              'agentId': final String agentId,
              'shareId': final String shareId,
              'binding': final String binding,
              'title': final String title,
            }
            when agentId.isNotEmpty &&
                agentId.length <= 256 &&
                _alias.hasMatch(shareId) &&
                _digest.hasMatch(binding) &&
                title.length <= 240) {
          final key = (agentId: agentId, shareId: shareId);
          final previous = _watches[key];
          next[key] = previous?.binding == binding
              ? previous!
              : _GuiActivityWatch(key, binding, title);
        }
      }
    }
    if (mapEquals(_watches, next)) return;
    for (final entry in _watches.entries) {
      if (!identical(next[entry.key], entry.value)) entry.value.cancel();
    }
    _watches
      ..clear()
      ..addAll(next);
    configurationChanged();
    notifyListeners();
  }

  void configurationChanged() {
    if (_disposed || !_foreground) return;
    for (final entry in _watches.values.toList(growable: false)) {
      if (entry.ended) continue;
      final config = configurationOf(entry.key.agentId);
      if (_binding(config) != entry.binding) {
        entry.cancel();
        entry.share = null;
        entry.revision = null;
        _publish(entry, OxGuiActivitySourceState.unavailable, clearSync: true);
      } else if (entry.timer == null && entry.call == null) {
        _schedule(entry, Duration.zero);
      }
    }
  }

  void setForeground(bool enabled) {
    if (_disposed || _foreground == enabled) return;
    _foreground = enabled;
    if (enabled) {
      configurationChanged();
    } else {
      for (final entry in _watches.values.toList(growable: false)) {
        entry.cancel();
        entry.revision = null;
        if (entry.source.state == OxGuiActivitySourceState.live) {
          _publish(entry, OxGuiActivitySourceState.offline);
        }
      }
    }
  }

  void _schedule(_GuiActivityWatch entry, Duration delay) {
    if (!_foreground ||
        _disposed ||
        entry.ended ||
        !identical(_watches[entry.key], entry)) {
      return;
    }
    entry.timer?.cancel();
    entry.timer = Timer(delay, () {
      entry.timer = null;
      unawaited(_poll(entry));
    });
  }

  Future<void> _poll(_GuiActivityWatch entry) async {
    final config = configurationOf(entry.key.agentId);
    if (!_foreground ||
        _disposed ||
        !identical(_watches[entry.key], entry) ||
        entry.call != null ||
        _binding(config) != entry.binding) {
      return;
    }
    final current = config!;
    final call = OxHarnessCall();
    entry.call = call;
    bool currentCall() =>
        _foreground &&
        !_disposed &&
        identical(_watches[entry.key], entry) &&
        identical(entry.call, call) &&
        _binding(configurationOf(entry.key.agentId)) == entry.binding;

    var delay = minimumInterval;
    try {
      final client = service();
      var share = entry.share;
      if (share == null || entry.expiresAt?.isAfter(_clock()) != true) {
        final shares = await client.listGuiShares(current, call: call);
        if (!currentCall()) return;
        share = shares
            .where((item) => item.id == entry.key.shareId)
            .firstOrNull;
        if (share == null || share.expiresIn == 0) {
          throw const OxGuiShareAccessDenied('共享已结束。');
        }
        entry.share = share;
        entry.expiresAt = _clock().add(Duration(seconds: share.expiresIn));
      }
      final peers = _watches.values.where(
        (watch) => !watch.ended && watch.binding == entry.binding,
      );
      final firstForShare = peers.firstWhere(
        (watch) => watch.key.shareId == entry.key.shareId,
      );
      final allowLongWait =
          peers.length <= 4 && identical(firstForShare, entry);
      final wait = entry.revision != null && allowLongWait
          ? pollWait
          : Duration.zero;
      final update = await client.readGuiActivity(
        current,
        share,
        known: entry.revision,
        wait: wait,
        call: call,
      );
      if (!currentCall()) return;
      final changed = entry.revision != update.revision;
      entry.revision = update.revision;
      entry.failures = 0;
      _publish(
        entry,
        OxGuiActivitySourceState.live,
        title: share.title,
        turns: update.turns,
        syncedAt: _clock(),
        changed: changed,
      );
      if (!allowLongWait) delay = const Duration(seconds: 2);
    } on OxGuiActivityUnsupported {
      if (currentCall()) {
        delay = const Duration(minutes: 1);
        entry.revision = null;
        _publish(entry, OxGuiActivitySourceState.unsupported);
      }
    } on OxGuiShareAccessDenied {
      if (currentCall()) {
        entry.ended = true;
        entry.share = null;
        entry.revision = null;
        _publish(entry, OxGuiActivitySourceState.unavailable, clearSync: true);
      }
    } on Exception {
      if (currentCall()) {
        entry.revision = null;
        delay = Duration(
          seconds: math.min(30, 2 << math.min(entry.failures++, 4)),
        );
        _publish(entry, OxGuiActivitySourceState.offline);
      }
    } finally {
      if (identical(entry.call, call)) {
        final again = currentCall();
        entry.call = null;
        if (again) _schedule(entry, delay);
      }
    }
  }

  void _publish(
    _GuiActivityWatch entry,
    OxGuiActivitySourceState state, {
    String? title,
    List<OxGuiActivityTurn> turns = const [],
    DateTime? syncedAt,
    bool changed = false,
    bool clearSync = false,
  }) {
    final before = entry.source;
    final next = OxGuiActivitySource(
      agentId: before.agentId,
      shareId: before.shareId,
      title: title ?? before.title,
      state: state,
      lastSyncedAt: clearSync ? null : syncedAt ?? before.lastSyncedAt,
      turns: List.unmodifiable(turns),
    );
    entry.source = next;
    int? minute(DateTime? time) => time == null
        ? null
        : time.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute;
    if (changed ||
        before.state != state ||
        before.title != next.title ||
        minute(before.lastSyncedAt) != minute(next.lastSyncedAt)) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final entry in _watches.values) {
      entry.cancel();
    }
    _watches.clear();
    super.dispose();
  }
}
