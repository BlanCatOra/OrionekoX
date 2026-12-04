import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'ox_network_proxy.dart';

/// Pure-Dart loopback (`127.0.0.1:0`) HTTP proxy bridge that forwards HTTP
/// `CONNECT` and plain HTTP requests to an upstream SOCKS5 or HTTP(S) proxy
/// (including optional username/password authentication).
class OxLocalProxyBridge {
  ServerSocket? _server;
  int? _port;
  OxProxyScheme _upstreamScheme = OxProxyScheme.http;
  String _upstreamHost = '127.0.0.1';
  int _upstreamPort = 0;
  String _username = '';
  String _password = '';

  int? get port => _port;
  bool get isRunning => _server != null && _port != null;

  String? get localHttpProxyUrl =>
      isRunning ? 'http://127.0.0.1:$_port' : null;

  Future<int> start({
    required OxProxyScheme upstreamScheme,
    required String upstreamHost,
    required int upstreamPort,
    String username = '',
    String password = '',
  }) async {
    if (_server != null &&
        _upstreamScheme == upstreamScheme &&
        _upstreamHost == upstreamHost &&
        _upstreamPort == upstreamPort &&
        _username == username &&
        _password == password &&
        _port != null) {
      return _port!;
    }
    await stop();
    _upstreamScheme = upstreamScheme;
    _upstreamHost = upstreamHost;
    _upstreamPort = upstreamPort;
    _username = username;
    _password = password;

    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    _port = server.port;
    server.listen(
      _handleClient,
      onError: (_) {},
      cancelOnError: false,
    );
    return server.port;
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    _port = null;
    await s?.close();
  }

  Future<void> _handleClient(Socket client) async {
    try {
      final headerBuf = BytesBuilder(copy: false);
      late final int headerEnd;
      final subscription = client.listen(null);
      final completer = Completer<Uint8List>();
      var leftover = Uint8List(0);

      subscription.onData((chunk) {
        headerBuf.add(chunk);
        final bytes = headerBuf.toBytes();
        final idx = _indexOfHeaderEnd(bytes);
        if (idx >= 0) {
          headerEnd = idx + 4;
          leftover = Uint8List.sublistView(bytes, headerEnd);
          subscription.pause();
          if (!completer.isCompleted) {
            completer.complete(Uint8List.sublistView(bytes, 0, idx));
          }
        } else if (bytes.length > 65536) {
          subscription.cancel();
          if (!completer.isCompleted) {
            completer.completeError(const FormatException('Header too large'));
          }
        }
      });
      subscription.onError((Object e) {
        if (!completer.isCompleted) completer.completeError(e);
      });
      subscription.onDone(() {
        if (!completer.isCompleted) {
          completer.completeError(const SocketException('Closed before header'));
        }
      });

      final headerBytes = await completer.future.timeout(
        const Duration(seconds: 15),
      );
      final headerText = latin1.decode(headerBytes);
      final lines = headerText.split('\r\n');
      if (lines.isEmpty) {
        await subscription.cancel();
        client.destroy();
        return;
      }

      final reqParts = lines.first.split(' ');
      if (reqParts.length < 3) {
        await subscription.cancel();
        client.destroy();
        return;
      }

      final method = reqParts[0].toUpperCase();
      final target = reqParts[1];
      final httpVersion = reqParts[2];

      if (method == 'CONNECT') {
        final hp = _parseHostPort(target, defaultPort: 443);
        if (hp == null) {
          client.add(ascii.encode('$httpVersion 400 Bad Request\r\n\r\n'));
          await subscription.cancel();
          client.destroy();
          return;
        }
        final conn = await _connectUpstreamTunnel(hp.$1, hp.$2);
        client.add(
          ascii.encode('$httpVersion 200 Connection Established\r\n\r\n'),
        );
        if (leftover.isNotEmpty) {
          conn.socket.add(leftover);
        }
        _pipeBidirectional(
          client,
          subscription,
          conn.socket,
          upstreamSub: conn.subscription,
          upstreamLeftover: conn.leftover,
        );
        return;
      }

      // Plain HTTP proxy request.
      final uri = Uri.tryParse(target);
      final hostHeader = _findHeaderValue(lines, 'host');
      final destHost = (uri != null && uri.host.isNotEmpty)
          ? uri.host
          : _parseHostPort(hostHeader ?? '', defaultPort: 80)?.$1;
      final destPort = (uri != null && uri.hasPort)
          ? uri.port
          : (_parseHostPort(hostHeader ?? '', defaultPort: 80)?.$2 ?? 80);

      if (destHost == null || destHost.isEmpty) {
        client.add(ascii.encode('$httpVersion 400 Bad Request\r\n\r\n'));
        await subscription.cancel();
        client.destroy();
        return;
      }

      if (_upstreamScheme == OxProxyScheme.socks5) {
        final conn = await _connectSocks5(destHost, destPort);
        final pathAndQuery = uri != null
            ? '${uri.path.isEmpty ? '/' : uri.path}${uri.hasQuery ? '?${uri.query}' : ''}'
            : target;
        final rebuilt = StringBuffer()
          ..write('$method $pathAndQuery $httpVersion\r\n');
        for (var i = 1; i < lines.length; i++) {
          final line = lines[i];
          if (line.toLowerCase().startsWith('proxy-connection:') ||
              line.toLowerCase().startsWith('proxy-authorization:')) {
            continue;
          }
          rebuilt.write('$line\r\n');
        }
        rebuilt.write('\r\n');
        conn.socket.add(latin1.encode(rebuilt.toString()));
        if (leftover.isNotEmpty) {
          conn.socket.add(leftover);
        }
        _pipeBidirectional(
          client,
          subscription,
          conn.socket,
          upstreamSub: conn.subscription,
          upstreamLeftover: conn.leftover,
        );
      } else {
        final upstream = await _connectUpstreamHttpSocket();
        final rebuilt = StringBuffer()..write('${lines.first}\r\n');
        var hasProxyAuth = false;
        for (var i = 1; i < lines.length; i++) {
          final line = lines[i];
          if (line.toLowerCase().startsWith('proxy-authorization:')) {
            hasProxyAuth = true;
          }
          rebuilt.write('$line\r\n');
        }
        if (!hasProxyAuth && _username.isNotEmpty) {
          final token = base64Encode(utf8.encode('$_username:$_password'));
          rebuilt.write('Proxy-Authorization: Basic $token\r\n');
        }
        rebuilt.write('\r\n');
        upstream.add(latin1.encode(rebuilt.toString()));
        if (leftover.isNotEmpty) {
          upstream.add(leftover);
        }
        _pipeBidirectional(client, subscription, upstream);
      }
    } catch (_) {
      try {
        client.destroy();
      } catch (_) {}
    }
  }

  Future<Socket> _connectUpstreamHttpSocket() async {
    if (_upstreamScheme == OxProxyScheme.https) {
      return SecureSocket.connect(
        _upstreamHost,
        _upstreamPort,
        timeout: const Duration(seconds: 15),
      );
    }
    return Socket.connect(
      _upstreamHost,
      _upstreamPort,
      timeout: const Duration(seconds: 15),
    );
  }

  Future<({Socket socket, StreamSubscription<Uint8List>? subscription, Uint8List leftover})>
      _connectUpstreamTunnel(String destHost, int destPort) async {
    if (_upstreamScheme == OxProxyScheme.socks5) {
      return _connectSocks5(destHost, destPort);
    }
    final upstream = await _connectUpstreamHttpSocket();
    final buf = StringBuffer('CONNECT $destHost:$destPort HTTP/1.1\r\n')
      ..write('Host: $destHost:$destPort\r\n');
    if (_username.isNotEmpty) {
      final token = base64Encode(utf8.encode('$_username:$_password'));
      buf.write('Proxy-Authorization: Basic $token\r\n');
    }
    buf.write('\r\n');
    upstream.add(ascii.encode(buf.toString()));

    final resp = await _readUntilHeaderEnd(upstream);
    final respText = latin1.decode(resp.header);
    final statusLine = respText.split('\r\n').first;
    final parts = statusLine.split(' ');
    final code = parts.length >= 2 ? int.tryParse(parts[1]) ?? 0 : 0;
    if (code < 200 || code >= 300) {
      await resp.subscription.cancel();
      upstream.destroy();
      throw HttpException('Upstream CONNECT failed: $statusLine');
    }
    return (
      socket: upstream,
      subscription: resp.subscription,
      leftover: resp.leftover,
    );
  }

  Future<({Socket socket, StreamSubscription<Uint8List> subscription, Uint8List leftover})>
      _connectSocks5(String destHost, int destPort) async {
    final socket = await Socket.connect(
      _upstreamHost,
      _upstreamPort,
      timeout: const Duration(seconds: 15),
    );
    final reader = _SocketByteReader(socket);
    try {
      final supportsUserPass = _username.isNotEmpty;
      socket.add(
        supportsUserPass
            ? const [0x05, 0x02, 0x00, 0x02]
            : const [0x05, 0x01, 0x00],
      );
      final methodReply = await reader.readExact(2);
      if (methodReply[0] != 0x05) {
        throw const SocketException('Invalid SOCKS5 greeting version');
      }
      final chosenMethod = methodReply[1];
      if (chosenMethod == 0xFF) {
        throw const SocketException('SOCKS5 no acceptable auth method');
      }
      if (chosenMethod == 0x02) {
        final uBytes = utf8.encode(_username);
        final pBytes = utf8.encode(_password);
        final authPacket = BytesBuilder()
          ..addByte(0x01)
          ..addByte(uBytes.length)
          ..add(uBytes)
          ..addByte(pBytes.length)
          ..add(pBytes);
        socket.add(authPacket.toBytes());
        final authReply = await reader.readExact(2);
        if (authReply[1] != 0x00) {
          throw const SocketException('SOCKS5 authentication failed');
        }
      }

      final hostBytes = utf8.encode(destHost);
      if (hostBytes.length > 255) {
        throw const FormatException('SOCKS5 hostname too long');
      }
      final connectPacket = BytesBuilder()
        ..add(const [0x05, 0x01, 0x00, 0x03])
        ..addByte(hostBytes.length)
        ..add(hostBytes)
        ..addByte((destPort >> 8) & 0xFF)
        ..addByte(destPort & 0xFF);
      socket.add(connectPacket.toBytes());

      final head = await reader.readExact(4);
      if (head[0] != 0x05 || head[1] != 0x00) {
        throw SocketException('SOCKS5 connect rejected: code=${head[1]}');
      }
      final atyp = head[3];
      if (atyp == 0x01) {
        await reader.readExact(4 + 2);
      } else if (atyp == 0x04) {
        await reader.readExact(16 + 2);
      } else if (atyp == 0x03) {
        final len = (await reader.readExact(1))[0];
        await reader.readExact(len + 2);
      }
      final detached = reader.detach();
      return (
        socket: socket,
        subscription: detached.subscription,
        leftover: detached.leftover,
      );
    } catch (e) {
      await reader.cancel();
      socket.destroy();
      rethrow;
    }
  }

  void _pipeBidirectional(
    Socket client,
    StreamSubscription<Uint8List> clientSub,
    Socket upstream, {
    StreamSubscription<Uint8List>? upstreamSub,
    Uint8List? upstreamLeftover,
  }) {
    clientSub.onData((data) {
      try {
        upstream.add(data);
      } catch (_) {}
    });
    clientSub.onDone(() {
      try {
        upstream.close();
      } catch (_) {}
    });
    clientSub.onError((_) {
      try {
        upstream.destroy();
      } catch (_) {}
    });
    clientSub.resume();

    if (upstreamLeftover != null && upstreamLeftover.isNotEmpty) {
      try {
        client.add(upstreamLeftover);
      } catch (_) {}
    }

    if (upstreamSub != null) {
      upstreamSub.onData((data) {
        try {
          client.add(data);
        } catch (_) {}
      });
      upstreamSub.onDone(() {
        try {
          client.close();
        } catch (_) {}
      });
      upstreamSub.onError((_) {
        try {
          client.destroy();
        } catch (_) {}
      });
      upstreamSub.resume();
    } else {
      upstream.listen(
        (data) {
          try {
            client.add(data);
          } catch (_) {}
        },
        onDone: () {
          try {
            client.close();
          } catch (_) {}
        },
        onError: (_) {
          try {
            client.destroy();
          } catch (_) {}
        },
        cancelOnError: true,
      );
    }
  }

  static Future<({Uint8List header, StreamSubscription<Uint8List> subscription, Uint8List leftover})>
      _readUntilHeaderEnd(Socket socket) async {
    final buf = BytesBuilder();
    final completer = Completer<({Uint8List header, StreamSubscription<Uint8List> subscription, Uint8List leftover})>();
    late StreamSubscription<Uint8List> sub;
    sub = socket.listen(
      (chunk) {
        buf.add(chunk);
        final bytes = buf.toBytes();
        final idx = _indexOfHeaderEnd(bytes);
        if (idx >= 0) {
          sub.pause();
          if (!completer.isCompleted) {
            completer.complete((
              header: Uint8List.fromList(bytes.sublist(0, idx)),
              subscription: sub,
              leftover: Uint8List.fromList(bytes.sublist(idx + 4)),
            ));
          }
        }
      },
      onError: (Object e) {
        if (!completer.isCompleted) completer.completeError(e);
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.completeError(const SocketException('Upstream closed'));
        }
      },
    );
    return completer.future.timeout(const Duration(seconds: 15));
  }

  static int _indexOfHeaderEnd(Uint8List bytes) {
    for (var i = 0; i <= bytes.length - 4; i++) {
      if (bytes[i] == 13 &&
          bytes[i + 1] == 10 &&
          bytes[i + 2] == 13 &&
          bytes[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }

  static (String, int)? _parseHostPort(
    String raw, {
    required int defaultPort,
  }) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    if (s.startsWith('[')) {
      final close = s.indexOf(']');
      if (close <= 1) return null;
      final host = s.substring(1, close);
      final rest = s.substring(close + 1);
      final port = rest.startsWith(':')
          ? (int.tryParse(rest.substring(1)) ?? defaultPort)
          : defaultPort;
      return (host, port);
    }
    final colon = s.lastIndexOf(':');
    if (colon <= 0) return (s, defaultPort);
    final host = s.substring(0, colon);
    final port = int.tryParse(s.substring(colon + 1)) ?? defaultPort;
    return (host, port);
  }

  static String? _findHeaderValue(List<String> lines, String name) {
    final prefix = '${name.toLowerCase()}:';
    for (var i = 1; i < lines.length; i++) {
      final line = lines[i];
      if (line.toLowerCase().startsWith(prefix)) {
        return line.substring(prefix.length).trim();
      }
    }
    return null;
  }
}

class _SocketByteReader {
  _SocketByteReader(Socket socket) {
    _sub = socket.listen(
      (chunk) {
        _buffer.addAll(chunk);
        _notify?.complete();
        _notify = null;
      },
      onError: (Object e) {
        _error = e;
        _notify?.completeError(e);
        _notify = null;
      },
      onDone: () {
        _done = true;
        _notify?.complete();
        _notify = null;
      },
    );
  }

  late final StreamSubscription<Uint8List> _sub;
  final List<int> _buffer = [];
  Completer<void>? _notify;
  Object? _error;
  bool _done = false;

  Future<Uint8List> readExact(int count) async {
    while (_buffer.length < count) {
      if (_error != null) throw _error!;
      if (_done) throw const SocketException('Unexpected EOF');
      _notify ??= Completer<void>();
      await _notify!.future.timeout(const Duration(seconds: 15));
    }
    final out = Uint8List.fromList(_buffer.sublist(0, count));
    _buffer.removeRange(0, count);
    return out;
  }

  ({StreamSubscription<Uint8List> subscription, Uint8List leftover}) detach() {
    _sub.pause();
    final leftover = Uint8List.fromList(_buffer);
    _buffer.clear();
    return (subscription: _sub, leftover: leftover);
  }

  Future<void> cancel() => _sub.cancel();
}
