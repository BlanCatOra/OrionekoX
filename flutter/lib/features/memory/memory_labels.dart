import 'package:material_ui/material_ui.dart';

typedef OxMemoryChatTitles = Map<String, String> Function(String agentId);

const memoryRecallPausedLabel = '已暂停召回';
const memorySourceDeletedLabel = '来源已删除';
const memorySourceReviewLabel = '来源待核对';
const memorySourceReviewFilter = 'source-review';

String memorySourceLabel(String source, Map<String, String> titles) {
  final title = titles[source]?.trim();
  if (title != null && title.isNotEmpty) return title;
  if (source.startsWith('s_')) return '原会话未找到';
  return source;
}

String memoryDateLabel(BuildContext context, String value) {
  if (!value.contains('T') && !value.contains(' ')) return value;
  final date = DateTime.tryParse(value)?.toLocal();
  if (date == null) return value;
  final labels = MaterialLocalizations.of(context);
  final time = labels.formatTimeOfDay(
    TimeOfDay.fromDateTime(date),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${labels.formatCompactDate(date)} $time';
}
