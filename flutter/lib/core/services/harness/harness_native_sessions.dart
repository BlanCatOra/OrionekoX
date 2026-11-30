import 'dart:convert';

import 'harness_types.dart';

/// 主机限定工作目录后返回的 CLI 会话。selection 和 receipt 仅在选择期间使用。
class OxNativeSessionEntry {
  const OxNativeSessionEntry(
    this.id,
    this.title,
    this.updatedAt,
    this.selection,
  );
  final String id, title, updatedAt, selection;
}

typedef OxNativeSessionPage = ({
  String cwd,
  List<OxNativeSessionEntry> entries,
  String nextCursor,
});
typedef OxNativeMessage = ({bool isUser, String text});

class OxNativeSessionPreview {
  const OxNativeSessionPreview({
    required this.entry,
    this.canAdopt = true,
    this.canCopy = false,
    required this.cwd,
    required this.model,
    required this.title,
    required this.receipt,
    required this.messages,
    required this.binding,
    required this.agentId,
  });
  final OxNativeSessionEntry entry;
  final bool canAdopt, canCopy;
  final String cwd, model, title, receipt, binding, agentId;
  final List<OxNativeMessage> messages;
  bool belongsTo(String agent, OxHarnessConnectionConfig config) =>
      agent == agentId && binding == config.memoryBinding;
}

bool oxNativeHandle(Object? value) =>
    value is String &&
    value.length == 32 &&
    RegExp(r'^[a-f0-9]+$').hasMatch(value);

OxNativeSessionPage oxParseNativePage(Map data, String backend) {
  final cwd = data['cwd'], next = data['next_cursor'], rows = data['sessions'];
  if (data['backend'] != backend ||
      cwd is! String ||
      cwd.isEmpty ||
      next is! String ||
      (next.isNotEmpty && !oxNativeHandle(next)) ||
      rows is! List ||
      rows.length > 25) {
    throw const FormatException();
  }
  final entries = <OxNativeSessionEntry>[];
  final ids = <String>{};
  for (final row in rows) {
    if (row
        case {
          'native_session': final String id,
          'title': final String title,
          'updated_at': final String updated,
          'selection': final String selection,
        }
        when id.isNotEmpty &&
            id.length <= 256 &&
            ids.add(id) &&
            title.runes.length <= 300 &&
            updated.length <= 100 &&
            oxNativeHandle(selection)) {
      entries.add(OxNativeSessionEntry(id, title, updated, selection));
    } else {
      throw const FormatException();
    }
  }
  return (cwd: cwd, entries: List.unmodifiable(entries), nextCursor: next);
}

OxNativeSessionPreview oxParseNativePreview(
  Map data, {
  required OxHarnessConnectionConfig config,
  required String cwd,
  required String agentId,
  required OxNativeSessionEntry entry,
}) {
  final rows = data['messages'],
      receipt = data['receipt'],
      title = data['title'],
      model = data['model'];
  if (data['backend'] != config.harness ||
      data['cwd'] != cwd ||
      data['native_session'] != entry.id ||
      title is! String ||
      title.runes.length > 300 ||
      model is! String ||
      model.runes.length > 200 ||
      receipt is! String ||
      receipt.length != 64 ||
      !RegExp(r'^[a-f0-9]+$').hasMatch(receipt) ||
      rows is! List ||
      rows.isEmpty ||
      rows.length > 512) {
    throw const FormatException();
  }
  final messages = <OxNativeMessage>[];
  var bytes = 0;
  for (final row in rows) {
    if (row case {'role': final String role, 'text': final String text}
        when (role == 'user' || role == 'assistant') &&
            text.trim().isNotEmpty) {
      bytes += utf8.encode(text).length;
      if (bytes > 1024 * 1024) throw const FormatException();
      messages.add((isUser: role == 'user', text: text));
    } else {
      throw const FormatException();
    }
  }
  final hasReadOnlyFallback = const {'claude', 'pi'}.contains(config.harness);
  final canAdopt = hasReadOnlyFallback
      ? data['adopt'] == true
      : !oxReadOnlyNativeClis.contains(config.harness) && data['adopt'] != false;
  return OxNativeSessionPreview(
    entry: entry,
    canAdopt: canAdopt,
    canCopy: !canAdopt || hasReadOnlyFallback,
    cwd: cwd,
    title: title,
    model: model,
    receipt: receipt,
    messages: List.unmodifiable(messages),
    binding: config.memoryBinding,
    agentId: agentId,
  );
}
