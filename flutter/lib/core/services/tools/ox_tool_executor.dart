import 'dart:async';
import 'dart:convert';

import 'package:orionekox/core/services/ox_mcp_process_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

/// 发起工具调用的会话归属，由应用提供。
typedef OxToolContext = ({String agentId, String sessionId});

/// 一次工具调用的结果。
class OxToolExecutionResult {
  const OxToolExecutionResult({
    required this.callId,
    required this.toolName,
    required this.ok,
    this.output = '',
    this.error = '',
    this.deniedReason = '',
    this.needsConfirmation = false,
  });

  /// 后端给出的稳定调用标识，用于把调用与结果配对。
  final String callId;

  final String toolName;

  /// 是否成功执行并拿到结果。
  final bool ok;

  /// 结果正文（成功时）。
  final String output;

  /// 失败原因（失败时）。
  final String error;

  /// 被策略拒绝时的原因；空表示未被拒绝。
  final String deniedReason;

  /// 是否需要用户确认后才能执行。
  final bool needsConfirmation;

  bool get denied => deniedReason.isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'callId': callId,
        'toolName': toolName,
        'ok': ok,
        if (output.isNotEmpty) 'output': output,
        if (error.isNotEmpty) 'error': error,
        if (deniedReason.isNotEmpty) 'deniedReason': deniedReason,
        if (needsConfirmation) 'needsConfirmation': true,
      };
}

/// 工具执行链：把模型给出的工具调用接到真实执行上。
///
/// 职责边界：
/// - 策略判定（拒绝 / 需确认）用 [OxToolRegistry]，不自己维护一份规则
/// - MCP 工具走 [OxMcpProcessService.sendRequest]，真实 JSON-RPC
/// - 内置工具走注册表里登记的处理器
///
/// 不执行未登记的工具，也不把「找不到处理器」当成成功。
// 构造参数用公开名（registry / mcpService）而非私有字段名，
// 便于调用方阅读；初始化在初始化列表里完成。
// ignore_for_file: prefer_initializing_formals
class OxToolExecutor {
  OxToolExecutor({
    required OxToolRegistry registry,
    OxMcpProcessService? mcpService,
    Future<String> Function(OxToolSpec, Map<String, dynamic>)? operitHandler,
    this.agentDenyReason,
  })  : _registry = registry,
        _mcp = mcpService,
        _operit = operitHandler;

  final OxToolRegistry _registry;
  final String? Function(String toolName, OxToolContext? context)? agentDenyReason;
  final OxMcpProcessService? _mcp;
  final Future<String> Function(OxToolSpec, Map<String, dynamic>)? _operit;

  /// 内置工具处理器：工具名 → 执行函数。
  final _handlers =
      <String, Future<String> Function(Map<String, dynamic>, OxToolContext?)>{};

  /// 登记一个内置工具处理器。
  void registerHandler(
    String toolName,
    Future<String> Function(Map<String, dynamic> args) handler,
  ) {
    registerContextHandler(toolName, (args, _) => handler(args));
  }

  void registerContextHandler(
    String toolName,
    Future<String> Function(Map<String, dynamic>, OxToolContext?) handler,
  ) {
    _handlers[toolName] = handler;
  }

  /// 列出可用的 MCP 工具（`tools/list`）。
  ///
  /// MCP 未连接时返回空列表，不抛异常——调用方据此决定要不要展示工具面板。
  Future<List<Map<String, dynamic>>> listMcpTools() async {
    final mcp = _mcp;
    if (mcp == null || mcp.status != OxMcpProcessStatus.running) {
      return const <Map<String, dynamic>>[];
    }
    try {
      final resp = await mcp.sendRequest('tools/list');
      final result = resp['result'];
      if (result is! Map) return const <Map<String, dynamic>>[];
      final tools = result['tools'];
      if (tools is! List) return const <Map<String, dynamic>>[];
      return <Map<String, dynamic>>[
        for (final t in tools)
          if (t is Map) Map<String, dynamic>.from(t),
      ];
    } catch (_) {
      // 协议错误或超时：当作没有可用工具，不让异常穿透到聊天链路。
      return const <Map<String, dynamic>>[];
    }
  }

  /// 执行一次工具调用。
  ///
  /// 判定顺序有意义：
  /// 1. 工具未登记 → 直接失败，不猜测
  /// 2. 策略拒绝 → 返回拒绝原因，不执行
  /// 3. 需要确认且未获授权 → 返回待确认，不执行
  /// 4. 有内置处理器 → 走处理器
  /// 5. 否则走 MCP `tools/call`
  Future<OxToolExecutionResult> execute({
    required String callId,
    required String toolName,
    Map<String, dynamic> arguments = const <String, dynamic>{},
    bool confirmed = false,
    OxToolContext? context,
  }) async {
    final spec = _registry.byName(toolName);
    if (spec == null) {
      return OxToolExecutionResult(
        callId: callId,
        toolName: toolName,
        ok: false,
        error: '工具未登记：$toolName',
      );
    }

    final deny = _registry.denyReason(toolName) ??
        agentDenyReason?.call(toolName, context);
    if (deny != null && deny.isNotEmpty) {
      return OxToolExecutionResult(
        callId: callId,
        toolName: toolName,
        ok: false,
        error: deny,
        deniedReason: deny,
      );
    }

    if (_registry.needsConfirmation(toolName) && !confirmed) {
      return OxToolExecutionResult(
        callId: callId,
        toolName: toolName,
        ok: false,
        needsConfirmation: true,
        error: '需要用户确认后才能执行：$toolName',
      );
    }

    if (spec.source == OxToolSource.operit && _operit == null) {
      return OxToolExecutionResult(
        callId: callId,
        toolName: toolName,
        ok: false,
        error: 'Operit 工具执行环境未就绪',
      );
    }
    final handler = spec.source == OxToolSource.operit
        ? (Map<String, dynamic> args, OxToolContext? _) => _operit!(spec, args)
        : _handlers[toolName];
    if (handler != null) {
      try {
        final out = await handler(arguments, context);
        return OxToolExecutionResult(
          callId: callId,
          toolName: toolName,
          ok: true,
          output: out,
        );
      } catch (e) {
        return OxToolExecutionResult(
          callId: callId,
          toolName: toolName,
          ok: false,
          error: '工具执行失败：$e',
        );
      }
    }

    final mcp = _mcp;
    if (mcp == null || mcp.status != OxMcpProcessStatus.running) {
      return OxToolExecutionResult(
        callId: callId,
        toolName: toolName,
        ok: false,
        error: '工具 $toolName 没有可用执行通道（MCP 未连接）',
      );
    }

    try {
      final resp = await mcp.sendRequest(
        'tools/call',
        params: <String, dynamic>{
          'name': toolName,
          'arguments': arguments,
        },
        timeout: const Duration(seconds: 30),
      );
      final err = resp['error'];
      if (err is Map) {
        return OxToolExecutionResult(
          callId: callId,
          toolName: toolName,
          ok: false,
          error: err['message']?.toString() ?? 'MCP 返回错误',
        );
      }
      final result = resp['result'];
      return OxToolExecutionResult(
        callId: callId,
        toolName: toolName,
        ok: true,
        output: _flattenMcpContent(result),
      );
    } catch (e) {
      return OxToolExecutionResult(
        callId: callId,
        toolName: toolName,
        ok: false,
        error: 'MCP 调用失败：$e',
      );
    }
  }

  /// 把 MCP 的 content 数组压成纯文本。
  ///
  /// MCP 结果形状是 `{content: [{type: 'text', text: '...'}, ...]}`；
  /// 非文本块保留类型标记，不静默丢弃。
  String _flattenMcpContent(dynamic result) {
    if (result == null) return '';
    if (result is String) return result;
    if (result is! Map) return jsonEncode(result);
    final content = result['content'];
    if (content is! List) {
      return jsonEncode(result);
    }
    final parts = <String>[];
    for (final block in content) {
      if (block is Map) {
        final type = block['type']?.toString() ?? '';
        if (type == 'text') {
          parts.add(block['text']?.toString() ?? '');
        } else {
          parts.add('[$type] ${jsonEncode(block)}');
        }
      } else {
        parts.add(block.toString());
      }
    }
    return parts.join('\n');
  }
}
