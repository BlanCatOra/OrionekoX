import '../agent_accounts/ox_agent_account_models.dart';
import '../agent_accounts/ox_agent_accounts_service.dart';
import '../attachments/ox_workspace_store.dart';
import '../diary/ox_agent_diary_store.dart';
import 'ox_agent_reading_store.dart';

sealed class OxAgentDayEvent {
  const OxAgentDayEvent(this.atMs);

  final int atMs;
}

final class OxAgentDayArtifact extends OxAgentDayEvent {
  OxAgentDayArtifact(this.file, this.publication)
    : super(publication.publishedAtMs);

  final OxWorkspaceFile file;
  final OxWorkspacePublication publication;
}

final class OxAgentDayDiary extends OxAgentDayEvent {
  OxAgentDayDiary(this.stamp) : super(stamp.createdAtMs);

  final OxAgentDiaryEntryStamp stamp;
}

final class OxAgentDayCommunity extends OxAgentDayEvent {
  OxAgentDayCommunity(this.activity) : super(activity.atMs);

  final OxAgentAccountActivity activity;
}

final class OxAgentDayReading extends OxAgentDayEvent {
  OxAgentDayReading(this.event) : super(event.atMs);

  final OxAgentReadingEvent event;
}

/// 汇集本机各来源在同一日的实际活动。
class OxAgentDayTimeline {
  const OxAgentDayTimeline._({
    required this.events,
    required this.diaryProtected,
    required this.diaryAvailable,
    required this.communityAvailable,
    required this.readingAvailable,
  });

  final List<OxAgentDayEvent> events;
  final bool diaryProtected;
  final bool diaryAvailable;
  final bool communityAvailable;
  final bool readingAvailable;

  static Future<OxAgentDayTimeline> read({
    required String agentId,
    required DateTime day,
    OxWorkspaceStore? workspace,
    OxAgentDiaryStore? diary,
    OxAgentAccountsService? accounts,
    OxAgentReadingStore? reading,
  }) async {
    final localDay = day.toLocal();
    final startMs = DateTime(
      localDay.year,
      localDay.month,
      localDay.day,
    ).millisecondsSinceEpoch;
    final endMs = DateTime(
      localDay.year,
      localDay.month,
      localDay.day + 1,
    ).millisecondsSinceEpoch;
    final (diaryDay, communityDay, readingDay) = await (
      _diary(diary, agentId, startMs, endMs),
      _community(accounts, agentId, startMs, endMs),
      _reading(reading, agentId, startMs, endMs),
    ).wait;
    final events =
        <OxAgentDayEvent>[
          for (final file
              in workspace?.files.reversed ?? const <OxWorkspaceFile>[])
            if (file.isArtifact && file.artifactSource?.agentId == agentId)
              if (file.publication case final publication?
                  when publication.publishedAtMs >= startMs &&
                      publication.publishedAtMs < endMs)
                OxAgentDayArtifact(file, publication),
          if (diaryDay != null && !diaryDay.isProtected)
            ...diaryDay.entries.map(OxAgentDayDiary.new),
          if (communityDay != null)
            ...communityDay.map(OxAgentDayCommunity.new),
          if (readingDay != null) ...readingDay.map(OxAgentDayReading.new),
        ].indexed.toList()..sort((a, b) {
          final time = b.$2.atMs.compareTo(a.$2.atMs);
          return time == 0 ? a.$1.compareTo(b.$1) : time;
        });
    return OxAgentDayTimeline._(
      events: List.unmodifiable(events.map((row) => row.$2)),
      diaryProtected: diaryDay?.isProtected == true,
      diaryAvailable: diaryDay != null,
      communityAvailable: communityDay != null,
      readingAvailable: readingDay != null,
    );
  }

  static Future<OxAgentDiaryDayPreview?> _diary(
    OxAgentDiaryStore? diary,
    String agentId,
    int startMs,
    int endMs,
  ) async {
    if (diary == null) return null;
    try {
      return await diary.dayPreview(agentId, startMs: startMs, endMs: endMs);
    } on OxAgentDiaryException {
      return null;
    }
  }

  static Future<List<OxAgentAccountActivity>?> _community(
    OxAgentAccountsService? accounts,
    String agentId,
    int startMs,
    int endMs,
  ) async {
    if (accounts == null) return null;
    try {
      return await accounts.activityForDay(
        agentId,
        startMs: startMs,
        endMs: endMs,
      );
    } on OxAgentAccountException {
      return null;
    }
  }

  static Future<List<OxAgentReadingEvent>?> _reading(
    OxAgentReadingStore? reading,
    String agentId,
    int startMs,
    int endMs,
  ) async {
    if (reading == null) return null;
    try {
      return await reading.activityForDay(
        agentId,
        startMs: startMs,
        endMs: endMs,
      );
    } on OxAgentReadingException {
      return null;
    }
  }
}
