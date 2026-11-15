import 'dart:convert';

import 'harness_types.dart';

/// 一条 Harness 工具事件落盘时的形状。
///
/// 决定四件事：
/// - 正文前缀：`tool_call` → ↗，`is_error` → ✗，其余 → ↳；
/// - 标题：优先 `name`，没有就用 `type`；
/// - 正文：`tool_call` 取 arguments，`tool_result` 取 content，其余取整条事件；
/// - 载荷：`{t, b, e, harness_event}`，其中 `harness_event` 原样保留，
///   不裁剪不改写，回放时才能拿到真实事件。
///
/// 抽成纯函数是因为事件变成哪一行本身不依赖界面与存储。
class OxHarnessEventRow {
  OxHarnessEventRow._();

  /// 正文前缀。
  static String mark(String type, bool failed) {
    if (type == 'tool_call') return '↗';
    if (failed) return '✗';
    return '↳';
  }

  /// 标题：优先 name，没有就用 type。
  static String title(OxHarnessEvent event) =>
      event.name.isEmpty ? event.type : event.name;

  /// 正文：按事件类型取不同字段。
  static String body(OxHarnessEvent event) {
    switch (event.type) {
      case 'tool_call':
        return event.arguments;
      case 'tool_result':
        return event.content;
      default:
        return jsonEncode(event.raw);
    }
  }

  /// 落盘的正文行（带前缀和标题）。
  static String line(OxHarnessEvent event) =>
      '${mark(event.type, event.isError)} tool_calling · ${title(event)}';

  /// 落盘的载荷：harness_event 原样保留。
  static String payload(OxHarnessEvent event) => jsonEncode(<String, dynamic>{
        't': title(event),
        'b': body(event),
        'e': event.isError,
        'harness_event': event.raw,
      });

  /// 这条事件是否算失败。
  static bool failed(OxHarnessEvent event) => event.isError;

  /// 事件类型。
  static String type(OxHarnessEvent event) => event.type;
}
