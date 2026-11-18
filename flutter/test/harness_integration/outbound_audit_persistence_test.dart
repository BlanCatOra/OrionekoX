import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_outbound_audit_service.dart';

/// 外发审计服务的持久化与读回。
///
/// 审计记录是外发动作的唯一凭据，必须满足：
/// - 写入是原子的：进程中断不留下半截 JSON
/// - 读回是健壮的：文件缺失/为空/损坏都回落内存日志，不抛异常
/// - 往返一致：写进去的记录能完整读回
void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('audit_');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  OxOutboundAuditService build([String name = 'audit.json']) =>
      OxOutboundAuditService(auditFile: File('${dir.path}/$name'));

  Future<OxOutboundAuditRecord> write(
    OxOutboundAuditService s, {
    required String id,
    String auth = 'user-confirmed',
    bool fail = false,
  }) =>
      s.execute(
        recordId: id,
        kind: OxOutboundKind.externalSend,
        target: 'test@example.com',
        authorizationSource: auth,
        payload: '内容 $id',
        simulateFailure: fail,
        failureReason: fail ? '投递失败' : null,
      );

  group('原子写', () {
    test('写入成功后不留临时文件', () async {
      final s = build();
      await write(s, id: 'r1');
      expect(File('${dir.path}/audit.json.tmp').existsSync(), isFalse);
    });

    test('落盘内容是合法 JSON 数组', () async {
      final s = build();
      await write(s, id: 'r1');
      final raw = await File('${dir.path}/audit.json').readAsString();
      expect(jsonDecode(raw), isA<List<dynamic>>());
    });

    test('多条记录按顺序落盘', () async {
      final s = build();
      await write(s, id: 'r1');
      await write(s, id: 'r2');
      await write(s, id: 'r3');

      final raw = await File('${dir.path}/audit.json').readAsString();
      expect((jsonDecode(raw) as List<dynamic>).length, 3);
    });
  });

  group('读回健壮性', () {
    test('正常往返：写进去的记录能读回', () async {
      final s = build();
      await write(s, id: 'r1');
      final back = await s.readBack();
      expect(back.length, 1);
      expect(back.single.recordId, 'r1');
    });

    test('文件不存在时回落内存日志', () async {
      final s = build('missing.json');
      expect(await s.readBack(), isEmpty);
    });

    test('文件为空时回落内存日志，不抛异常', () async {
      final s = build('empty.json');
      await File('${dir.path}/empty.json').writeAsString('   \n ');
      expect(await s.readBack(), isEmpty);
    });

    test('文件是截断 JSON 时回落内存日志，不抛异常', () async {
      final s = build('truncated.json');
      await File('${dir.path}/truncated.json')
          .writeAsString('[{"recordId":"r1"');
      expect(await s.readBack(), isEmpty);
    });

    test('文件是对象而非数组时回落内存日志', () async {
      final s = build('object.json');
      await File('${dir.path}/object.json').writeAsString('{"a":1}');
      expect(await s.readBack(), isEmpty);
    });

    test('数组里混入非对象元素时跳过它们', () async {
      final s = build('mixed.json');
      await File('${dir.path}/mixed.json').writeAsString('[1,"x",null]');
      expect(await s.readBack(), isEmpty);
    });

    test('单条损坏只跳过该条，其余记录仍可读', () async {
      final s = build('partial.json');
      // 先写两条正常记录
      await write(s, id: 'r1');
      await write(s, id: 'r2');

      // 手工插入一条缺字段的坏记录
      final raw = await File('${dir.path}/partial.json').readAsString();
      final list = jsonDecode(raw) as List<dynamic>;
      list.insert(1, <String, dynamic>{'recordId': 'broken'});
      await File('${dir.path}/partial.json').writeAsString(jsonEncode(list));

      final back = await s.readBack();
      expect(back.length, 2, reason: '两条好记录应保留，坏记录被跳过');
      expect(back.map((r) => r.recordId), containsAll(['r1', 'r2']));
    });

    test('时间戳非法的记录被跳过，其余保留', () async {
      final s = build('badtime.json');
      await write(s, id: 'r1');

      final raw = await File('${dir.path}/badtime.json').readAsString();
      final list = jsonDecode(raw) as List<dynamic>;
      final bad = Map<String, dynamic>.from(list.first as Map);
      bad['recordId'] = 'badtime';
      bad['timestamp'] = 'not-a-date';
      list.add(bad);
      await File('${dir.path}/badtime.json').writeAsString(jsonEncode(list));

      final back = await s.readBack();
      expect(back.length, 1);
      expect(back.single.recordId, 'r1');
    });

    test('枚举名非法的记录被跳过，其余保留', () async {
      final s = build('badenum.json');
      await write(s, id: 'r1');

      final raw = await File('${dir.path}/badenum.json').readAsString();
      final list = jsonDecode(raw) as List<dynamic>;
      final bad = Map<String, dynamic>.from(list.first as Map);
      bad['recordId'] = 'badenum';
      bad['kind'] = 'nonexistent_kind';
      list.add(bad);
      await File('${dir.path}/badenum.json').writeAsString(jsonEncode(list));

      final back = await s.readBack();
      expect(back.length, 1);
      expect(back.single.recordId, 'r1');
    });

    test('全部记录都损坏时返回空列表而非抛异常', () async {
      final s = build('allbad.json');
      await File('${dir.path}/allbad.json').writeAsString(
        jsonEncode([
          <String, dynamic>{'recordId': 'x'},
          <String, dynamic>{'recordId': 'y'},
        ]),
      );

      final back = await s.readBack();
      expect(back, isEmpty);
    });

    test('截断文件存在时仍能用内存日志继续记录', () async {
      final s = build('recover.json');
      await write(s, id: 'r1');
      // 模拟上次写入被中断
      await File('${dir.path}/recover.json').writeAsString('[{"recordId"');

      // 读回回落内存
      expect((await s.readBack()).length, 1);

      // 继续记录会重新写出完整文件
      await write(s, id: 'r2');
      final raw = await File('${dir.path}/recover.json').readAsString();
      expect((jsonDecode(raw) as List<dynamic>).length, 2);
    });
  });

  group('状态记录', () {
    test('模拟失败时状态为 failed 且保留原因', () async {
      final s = build();
      final r = await write(s, id: 'r1', fail: true);
      expect(r.status, OxOutboundStatus.failed);
      expect(r.errorReason, '投递失败');
    });

    test('缺少授权来源时阻止外发并标记 pendingAuth', () async {
      final s = build();
      final r = await write(s, id: 'r1', auth: '');
      expect(r.status, OxOutboundStatus.pendingAuth);
      expect(r.errorReason, contains('缺少明确授权来源'));
    });

    test('授权齐全时标记 delivered', () async {
      final s = build();
      final r = await write(s, id: 'r1');
      expect(r.status, OxOutboundStatus.delivered);
    });

    test('pendingAuth 记录同样落盘可读回', () async {
      final s = build();
      await write(s, id: 'r1', auth: '');
      final back = await s.readBack();
      expect(back.single.recordId, 'r1');
      expect(back.single.status, OxOutboundStatus.pendingAuth);
    });
  });
}
