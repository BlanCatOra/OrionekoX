part of 'harness_desktop_host.dart';

typedef OxDesktopShareAddress = ({String address, String network});
typedef OxDesktopPairingCode = ({String code, Duration lifetime});
typedef OxDesktopPairedDevice = ({String id, String name});

enum OxDesktopShareRoute { lan, tailscale }

class OxDesktopShareStatus {
  const OxDesktopShareStatus({
    this.lanEndpoint,
    this.tailscaleEndpoint,
    this.lastEndpoint,
    this.lastTailscaleEndpoint,
  });

  final Uri? lanEndpoint;
  final Uri? tailscaleEndpoint;
  final Uri? lastEndpoint;
  final Uri? lastTailscaleEndpoint;

  Uri? get endpoint => lanEndpoint ?? tailscaleEndpoint;
}

Future<List<OxDesktopShareAddress>> oxDesktopShareAddresses() async {
  final found = <String, OxDesktopShareAddress>{};
  for (final interface in await NetworkInterface.list()) {
    for (final address in interface.addresses) {
      if (!isOxPrivateHarnessAddress(address)) continue;
      final shared =
          address.type == InternetAddressType.IPv4 &&
          address.rawAddress[0] == 100;
      final network = interface.name.startsWith('tailscale')
          ? 'Tailscale'
          : shared
          ? '私有网络'
          : '局域网';
      found[address.address] = (address: address.address, network: network);
    }
  }
  return found.values.toList(growable: false);
}

extension OxDesktopHarnessSharing on OxDesktopHarnessHost {
  Future<OxDesktopShareStatus> shareStatus(String directory) async {
    final host = await _storedHost(directory);
    if (host == null) return const OxDesktopShareStatus();
    final reply = await host.request('share_status');
    return OxDesktopShareStatus(
      lanEndpoint: _lanShareEndpoint(reply['endpoint']),
      tailscaleEndpoint: _tailscaleShareEndpoint(
        reply['tailscaleEndpoint'] ?? reply['endpoint'],
      ),
      lastEndpoint: _lanShareEndpoint(reply['lastEndpoint']),
      lastTailscaleEndpoint: _tailscaleShareEndpoint(
        reply['lastTailscaleEndpoint'],
      ),
    );
  }

  Future<Uri> startSharing(
    String directory,
    String address, {
    int port = 0,
  }) async {
    final host = await _resolveHost(directory);
    final reply = await host.request(
      'share_start',
      fields: {'address': address, 'port': port},
    );
    final endpoint = _lanShareEndpoint(reply['endpoint']);
    if (endpoint == null ||
        InternetAddress.tryParse(endpoint.host) !=
            InternetAddress.tryParse(address) ||
        (port != 0 && endpoint.port != port)) {
      throw OxHarnessException('本机 Host 返回了无效的共享地址。');
    }
    return endpoint;
  }

  Future<Uri> startTailscaleSharing(String directory, {int port = 0}) async {
    final host = await _resolveHost(directory);
    final reply = await host.request(
      'share_start_tailscale',
      fields: {'port': port},
      timeout: const Duration(seconds: 30),
    );
    final endpoint = _tailscaleShareEndpoint(
      reply['tailscaleEndpoint'] ?? reply['endpoint'],
    );
    if (endpoint == null || (port != 0 && endpoint.port != port)) {
      throw OxHarnessException('本机 Host 返回了无效的 Tailscale HTTPS 地址。');
    }
    return endpoint;
  }

  Future<void> stopSharing(
    String directory, {
    OxDesktopShareRoute? route,
  }) async {
    final host = _hosts[await projectDirectory(directory)];
    if (host != null) {
      await (await host).request(
        route == null ? 'share_stop' : 'share_stop_${route.name}',
      );
    }
  }

  Future<OxDesktopPairingCode> issuePairingCode(
    String directory, {
    OxDesktopShareRoute? route,
  }) async {
    final host = await _sharingHost(directory);
    final reply = await host.request(
      route == null ? 'pair_issue' : 'pair_issue_${route.name}',
    );
    final code = reply['code'], seconds = reply['expiresInSeconds'];
    if (code is! String ||
        !RegExp(r'^[0-9]{6}$').hasMatch(code) ||
        seconds is! int ||
        seconds <= 0) {
      throw OxHarnessException('本机 Host 返回了无效的配对码。');
    }
    return (code: code, lifetime: Duration(seconds: seconds));
  }

  Future<List<OxDesktopPairedDevice>> pairedDevices(String directory) async {
    final host = await _storedHost(directory);
    if (host == null) return const [];
    final reply = await host.request('devices_list');
    final rows = reply['devices'];
    if (rows is! List) throw OxHarnessException('本机 Host 返回了无效的设备清单。');
    final devices = <OxDesktopPairedDevice>[];
    final ids = <String>{};
    for (final row in rows) {
      if (row case {'id': final String id, 'name': final String name}
          when id.isNotEmpty && name.trim().isNotEmpty && ids.add(id)) {
        devices.add((id: id, name: name));
      } else {
        throw OxHarnessException('本机 Host 返回了无效的设备清单。');
      }
    }
    return devices;
  }

  Future<void> revokePairedDevice(String directory, String id) async {
    final host = await _sharingHost(directory);
    await host.request('device_revoke', fields: {'deviceId': id});
  }

  Future<_DesktopHost> _sharingHost(String directory) async {
    final host = await _storedHost(directory);
    if (host == null) throw OxHarnessException('请先打开本机项目共享。');
    return host;
  }

  Future<_DesktopHost?> _storedHost(String directory) async {
    final cwd = await projectDirectory(directory);
    final running = _hosts[cwd];
    if (running != null) return await running;
    if (await File('${_stateFor(cwd).path}/token').exists()) {
      return _resolveHost(cwd);
    }
    return null;
  }
}

Uri? _lanShareEndpoint(Object? value) {
  final uri = value is String ? parseOxRemoteHarnessEndpoint(value) : null;
  if (uri == null ||
      uri.scheme != 'http' ||
      InternetAddress.tryParse(uri.host) == null ||
      uri.path.isNotEmpty) {
    return null;
  }
  return uri;
}

final _dnsLabel = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
final _tailscaleSharePath = RegExp(r'^/ox-[0-9a-f]{16}$');

Uri? _tailscaleShareEndpoint(Object? value) {
  final uri = value is String ? parseOxRemoteHarnessEndpoint(value) : null;
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.length > 253 ||
      !uri.host.contains('.') ||
      InternetAddress.tryParse(uri.host) != null ||
      !uri.host.split('.').every(_dnsLabel.hasMatch) ||
      !_tailscaleSharePath.hasMatch(uri.path)) {
    return null;
  }
  return uri;
}

String _shareError(Object? code) => switch (code) {
  'share_bind_failed' => '无法在这个地址监听。请确认网络仍可用，或选一个新端口。',
  'share_already_active' => '项目已在共享，请先停止当前共享。',
  'share_not_running' => '请先打开本机项目共享。',
  'invalid_share_address' => '请选择本机的私有局域网或 Tailscale 地址。',
  'share_state_unavailable' => '无法保存共享地址，请检查本机存储。',
  'tailscale_unavailable' => '找不到可用的 Tailscale，请安装后重试。',
  'tailscale_not_connected' => 'Tailscale 未连通，请检查登录和设备 DNS。',
  'tailscale_port_unavailable' => 'Tailscale HTTPS 端口不可用，请检查现有共享。',
  'tailscale_https_unavailable' => '请在 Tailscale 中启用 HTTPS 后重试。',
  'tailscale_serve_failed' => '无法开启 Tailscale HTTPS 共享，请检查 Serve 状态。',
  'tailscale_share_inactive' => 'Tailscale HTTPS 共享已失效，请刷新共享状态。',
  'pairing_storage_unavailable' => '无法读取设备配对记录，请检查本机存储。',
  'device_not_found' => '此设备已移除，请刷新列表。',
  _ => '本机 Host 无法执行此操作，请刷新后重试。',
};
