import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart' show sha256;
import 'package:orionekox/core/services/attachments/ox_image_mime.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';

enum OxImageGenerationSize {
  square(1024, 1024),
  landscape(1536, 1024),
  portrait(1024, 1536);

  const OxImageGenerationSize(this.width, this.height);

  final int width;
  final int height;

  String get apiValue => '${width}x$height';
}

enum OxImageContextScope {
  description('仅图片描述'),
  session('本会话相关记忆'),
  agent('Agent 相关记忆');

  const OxImageContextScope(this.label);
  final String label;
}

class OxImageGenerationRequest {
  const OxImageGenerationRequest({
    required this.providerId,
    required this.prompt,
    required this.model,
    required this.size,
    this.contextScope = OxImageContextScope.description,
  });

  final String providerId;
  final String prompt;
  final String model;
  final OxImageGenerationSize size;
  final OxImageContextScope contextScope;

  Map<String, String> toJson() => {
    'providerId': providerId,
    'prompt': prompt,
    'model': model,
    'size': size.apiValue,
    if (contextScope != OxImageContextScope.description) 'contextScope': contextScope.name,
  };

  static OxImageGenerationRequest? read(Object? json) {
    if (json
        case {
          'providerId': final String providerId,
          'prompt': final String prompt,
          'model': final String model,
          'size': final String size,
        }
        when providerId.isNotEmpty && prompt.isNotEmpty && model.isNotEmpty) {
      final dimensions = OxImageGenerationSize.values
          .where((value) => value.apiValue == size)
          .firstOrNull;
      if (dimensions != null) {
        return OxImageGenerationRequest(
          providerId: providerId,
          prompt: prompt,
          model: model,
          size: dimensions,
          contextScope: OxImageContextScope.values
              .where((scope) => scope.name == (json as Map)['contextScope'])
              .firstOrNull ?? OxImageContextScope.description,
        );
      }
    }
    return null;
  }
}

typedef OxGeneratedImage = ({
  Uint8List bytes,
  String mime,
  String extension,
  String digest,
});

class OxImageGenerationException implements Exception {
  const OxImageGenerationException(this.message);

  final String message;
}

/// 一次图片生成及其资源下载共用同一个取消句柄。
class OxImageGenerationCall {
  OxImageGenerationCall({required int timeoutSec})
    : _connectTimeout = Duration(seconds: timeoutSec > 0 ? timeoutSec : 30),
      _generationTimeout = Duration(seconds: math.max(timeoutSec, 180));

  static const _maxImageBytes = OxFilePickerService.maxAttachmentBytes;
  static const _maxResponseBytes = ((_maxImageBytes + 2) ~/ 3) * 4 + 262144;

  final Duration _connectTimeout;
  final Duration _generationTimeout;
  HttpClient? _client;
  bool _closed = false;

  static Uri? endpointFor(String baseUrl) {
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      return null;
    }
    const route = '/images/generations';
    final path = uri.path.replaceFirst(RegExp(r'/+$'), '');
    if (path.endsWith(route)) return uri.replace(path: path);
    final base = path.replaceFirst(
      RegExp(r'/(chat/completions|responses|models)$'),
      '',
    );
    return uri.replace(path: '$base$route');
  }

  void cancel() {
    _closed = true;
    _client?.close(force: true);
    _client = null;
  }

  Future<OxGeneratedImage> generate({
    required OxImageGenerationRequest input,
    required Uri endpoint,
    required Map<String, String> headers,
  }) async {
    try {
      return await _generate(
        input,
        endpoint,
        headers,
      ).timeout(_generationTimeout);
    } finally {
      cancel();
    }
  }

  Future<OxGeneratedImage> _generate(
    OxImageGenerationRequest input,
    Uri endpoint,
    Map<String, String> headers,
  ) async {
    final post = await _newClient().postUrl(endpoint);
    _checkOpen();
    post.followRedirects = false;
    headers.forEach(post.headers.set);
    post.headers.contentType = ContentType.json;
    post.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final payload = utf8.encode(
      jsonEncode({
        'model': input.model,
        'prompt': input.prompt,
        'size': input.size.apiValue,
        'n': 1,
      }),
    );
    post.contentLength = payload.length;
    post.add(payload);
    final response = await post.close();
    _checkStatus(response, '图片生成请求失败');
    final responseBytes = await _readBytes(response, _maxResponseBytes);
    final data = await Isolate.run(() => _decodeResponse(responseBytes));
    _checkOpen();
    final bytes = data.bytes ?? await _download(data.url!);
    _checkOpen();
    if (bytes.length > _maxImageBytes) {
      throw const OxImageGenerationException('生成的图片超过附件大小上限。');
    }
    final mime = oxImageMime(bytes);
    final extension = switch (mime) {
      'image/png' => 'png',
      'image/jpeg' => 'jpg',
      'image/webp' => 'webp',
      'image/gif' => 'gif',
      'image/bmp' => 'bmp',
      _ => throw const OxImageGenerationException('服务商返回的内容无法作为图片打开。'),
    };
    await _verifyImage(bytes);
    _checkOpen();
    final digest = await Isolate.run(() => sha256.convert(bytes).toString());
    return (bytes: bytes, mime: mime!, extension: extension, digest: digest);
  }

  HttpClient _newClient() {
    _checkOpen();
    _client?.close(force: true);
    final client = HttpClient()..connectionTimeout = _connectTimeout;
    return _client = client;
  }

  void _checkOpen() {
    if (_closed) throw const OxImageGenerationException('图片生成已停止。');
  }

  static void _checkStatus(HttpClientResponse response, String action) {
    final status = response.statusCode;
    if (status < 200 || status >= 300) {
      throw OxImageGenerationException('$action（HTTP $status）。');
    }
  }

  static Future<Uint8List> _readBytes(
    HttpClientResponse response,
    int limit,
  ) async {
    const tooLarge = OxImageGenerationException('生成的图片超过附件大小上限。');
    if (response.contentLength > limit) throw tooLarge;
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (buffer.length + chunk.length > limit) throw tooLarge;
      buffer.add(chunk);
    }
    return buffer.takeBytes();
  }

  static ({Uint8List? bytes, String? url}) _decodeResponse(Uint8List bytes) {
    try {
      final result = jsonDecode(utf8.decode(bytes));
      if (result case {'data': [final Map item, ...]}) {
        if (item['b64_json'] case final String encoded
            when encoded.isNotEmpty) {
          return (bytes: base64Decode(encoded), url: null);
        }
        if (item['url'] case final String url when url.isNotEmpty) {
          return (bytes: null, url: url);
        }
      }
    } on FormatException {
      throw const OxImageGenerationException('服务商返回的图片数据无法读取。');
    }
    throw const OxImageGenerationException('服务商未返回图片。');
  }

  Future<Uint8List> _download(String url) async {
    var uri = Uri.tryParse(url);
    for (var redirects = 0; redirects <= 3; redirects++) {
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment) {
        throw const OxImageGenerationException('服务商返回的图片地址需要使用有效的 HTTPS 链接。');
      }
      // 图片链接使用独立连接，只发送图片下载所需的请求头。
      final get = await _newClient().getUrl(uri);
      _checkOpen();
      get.followRedirects = false;
      get.headers.set(HttpHeaders.acceptHeader, 'image/*');
      final response = await get.close();
      if (response.isRedirect) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        final next = location == null ? null : Uri.tryParse(location);
        uri = next == null ? null : uri.resolveUri(next);
        await response.listen(null).cancel();
        continue;
      }
      _checkStatus(response, '生成图片下载失败');
      return _readBytes(response, _maxImageBytes);
    }
    throw const OxImageGenerationException('生成图片的下载链接重定向次数过多。');
  }

  static Future<void> _verifyImage(Uint8List bytes) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width * descriptor.height > 16 * 1024 * 1024) {
        throw const OxImageGenerationException('生成的图片尺寸过大。');
      }
      codec = await descriptor.instantiateCodec(targetWidth: 64);
      (await codec.getNextFrame()).image.dispose();
    } on OxImageGenerationException {
      rethrow;
    } catch (_) {
      throw const OxImageGenerationException('服务商返回的图片无法解码。');
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }
}
