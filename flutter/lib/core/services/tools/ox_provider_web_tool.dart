import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/providers/ox_deepseek_app_api.dart';

import 'ox_tool_executor.dart';
import 'ox_tool_registry.dart';

abstract final class OxProviderWebTool {
  static const name = 'provider_web';
  static const spec = OxToolSpec(
    name: name,
    source: OxToolSource.builtin,
    description: '使用已启用的 Provider 联网服务搜索网页或读取公开 URL。',
    permissions: ['联网访问'],
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['search', 'fetch'],
        },
        'query': {'type': 'string', 'maxLength': 128},
        'url': {'type': 'string', 'maxLength': 8192},
      },
      'required': ['action'],
    },
  );

  static void bind(
    OxToolExecutor executor,
    OxProviderConfig? Function(String agentId) findProvider,
  ) {
    executor.registerCancellableLocalHandler(name, (
      arguments,
      owner,
      cancellation,
      checkCurrent,
      invocation,
    ) async {
      final provider = owner == null ? null : findProvider(owner.agentId);
      if (provider == null ||
          owner!.sessionId.isEmpty ||
          invocation?.workflow == true) {
        throw const OxToolExecutionError('此会话没有启用 Provider 联网服务。');
      }
      void checkDestination() {
        checkCurrent();
        if (!provider.hasSameChatDestination(findProvider(owner.agentId))) {
          throw const OxToolExecutionError('Provider 联网设置已更改。');
        }
      }

      final query = arguments['query'];
      final url = arguments['url'];
      final action = arguments['action'];
      final payload = switch (action) {
        'search'
            when query is String &&
                query.trim().isNotEmpty &&
                query.trim().runes.length <= 128 =>
          {'query': query.trim(), 'count': 8},
        'fetch' when url is String && _webUrl(url) => {'url': url.trim()},
        _ => throw const OxToolExecutionError('请输入搜索词或完整的网页地址。'),
      };
      final timeout = Duration(seconds: provider.timeoutSec.clamp(5, 90));
      final client = HttpClient()..connectionTimeout = timeout;
      cancellation?.onCancel = () => client.close(force: true);
      try {
        checkDestination();
        final request = await client
            .postUrl(OxDeepSeekAppApi.endpoint(provider, action as String))
            .timeout(timeout);
        checkDestination();
        request.followRedirects = false;
        OxDeepSeekAppApi.headers(provider).forEach(request.headers.set);
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(payload)));
        final response = await request.close().timeout(timeout);
        if (response.statusCode != HttpStatus.ok) {
          throw OxToolExecutionError('联网请求失败（HTTP ${response.statusCode}）。');
        }
        final buffer = BytesBuilder(copy: false);
        await for (final chunk in response.timeout(timeout)) {
          checkDestination();
          if (buffer.length + chunk.length > 2 * 1024 * 1024) {
            throw const OxToolExecutionError('联网结果超过读取上限。');
          }
          buffer.add(chunk);
        }
        checkDestination();
        final data = jsonDecode(utf8.decode(buffer.takeBytes()));
        if (data is! Map) {
          throw const OxToolExecutionError('Provider 返回了无效的联网结果。');
        }
        final result = action == 'search'
            ? _searchResult(data)
            : _fetchedPage(data, url as String);
        return (text: jsonEncode(result), memorySources: null, image: null);
      } on FormatException {
        throw const OxToolExecutionError('无法读取 Provider 的联网结果。');
      } on IOException {
        checkDestination();
        throw const OxToolExecutionError('无法连接 Provider 联网服务。');
      } on TimeoutException {
        throw const OxToolExecutionError('Provider 联网请求超时。');
      } finally {
        cancellation?.onCancel = null;
        client.close(force: true);
      }
    });
  }

  static bool _webUrl(String text) {
    final raw = text.trim();
    if (raw.length > 8192 || raw.contains(RegExp(r'[\x00-\x20\x7F\\]'))) {
      return false;
    }
    final address = Uri.tryParse(raw);
    return address != null &&
        (address.isScheme('https') || address.isScheme('http')) &&
        address.host.isNotEmpty &&
        address.userInfo.isEmpty;
  }

  static Map<String, Object> _searchResult(Map data) {
    final results = data['results'];
    if (results is! List) {
      throw const OxToolExecutionError('Provider 未返回网页搜索结果。');
    }
    return {
      'results': [
        for (final row in results.whereType<Map>().take(8))
          if (row['url'] case final String url when _webUrl(url))
            {
              'url': url,
              'title': _shortText(row['title'], 256),
              'snippet': _shortText(row['snippet'] ?? row['summary'], 800),
            },
      ],
    };
  }

  static Map<String, Object> _fetchedPage(Map data, String url) {
    final content = data['content'];
    if (content is! String) {
      throw const OxToolExecutionError('Provider 未返回网页正文。');
    }
    return {
      'url': url.trim(),
      'title': _shortText(data['title'], 256),
      'content': _shortText(content, 16000),
      'truncated': content.length > 16000,
    };
  }

  static String _shortText(Object? value, int limit) => value is String
      ? (value.length <= limit
            ? value
            : String.fromCharCodes(value.runes.take(limit)))
      : '';
}
