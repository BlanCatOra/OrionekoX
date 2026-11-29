import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import 'ox_agent_account_models.dart';

class OxMastodonClient implements OxAgentSocialClient {
  OxMastodonClient({HttpClient Function()? clientFactory})
    : _clientFactory = clientFactory ?? HttpClient.new;

  static const _requestTimeout = Duration(seconds: 12);
  static const _maxTimelinePosts = 12;
  static const _maxResponseBytes = 1024 * 1024;
  static const _maxHtmlUnits = 64 * 1024;
  static const _maxTextUnits = 8 * 1024;
  static const _maxWarningUnits = 512;
  static const _timelinePath = '/api/v1/timelines/home';

  static const _invalidOrigin = OxAgentSocialException(
    '请输入完整的 HTTPS 实例地址，例如 https://social.example。',
  );
  static const _invalidResponse = OxAgentSocialException(
    '实例返回的数据格式无效。',
    code: 'invalid_response',
  );
  static const _missingReceipt = OxAgentSocialException(
    '暂未收到有效的发布回执，请到社区核对。',
    uncertain: true,
    code: 'invalid_response',
  );

  static final _originSyntax = RegExp(
    r'https://(\[[0-9a-f:.]+\]|[a-z0-9.-]+)(?::([0-9]{1,5}))?/?',
    caseSensitive: false,
  );
  static final _dnsLabel = RegExp(r'[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?');
  static final _numericLabel = RegExp(r'(?:0x[0-9a-f]*|[0-9]+)');
  static final _tokenSyntax = RegExp(r'[A-Za-z0-9._~+/\-]+=*');
  static final _idSyntax = RegExp(r'[A-Za-z0-9._:~\-]+');
  static final _handleSyntax = RegExp(
    r'@?[\p{L}\p{M}\p{N}_.-]+(?:@[a-z0-9.-]+(?::[0-9]{1,5})?)?',
    unicode: true,
    caseSensitive: false,
  );
  static final _controlCharacters = RegExp(r'[\x00-\x08\x0b-\x1f\x7f]');

  static const _discardedTags = {
    'embed',
    'head',
    'iframe',
    'noscript',
    'object',
    'script',
    'style',
    'template',
  };
  static const _blockTags = {'blockquote', 'div', 'li', 'p', 'pre'};

  final HttpClient Function() _clientFactory;

  static Uri instanceOrigin(String input) {
    if (input.length > 320) throw _invalidOrigin;
    // 在 URI 规范化之前检查原始地址，拒绝会被归并的路径和转义。
    final match = _originSyntax.matchAsPrefix(input);
    if (match == null || match.end != input.length) throw _invalidOrigin;
    final host = _canonicalHost(match[1]!.toLowerCase());
    final portText = match[2];
    final port = portText == null ? null : int.parse(portText);
    if (host == null || (port != null && (port < 1 || port > 65535))) {
      throw _invalidOrigin;
    }
    return Uri(scheme: 'https', host: host, port: port);
  }

  static String? _canonicalHost(String host) {
    if (host.startsWith('[')) {
      final address = InternetAddress.tryParse(
        host.substring(1, host.length - 1),
      );
      return address != null && address.type == InternetAddressType.IPv6
          ? InternetAddress.fromRawAddress(address.rawAddress).address
          : null;
    }
    final labels = host.split('.');
    if (host.length > 253 ||
        labels.any((label) => !_matches(_dnsLabel, label))) {
      return null;
    }
    if (_matches(_numericLabel, labels.last)) {
      final address = InternetAddress.tryParse(host);
      if (address == null ||
          address.type != InternetAddressType.IPv4 ||
          InternetAddress.fromRawAddress(address.rawAddress).address != host) {
        return null;
      }
    }
    return host;
  }

  @override
  Future<OxAgentSocialIdentity> verify(
    Uri origin,
    String accessToken, {
    void Function()? checkCurrent,
  }) async {
    // https://docs.joinmastodon.org/methods/accounts/#verify_credentials
    final data = await _request(
      origin,
      '/api/v1/accounts/verify_credentials',
      accessToken,
      checkCurrent: checkCurrent,
    );
    if (data is! Map<String, Object?>) throw _invalidResponse;
    final id = _remoteId(data['id'], accessToken);
    final handle = _handle(data['acct'] ?? data['username'], accessToken);
    if (id == null || handle == null) throw _invalidResponse;
    checkCurrent?.call();
    return OxAgentSocialIdentity(remoteId: id, handle: handle);
  }

  @override
  Future<List<OxAgentPublicPost>> readHome(
    Uri origin,
    String accessToken, {
    required int limit,
    void Function()? checkCurrent,
  }) async {
    // https://docs.joinmastodon.org/methods/timelines/#home
    final count = limit.clamp(1, _maxTimelinePosts);
    final data = await _request(
      origin,
      _timelinePath,
      accessToken,
      query: {'limit': '$count'},
      checkCurrent: checkCurrent,
    );
    if (data is! List<Object?>) throw _invalidResponse;
    final posts = <OxAgentPublicPost>[];
    for (final item in data.take(count)) {
      final post = _publicPost(item, accessToken);
      if (post != null) posts.add(post);
    }
    checkCurrent?.call();
    return posts;
  }

  @override
  Future<String> publish(
    Uri origin,
    String accessToken, {
    required String text,
    required OxAgentPostVisibility visibility,
    required String idempotencyKey,
    void Function()? checkCurrent,
  }) async {
    if (text.length > 1000 ||
        text.trim().isEmpty ||
        text.runes.length > 500 ||
        text.contains('\x00')) {
      throw const OxAgentSocialException('请输入 1 到 500 字的帖子正文。');
    }
    if (accessToken.isNotEmpty && text.contains(accessToken)) {
      throw const OxAgentSocialException('请从帖子正文中删除访问令牌。');
    }
    if (idempotencyKey.length > 128 || !_matches(_idSyntax, idempotencyKey)) {
      throw const OxAgentSocialException('发布标识无效。请重新打开草稿。');
    }
    // https://docs.joinmastodon.org/methods/statuses/#create
    final data = await _request(
      origin,
      '/api/v1/statuses',
      accessToken,
      body: utf8.encode(
        jsonEncode({'status': text, 'visibility': visibility.wire}),
      ),
      idempotencyKey: idempotencyKey,
      checkCurrent: checkCurrent,
    );
    final id = data is Map<String, Object?>
        ? _remoteId(data['id'], accessToken)
        : null;
    if (id == null) throw _missingReceipt;
    // 请求发出后保留真实回执，调用方据此结束草稿发布。
    return id;
  }

  Future<Object?> _request(
    Uri origin,
    String path,
    String token, {
    Map<String, String>? query,
    List<int>? body,
    String? idempotencyKey,
    void Function()? checkCurrent,
  }) async {
    final uri = instanceOrigin(origin.toString())
        .replace(path: path, queryParameters: query);
    // https://www.rfc-editor.org/rfc/rfc6750#section-2.1
    if (token.length > 4096 || !_matches(_tokenSyntax, token)) {
      throw const OxAgentSocialException('访问令牌格式无效。');
    }
    checkCurrent?.call();

    final elapsed = Stopwatch()..start();
    HttpClient? client;
    try {
      final HttpClientRequest request;
      try {
        final activeClient = client = _clientFactory();
        activeClient
          ..connectionTimeout = _requestTimeout
          ..badCertificateCallback = null
          ..autoUncompress = false;
        final remaining = _timeLeft(elapsed);
        request = await activeClient
            .openUrl(body == null ? 'GET' : 'POST', uri)
            .timeout(remaining);
        request.done.ignore();
      } catch (_) {
        throw _connectionError();
      }

      checkCurrent?.call();
      final HttpClientResponse response;
      var dispatched = false;
      try {
        final remaining = _timeLeft(elapsed);
        request
          ..followRedirects = false
          ..persistentConnection = false;
        request.headers
          ..set(HttpHeaders.acceptHeader, 'application/json')
          ..set(HttpHeaders.acceptEncodingHeader, 'identity')
          ..set(HttpHeaders.authorizationHeader, 'Bearer $token');
        if (body != null) {
          request.headers
            ..contentType = ContentType.json
            ..set('Idempotency-Key', idempotencyKey!);
          request.contentLength = body.length;
          dispatched = true;
          request.add(body);
        }
        response = await request.close().timeout(remaining);
      } catch (_) {
        throw _connectionError(uncertain: dispatched);
      }

      final status = response.statusCode;
      final posting = body != null;
      if (path == _timelinePath && status == HttpStatus.partialContent) {
        throw const OxAgentSocialException(
          '关注流正在生成，请稍后重试。',
          code: 'invalid_response',
        );
      }
      if (status != HttpStatus.ok &&
          (!posting || status < 200 || status >= 300)) {
        throw _statusError(status, posting: posting);
      }
      try {
        final remaining = _timeLeft(elapsed);
        return await _readJson(response).timeout(remaining);
      } on FormatException {
        throw posting ? _missingReceipt : _invalidResponse;
      } catch (_) {
        throw _connectionError(uncertain: posting);
      }
    } finally {
      client?.close(force: true);
    }
  }

  static Duration _timeLeft(Stopwatch elapsed) {
    final remaining = _requestTimeout - elapsed.elapsed;
    if (remaining <= Duration.zero) throw TimeoutException('请求已超时。');
    return remaining;
  }

  static Future<Object?> _readJson(HttpClientResponse response) async {
    if (response.contentLength > _maxResponseBytes) {
      throw const FormatException();
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > _maxResponseBytes) {
        throw const FormatException();
      }
      bytes.add(chunk);
    }
    return jsonDecode(utf8.decode(bytes.takeBytes()));
  }

  static OxAgentSocialException _connectionError({bool uncertain = false}) =>
      OxAgentSocialException(
        uncertain ? '发布连接已中断，请到社区核对。' : '未能连接实例，请检查网络后重试。',
        uncertain: uncertain,
        code: 'connection_failed',
      );

  static OxAgentSocialException _statusError(
    int status, {
    required bool posting,
  }) => switch (status) {
    HttpStatus.unauthorized => const OxAgentSocialException(
      '实例拒绝了访问令牌。请更新账号令牌。',
      code: 'auth_expired',
    ),
    HttpStatus.forbidden => const OxAgentSocialException(
      '实例拒绝了本次操作。请检查账号权限。',
      code: 'permission_denied',
    ),
    HttpStatus.tooManyRequests => const OxAgentSocialException(
      '实例请求过于频繁，请稍后重试。',
      code: 'rate_limited',
    ),
    HttpStatus.badRequest ||
    HttpStatus.notFound ||
    HttpStatus.methodNotAllowed ||
    HttpStatus.requestEntityTooLarge ||
    HttpStatus.unsupportedMediaType ||
    HttpStatus.unprocessableEntity => const OxAgentSocialException(
      '实例拒绝了本次请求。',
      code: 'remote_rejected',
    ),
    _ => posting ? _missingReceipt : _invalidResponse,
  };

  static bool _matches(RegExp pattern, String value) =>
      pattern.matchAsPrefix(value)?.end == value.length;

  static String? _remoteId(Object? value, String token) =>
      value is String &&
          value.length <= 160 &&
          _matches(_idSyntax, value) &&
          !value.contains(token)
      ? value
      : null;

  static String? _handle(Object? value, String token) {
    if (value is! String ||
        value.length > 256 ||
        !_matches(_handleSyntax, value)) {
      return null;
    }
    final handle = value.startsWith('@') ? value : '@$value';
    return handle.contains(token) ? null : handle;
  }

  static OxAgentPublicPost? _publicPost(Object? item, String token) {
    if (item is! Map<String, Object?> || !_isPublic(item)) return null;
    final original = item['reblog'];
    if (original != null &&
        (original is! Map<String, Object?> ||
            !_isPublic(original) ||
            original['reblog'] != null)) {
      return null;
    }
    final post = original is Map<String, Object?> ? original : item;
    final id = _remoteId(post['id'], token);
    final author = post['account'];
    final handle = author is Map<String, Object?>
        ? _handle(author['acct'] ?? author['username'], token)
        : null;
    final createdAt = post['created_at'];
    final content = post['content'];
    if (id == null ||
        handle == null ||
        createdAt is! String ||
        createdAt.length > 40 ||
        createdAt.contains(token) ||
        DateTime.tryParse(createdAt)?.isUtc != true ||
        content is! String ||
        content.length > _maxHtmlUnits) {
      return null;
    }
    final spoiler = post['spoiler_text'];
    final warning = spoiler is String
        ? _plainText(spoiler, token, limit: _maxWarningUnits)
        : '';
    return OxAgentPublicPost(
      id: id,
      author: handle,
      text: _plainText(_htmlText(content), token, limit: _maxTextUnits),
      createdAt: createdAt,
      sensitive: post['sensitive'] == true,
      contentWarning: warning.isEmpty ? null : warning,
    );
  }

  static bool _isPublic(Map<String, Object?> data) =>
      data['visibility'] == 'public' || data['visibility'] == 'unlisted';

  static String _htmlText(String source) {
    final text = StringBuffer();
    void append(dom.Node node, int depth) {
      if (depth > 32) return;
      if (node is dom.Text) {
        text.write(node.data);
        return;
      }
      if (node is! dom.Element ||
          node.namespaceUri != 'http://www.w3.org/1999/xhtml' ||
          _discardedTags.contains(node.localName) ||
          node.attributes.containsKey('hidden') ||
          node.attributes['aria-hidden'] == 'true') {
        return;
      }
      if (node.localName == 'br') {
        text.writeln();
        return;
      }
      final block = _blockTags.contains(node.localName);
      if (block) text.writeln();
      for (final child in node.nodes) {
        append(child, depth + 1);
      }
      if (block) text.writeln();
    }

    for (final child in html.parseFragment(source).nodes) {
      append(child, 0);
    }
    return text.toString();
  }

  static String _plainText(String source, String token, {required int limit}) {
    final text = source
        .replaceAll(_controlCharacters, '')
        .replaceAll(token, '［凭据已隐藏］')
        .trim();
    if (text.length <= limit) return text;
    var end = limit - 1;
    final last = text.codeUnitAt(end - 1);
    if (last >= 0xd800 && last <= 0xdbff) end--;
    return '${text.substring(0, end)}…';
  }
}
