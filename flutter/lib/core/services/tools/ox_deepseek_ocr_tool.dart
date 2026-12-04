import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_original_files.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/providers/ox_deepseek_app_api.dart';

import '../workflows/ox_follow_up_source.dart';
import 'ox_tool_executor.dart';
import 'ox_tool_registry.dart';
import 'ox_workspace_document_tools.dart';

abstract final class OxDeepSeekOcrTool {
  static const name = 'deepseek_ocr';
  static const int maxImageBytes = 16 * 1024 * 1024;
  static const int _maxTextChars = 24000;

  static const _mimeByExtension = {
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'webp': 'image/webp',
    'bmp': 'image/bmp',
    'gif': 'image/gif',
  };

  static const spec = OxToolSpec(
    name: name,
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    description: '使用已启用的 DeepSeek 共享工具服务识别图片中的文字，支持工作区图片路径或公开图片链接。',
    permissions: ['联网访问', '图片识别'],
    inputSchema: {
      'type': 'object',
      'properties': {
        'path': {'type': 'string', 'maxLength': 512},
        'url': {'type': 'string', 'maxLength': 2048},
      },
    },
  );

  static void bind(
    OxToolExecutor executor, {
    required OxProviderConfig? Function(String agentId) findProvider,
    required OxWorkspaceStore workspaceStore,
    required OxWorkspaceOriginalFiles? originalFiles,
  }) {
    executor.registerCancellableLocalHandler(name, (
      arguments,
      owner,
      cancellation,
      checkCurrent,
      invocation,
    ) async {
      if (owner == null ||
          owner.sessionId.isEmpty ||
          invocation?.workflow == true) {
        throw const OxToolExecutionError('此会话没有启用共享 OCR 服务。');
      }
      final provider = findProvider(owner.agentId);
      if (provider == null) {
        throw const OxToolExecutionError('此会话没有启用共享 OCR 服务。');
      }

      void checkDestination() {
        checkCurrent();
        final current = findProvider(owner.agentId);
        if (current == null ||
            !provider.hasSameChatDestination(current) ||
            provider.apiKey != current.apiKey) {
          throw const OxToolExecutionError('共享工具设置已更改，请重新请求。');
        }
      }

      final rawPath = arguments['path'] is String
          ? (arguments['path'] as String).trim()
          : '';
      final rawUrl = arguments['url'] is String
          ? (arguments['url'] as String).trim()
          : '';
      if (rawPath.isEmpty && rawUrl.isEmpty) {
        throw const OxToolExecutionError('请提供工作区图片路径（path）或公开图片链接（url）。');
      }
      if (rawPath.isNotEmpty && rawUrl.isNotEmpty) {
        throw const OxToolExecutionError('请仅提供 path 或 url 中的一项。');
      }

      final Map<String, Object> payload;
      if (rawPath.isNotEmpty) {
        if (!OxWorkspaceDocumentTools.isRelativePath(rawPath)) {
          throw const OxToolExecutionError('请使用工作区内的相对图片路径。');
        }
        final entry =
            workspaceStore.byPath(rawPath, ownerId: owner.agentId) ??
            workspaceStore.byPath(rawPath, ownerId: '');
        if (entry == null) {
          throw OxToolExecutionError('未找到工作区图片：$rawPath');
        }
        final ext = rawPath.split('.').last.toLowerCase();
        final mime = _mimeByExtension[ext];
        if (mime == null) {
          throw const OxToolExecutionError('仅支持 PNG、JPG、WEBP、BMP 或 GIF 图片。');
        }
        final file = entry.original != null && originalFiles != null
            ? await originalFiles.resolve(entry.original!, verify: true)
            : null;
        if (file == null) {
          throw const OxToolExecutionError('当前工作区文件缺少可读取的图片原件。');
        }
        final length = await file.length();
        if (length <= 0 || length > maxImageBytes) {
          throw const OxToolExecutionError('图片文件大小超出限制（最大 16 MiB）。');
        }
        final bytes = await file.readAsBytes();
        payload = {'image': 'data:$mime;base64,${base64Encode(bytes)}'};
      } else {
        if (provider.apiKey.isNotEmpty && rawUrl.contains(provider.apiKey)) {
          throw const OxToolExecutionError('请求含有连接凭据，已停止发送。');
        }
        final pageUrl = OxFollowUpReader.pageUrl(rawUrl).toString();
        payload = {'url': pageUrl};
      }

      final timeout = Duration(seconds: provider.timeoutSec.clamp(5, 45));
      final client = HttpClient()..connectionTimeout = timeout;
      cancellation?.onCancel = () => client.close(force: true);
      try {
        checkDestination();
        final target = OxDeepSeekAppApi.endpoint(provider, 'ocr');
        final request = await client.postUrl(target);
        checkDestination();
        request.followRedirects = false;
        OxDeepSeekAppApi.headers(provider).forEach(request.headers.set);
        request.headers.contentType = ContentType.json;
        final body = utf8.encode(jsonEncode(payload));
        request.contentLength = body.length;
        request.add(body);
        final response = await request.close().timeout(timeout);
        checkDestination();
        if (response.statusCode != HttpStatus.ok) {
          throw OxToolExecutionError(
            'DeepSeek OCR 请求失败（HTTP ${response.statusCode}）。',
          );
        }
        final rawBytes = <int>[];
        await for (final chunk in response) {
          if (rawBytes.length + chunk.length > 2 * 1024 * 1024) {
            throw const OxToolExecutionError('DeepSeek OCR 返回内容过大。');
          }
          rawBytes.addAll(chunk);
        }
        final decoded = jsonDecode(utf8.decode(rawBytes));
        final text = _extractText(decoded);
        checkDestination();
        return (
          text: jsonEncode({
            'engine': 'DeepSeek OCR',
            'text': text.length > _maxTextChars
                ? text.substring(0, _maxTextChars)
                : text,
          }),
          memorySources: null,
          image: null,
        );
      } on FormatException catch (error) {
        throw OxToolExecutionError('DeepSeek OCR · ${error.message}');
      } on IOException {
        checkDestination();
        throw const OxToolExecutionError('DeepSeek OCR 连接失败，请检查网络或配置。');
      } on TimeoutException {
        throw const OxToolExecutionError('DeepSeek OCR 请求超时，请重试。');
      } finally {
        cancellation?.onCancel = null;
        client.close(force: true);
      }
    });
  }

  static String _extractText(Object? decoded) {
    if (decoded is String) return decoded.trim();
    if (decoded is! Map) throw const FormatException('响应格式无效。');
    for (final key in const ['text', 'content', 'markdown']) {
      if (decoded[key] case final String value when value.trim().isNotEmpty) {
        return value.trim();
      }
    }
    for (final nestedKey in const ['data', 'result']) {
      final nested = decoded[nestedKey];
      if (nested is Map) {
        for (final key in const ['text', 'content', 'markdown']) {
          if (nested[key] case final String value
              when value.trim().isNotEmpty) {
            return value.trim();
          }
        }
      }
    }
    if (decoded['pages'] case final List pages) {
      final lines = <String>[
        for (final page in pages)
          if (page is Map && page['text'] is String)
            (page['text'] as String).trim(),
      ].where((s) => s.isNotEmpty).toList();
      if (lines.isNotEmpty) return lines.join('\n\n');
    }
    return '';
  }
}
