import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/features/terminal/terminal_models.dart';

/// 终端会话列表的索引边界。
///
/// `closeSession(index)` 与 `activeSession` 都按索引取列表。
/// 外部传入越界索引或列表失配时不应让页面崩。
void main() {
  late TerminalController c;

  setUp(() {
    c = TerminalController();
  });

  tearDown(() {
    c.dispose();
  });

  group('closeSession 索引校验', () {
    test('正常索引可关闭', () {
      final before = c.sessions.length;
      expect(before, greaterThan(1));

      c.closeSession(0);

      expect(c.sessions.length, before - 1);
    });

    test('负数索引被忽略，不抛异常', () {
      final before = c.sessions.length;
      expect(() => c.closeSession(-1), returnsNormally);
      expect(c.sessions.length, before, reason: '越界索引不应改变列表');
    });

    test('超出长度的索引被忽略，不抛异常', () {
      final before = c.sessions.length;
      expect(() => c.closeSession(before + 5), returnsNormally);
      expect(c.sessions.length, before);
    });

    test('极大索引被忽略', () {
      final before = c.sessions.length;
      expect(() => c.closeSession(999999), returnsNormally);
      expect(c.sessions.length, before);
    });

    test('只剩一个会话时任何索引都无效（既有保护）', () {
      while (c.sessions.length > 1) {
        c.closeSession(c.sessions.length - 1);
      }
      expect(c.sessions.length, 1);

      c.closeSession(0);
      expect(c.sessions.length, 1, reason: '最后一个会话应被保留');
    });
  });

  group('activeSession 索引夹紧', () {
    test('正常情况返回当前会话', () {
      expect(c.activeSession, isNotNull);
      expect(c.activeSession.id, c.sessions[c.activeIndex].id);
    });

    test('关闭当前会话后 activeSession 仍有效', () {
      // 先切到最后一个，再关掉它
      c.selectSession(c.sessions.length - 1);
      final last = c.activeIndex;
      c.closeSession(last);

      expect(() => c.activeSession, returnsNormally);
      expect(c.activeSession.id, isNotNull);
    });

    test('反复关闭后 activeSession 始终有效', () {
      while (c.sessions.length > 1) {
        c.closeSession(c.sessions.length - 1);
        expect(() => c.activeSession, returnsNormally);
      }
      expect(c.sessions.length, 1);
      expect(c.activeSession.id, isNotNull);
    });

    test('selectSession 越界被忽略（既有保护）', () {
      final before = c.activeIndex;
      c.selectSession(-1);
      expect(c.activeIndex, before);
      c.selectSession(999);
      expect(c.activeIndex, before);
    });
  });

  group('新建会话', () {
    test('新建后 activeIndex 指向新会话', () {
      final before = c.sessions.length;
      c.createSession();

      expect(c.sessions.length, before + 1);
      expect(c.activeIndex, c.sessions.length - 1);
      expect(() => c.activeSession, returnsNormally);
    });

    test('新建后关闭它，activeSession 回到有效会话', () {
      c.createSession();
      c.closeSession(c.activeIndex);

      expect(() => c.activeSession, returnsNormally);
      expect(c.sessions.length, greaterThan(0));
    });
  });
}
