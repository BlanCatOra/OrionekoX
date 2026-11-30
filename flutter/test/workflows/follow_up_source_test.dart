import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/workflows/ox_follow_up_source.dart';

const _host = 'updates.example.com';
final _publicIp = InternetAddress('93.184.216.34');
final _publicIpv6 = InternetAddress('2606:4700::1111');

OxFollowUpSource _web(String url, {String? filter}) =>
    OxFollowUpSource.fromJson({'url': url, 'contains': ?filter});

OxFollowUpSource _file({String? filter}) => OxFollowUpSource.fromJson({
  'workspace_path': 'docs/发布 计划.md',
  'contains': ?filter,
});

String _digest(String text) => sha256.convert(utf8.encode(text)).toString();

Future<String?> _emptyWorkspace(String agent, String path) async => null;

Matcher _error(String text) => isA<FormatException>()
    .having((error) => error.message, 'message', contains(text))
    .having((error) => error.source, 'source', isNull);

Future<void> _respond(
  HttpRequest request,
  List<int> bytes, {
  ContentType? type,
}) async {
  final response = request.response;
  if (type != null) response.headers.contentType = type;
  response.add(bytes);
  try {
    await response.close();
  } on IOException {
    // 客户端检测到格式错误或超出限制时会关闭连接。
  }
}

void main() {
  test('公开网页和工作区路径可还原为同一来源', () {
    final webpage = _web(
      'HTTPS://UPDATES.example.com/items?version=1',
      filter: '版本',
    );
    final file = _file(filter: '版本 ');
    for (final source in [webpage, file]) {
      final persisted = jsonDecode(jsonEncode(source.toJson()));
      final restored = OxFollowUpSource.fromJson(persisted);
      expect(restored.toJson(), persisted);
      expect(restored.display, source.display);
    }
    expect(webpage.display, 'https://$_host/items?version=1');
    expect(webpage.workspacePath, isNull);
    expect(file.url, isNull);
    expect(file.display, 'docs/发布 计划.md');
    expect(file.contains, '版本 ');
    final encodedPath = _web('https://$_host/发布');
    expect(
      OxFollowUpSource.fromJson(encodedPath.toJson()).url,
      encodedPath.url,
    );
    expect(_web('http://${_publicIp.address}').url?.host, _publicIp.address);
    expect(
      _web('https://[${_publicIpv6.address}]').url?.host,
      _publicIpv6.address,
    );
  });

  test('拒绝多选来源、无效筛选条件与非规范工作区路径', () {
    final invalid = [
      null,
      '',
      {},
      {1: 'docs/a.md'},
      {'url': null, 'workspace_path': 'docs/a.md'},
      {'url': 'https://$_host', 'contains': null},
      {'url': 'https://$_host', 'contains': '  '},
      {'url': 'https://$_host', 'contains': '一行\n另一行'},
      {'url': 'https://$_host', 'contains': '复' * 161},
      {'url': 'https://$_host', 'scope': 'shared'},
      for (final path in [
        '',
        '/docs/a.md',
        'docs/a.md/',
        'docs//a.md',
        './docs/a.md',
        '../a.md',
        'docs/../a.md',
        'docs/%2e%2e/a.md',
        r'docs\..\a.md',
        'docs/a%2Fb.md',
        'C:/a.md',
        'docs/ a.md',
        'file://docs/a.md',
        'docs/ \uD800.a',
        'docs/a\n.md',
      ])
        {'workspace_path': path},
    ];
    for (final source in invalid) {
      expect(
        () => OxFollowUpSource.fromJson(source),
        throwsFormatException,
        reason: '$source',
      );
    }
  });

  test('URL 在联网前排除凭据、片段、歧义地址和特殊用途 IP', () {
    for (final url in [
      'ftp://$_host/check',
      'https://$_host/path#',
      'https://@$_host/',
      'https://username:placeholder@$_host/',
      'https://$_host:0/',
      'https://$_host:65536/',
      'https://$_host:%38%30/',
      'https://$_host/a b',
      'https://$_host/%x',
      'https://$_host/${'行' * (OxFollowUpSource.maxUrlLength ~/ 2)}',
      'https://%75pdates.example.com/',
      'https://fake.example\\@$_host/',
      'http://localhost/',
      'http://device.local/',
      'http://device.home.arpa/',
      'http://127.1/',
      'http://0177.0.0.1/',
      'http://2130706433/',
      'http://0x7f000001/',
      for (final host in [
        '0.2.1.1',
        [10, 0, 0, 1].join('.'),
        '100.64.0.1',
        '127.1.2.3',
        '169.254.169.254',
        [172, 16, 0, 1].join('.'),
        '192.0.2.1',
        [192, 168, 0, 1].join('.'),
        '198.19.1.2',
        '198.51.100.8',
        '203.0.113.9',
        '224.0.0.10',
        '242.1.2.3',
        '255.255.255.255',
        '[::]',
        '[::1]',
        '[::ffff:127.0.0.1]',
        '[64:ff9b::7f00:1]',
        '[100:0:0:1::1]',
        '[2001::1]',
        '[2001:db8::1]',
        '[2002:7f00:1::1]',
        '[3fff::1]',
        '[5f00::1]',
        '[fc00::1]',
        '[fe80::1]',
        '[fe80::1%25eth0]',
        '[ff00::1]',
      ])
        'http://$host/',
    ]) {
      expect(() => _web(url), throwsFormatException, reason: url);
    }
  });

  test('文件读取按传入归属和原始路径过滤字面行，忽略未匹配行的变化', () async {
    final reads = <(String, String)>[];
    var contents = '\uFEFF背景更新\r\n[A] 已发布\r[A] 等待审核\n[a] 已归档';
    final reader = OxFollowUpReader(
      readWorkspace: (agent, path) async {
        reads.add((agent, path));
        return contents;
      },
    );
    final source = _file(filter: '[A]');
    final baseline = await reader.read(source, agent: 'agent-1');
    expect(baseline.preview, '[A] 已发布\n[A] 等待审核');
    expect(baseline.digest, _digest('[A] 已发布\n[A] 等待审核'));
    contents = '顶部变更\n[A] 已发布\n[A] 等待审核\n[a] 内容变更';
    expect(
      (await reader.read(source, agent: 'agent-1')).digest,
      baseline.digest,
    );
    contents = '无匹配';
    final observation = await reader.read(source, agent: 'agent-1');
    expect(observation.digest, _digest(''));
    expect(observation.preview, isEmpty);
    expect(reads, List.filled(3, ('agent-1', 'docs/发布 计划.md')));
  });

  test('预览截取完整 Unicode 字符，摘要覆盖整个文本', () async {
    final prefix = '列' * (OxFollowUpReader.maxPreviewLength - 2);
    final text = '$prefix🧪追加变更';
    final reader = OxFollowUpReader(readWorkspace: (_, _) async => text);
    final result = await reader.read(_file(), agent: 'agent-1');
    expect(result.preview, '$prefix…');
    expect(result.digest, _digest(text));
  });

  test('文件读取拒绝二进制、无效编码和超限字节，并隐藏底层异常', () async {
    for (final (contents, error) in <(String?, String)>[
      (null, '找不到'),
      ('状态\u0000', 'UTF-8'),
      ('状态\uD800', 'UTF-8'),
      ('行' * (OxFollowUpReader.maxBytes ~/ 3 + 1), '512 KiB'),
    ]) {
      final reader = OxFollowUpReader(readWorkspace: (_, _) async => contents);
      await expectLater(
        reader.read(_file(), agent: 'agent-1'),
        throwsA(_error(error)),
      );
    }
    final reader = OxFollowUpReader(
      readWorkspace: (_, _) async {
        throw const FileSystemException('storage detail', '/fixture/path');
      },
    );
    await expectLater(
      reader.read(_file(), agent: 'agent-1'),
      throwsA(_error('无法读取共享工作区文件。')),
    );
  });

  test('DNS 中混入特殊用途 IPv4 或 IPv6 地址时不建立连接', () async {
    var opened = 0;
    for (final addresses in <List<InternetAddress>>[
      [],
      [_publicIp, InternetAddress('169.254.169.254')],
      [_publicIpv6, InternetAddress('::ffff:127.0.0.1')],
      [InternetAddress('64:ff9b::7f00:1')],
      [InternetAddress('2001:2::1')],
    ]) {
      final reader = OxFollowUpReader.forTesting(
        readWorkspace: _emptyWorkspace,
        lookup: (_) async => addresses,
        startConnect: (_, _) async {
          opened++;
          throw const SocketException('unexpected');
        },
      );
      await expectLater(
        reader.read(_web('https://$_host'), agent: 'agent-1'),
        throwsA(_error('公开网络')),
      );
    }
    expect(opened, 0);
  });

  test('DNS 超时后即使迟到返回公开地址，也不建立连接', () async {
    final addresses = Completer<List<InternetAddress>>();
    var opened = 0;
    final reader = OxFollowUpReader.forTesting(
      readWorkspace: _emptyWorkspace,
      lookup: (_) => addresses.future,
      startConnect: (_, _) async {
        opened++;
        throw const SocketException('unexpected');
      },
      timeout: const Duration(milliseconds: 70),
    );
    await expectLater(
      reader.read(_web('https://$_host'), agent: 'agent-1'),
      throwsA(_error('超时')),
    );
    addresses.complete([_publicIp]);
    await Future<void>.delayed(Duration.zero);
    expect(opened, 0);
  });

  group('公开网页', () {
    late HttpServer server;
    late OxFollowUpReader reader;
    late String origin;
    late List<String> lookups;
    late List<(InternetAddress, int)> connections;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      origin = 'http://$_host:${server.port}';
      lookups = [];
      connections = [];
      reader = OxFollowUpReader.forTesting(
        readWorkspace: _emptyWorkspace,
        lookup: (host) async {
          lookups.add(host);
          return [_publicIp];
        },
        startConnect: (address, port) {
          connections.add((address, port));
          return Socket.startConnect(InternetAddress.loopbackIPv4, port);
        },
      );
    });
    tearDown(() => server.close(force: true));

    test('固定使用通过校验的 IP，保留 HTTP 主机名并生成可见行摘要', () async {
      var markup = '''<!doctype html><html><head><title>元数据</title></head>
        <body><h1>发布说明</h1>
        <p>版本 <b>1.0</b> &amp; 修复</p>
        <section>状态：已上线<br>说明：测试完成</section>
        <span hidden>版本 2.0</span><span aria-hidden="TRUE">版本 3.0</span>
        <p style="color:red; display: none !important">版本 4.0</p>
        <script>版本 5.0</script><template>版本 6.0</template>
        <!-- 版本 7.0 --></body></html>''';
      final received = <(String?, String, String?)>[];
      server.listen((request) async {
        received.add((
          request.headers.value(HttpHeaders.hostHeader),
          request.uri.path,
          request.headers.value(HttpHeaders.acceptEncodingHeader),
        ));
        await _respond(request, utf8.encode(markup), type: ContentType.html);
      });
      final source = _web('$origin/release', filter: '版本');
      final before = await reader.read(source, agent: 'agent-1');
      expect(before.preview, '版本 1.0 & 修复');
      expect(before.digest, _digest('版本 1.0 & 修复'));
      markup = '<div>新公告</div><div>版本\n <i>1.0</i> &amp; 修复</div>';
      expect(
        (await reader.read(source, agent: 'agent-1')).digest,
        before.digest,
      );
      expect(lookups, [_host, _host]);
      expect(connections, List.filled(2, (_publicIp, server.port)));
      expect(
        received,
        List.filled(2, ('$_host:${server.port}', '/release', 'identity')),
      );
    });

    test('预格式化文本按显示的换行筛选，隐藏页面允许返回空结果', () async {
      server.listen((request) async {
        final text = request.uri.path == '/hidden'
            ? '<body hidden>版本 3.0</body>'
            : '<pre>其他内容\n版本 2.0\n说明</pre>';
        await _respond(request, utf8.encode(text), type: ContentType.html);
      });
      final preformatted = await reader.read(
        _web('$origin/pre', filter: '版本'),
        agent: 'agent-1',
      );
      expect(preformatted.preview, '版本 2.0');
      final hidden = await reader.read(
        _web('$origin/hidden'),
        agent: 'agent-1',
      );
      expect(hidden.preview, isEmpty);
      expect(hidden.digest, _digest(''));
    });

    test('拒绝同站和跨站重定向，目标不会收到请求', () async {
      final requested = <String>[];
      server.listen((request) async {
        requested.add(request.uri.path);
        final next = switch (request.uri.path) {
          '/same' => '$origin/target',
          '/cross' => 'http://127.0.0.1:${server.port}/target',
          _ => null,
        };
        if (next == null) {
          await _respond(request, utf8.encode('重定向目标'), type: ContentType.text);
        } else {
          await request.response.redirect(Uri.parse(next));
        }
      });
      for (final path in ['/same', '/cross']) {
        await expectLater(
          reader.read(_web('$origin$path'), agent: 'agent-1'),
          throwsA(_error('需要跳转')),
        );
      }
      expect(requested, ['/same', '/cross']);
      expect(connections, hasLength(2));
    });

    test('拒绝编码错误、二进制响应和非成功状态，异常不带响应正文', () async {
      server.listen((request) async {
        switch (request.uri.path) {
          case '/invalid':
            await _respond(request, [0xf8], type: ContentType.text);
          case '/binary':
            await _respond(request, [0x61, 0x00], type: ContentType.binary);
          case '/charset':
            await _respond(request, [
              0x61,
            ], type: ContentType('text', 'plain', charset: 'iso-8859-1'));
          default:
            request.response.statusCode = HttpStatus.forbidden;
            await _respond(
              request,
              utf8.encode('example restriction'),
              type: ContentType.text,
            );
        }
      });
      for (final path in ['/invalid', '/binary', '/charset']) {
        await expectLater(
          reader.read(_web('$origin$path'), agent: 'agent-1'),
          throwsA(_error('UTF-8')),
        );
      }
      await expectLater(
        reader.read(_web('$origin/forbidden'), agent: 'agent-1'),
        throwsA(_error('HTTP 403')),
      );
    });

    test('超出声明长度或分块字节限制时提前结束读取', () async {
      server.listen((request) async {
        final response = request.response;
        response.headers.contentType = ContentType.text;
        if (request.uri.path == '/declared') {
          response.contentLength = OxFollowUpReader.maxBytes + 1;
        }
        await _respond(
          request,
          List.filled(OxFollowUpReader.maxBytes + 1, 0x61),
        );
      });
      for (final path in ['/declared', '/chunked']) {
        await expectLater(
          reader.read(_web('$origin$path'), agent: 'agent-1'),
          throwsA(_error('512 KiB')),
        );
      }
    });

    test('响应长时间未完成时按总时限结束', () async {
      final finish = Completer<void>();
      addTearDown(() => finish.complete());
      final requests = <String>[];
      server.listen((request) async {
        requests.add(request.uri.path);
        request.response.headers.contentType = ContentType.text;
        request.response.write('进度开始');
        await request.response.flush();
        await finish.future;
      });
      final withDeadline = OxFollowUpReader.forTesting(
        readWorkspace: _emptyWorkspace,
        lookup: (_) async => [_publicIp],
        startConnect: (_, port) =>
            Socket.startConnect(InternetAddress.loopbackIPv4, port),
        timeout: const Duration(milliseconds: 200),
      );
      await expectLater(
        withDeadline.read(_web('$origin/slow'), agent: 'agent-1'),
        throwsA(_error('超时')),
      );
      expect(requests, ['/slow']);
    });
  });

  test('HTTPS 使用原域名校验证书且连接通过校验的地址', () async {
    final files = await Directory.systemTemp.createTemp('ox-follow-up-test-');
    addTearDown(() => files.delete(recursive: true));
    final certificate = '${files.path}/certificate.pem';
    final key = '${files.path}/key.pem';
    final generated = await Process.run('openssl', [
      'req',
      '-x509',
      '-newkey',
      'rsa:2048',
      '-nodes',
      '-sha256',
      '-days',
      '1',
      '-subj',
      '/CN=$_host',
      '-addext',
      'subjectAltName=DNS:$_host',
      '-addext',
      'basicConstraints=critical,CA:TRUE',
      '-out',
      certificate,
      '-keyout',
      key,
    ]);
    expect(generated.exitCode, 0, reason: '${generated.stderr}');
    final serverContext = SecurityContext()
      ..useCertificateChain(certificate)
      ..usePrivateKey(key);
    final clientContext = SecurityContext()
      ..setTrustedCertificates(certificate);
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      serverContext,
    );
    addTearDown(() => server.close(force: true));
    final received = <String?>[];
    server.listen((request) async {
      received.add(request.headers.value(HttpHeaders.hostHeader));
      await _respond(request, utf8.encode('已发布'), type: ContentType.text);
    });
    final reader = OxFollowUpReader.forTesting(
      readWorkspace: _emptyWorkspace,
      lookup: (_) async => [_publicIp],
      startConnect: (address, port) {
        expect(address, _publicIp);
        return Socket.startConnect(InternetAddress.loopbackIPv4, port);
      },
      tlsContext: clientContext,
    );
    final valid = await reader.read(
      _web('https://$_host:${server.port}/release'),
      agent: 'agent-1',
    );
    expect(valid.preview, '已发布');
    await expectLater(
      reader.read(
        _web('https://other.example.com:${server.port}/release'),
        agent: 'agent-1',
      ),
      throwsA(_error('无法读取公开网页')),
    );
    expect(received, ['$_host:${server.port}']);
  });
}
