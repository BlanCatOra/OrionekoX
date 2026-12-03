import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  test('local dates at midnight and year boundaries', () {
    final time = DateTime(2026, 6, 5, 21, 9, 3, 7).millisecondsSinceEpoch;
    expect(oxChatTime(time, now: DateTime(2026, 6, 5)), '21:09');
    expect(oxChatTime(time, now: DateTime(2026, 6, 6)), '06-05 21:09');
    expect(oxChatTime(time, now: DateTime(2027)), '2026-06-05 21:09');
    expect(oxChatTime(time, detailed: true), '2026-06-05 21:09:03.007');
    expect(oxChatTime(0, fallback: '刚刚'), '');
    expect(oxChatTime(0, fallback: '19:31'), '19:31');
  });

  test('persisted message time takes priority over stale labels', () {
    final time = DateTime(2025, 1, 1, 1, 9).millisecondsSinceEpoch;
    final record = OxChatMessage(
      id: 'one', text: 'text', isUser: true, createdAtMs: time,
      timestampLabel: '刚刚',
    ).toJson();
    expect(OxChatMessage.fromJson(record).timestampLabel, endsWith('01:09'));
    record.remove('createdAtMs');
    expect(OxChatMessage.fromJson(record).timestampLabel, isEmpty);
  });

  test('history sorts by activity without changing session identities', () {
    final chat = OxChatRuntimeController(seedInitialDemo: false);
    addTearDown(chat.dispose);
    final old = chat.activeSession..updatedAt = '刚刚';
    final newer = OxChatSessionMeta(
      id: 'next', title: 'next', agentId: old.agentId, updatedAt: '2025-01-01',
    );
    chat.sessions.add(newer);
    expect(chat.recentSessions.first, newer);
    chat.messages.add(OxChatMessage(id: 'row', text: 'text', isUser: true,
        createdAtMs: DateTime(2025, 1, 2, 4, 5).millisecondsSinceEpoch));
    expect(chat.recentSessions.first, old);
    expect(chat.sessionTimeLabel(old), endsWith('04:05'));
    expect(chat.activeSession, old);
  });
}
