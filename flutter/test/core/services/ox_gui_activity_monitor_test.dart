import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/ox_gui_activity_monitor.dart';

const _alias = 'oxg_11001100110011001100110011001100';
const _other = 'oxg_22002200220022002200220022002200';
const _turn = '01010101010101010101010101010101';
const _running =
    '1111111111111111111111111111111111111111111111111111111111111111';
const _ended =
    '2222222222222222222222222222222222222222222222222222222222222222';
final _now = DateTime.utc(2026, 11, 1, 8);

OxHarnessConnectionConfig _pair(String value) => OxHarnessConnectionConfig(
  harness: 'claude',
  endpoint: 'http://host.example.test:11907',
  token: 'oxdt_${List.filled(43, value).join()}',
);

OxGuiShare _share(String id, {String receipt = 'A'}) => OxGuiShare(
  id: id,
  title: '共享项目',
  harness: 'claude',
  model: '',
  receipt: List.filled(43, receipt).join(),
  after: 0,
  expiresIn: 90,
);

class _Query {
  _Query(this.share, this.call, this.known, this.wait);
  final OxGuiShare share;
  final OxHarnessCall call;
  final String? known;
  final Duration wait;
  final result = Completer<OxGuiActivitySnapshot>();

  void answer(OxGuiActivityStatus status, {String revision = _running}) {
    result.complete(
      OxGuiActivitySnapshot(
        sessionId: share.id,
        revision: revision,
        turns: [
          OxGuiActivityTurn(
            turnId: _turn,
            sequence: 3,
            status: status,
            startedAtMs: _now.millisecondsSinceEpoch,
            updatedAtMs: _now.millisecondsSinceEpoch,
            canApprove: false,
          ),
        ],
      ),
    );
  }
}

class _Host extends OxHarnessService {
  final visits = Queue<_Query>();
  var _waiting = Completer<void>();
  List<OxGuiShare> catalog = [];
  int lists = 0;

  Future<_Query> next() async {
    while (visits.isEmpty) {
      await _waiting.future.timeout(const Duration(seconds: 4));
    }
    return visits.removeFirst();
  }

  @override
  Future<List<OxGuiShare>> listGuiShares(
    OxHarnessConnectionConfig config, {
    OxHarnessCall? call,
  }) async {
    lists++;
    return catalog;
  }

  @override
  Future<OxGuiActivitySnapshot> readGuiActivity(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    String? known,
    Duration wait = Duration.zero,
    OxHarnessCall? call,
  }) {
    final query = _Query(share, call!, known, wait);
    visits.add(query);
    _waiting.complete();
    _waiting = Completer<void>();
    return query.result.future;
  }
}

OxGuiActivityMonitor _watch(
  _Host host,
  Map<String, OxHarnessConnectionConfig> configs, {
  void Function()? persist,
}) => OxGuiActivityMonitor(
  service: () => host,
  configurationOf: (id) => configs[id],
  persist: persist ?? () {},
  clock: () => _now,
  minimumInterval: const Duration(milliseconds: 5),
);

void main() {
  test('活动只在关注的 Agent 更新，同次同步的心跳不重复刷新界面', () async {
    final host = _Host();
    final pair = _pair('a');
    final monitor = _watch(host, {'reader': pair, 'other': pair});
    addTearDown(monitor.dispose);
    var updates = 0;
    monitor.addListener(() => updates++);
    monitor.setForeground(true);
    expect(
      await monitor.setFollowing('reader', pair, _share(_alias), enabled: true),
      isTrue,
    );
    expect(monitor.sourcesFor('other'), isEmpty);
    final first = await host.next();
    expect(first.known, isNull);
    first.answer(OxGuiActivityStatus.running);
    final heartbeat = await host.next();
    expect(heartbeat.known, _running);
    expect(heartbeat.wait, const Duration(seconds: 12));
    expect(monitor.sourcesFor('reader').single.turns.single.turnId, _turn);
    final before = updates;
    heartbeat.answer(OxGuiActivityStatus.running);
    final finished = await host.next();
    expect(updates, before);
    finished.answer(OxGuiActivityStatus.completed, revision: _ended);
    await host.next();
    expect(
      monitor.sourcesFor('reader').single.turns.single.status,
      OxGuiActivityStatus.completed,
    );
    expect(updates, before + 1);
    expect(monitor.sourcesFor('other'), isEmpty);
  });

  test('恢复时重新读取回执，换连接授权会丢弃所有迟到状态', () async {
    final host = _Host()
      ..catalog = [_share(_alias, receipt: 'B'), _share(_other)];
    final pair = _pair('a');
    final configs = {'reader': pair};
    final previous = _watch(host, configs);
    expect(
      await previous.setFollowing(
        'reader',
        pair,
        _share(_alias),
        enabled: true,
      ),
      isTrue,
    );
    final saved = previous.toJson();
    final serialized = jsonEncode(saved);
    expect(serialized, isNot(contains(_share(_alias).receipt)));
    expect(serialized, isNot(contains(pair.token)));
    previous.dispose();

    final monitor = _watch(host, configs);
    addTearDown(monitor.dispose);
    monitor.restore(saved);
    monitor.setForeground(true);
    final reading = await host.next();
    expect(host.lists, 1);
    expect(reading.share.id, _alias);
    expect(reading.share.receipt, _share(_alias, receipt: 'B').receipt);

    configs['reader'] = pair.copyWith(model: 'another-model');
    monitor.configurationChanged();
    expect(reading.call.isCancelled, isFalse);
    configs['reader'] = _pair('c');
    monitor.configurationChanged();
    expect(reading.call.isCancelled, isTrue);
    reading.answer(OxGuiActivityStatus.running);
    await Future<void>.delayed(Duration.zero);
    expect(
      monitor.sourcesFor('reader').single.state,
      OxGuiActivitySourceState.unavailable,
    );
    expect(monitor.sourcesFor('reader').single.turns, isEmpty);
    expect(monitor.follows('reader', configs['reader']!, _alias), isFalse);
  });

  test('到后台立即取消观察，重新打开后确认状态再显示任务', () async {
    final host = _Host();
    final pair = _pair('a');
    final monitor = _watch(host, {'reader': pair});
    addTearDown(monitor.dispose);
    monitor.setForeground(true);
    await monitor.setFollowing('reader', pair, _share(_alias), enabled: true);
    (await host.next()).answer(OxGuiActivityStatus.waitingForApproval);
    final old = await host.next();
    monitor.setForeground(false);
    expect(old.call.isCancelled, isTrue);
    expect(
      monitor.sourcesFor('reader').single.state,
      OxGuiActivitySourceState.offline,
    );
    expect(monitor.sourcesFor('reader').single.lastSyncedAt, _now);
    expect(monitor.sourcesFor('reader').single.turns, isEmpty);
    old.answer(OxGuiActivityStatus.running);

    monitor.setForeground(true);
    final resumed = await host.next();
    expect(resumed.known, isNull);
    expect(monitor.sourcesFor('reader').single.turns, isEmpty);
    resumed.answer(OxGuiActivityStatus.completed, revision: _ended);
    await host.next();
    expect(
      monitor.sourcesFor('reader').single.turns.single.status,
      OxGuiActivityStatus.completed,
    );
    expect(await monitor.remove('reader', _alias), isTrue);
    expect(monitor.toJson(), isEmpty);
    expect(monitor.sourcesFor('reader'), isEmpty);
  });

  testWidgets('撤回后停止读取共享，旧主机仍可等待更新', (tester) async {
    final host = _Host();
    final pair = _pair('a');
    final monitor = _watch(host, {'reader': pair});
    addTearDown(monitor.dispose);
    monitor.setForeground(true);
    await monitor.setFollowing('reader', pair, _share(_alias), enabled: true);
    await monitor.setFollowing('reader', pair, _share(_other), enabled: true);
    await tester.pump(const Duration(milliseconds: 1));
    expect(host.visits, hasLength(2));
    final pending = host.visits.toList();
    host.visits.clear();
    pending
        .singleWhere((item) => item.share.id == _alias)
        .result
        .completeError(const OxGuiActivityUnsupported());
    pending
        .singleWhere((item) => item.share.id == _other)
        .result
        .completeError(const OxGuiShareAccessDenied('共享已结束。'));
    await tester.pump();
    final states = {
      for (final source in monitor.sourcesFor('reader'))
        source.shareId: source.state,
    };
    expect(states, {
      _alias: OxGuiActivitySourceState.unsupported,
      _other: OxGuiActivitySourceState.unavailable,
    });
    await tester.pump(const Duration(seconds: 25));
    expect(host.visits, isEmpty);
    expect(host.lists, 0);
    await tester.pump(const Duration(seconds: 35));
    expect(host.visits.single.share.id, _alias);
    expect(host.lists, 0);
    monitor.setForeground(false);
  });
}
