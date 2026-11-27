import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:orionekox/core/services/agents/ox_waifu_store.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';

enum _Action { add, same, keep, invalidLocal }

class OxWaifuBackupChanged extends FormatException {
  const OxWaifuBackupChanged() : super('本机切句规则已更改，请核对最新预检后再导入。');
}

class OxWaifuBackupReview {
  const OxWaifuBackupReview._(this._actions, this._unavailable, this._names);
  final Map<String, _Action> _actions;
  final Map<String, String> _unavailable, _names;

  int _count(_Action action) =>
      _actions.values.where((v) => v == action).length;
  int get added => _count(_Action.add);
  int get retained => _count(_Action.keep) + _count(_Action.invalidLocal);
  int get unavailable => _unavailable.length;

  bool matches(OxWaifuBackupReview other) =>
      mapEquals(_actions, other._actions) &&
      mapEquals(_unavailable, other._unavailable);

  List<({String id, String name, String result})> get details => [
    for (final entry in _actions.entries)
      (
        id: entry.key,
        name: _names[entry.key] ?? entry.key,
        result: switch (entry.value) {
          _Action.add => '将新增规则文件',
          _Action.same => '本机已有相同规则',
          _Action.keep => '保留本机修订',
          _Action.invalidLocal => '保留本机无法读取或解析的原件',
        },
      ),
    for (final entry in _unavailable.entries)
      (
        id: entry.key,
        name: _names[entry.key] ?? entry.key,
        result: switch (entry.value) {
          'oversize' => '源文件超过 32 KiB，跳过',
          'invalid' => '源文件无效，跳过',
          _ => '源文件无法读取，跳过',
        },
      ),
  ];

  String get summary => [
    '切句规则将新增 $added 份',
    if (_count(_Action.same) > 0) '${_count(_Action.same)} 份与本机相同',
    if (_count(_Action.keep) > 0) '${_count(_Action.keep)} 份保留本机修订',
    if (_count(_Action.invalidLocal) > 0)
      '${_count(_Action.invalidLocal)} 份保留本机无法解析的原件',
    if (_unavailable.containsValue('invalid'))
      '源文件无效 ${_unavailable.values.where((e) => e == 'invalid').length} 份',
    if (_unavailable.containsValue('oversize'))
      '源文件超过 32 KiB ${_unavailable.values.where((e) => e == 'oversize').length} 份',
    if (_unavailable.containsValue('unreadable'))
      '源文件无法读取 ${_unavailable.values.where((e) => e == 'unreadable').length} 份',
  ].join('，');
}

/// 每个 Agent 只携带已经保存的 waifu.md，文件位置由目标设备确定。
class OxBackupWaifu {
  const OxBackupWaifu._(
    this.files,
    this._unavailable, [
    this._names = const {},
  ]);
  static const key = 'waifuRules', pendingKey = 'waifuRulesImportPending';
  final Map<String, String> files, _unavailable, _names;

  static Set<String> _owners(Map data) => {
    if (data['agents'] case final List agents)
      for (final row in agents.whereType<Map>())
        if (row['id'] case final String id when OxWaifuStore.validId(id)) id,
  };

  static bool hasWorkspace(String? statePath) =>
      statePath != null &&
      FileSystemEntity.typeSync(
            '${File(statePath).parent.path}/oxworkspace',
            followLinks: false,
          ) !=
          FileSystemEntityType.notFound;

  static OxBackupWaifu? capture(Map snapshot, OxWaifuStore store) {
    if (snapshot['scope'] == 'settingsOnly') return null;
    final files = <String, String>{}, unavailable = <String, String>{};
    for (final owner in _owners(snapshot['data'] as Map)) {
      try {
        final raw = store.readDocument(owner);
        if (raw == null) continue;
        OxReplyRules.parse(OxWaifuStore.withoutBom(raw));
        files[owner] = raw;
      } on OxWaifuSizeException {
        unavailable[owner] = 'oversize';
      } on FormatException {
        unavailable[owner] = 'invalid';
      } on FileSystemException {
        unavailable[owner] = 'unreadable';
      }
    }
    if (files.isEmpty && unavailable.isEmpty) return null;
    return OxBackupWaifu._(files, unavailable);
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'files': files,
    if (_unavailable.isNotEmpty) 'unavailable': _unavailable,
  };
  static OxBackupWaifu? inspect(Map envelope, Map data) {
    if (!data.containsKey(key)) return null;
    if (envelope['scope'] != 'all' && envelope['scope'] != 'selectedAgent') {
      throw const FormatException('切句规则只适用于全部数据或指定 Agent 备份。');
    }
    final section = data[key];
    const invalid = FormatException('备份中的切句规则清单无效。');
    if (section is! Map ||
        section['version'] != 1 ||
        section['files'] is! Map ||
        section.keys.any(
          (k) => !const {'version', 'files', 'unavailable'}.contains(k),
        ) ||
        (section.containsKey('unavailable') &&
            section['unavailable'] is! Map)) {
      throw invalid;
    }
    final owners = _owners(data),
        files = <String, String>{},
        skipped = <String, String>{};
    if (envelope['scope'] == 'selectedAgent') {
      owners.retainWhere((id) => id == envelope['agentId']);
    }
    for (final e in (section['files'] as Map).entries) {
      final owner = e.key, raw = e.value;
      if (owner is! String || !owners.contains(owner)) {
        throw const FormatException('切句规则不属于备份中的 Agent。');
      }
      if (raw is! String) throw invalid;
      if (raw.length > OxReplyRules.maxBytes ||
          utf8.encode(raw).length > OxReplyRules.maxBytes) {
        throw const OxWaifuSizeException();
      }
      OxReplyRules.parse(OxWaifuStore.withoutBom(raw));
      files[owner] = raw;
    }
    for (final e in (section['unavailable'] as Map? ?? const {}).entries) {
      final owner = e.key, value = e.value;
      if (owner is! String ||
          !owners.contains(owner) ||
          files.containsKey(owner) ||
          value is! String ||
          !const {'invalid', 'oversize', 'unreadable'}.contains(value)) {
        throw invalid;
      }
      skipped[owner] = value;
    }
    final names = <String, String>{
      if (data['agents'] case final List agents)
        for (final row in agents.whereType<Map>())
          if (row case {'id': final String id, 'name': final String name}
              when name.trim().isNotEmpty &&
                  (files.containsKey(id) || skipped.containsKey(id)))
            id: name,
    };
    return OxBackupWaifu._(files, skipped, names);
  }

  OxWaifuBackupReview review(OxWaifuStore store) {
    final actions = <String, _Action>{};
    for (final e in files.entries) {
      try {
        final local = store.readDocument(e.key);
        if (local == null) {
          actions[e.key] = _Action.add;
        } else if (local == e.value) {
          actions[e.key] = _Action.same;
        } else {
          OxReplyRules.parse(OxWaifuStore.withoutBom(local));
          actions[e.key] = _Action.keep;
        }
      } on Exception {
        actions[e.key] = _Action.invalidLocal;
      }
    }
    return OxWaifuBackupReview._(actions, _unavailable, _names);
  }

  void stage(
    Map<String, dynamic> state,
    OxWaifuStore store,
    OxWaifuBackupReview? reviewed,
  ) {
    final current = review(store);
    if (reviewed != null && !reviewed.matches(current)) {
      throw const OxWaifuBackupChanged();
    }
    final additions = {
      for (final e in files.entries)
        if (current._actions[e.key] == _Action.add) e.key: e.value,
    };
    if (additions.isNotEmpty) {
      state[pendingKey] = {'version': 1, 'files': additions};
    }
  }

  static int recover(
    Map state,
    OxWaifuStore store, {
    String? owner,
    void Function(String)? completed,
  }) {
    final pending = state[pendingKey];
    if (pending == null) return 0;
    final archive = inspect(
      const {'scope': 'all'},
      {'agents': state['agents'], key: pending},
    )!;
    var retained = 0;
    for (final e in archive.files.entries) {
      if (owner != null && e.key != owner) continue;
      if (!store.installIfMissing(e.key, e.value)) retained++;
      completed?.call(e.key);
    }
    return retained;
  }
}
