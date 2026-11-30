import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../attachments/ox_workspace_documents.dart';

final class OxFollowUpSource {
  const OxFollowUpSource._({this.url, this.workspacePath, this.contains});

  static const maxUrlLength = 2048;
  static const maxPathLength = 512;
  static const maxContainsLength = 160;

  final Uri? url;
  final String? workspacePath;
  final String? contains;

  String get display => workspacePath ?? url!.toString();

  Map<String, dynamic> toJson() => {
    'url': ?url?.toString(),
    'workspace_path': ?workspacePath,
    'contains': ?contains,
  };

  static final _unsafeSingleLine = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]',
  );
  static final _authority = RegExp(
    r'^https?://(?:\[[0-9a-f:.]+\]|[a-z0-9.-]+)(?::[0-9]{1,5})?(?=[/?]|$)',
    caseSensitive: false,
  );
  static final _dnsLabel = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
  static final _numericLabel = RegExp(r'^(?:0x[0-9a-f]*|[0-9]+)$');
  static final _invalidUrlCharacters = RegExp(
    r'[\s#\\]|%(?![0-9a-f]{2})',
    caseSensitive: false,
  );
  static final _ambiguousPath = RegExp(
    r'[:\\]|%[0-9a-f]{2}',
    caseSensitive: false,
  );

  static OxFollowUpSource fromJson(Object? raw) {
    const sourceFields = {'url', 'workspace_path', 'contains'};
    if (raw is! Map || raw.keys.any((key) => !sourceFields.contains(key))) {
      throw const FormatException('请检查跟进来源参数。');
    }
    final hasUrl = raw.containsKey('url');
    if (hasUrl == raw.containsKey('workspace_path')) {
      throw const FormatException('请在 url 和 workspace_path 中选择一个跟进来源。');
    }
    final filter = raw['contains'];
    if (raw.containsKey('contains') &&
        (!_singleLine(filter, maxContainsLength) ||
            (filter as String).trim().isEmpty)) {
      throw const FormatException('请填写 $maxContainsLength 字以内的单行检索文字。');
    }
    return OxFollowUpSource._(
      url: hasUrl ? _readUrl(raw['url']) : null,
      workspacePath: hasUrl ? null : _readPath(raw['workspace_path']),
      contains: filter as String?,
    );
  }

  static bool _singleLine(Object? value, int limit) =>
      value is String &&
      value.length <= limit * 2 &&
      value.runes.length <= limit &&
      !_unsafeSingleLine.hasMatch(value) &&
      OxWorkspaceDocuments.canEncodeUtf8(value);

  static Uri _readUrl(Object? value) {
    const invalid = FormatException('请输入有效的公开 HTTP 或 HTTPS 地址。');
    if (value is! String ||
        !_singleLine(value, maxUrlLength) ||
        _invalidUrlCharacters.hasMatch(value)) {
      throw invalid;
    }
    if (!_authority.hasMatch(value)) throw invalid;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.toString().length > maxUrlLength ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw invalid;
    }

    final host = uri.host;
    final address = InternetAddress.tryParse(host);
    if (address != null) {
      if (address.type == InternetAddressType.IPv4 && address.address != host) {
        throw invalid;
      }
      if (!_isPublicAddress(address)) throw _privateAddress;
    } else {
      final labels = host.split('.');
      if (host.length > 253 ||
          labels.length < 2 ||
          labels.any((label) => !_dnsLabel.hasMatch(label)) ||
          _numericLabel.hasMatch(labels.last) ||
          const {
            'localhost',
            'local',
            'internal',
            'onion',
          }.contains(labels.last) ||
          host == 'home.arpa' ||
          host.endsWith('.home.arpa')) {
        throw invalid;
      }
    }
    return uri;
  }

  static String _readPath(Object? value) {
    const invalid = FormatException('请填写共享工作区中的相对文本文件路径。');
    if (value is! String ||
        !_singleLine(value, maxPathLength) ||
        _ambiguousPath.hasMatch(value) ||
        value
            .split('/')
            .any(
              (part) =>
                  part.isEmpty ||
                  part == '.' ||
                  part == '..' ||
                  part.trim() != part,
            )) {
      throw invalid;
    }
    return value;
  }
}

final class OxFollowUpObservation {
  const OxFollowUpObservation({required this.digest, required this.preview});

  final String digest;
  final String preview;
}

final class OxFollowUpReader {
  OxFollowUpReader({
    required Future<String?> Function(String agent, String path) readWorkspace,
  }) : this.forTesting(readWorkspace: readWorkspace);

  @visibleForTesting
  OxFollowUpReader.forTesting({
    required this._readWorkspace,
    Future<List<InternetAddress>> Function(String host)? lookup,
    Future<ConnectionTask<Socket>> Function(InternetAddress address, int port)?
    startConnect,
    this._tlsContext,
    this._timeout = const Duration(seconds: 12),
  }) : _lookup = lookup ?? InternetAddress.lookup,
       _startConnect = startConnect ?? Socket.startConnect;

  static const maxBytes = 512 * 1024;
  static const maxPreviewLength = 320;

  final Future<String?> Function(String agent, String path) _readWorkspace;
  final Future<List<InternetAddress>> Function(String host) _lookup;
  final Future<ConnectionTask<Socket>> Function(
    InternetAddress address,
    int port,
  )
  _startConnect;
  final SecurityContext? _tlsContext;
  final Duration _timeout;

  Future<OxFollowUpObservation> read(
    OxFollowUpSource source, {
    required String agent,
  }) async {
    final String text;
    if (source.url case final url?) {
      text = await _readWeb(url);
    } else {
      text = await _readWorkspaceText(agent, source.workspacePath!);
    }
    final normalized = text.replaceAll(_lineBreaks, '\n');
    final filter = source.contains;
    final matched = filter == null
        ? normalized
        : normalized
              .split('\n')
              .where((line) => line.contains(filter))
              .join('\n');
    return OxFollowUpObservation(
      digest: sha256.convert(utf8.encode(matched)).toString(),
      preview: _preview(matched),
    );
  }

  Future<String> _readWorkspaceText(String agent, String path) async {
    final String? text;
    try {
      text = await _readWorkspace(agent, path).timeout(_timeout);
    } on TimeoutException {
      throw const FormatException('读取共享工作区文件超时。');
    } on Exception {
      throw const FormatException('无法读取共享工作区文件。');
    }
    if (text == null) throw const FormatException('共享工作区中找不到可读取的文本文件。');
    if (text.length > maxBytes) throw _tooLarge;
    _validateText(text);
    if (utf8.encode(text).length > maxBytes) throw _tooLarge;
    return text.startsWith('\uFEFF') ? text.substring(1) : text;
  }

  Future<String> _readWeb(Uri url) async {
    final client = HttpClient()
      ..autoUncompress = false
      ..findProxy = (_) => 'DIRECT';
    try {
      return await _fetch(url, client).timeout(_timeout);
    } on _SourceReadFailure {
      rethrow;
    } on TimeoutException {
      throw const FormatException('读取公开网页超时。');
    } on Exception {
      throw const FormatException('无法读取公开网页。请检查地址和网络。');
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _fetch(Uri url, HttpClient client) async {
    final literal = InternetAddress.tryParse(url.host);
    final addresses = literal == null
        ? [...await _lookup(url.host)]
        : [literal];
    if (addresses.isEmpty || addresses.any((ip) => !_isPublicAddress(ip))) {
      throw _privateAddress;
    }
    client.connectionFactory = (uri, proxyHost, proxyPort) async {
      if (uri != url || proxyHost != null || proxyPort != null) {
        throw _privateAddress;
      }
      return _connect(uri, addresses);
    };
    final request = await client.getUrl(url);
    request.followRedirects = false;
    request.persistentConnection = false;
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    final response = await request.close();
    final status = response.statusCode;
    if (status >= 300 && status < 400) {
      throw const _SourceReadFailure('该网页需要跳转。请使用跳转后的公开地址。');
    }
    if (status < 200 || status >= 300 || status == HttpStatus.partialContent) {
      throw _SourceReadFailure('网页返回 HTTP $status，无法读取完整文本。');
    }
    if (response.contentLength > maxBytes) throw _tooLarge;
    final encoding = response.headers.value(HttpHeaders.contentEncodingHeader);
    final type = response.headers.contentType;
    if (encoding != null && encoding.toLowerCase() != 'identity' ||
        !_isTextType(type)) {
      throw _invalidText;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (chunk.length > maxBytes - bytes.length) throw _tooLarge;
      bytes.add(chunk);
    }
    final String text;
    try {
      text = utf8.decode(bytes.takeBytes());
    } on FormatException {
      throw _invalidText;
    }
    _validateText(text);
    return switch (type?.mimeType) {
      'text/html' || 'application/xhtml+xml' => _htmlText(text),
      _ => text,
    };
  }

  ConnectionTask<Socket> _connect(Uri uri, List<InternetAddress> addresses) {
    ConnectionTask<Socket>? attempt;
    Socket? connected;
    var cancelled = false;

    Future<Socket> open() async {
      for (final address in addresses) {
        try {
          final task = attempt = await _startConnect(address, uri.port);
          if (cancelled) task.cancel();
          final socket = connected = await task.socket;
          if (!cancelled) {
            // 握手沿用网页域名。TCP 连接使用已经检查过的 IP 地址。
            connected = uri.scheme == 'https'
                ? await SecureSocket.secure(
                    socket,
                    host: uri.host,
                    context: _tlsContext,
                  )
                : socket;
          }
          if (!cancelled) return connected!;
        } on SocketException {
          if (cancelled) break;
          continue;
        }
        break;
      }
      connected?.destroy();
      throw const _SourceReadFailure('无法连接公开网页。请检查网络。');
    }

    return ConnectionTask.fromSocket(open(), () {
      cancelled = true;
      attempt?.cancel();
      connected?.destroy();
    });
  }

  static bool _isTextType(ContentType? type) {
    if (type == null) return true;
    final charset = type.charset?.toLowerCase();
    if (charset != null &&
        !const {'utf-8', 'utf8', 'us-ascii'}.contains(charset)) {
      return false;
    }
    return type.primaryType == 'text' ||
        type.primaryType == 'application' &&
            (const {'json', 'xml'}.contains(type.subType) ||
                type.subType.endsWith('+json') ||
                type.subType.endsWith('+xml'));
  }

  static void _validateText(String text) {
    if (!OxWorkspaceDocuments.canEncodeUtf8(text) ||
        !OxWorkspaceDocuments.isTextContent(text)) {
      throw _invalidText;
    }
  }

  static final _lineBreaks = RegExp(r'\r\n?');
  static final _htmlWhitespace = RegExp(r'[\t\n\x0c\r \u00a0]+');
  static final _horizontalWhitespace = RegExp(r' +');
  static final _hiddenStyle = RegExp(
    r'(?:^|;)\s*(?:display\s*:\s*none|(?:visibility|content-visibility)\s*:\s*hidden)\s*(?:!\s*important\s*)?(?:;|$)',
    caseSensitive: false,
  );
  static const _discardedTags = {
    'embed',
    'head',
    'iframe',
    'noscript',
    'object',
    'script',
    'style',
    'template',
    'title',
  };
  static const _blockTags = {
    'address',
    'article',
    'aside',
    'blockquote',
    'caption',
    'dd',
    'details',
    'div',
    'dl',
    'dt',
    'fieldset',
    'figcaption',
    'figure',
    'footer',
    'form',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'header',
    'hr',
    'li',
    'main',
    'nav',
    'ol',
    'p',
    'pre',
    'section',
    'summary',
    'table',
    'tr',
    'ul',
  };

  static String _htmlText(String source) {
    final body = html.parse(source).body;
    if (body == null || !_elementVisible(body)) return '';
    final out = StringBuffer();
    final stack = [(nodes: body.nodes.iterator, block: false, preserve: false)];
    while (stack.isNotEmpty) {
      final frame = stack.last;
      if (!frame.nodes.moveNext()) {
        if (stack.removeLast().block) out.writeln();
        continue;
      }
      final node = frame.nodes.current;
      if (node is dom.Text) {
        out.write(
          frame.preserve
              ? node.data
              : node.data.replaceAll(_htmlWhitespace, ' '),
        );
        continue;
      }
      if (node is! dom.Element || !_elementVisible(node)) continue;
      final tag = node.localName;
      if (tag == 'br') {
        out.writeln();
        continue;
      }
      final block = _blockTags.contains(tag);
      if (block) out.writeln();
      if (tag == 'td' || tag == 'th') out.write(' ');
      stack.add((
        nodes: node.nodes.iterator,
        block: block,
        preserve: frame.preserve || tag == 'pre' || tag == 'textarea',
      ));
    }
    return out
        .toString()
        .split('\n')
        .map((line) => line.trim().replaceAll(_horizontalWhitespace, ' '))
        .where((line) => line.isNotEmpty)
        .join('\n');
  }

  static bool _elementVisible(dom.Element element) =>
      element.namespaceUri == 'http://www.w3.org/1999/xhtml' &&
      !_discardedTags.contains(element.localName) &&
      !element.attributes.containsKey('hidden') &&
      element.attributes['aria-hidden']?.trim().toLowerCase() != 'true' &&
      !_hiddenStyle.hasMatch(element.attributes['style'] ?? '');

  static final _previewControls = RegExp(
    r'[\x00-\x08\x0b-\x1f\x7f-\x9f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]',
  );

  static String _preview(String text) {
    final display = text.replaceAll(_previewControls, '').trim();
    if (display.length <= maxPreviewLength) return display;
    var end = maxPreviewLength - 1;
    final last = display.codeUnitAt(end - 1);
    if (last >= 0xd800 && last <= 0xdbff) end--;
    return '${display.substring(0, end).trimRight()}…';
  }
}

final class _SourceReadFailure extends FormatException {
  const _SourceReadFailure(super.message);
}

const _privateAddress = _SourceReadFailure('跟进地址必须指向公开网络。');
const _tooLarge = _SourceReadFailure('跟进来源超过 512 KiB。');
const _invalidText = _SourceReadFailure('跟进来源须为 UTF-8 编码的文本。');

bool _isPublicAddress(InternetAddress address) {
  final bytes = address.rawAddress;
  if (address.type == InternetAddressType.IPv4) {
    // 过滤 IANA 特殊用途地址与 IPv4 组播。
    return switch ((bytes[0], bytes[1], bytes[2])) {
      (0 || 10 || 127 || >= 224, _, _) => false,
      (100, >= 64 && <= 127, _) => false,
      (169, 254, _) || (172, >= 16 && <= 31, _) => false,
      (192, 0, 0 || 2) || (192, 168, _) => false,
      (192, 31, 196) ||
      (192, 52, 193) ||
      (192, 88, 99) ||
      (192, 175, 48) => false,
      (198, 18 || 19, _) || (198, 51, 100) || (203, 0, 113) => false,
      _ => true,
    };
  }
  if (address.type != InternetAddressType.IPv6) return false;
  // 仅接受 IPv6 全球单播，排除其中的特殊用途网段。
  return switch ((bytes[0], bytes[1], bytes[2], bytes[3])) {
    (< 0x20 || > 0x3f, _, _, _) => false,
    (0x20, 0x01, 0x00 || 0x01, _) || (0x20, 0x01, 0x0d, 0xb8) => false,
    (0x20, 0x02, _, _) || (0x3f, 0xff, <= 0x0f, _) => false,
    (0x26, 0x20, 0x00, 0x4f) => bytes[4] != 0x80 || bytes[5] != 0,
    _ => true,
  };
}
