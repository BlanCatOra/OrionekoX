import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

/// Active proxy engine mode. All modes operate strictly in userspace on
/// loopback (`127.0.0.1`) and never claim a system VPN slot.
enum OxProxyMode {
  off,
  mihomo,
  tailscaleOnly,
  tailscaleAndMihomo,
  manual;

  static OxProxyMode fromName(String? value) {
    for (final mode in values) {
      if (mode.name == value) return mode;
    }
    return OxProxyMode.off;
  }

  String get label {
    switch (this) {
      case OxProxyMode.off:
        return '关闭';
      case OxProxyMode.mihomo:
        return 'Mihomo 代理';
      case OxProxyMode.tailscaleOnly:
        return '仅 Tailscale';
      case OxProxyMode.tailscaleAndMihomo:
        return 'Tailscale + Mihomo';
      case OxProxyMode.manual:
        return '手动代理';
    }
  }
}

enum OxProxyScheme {
  http,
  https,
  socks5;

  static OxProxyScheme fromName(String? value) {
    for (final scheme in values) {
      if (scheme.name == value) return scheme;
    }
    return OxProxyScheme.http;
  }
}

enum OxProxyScope {
  apiRequests,
  shell,
  containerCli,
  other,
}

enum OxMihomoRuleMode {
  rule,
  global,
  direct;

  static OxMihomoRuleMode fromName(String? value) {
    for (final mode in values) {
      if (mode.name == value) return mode;
    }
    return OxMihomoRuleMode.rule;
  }

  String get label {
    switch (this) {
      case OxMihomoRuleMode.rule:
        return '规则 (Rule)';
      case OxMihomoRuleMode.global:
        return '全局 (Global)';
      case OxMihomoRuleMode.direct:
        return '直连 (Direct)';
    }
  }
}

class OxProxyScopes {
  const OxProxyScopes({
    this.apiRequests = true,
    this.shell = true,
    this.containerCli = true,
    this.other = true,
  });

  final bool apiRequests;
  final bool shell;
  final bool containerCli;
  final bool other;

  bool get anyEnabled => apiRequests || shell || containerCli || other;

  bool isEnabled(OxProxyScope scope) {
    switch (scope) {
      case OxProxyScope.apiRequests:
        return apiRequests;
      case OxProxyScope.shell:
        return shell;
      case OxProxyScope.containerCli:
        return containerCli;
      case OxProxyScope.other:
        return other;
    }
  }

  OxProxyScopes copyWith({
    bool? apiRequests,
    bool? shell,
    bool? containerCli,
    bool? other,
  }) {
    return OxProxyScopes(
      apiRequests: apiRequests ?? this.apiRequests,
      shell: shell ?? this.shell,
      containerCli: containerCli ?? this.containerCli,
      other: other ?? this.other,
    );
  }

  Map<String, dynamic> toJson() => {
        'apiRequests': apiRequests,
        'shell': shell,
        'containerCli': containerCli,
        'other': other,
      };

  factory OxProxyScopes.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const OxProxyScopes();
    return OxProxyScopes(
      apiRequests: json['apiRequests'] as bool? ?? true,
      shell: json['shell'] as bool? ?? true,
      containerCli: json['containerCli'] as bool? ?? true,
      other: json['other'] as bool? ?? true,
    );
  }
}

class OxMihomoProfile {
  const OxMihomoProfile({
    required this.id,
    required this.name,
    required this.sourceType,
    this.subscriptionUrl = '',
    this.rawYaml = '',
    this.updatedAtMs = 0,
    this.uploadBytes,
    this.downloadBytes,
    this.totalBytes,
    this.expireMs,
  });

  final String id;
  final String name;
  final String sourceType; // 'yaml' | 'subscription' | 'shareLinks'
  final String subscriptionUrl;
  final String rawYaml;
  final int updatedAtMs;
  final int? uploadBytes;
  final int? downloadBytes;
  final int? totalBytes;
  final int? expireMs;

  OxMihomoProfile copyWith({
    String? id,
    String? name,
    String? sourceType,
    String? subscriptionUrl,
    String? rawYaml,
    int? updatedAtMs,
    int? uploadBytes,
    int? downloadBytes,
    int? totalBytes,
    int? expireMs,
  }) {
    return OxMihomoProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      sourceType: sourceType ?? this.sourceType,
      subscriptionUrl: subscriptionUrl ?? this.subscriptionUrl,
      rawYaml: rawYaml ?? this.rawYaml,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      uploadBytes: uploadBytes ?? this.uploadBytes,
      downloadBytes: downloadBytes ?? this.downloadBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      expireMs: expireMs ?? this.expireMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sourceType': sourceType,
        'subscriptionUrl': subscriptionUrl,
        'rawYaml': rawYaml,
        'updatedAtMs': updatedAtMs,
        if (uploadBytes != null) 'uploadBytes': uploadBytes,
        if (downloadBytes != null) 'downloadBytes': downloadBytes,
        if (totalBytes != null) 'totalBytes': totalBytes,
        if (expireMs != null) 'expireMs': expireMs,
      };

  factory OxMihomoProfile.fromJson(Map<String, dynamic> json) {
    return OxMihomoProfile(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '未命名配置',
      sourceType: json['sourceType']?.toString() ?? 'yaml',
      subscriptionUrl: json['subscriptionUrl']?.toString() ?? '',
      rawYaml: json['rawYaml']?.toString() ?? '',
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      uploadBytes: (json['uploadBytes'] as num?)?.toInt(),
      downloadBytes: (json['downloadBytes'] as num?)?.toInt(),
      totalBytes: (json['totalBytes'] as num?)?.toInt(),
      expireMs: (json['expireMs'] as num?)?.toInt(),
    );
  }
}

class OxMihomoConfig {
  const OxMihomoConfig({
    this.profiles = const [],
    this.activeProfileId,
    this.ruleMode = OxMihomoRuleMode.rule,
    this.selectedGroup = 'PROXY',
    this.selectedNodes = const {},
    this.latencyTestUrl = 'https://www.gstatic.com/generate_204',
    this.binaryPathOverride,
  });

  final List<OxMihomoProfile> profiles;
  final String? activeProfileId;
  final OxMihomoRuleMode ruleMode;
  final String selectedGroup;
  final Map<String, String> selectedNodes;
  final String latencyTestUrl;
  final String? binaryPathOverride;

  OxMihomoProfile? get activeProfile {
    if (profiles.isEmpty) return null;
    if (activeProfileId != null) {
      for (final p in profiles) {
        if (p.id == activeProfileId) return p;
      }
    }
    return profiles.first;
  }

  OxMihomoConfig copyWith({
    List<OxMihomoProfile>? profiles,
    String? activeProfileId,
    bool clearActiveProfileId = false,
    OxMihomoRuleMode? ruleMode,
    String? selectedGroup,
    Map<String, String>? selectedNodes,
    String? latencyTestUrl,
    String? binaryPathOverride,
  }) {
    return OxMihomoConfig(
      profiles: profiles ?? this.profiles,
      activeProfileId:
          clearActiveProfileId ? null : (activeProfileId ?? this.activeProfileId),
      ruleMode: ruleMode ?? this.ruleMode,
      selectedGroup: selectedGroup ?? this.selectedGroup,
      selectedNodes: selectedNodes ?? this.selectedNodes,
      latencyTestUrl: latencyTestUrl ?? this.latencyTestUrl,
      binaryPathOverride: binaryPathOverride ?? this.binaryPathOverride,
    );
  }

  Map<String, dynamic> toJson() => {
        'profiles': profiles.map((p) => p.toJson()).toList(),
        if (activeProfileId != null) 'activeProfileId': activeProfileId,
        'ruleMode': ruleMode.name,
        'selectedGroup': selectedGroup,
        'selectedNodes': selectedNodes,
        'latencyTestUrl': latencyTestUrl,
        if (binaryPathOverride != null && binaryPathOverride!.isNotEmpty)
          'binaryPathOverride': binaryPathOverride,
      };

  factory OxMihomoConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const OxMihomoConfig();
    final rawProfiles = json['profiles'];
    final profiles = <OxMihomoProfile>[];
    if (rawProfiles is List) {
      for (final item in rawProfiles) {
        if (item is Map) {
          profiles.add(
            OxMihomoProfile.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    final rawNodes = json['selectedNodes'];
    final selectedNodes = <String, String>{};
    if (rawNodes is Map) {
      for (final entry in rawNodes.entries) {
        selectedNodes[entry.key.toString()] = entry.value.toString();
      }
    }
    return OxMihomoConfig(
      profiles: profiles,
      activeProfileId: json['activeProfileId']?.toString(),
      ruleMode: OxMihomoRuleMode.fromName(json['ruleMode']?.toString()),
      selectedGroup: json['selectedGroup']?.toString() ?? 'PROXY',
      selectedNodes: selectedNodes,
      latencyTestUrl: json['latencyTestUrl']?.toString() ??
          'https://www.gstatic.com/generate_204',
      binaryPathOverride: json['binaryPathOverride']?.toString(),
    );
  }
}

class OxTailscaleConfig {
  const OxTailscaleConfig({
    this.hostname = 'orionekox',
    this.loginServer = 'https://controlplane.tailscale.com',
    this.authKey = '',
    this.enableExitNode = false,
    this.exitNode = '',
    this.allowLanAccess = false,
    this.acceptDns = true,
    this.binaryPathOverride,
  });

  final String hostname;
  final String loginServer;
  final String authKey;
  final bool enableExitNode;
  final String exitNode;
  final bool allowLanAccess;
  final bool acceptDns;
  final String? binaryPathOverride;

  OxTailscaleConfig copyWith({
    String? hostname,
    String? loginServer,
    String? authKey,
    bool? enableExitNode,
    String? exitNode,
    bool? allowLanAccess,
    bool? acceptDns,
    String? binaryPathOverride,
  }) {
    return OxTailscaleConfig(
      hostname: hostname ?? this.hostname,
      loginServer: loginServer ?? this.loginServer,
      authKey: authKey ?? this.authKey,
      enableExitNode: enableExitNode ?? this.enableExitNode,
      exitNode: exitNode ?? this.exitNode,
      allowLanAccess: allowLanAccess ?? this.allowLanAccess,
      acceptDns: acceptDns ?? this.acceptDns,
      binaryPathOverride: binaryPathOverride ?? this.binaryPathOverride,
    );
  }

  Map<String, dynamic> toJson() => {
        'hostname': hostname,
        'loginServer': loginServer,
        if (authKey.isNotEmpty) 'authKey': authKey,
        'enableExitNode': enableExitNode,
        'exitNode': exitNode,
        'allowLanAccess': allowLanAccess,
        'acceptDns': acceptDns,
        if (binaryPathOverride != null && binaryPathOverride!.isNotEmpty)
          'binaryPathOverride': binaryPathOverride,
      };

  factory OxTailscaleConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const OxTailscaleConfig();
    return OxTailscaleConfig(
      hostname: json['hostname']?.toString().trim().isNotEmpty == true
          ? json['hostname'].toString().trim()
          : 'orionekox',
      loginServer: json['loginServer']?.toString().trim().isNotEmpty == true
          ? json['loginServer'].toString().trim()
          : 'https://controlplane.tailscale.com',
      authKey: json['authKey']?.toString() ?? '',
      enableExitNode: json['enableExitNode'] as bool? ?? false,
      exitNode: json['exitNode']?.toString() ?? '',
      allowLanAccess: json['allowLanAccess'] as bool? ?? false,
      acceptDns: json['acceptDns'] as bool? ?? true,
      binaryPathOverride: json['binaryPathOverride']?.toString(),
    );
  }
}

class OxNetworkProxyConfig {
  const OxNetworkProxyConfig({
    this.mode = OxProxyMode.off,
    this.scopes = const OxProxyScopes(),
    this.noProxy = defaultNoProxy,
    this.scheme = OxProxyScheme.http,
    this.host = '127.0.0.1',
    this.port = 7890,
    this.username = '',
    this.password = '',
    this.mihomo = const OxMihomoConfig(),
    this.tailscale = const OxTailscaleConfig(),
  });

  static const String defaultNoProxy =
      'localhost,127.0.0.1,::1,100.64.0.0/10,.local';

  static const List<String> proxyEnvKeys = [
    'HTTP_PROXY',
    'http_proxy',
    'HTTPS_PROXY',
    'https_proxy',
    'ALL_PROXY',
    'all_proxy',
    'NO_PROXY',
    'no_proxy',
  ];

  final OxProxyMode mode;
  final OxProxyScopes scopes;
  final String noProxy;
  final OxProxyScheme scheme;
  final String host;
  final int port;
  final String username;
  final String password;
  final OxMihomoConfig mihomo;
  final OxTailscaleConfig tailscale;

  bool get isEnabled => mode != OxProxyMode.off;

  String get effectiveNoProxyCsv {
    final seen = <String>{};
    final parts = <String>[];
    for (final raw in ['localhost', '127.0.0.1', '::1', ...noProxy.split(',')]) {
      final token = raw.trim();
      if (token.isEmpty) continue;
      if (seen.add(token.toLowerCase())) {
        parts.add(token);
      }
    }
    return parts.join(',');
  }

  Uri? get manualUpstreamUri {
    final trimmedHost = host.trim();
    if (trimmedHost.isEmpty || port <= 0 || port > 65535) return null;
    final userInfo = username.isNotEmpty
        ? (password.isNotEmpty ? '$username:$password' : username)
        : null;
    return Uri(
      scheme: scheme.name,
      userInfo: userInfo,
      host: trimmedHost,
      port: port,
    );
  }

  static bool matchesNoProxy(String rawHost, String noProxyCsv) {
    final normalized = _normalizeHost(rawHost);
    if (normalized.isEmpty) return true;
    if (_isLoopbackHost(normalized)) return true;

    final ipV4 = _parseIpv4(normalized);
    for (final rawRule in noProxyCsv.split(',')) {
      final rule = rawRule.trim().toLowerCase();
      if (rule.isEmpty) continue;
      if (rule == '*') return true;

      if (rule.contains('/')) {
        if (ipV4 != null && _matchesCidrV4(ipV4, rule)) {
          return true;
        }
        continue;
      }

      final cleanRule = rule.startsWith('*.')
          ? rule.substring(1) // '.example.com'
          : rule;
      if (cleanRule.startsWith('.')) {
        final suffix = cleanRule;
        final bare = cleanRule.substring(1);
        if (normalized == bare || normalized.endsWith(suffix)) {
          return true;
        }
      } else {
        if (normalized == cleanRule || normalized.endsWith('.$cleanRule')) {
          return true;
        }
      }
    }
    return false;
  }

  static Map<String, String> buildProcessEnv({
    required String? httpProxyUrl,
    String? socksProxyUrl,
    required String noProxyCsv,
  }) {
    final env = <String, String>{};
    if (httpProxyUrl != null && httpProxyUrl.isNotEmpty) {
      env['HTTP_PROXY'] = httpProxyUrl;
      env['http_proxy'] = httpProxyUrl;
      env['HTTPS_PROXY'] = httpProxyUrl;
      env['https_proxy'] = httpProxyUrl;
    }
    final allProxy =
        (socksProxyUrl != null && socksProxyUrl.isNotEmpty) ? socksProxyUrl : httpProxyUrl;
    if (allProxy != null && allProxy.isNotEmpty) {
      env['ALL_PROXY'] = allProxy;
      env['all_proxy'] = allProxy;
    }
    if (env.isNotEmpty && noProxyCsv.isNotEmpty) {
      env['NO_PROXY'] = noProxyCsv;
      env['no_proxy'] = noProxyCsv;
    }
    return env;
  }

  OxNetworkProxyConfig copyWith({
    OxProxyMode? mode,
    OxProxyScopes? scopes,
    String? noProxy,
    OxProxyScheme? scheme,
    String? host,
    int? port,
    String? username,
    String? password,
    OxMihomoConfig? mihomo,
    OxTailscaleConfig? tailscale,
  }) {
    return OxNetworkProxyConfig(
      mode: mode ?? this.mode,
      scopes: scopes ?? this.scopes,
      noProxy: noProxy ?? this.noProxy,
      scheme: scheme ?? this.scheme,
      host: host ?? this.host,
      port: port ?? this.port,
      username: username ?? this.username,
      password: password ?? this.password,
      mihomo: mihomo ?? this.mihomo,
      tailscale: tailscale ?? this.tailscale,
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'scopes': scopes.toJson(),
        'noProxy': noProxy,
        'scheme': scheme.name,
        'host': host,
        'port': port,
        if (username.isNotEmpty) 'username': username,
        if (password.isNotEmpty) 'password': password,
        'mihomo': mihomo.toJson(),
        'tailscale': tailscale.toJson(),
      };

  factory OxNetworkProxyConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const OxNetworkProxyConfig();
    return OxNetworkProxyConfig(
      mode: OxProxyMode.fromName(json['mode']?.toString()),
      scopes: OxProxyScopes.fromJson(
        json['scopes'] is Map
            ? Map<String, dynamic>.from(json['scopes'] as Map)
            : null,
      ),
      noProxy: json['noProxy']?.toString() ?? defaultNoProxy,
      scheme: OxProxyScheme.fromName(json['scheme']?.toString()),
      host: json['host']?.toString() ?? '127.0.0.1',
      port: (json['port'] as num?)?.toInt() ?? 7890,
      username: json['username']?.toString() ?? '',
      password: json['password']?.toString() ?? '',
      mihomo: OxMihomoConfig.fromJson(
        json['mihomo'] is Map
            ? Map<String, dynamic>.from(json['mihomo'] as Map)
            : null,
      ),
      tailscale: OxTailscaleConfig.fromJson(
        json['tailscale'] is Map
            ? Map<String, dynamic>.from(json['tailscale'] as Map)
            : null,
      ),
    );
  }

  static String _normalizeHost(String raw) {
    var s = raw.trim().toLowerCase();
    if (s.startsWith('[') && s.endsWith(']')) {
      s = s.substring(1, s.length - 1);
    }
    return s;
  }

  static bool _isLoopbackHost(String normalized) {
    if (normalized == 'localhost' ||
        normalized == '::1' ||
        normalized == '0:0:0:0:0:0:0:1') {
      return true;
    }
    final ip = _parseIpv4(normalized);
    if (ip != null && ((ip >> 24) & 0xFF) == 127) {
      return true;
    }
    return false;
  }

  static int? _parseIpv4(String host) {
    final addr = InternetAddress.tryParse(host);
    if (addr == null || addr.type != InternetAddressType.IPv4) return null;
    final b = addr.rawAddress;
    return (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
  }

  static bool _matchesCidrV4(int ip, String cidr) {
    final slash = cidr.indexOf('/');
    if (slash <= 0) return false;
    final netIp = _parseIpv4(cidr.substring(0, slash));
    final prefix = int.tryParse(cidr.substring(slash + 1));
    if (netIp == null || prefix == null || prefix < 0 || prefix > 32) {
      return false;
    }
    if (prefix == 0) return true;
    final mask = (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
    return (ip & mask) == (netIp & mask);
  }
}

/// Parses proxy share links (`vless://`, `trojan://`, `ss://`, `vmess://`,
/// `hy2://`, `hysteria2://`) or base64-encoded link subscriptions into Mihomo
/// YAML configurations.
class OxProxyLinkParser {
  static List<Map<String, dynamic>> parseShareInput(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const [];

    var decoded = trimmed;
    if (!trimmed.contains('://')) {
      final maybe = _tryDecodeBase64Utf8(trimmed);
      if (maybe != null && maybe.contains('://')) {
        decoded = maybe;
      }
    }

    final proxies = <Map<String, dynamic>>[];
    final usedNames = <String>{};

    for (final rawLine in LineSplitter.split(decoded)) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final parsed = _parseSingleLink(line);
      if (parsed == null) continue;
      final baseName = (parsed['name']?.toString().trim().isNotEmpty == true)
          ? parsed['name'].toString().trim()
          : '${parsed['type']}-${proxies.length + 1}';
      var unique = baseName;
      var suffix = 2;
      while (!usedNames.add(unique)) {
        unique = '$baseName ($suffix)';
        suffix++;
      }
      parsed['name'] = unique;
      proxies.add(parsed);
    }
    return proxies;
  }

  static String buildMihomoYamlFromProxies(
    List<Map<String, dynamic>> proxies, {
    String groupName = 'PROXY',
  }) {
    if (proxies.isEmpty) {
      throw const FormatException('未解析到有效节点（支持 vless://、trojan://、ss://、vmess://、hy2://）');
    }
    final names = proxies.map((p) => p['name'].toString()).toList();
    final root = <String, dynamic>{
      'proxies': proxies,
      'proxy-groups': [
        {
          'name': groupName,
          'type': 'select',
          'proxies': ['AUTO', ...names, 'DIRECT'],
        },
        {
          'name': 'AUTO',
          'type': 'url-test',
          'proxies': names,
          'url': 'https://www.gstatic.com/generate_204',
          'interval': 300,
        },
      ],
      'rules': [
        'IP-CIDR,127.0.0.0/8,DIRECT,no-resolve',
        'GEOIP,PRIVATE,DIRECT,no-resolve',
        'MATCH,$groupName',
      ],
    };
    return OxMihomoYamlBuilder.encodeYaml(root);
  }

  static Map<String, dynamic>? _parseSingleLink(String line) {
    final lower = line.toLowerCase();
    if (lower.startsWith('vless://')) return _parseVless(line);
    if (lower.startsWith('trojan://')) return _parseTrojan(line);
    if (lower.startsWith('ss://')) return _parseShadowsocks(line);
    if (lower.startsWith('vmess://')) return _parseVmess(line);
    if (lower.startsWith('hy2://') || lower.startsWith('hysteria2://')) {
      return _parseHysteria2(line);
    }
    return null;
  }

  static Map<String, dynamic>? _parseVless(String link) {
    final uri = Uri.tryParse(link);
    if (uri == null || uri.host.isEmpty || uri.userInfo.isEmpty) return null;
    final port = uri.hasPort ? uri.port : 443;
    final q = uri.queryParameters;
    final security = (q['security'] ?? '').toLowerCase();
    final network = (q['type'] ?? q['net'] ?? 'tcp').toLowerCase();
    final name = uri.fragment.isNotEmpty
        ? Uri.decodeComponent(uri.fragment)
        : '${uri.host}:$port';

    final map = <String, dynamic>{
      'name': name,
      'type': 'vless',
      'server': uri.host,
      'port': port,
      'uuid': Uri.decodeComponent(uri.userInfo),
      'udp': true,
    };

    if (security == 'tls' || security == 'reality') {
      map['tls'] = true;
    }
    final sni = q['sni'] ?? q['peer'];
    if (sni != null && sni.isNotEmpty) {
      map['servername'] = sni;
    }
    final fp = q['fp'];
    if (fp != null && fp.isNotEmpty) {
      map['client-fingerprint'] = fp;
    }
    final flow = q['flow'];
    if (flow != null && flow.isNotEmpty) {
      map['flow'] = flow;
    }
    final alpn = q['alpn'];
    if (alpn != null && alpn.isNotEmpty) {
      map['alpn'] =
          alpn.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    }
    if (q['allowInsecure'] == '1' ||
        q['allowInsecure'] == 'true' ||
        q['insecure'] == '1' ||
        q['insecure'] == 'true') {
      map['skip-cert-verify'] = true;
    }

    if (security == 'reality') {
      final pbk = q['pbk'] ?? '';
      final sid = q['sid'] ?? '';
      map['reality-opts'] = <String, dynamic>{
        if (pbk.isNotEmpty) 'public-key': pbk,
        if (sid.isNotEmpty) 'short-id': sid,
      };
    }

    if (network == 'ws' || network == 'httpupgrade') {
      map['network'] = 'ws';
      final wsOpts = <String, dynamic>{
        'path': (q['path']?.isNotEmpty == true) ? q['path']! : '/',
      };
      if (q['host']?.isNotEmpty == true) {
        wsOpts['headers'] = {'Host': q['host']!};
      }
      map['ws-opts'] = wsOpts;
    } else if (network == 'grpc') {
      map['network'] = 'grpc';
      final serviceName = q['serviceName'] ?? q['path'] ?? '';
      if (serviceName.isNotEmpty) {
        map['grpc-opts'] = {'grpc-service-name': serviceName};
      }
    } else if (network == 'h2') {
      map['network'] = 'h2';
      map['h2-opts'] = {
        'path': (q['path']?.isNotEmpty == true) ? q['path']! : '/',
        if (q['host']?.isNotEmpty == true) 'host': [q['host']!],
      };
    } else if (network != 'tcp') {
      map['network'] = network;
    }

    return map;
  }

  static Map<String, dynamic>? _parseTrojan(String link) {
    final uri = Uri.tryParse(link);
    if (uri == null || uri.host.isEmpty || uri.userInfo.isEmpty) return null;
    final port = uri.hasPort ? uri.port : 443;
    final q = uri.queryParameters;
    final name = uri.fragment.isNotEmpty
        ? Uri.decodeComponent(uri.fragment)
        : '${uri.host}:$port';
    final map = <String, dynamic>{
      'name': name,
      'type': 'trojan',
      'server': uri.host,
      'port': port,
      'password': Uri.decodeComponent(uri.userInfo),
      'udp': true,
    };
    final sni = q['sni'] ?? q['peer'];
    if (sni != null && sni.isNotEmpty) {
      map['sni'] = sni;
    }
    if (q['fp']?.isNotEmpty == true) {
      map['client-fingerprint'] = q['fp']!;
    }
    if (q['allowInsecure'] == '1' || q['allowInsecure'] == 'true') {
      map['skip-cert-verify'] = true;
    }
    final network = (q['type'] ?? '').toLowerCase();
    if (network == 'ws') {
      map['network'] = 'ws';
      map['ws-opts'] = {
        'path': (q['path']?.isNotEmpty == true) ? q['path']! : '/',
        if (q['host']?.isNotEmpty == true) 'headers': {'Host': q['host']!},
      };
    } else if (network == 'grpc' && q['serviceName']?.isNotEmpty == true) {
      map['network'] = 'grpc';
      map['grpc-opts'] = {'grpc-service-name': q['serviceName']!};
    }
    return map;
  }

  static Map<String, dynamic>? _parseShadowsocks(String link) {
    var body = link.substring(5);
    var name = '';
    final hashIdx = body.indexOf('#');
    if (hashIdx >= 0) {
      name = Uri.decodeComponent(body.substring(hashIdx + 1));
      body = body.substring(0, hashIdx);
    }
    final qIdx = body.indexOf('?');
    if (qIdx >= 0) {
      body = body.substring(0, qIdx);
    }

    String? method;
    String? password;
    String? host;
    int? port;

    if (body.contains('@')) {
      final atIdx = body.lastIndexOf('@');
      final userPart = body.substring(0, atIdx);
      final hostPart = body.substring(atIdx + 1);
      final decodedUser = userPart.contains(':')
          ? Uri.decodeComponent(userPart)
          : (_tryDecodeBase64Utf8(userPart) ?? userPart);
      final colon = decodedUser.indexOf(':');
      if (colon <= 0) return null;
      method = decodedUser.substring(0, colon);
      password = decodedUser.substring(colon + 1);
      final hp = _splitHostPort(hostPart);
      if (hp == null) return null;
      host = hp.$1;
      port = hp.$2;
    } else {
      final decoded = _tryDecodeBase64Utf8(body);
      if (decoded == null || !decoded.contains('@')) return null;
      final atIdx = decoded.lastIndexOf('@');
      final userPart = decoded.substring(0, atIdx);
      final hostPart = decoded.substring(atIdx + 1);
      final colon = userPart.indexOf(':');
      if (colon <= 0) return null;
      method = userPart.substring(0, colon);
      password = userPart.substring(colon + 1);
      final hp = _splitHostPort(hostPart);
      if (hp == null) return null;
      host = hp.$1;
      port = hp.$2;
    }

    return {
      'name': name.isNotEmpty ? name : '$host:$port',
      'type': 'ss',
      'server': host,
      'port': port,
      'cipher': method,
      'password': password,
      'udp': true,
    };
  }

  static Map<String, dynamic>? _parseVmess(String link) {
    final b64 = link.substring(8).trim();
    final jsonText = _tryDecodeBase64Utf8(b64);
    if (jsonText == null) return null;
    try {
      final obj = jsonDecode(jsonText);
      if (obj is! Map) return null;
      final server = obj['add']?.toString() ?? '';
      final port = int.tryParse(obj['port']?.toString() ?? '') ?? 0;
      final uuid = obj['id']?.toString() ?? '';
      if (server.isEmpty || port <= 0 || uuid.isEmpty) return null;
      final map = <String, dynamic>{
        'name': (obj['ps']?.toString().isNotEmpty == true)
            ? obj['ps'].toString()
            : '$server:$port',
        'type': 'vmess',
        'server': server,
        'port': port,
        'uuid': uuid,
        'alterId': int.tryParse(obj['aid']?.toString() ?? '0') ?? 0,
        'cipher': (obj['scy']?.toString().isNotEmpty == true)
            ? obj['scy'].toString()
            : 'auto',
        'udp': true,
      };
      if (obj['tls']?.toString() == 'tls') {
        map['tls'] = true;
        if (obj['sni']?.toString().isNotEmpty == true) {
          map['servername'] = obj['sni'].toString();
        }
      }
      final net = obj['net']?.toString().toLowerCase() ?? '';
      if (net == 'ws') {
        map['network'] = 'ws';
        map['ws-opts'] = {
          'path': (obj['path']?.toString().isNotEmpty == true)
              ? obj['path'].toString()
              : '/',
          if (obj['host']?.toString().isNotEmpty == true)
            'headers': {'Host': obj['host'].toString()},
        };
      }
      return map;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? _parseHysteria2(String link) {
    final normalized = link.startsWith('hy2://')
        ? 'hysteria2://${link.substring(6)}'
        : link;
    final uri = Uri.tryParse(normalized);
    if (uri == null || uri.host.isEmpty) return null;
    final port = uri.hasPort ? uri.port : 443;
    final q = uri.queryParameters;
    final name = uri.fragment.isNotEmpty
        ? Uri.decodeComponent(uri.fragment)
        : '${uri.host}:$port';
    return {
      'name': name,
      'type': 'hysteria2',
      'server': uri.host,
      'port': port,
      'password': Uri.decodeComponent(uri.userInfo),
      if (q['sni']?.isNotEmpty == true) 'sni': q['sni']!,
      if (q['insecure'] == '1' || q['insecure'] == 'true')
        'skip-cert-verify': true,
    };
  }

  static (String, int)? _splitHostPort(String hostPort) {
    if (hostPort.startsWith('[')) {
      final close = hostPort.indexOf(']');
      if (close <= 1) return null;
      final host = hostPort.substring(1, close);
      final rest = hostPort.substring(close + 1);
      if (!rest.startsWith(':')) return null;
      final port = int.tryParse(rest.substring(1));
      if (port == null || port <= 0) return null;
      return (host, port);
    }
    final colon = hostPort.lastIndexOf(':');
    if (colon <= 0) return null;
    final host = hostPort.substring(0, colon);
    final port = int.tryParse(hostPort.substring(colon + 1));
    if (host.isEmpty || port == null || port <= 0) return null;
    return (host, port);
  }

  static String? _tryDecodeBase64Utf8(String raw) {
    final compact = raw.replaceAll(RegExp(r'\s+'), '');
    if (compact.isEmpty) return null;
    final padded = compact.padRight((compact.length + 3) ~/ 4 * 4, '=');
    try {
      return utf8.decode(base64Decode(padded), allowMalformed: false);
    } catch (_) {
      try {
        return utf8.decode(base64Url.decode(padded), allowMalformed: false);
      } catch (_) {
        return null;
      }
    }
  }
}

/// Builds a sanitized runtime YAML for Mihomo that strictly runs in userspace
/// on `127.0.0.1` with TUN disabled (`tun.enable = false`).
class OxMihomoYamlBuilder {
  static String buildRuntimeYaml({
    required String sourceYaml,
    required int mixedPort,
    required int controllerPort,
    required String controllerSecret,
    required OxMihomoRuleMode ruleMode,
    int? tailscaleSocksPort,
    bool chainViaTailscale = false,
    bool hasGeoIp = false,
    bool hasGeoSite = false,
  }) {
    final parsed = loadYaml(sourceYaml.trim().isEmpty ? '{}' : sourceYaml);
    final root = parsed is YamlMap
        ? _toDartMap(parsed)
        : <String, dynamic>{};

    root.remove('port');
    root.remove('socks-port');
    root.remove('redir-port');
    root.remove('tproxy-port');

    root['mixed-port'] = mixedPort;
    root['bind-address'] = '127.0.0.1';
    root['allow-lan'] = false;
    root['mode'] = ruleMode.name;
    root['external-controller'] = '127.0.0.1:$controllerPort';
    root['secret'] = controllerSecret;
    root['tun'] = {'enable': false};
    root['geo-auto-update'] = false;
    if (!hasGeoIp && !hasGeoSite) {
      root['geodata-mode'] = false;
    }

    _normalizeProxies(root);
    _sanitizeDns(root, hasGeoIp: hasGeoIp, hasGeoSite: hasGeoSite);
    _sanitizeRules(root, hasGeoIp: hasGeoIp, hasGeoSite: hasGeoSite);

    if (chainViaTailscale &&
        tailscaleSocksPort != null &&
        tailscaleSocksPort > 0) {
      const tsProxyName = 'tailscale-exit';
      final proxies = _toDartList(root['proxies']);
      proxies.removeWhere(
        (item) => item is Map && item['name']?.toString() == tsProxyName,
      );
      proxies.add({
        'name': tsProxyName,
        'type': 'socks5',
        'server': '127.0.0.1',
        'port': tailscaleSocksPort,
        'udp': true,
      });
      root['proxies'] = proxies;

      final rules = _toDartList(root['rules'])
          .map((e) => e.toString())
          .where((r) => !r.contains(',$tsProxyName'))
          .toList();
      root['rules'] = [
        'IP-CIDR,100.64.0.0/10,$tsProxyName,no-resolve',
        'DOMAIN-SUFFIX,ts.net,$tsProxyName',
        ...rules,
      ];
    }

    return encodeYaml(root);
  }

  static void _normalizeProxies(Map<String, dynamic> root) {
    final rawProxies = root['proxies'];
    if (rawProxies is! List) return;
    final normalized = <dynamic>[];
    for (final item in rawProxies) {
      if (item is! Map) {
        normalized.add(item);
        continue;
      }
      final map = Map<String, dynamic>.from(item);
      for (final key in const ['name', 'uuid', 'password', 'servername', 'sni']) {
        if (map.containsKey(key) && map[key] != null) {
          map[key] = map[key].toString();
        }
      }
      if (map['reality-opts'] is Map) {
        final ro = Map<String, dynamic>.from(map['reality-opts'] as Map);
        for (final key in const ['public-key', 'short-id']) {
          if (ro.containsKey(key) && ro[key] != null) {
            ro[key] = ro[key].toString();
          }
        }
        map['reality-opts'] = ro;
      }
      normalized.add(map);
    }
    root['proxies'] = normalized;
  }

  static void _sanitizeDns(
    Map<String, dynamic> root, {
    required bool hasGeoIp,
    required bool hasGeoSite,
  }) {
    final dnsRaw = root['dns'];
    if (dnsRaw is! Map) return;
    final dns = Map<String, dynamic>.from(dnsRaw);
    dns['enhanced-mode'] = 'redir-host';
    dns.remove('fake-ip-range');
    dns.remove('fake-ip-filter');
    const fallbackDns = ['223.5.5.5', '119.29.29.29', '1.1.1.1'];
    if (dns['default-nameserver'] is! List ||
        (dns['default-nameserver'] as List).isEmpty) {
      dns['default-nameserver'] = List<String>.from(fallbackDns);
    }
    if (dns['nameserver'] is! List || (dns['nameserver'] as List).isEmpty) {
      dns['nameserver'] = List<String>.from(fallbackDns);
    }
    if (dns['fallback-filter'] is Map) {
      final ff = Map<String, dynamic>.from(dns['fallback-filter'] as Map);
      if (!hasGeoIp) {
        ff['geoip'] = false;
        ff.remove('geoip-code');
      }
      if (!hasGeoSite) ff.remove('geosite');
      dns['fallback-filter'] = ff;
    }
    if (!hasGeoSite && dns['nameserver-policy'] is Map) {
      final policy = Map<String, dynamic>.from(dns['nameserver-policy'] as Map);
      policy.removeWhere((k, _) => k.toString().toLowerCase().contains('geosite:'));
      if (policy.isEmpty) {
        dns.remove('nameserver-policy');
      } else {
        dns['nameserver-policy'] = policy;
      }
    }
    root['dns'] = dns;
  }

  static void _sanitizeRules(
    Map<String, dynamic> root, {
    required bool hasGeoIp,
    required bool hasGeoSite,
  }) {
    final rawRules = root['rules'];
    if (rawRules is! List) return;
    final sanitized = <String>[];
    for (final entry in rawRules) {
      final rule = entry.toString().trim();
      if (rule.isEmpty) continue;
      final upper = rule.toUpperCase();
      if (upper.startsWith('GEOIP,')) {
        if (hasGeoIp) {
          sanitized.add(rule);
        } else {
          final parts = rule.split(',');
          if (parts.length >= 3 && parts[1].trim().toUpperCase() == 'PRIVATE') {
            final target = parts[2].trim();
            sanitized.add('IP-CIDR,127.0.0.0/8,$target,no-resolve');
            for (final (a, b, prefix) in const [
              (10, 0, 8),
              (172, 16, 12),
              (192, 168, 16),
            ]) {
              sanitized.add('IP-CIDR,$a.$b.0.0/$prefix,$target,no-resolve');
            }
          }
        }
        continue;
      }
      if (upper.startsWith('GEOSITE,')) {
        if (hasGeoSite) sanitized.add(rule);
        continue;
      }
      sanitized.add(rule);
    }
    root['rules'] = sanitized;
  }

  static String encodeYaml(Object? value) {
    final buffer = StringBuffer();
    _writeYaml(buffer, value, 0);
    return buffer.toString();
  }

  static Map<String, dynamic> _toDartMap(YamlMap source) {
    final result = <String, dynamic>{};
    for (final entry in source.entries) {
      result[entry.key.toString()] = _toDartValue(entry.value);
    }
    return result;
  }

  static List<dynamic> _toDartList(Object? source) {
    if (source is YamlList) {
      return source.map(_toDartValue).toList();
    }
    if (source is List) {
      return source.map(_toDartValue).toList();
    }
    return <dynamic>[];
  }

  static dynamic _toDartValue(Object? value) {
    if (value is YamlMap) return _toDartMap(value);
    if (value is YamlList) return _toDartList(value);
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), _toDartValue(v)));
    }
    if (value is List) {
      return value.map(_toDartValue).toList();
    }
    return value;
  }

  static void _writeYaml(StringBuffer buf, Object? value, int indent) {
    final pad = '  ' * indent;
    if (value is Map) {
      if (value.isEmpty) {
        buf.writeln('{}');
        return;
      }
      for (final entry in value.entries) {
        final k = entry.key.toString();
        final v = entry.value;
        if (v is Map && v.isNotEmpty) {
          buf.writeln('$pad$k:');
          _writeYaml(buf, v, indent + 1);
        } else if (v is List && v.isNotEmpty) {
          buf.writeln('$pad$k:');
          _writeYaml(buf, v, indent + 1);
        } else {
          buf.writeln('$pad$k: ${_formatScalar(v)}');
        }
      }
      return;
    }
    if (value is List) {
      if (value.isEmpty) {
        buf.writeln('[]');
        return;
      }
      for (final item in value) {
        if (item is Map && item.isNotEmpty) {
          var first = true;
          for (final entry in item.entries) {
            final prefix = first ? '$pad- ' : '$pad  ';
            first = false;
            final k = entry.key.toString();
            final v = entry.value;
            if ((v is Map && v.isNotEmpty) || (v is List && v.isNotEmpty)) {
              buf.writeln('$prefix$k:');
              _writeYaml(buf, v, indent + 2);
            } else {
              buf.writeln('$prefix$k: ${_formatScalar(v)}');
            }
          }
        } else if (item is List && item.isNotEmpty) {
          buf.writeln('$pad-');
          _writeYaml(buf, item, indent + 1);
        } else {
          buf.writeln('$pad- ${_formatScalar(item)}');
        }
      }
      return;
    }
    buf.writeln('$pad${_formatScalar(value)}');
  }

  static String _formatScalar(Object? v) {
    if (v == null) return 'null';
    if (v is bool || v is num) return v.toString();
    if (v is Map && v.isEmpty) return '{}';
    if (v is List && v.isEmpty) return '[]';
    return jsonEncode(v.toString());
  }
}
