import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// 系统凭据密文的统一前缀。
const String oxVaultPrefix = 'ox1:';

/// 判断字符串是否为已封装的 Vault 密文。
bool isOxVaultWrapped(String? value) =>
    value != null && value.startsWith(oxVaultPrefix);

/// 凭据加解密异常。
class OxVaultException implements Exception {
  const OxVaultException(this.message, {this.code = 'VAULT_ERROR'});

  final String message;
  final String code;

  @override
  String toString() => 'OxVaultException($code): $message';
}

/// 平台凭据通道可用性状态。
enum OxVaultPlatformState {
  available,
  unsupportedPlatform,
  channelMissing,
  bindingUninitialized,
  keystoreUnavailable,
}

/// 平台凭据通道状态快照。
class OxVaultAvailability {
  const OxVaultAvailability({
    required this.state,
    required this.code,
    required this.message,
  });

  final OxVaultPlatformState state;
  final String code;
  final String message;

  bool get isAvailable => state == OxVaultPlatformState.available;
}

/// 单条凭据解封状态。
enum OxUnwrapStatus { ok, plaintext, empty, corrupted }

/// 单条凭据解封结果。
class OxUnwrapItem {
  const OxUnwrapItem({required this.status, this.value = '', this.error = ''});

  final OxUnwrapStatus status;
  final String value;
  final String error;
}

/// 凭据加解密客户端抽象，用于平台通道调用与测试替身注入。
abstract interface class OxVaultClient {
  static const String channelName = 'orionekox/vault';

  /// 批量加密明文凭据；任一条失败时整体抛 [OxVaultException]。
  Future<Map<String, String>> wrapBatch(Map<String, String> entries);

  /// 批量解封存储值；单条密文损坏时在对应条目返回 [OxUnwrapStatus.corrupted]，
  /// 通道或 Keystore 整体不可用时抛 [OxVaultException]。
  Future<Map<String, OxUnwrapItem>> unwrapBatch(Map<String, String> entries);
}

/// 系统凭据通道，使用 AndroidKeyStore、Linux Secret Service 或 Windows DPAPI。
class OxPlatformVaultClient implements OxVaultClient {
  static Future<bool> copySecret(String value) async {
    if (value.isEmpty || isOxVaultWrapped(value)) return false;
    try {
      if (Platform.isAndroid) {
        return await const MethodChannel(OxVaultClient.channelName)
            .invokeMethod<bool>('copySecret', {'text': value}) == true;
      }
      await Clipboard.setData(ClipboardData(text: value));
      return true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  OxPlatformVaultClient({
    MethodChannel? channel,
    bool? isAndroidOverride,
    bool? isLinuxOverride,
  }) : _channel = channel ?? const MethodChannel(OxVaultClient.channelName),
       _isAndroid = isAndroidOverride ?? Platform.isAndroid,
       _isLinux =
           isLinuxOverride ?? (isAndroidOverride == null && Platform.isLinux);

  final MethodChannel _channel;
  final bool _isAndroid;
  final bool _isLinux;
  bool get _isWindows => !_isAndroid && !_isLinux && Platform.isWindows;
  bool get _supported => _isAndroid || _isLinux || _isWindows;
  String get _storeName => _isLinux
      ? '系统钥匙环'
      : _isWindows ? 'Windows 凭据保护' : 'AndroidKeyStore';

  // Flutter Linux 以 C 字符串传递槽位名和值，含 NUL 的文本需要无损编码。
  String _wireKey(String slot) =>
      _isLinux && (slot.contains('\u0000') || slot.startsWith('~ox-key:'))
      ? '~ox-key:${base64Url.encode(utf8.encode(slot))}'
      : slot;
  Map<String, Object> _wireEntries(Map<String, String> entries) => {
    for (final e in entries.entries)
      _wireKey(e.key): _isLinux && e.value.contains('\u0000')
          ? Uint8List.fromList(utf8.encode(e.value))
          : e.value,
  };

  /// 探测当前平台原生凭据通道与 Keystore 可用性。
  Future<OxVaultAvailability> checkAvailability() async {
    final Map<dynamic, dynamic>? resp;
    try {
      resp = await _channel.invokeMethod<Map<dynamic, dynamic>>('isAvailable');
    } on MissingPluginException {
      final ex = _missingChannelException();
      return OxVaultAvailability(
        state: _supported
            ? OxVaultPlatformState.channelMissing
            : OxVaultPlatformState.unsupportedPlatform,
        code: ex.code,
        message: ex.message,
      );
    } on PlatformException catch (e) {
      return OxVaultAvailability(
        state: OxVaultPlatformState.keystoreUnavailable,
        code: e.code,
        message: e.message ?? '原生凭据通道返回异常',
      );
    } catch (e) {
      final ex = _unavailableBindingException(e);
      return OxVaultAvailability(
        state: _supported
            ? OxVaultPlatformState.bindingUninitialized
            : OxVaultPlatformState.unsupportedPlatform,
        code: ex.code,
        message: ex.message,
      );
    }

    if (resp != null && resp['ok'] == true) {
      return OxVaultAvailability(
        state: OxVaultPlatformState.available,
        code: 'OK',
        message: '${_storeName}可用',
      );
    }
    final code =
        resp?['code']?.toString() ??
        (_isLinux ? 'KEYRING_UNAVAILABLE' : 'KEYSTORE_UNAVAILABLE');
    final error = resp?['error']?.toString() ?? '${_storeName}不可用';
    return OxVaultAvailability(
      state: OxVaultPlatformState.keystoreUnavailable,
      code: code,
      message: error,
    );
  }

  @override
  Future<Map<String, String>> wrapBatch(Map<String, String> entries) async {
    if (entries.isEmpty) return const <String, String>{};
    final Map<dynamic, dynamic>? resp;
    try {
      resp = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'wrapBatch',
        <String, dynamic>{'entries': _wireEntries(entries)},
      );
    } on MissingPluginException {
      throw _missingChannelException();
    } on PlatformException catch (e) {
      throw OxVaultException(e.message ?? '原生凭据加密调用异常', code: e.code);
    } catch (e) {
      throw _unavailableBindingException(e);
    }

    if (resp == null || resp['ok'] != true) {
      final code = resp?['code']?.toString() ?? 'WRAP_FAILED';
      final error = resp?['error']?.toString() ?? '原生凭据加密失败';
      throw OxVaultException(error, code: code);
    }

    final rawEntries = resp['entries'];
    if (rawEntries is! Map) {
      throw const OxVaultException(
        '原生凭据加密返回结构缺失 entries',
        code: 'INVALID_RESPONSE',
      );
    }

    final out = <String, String>{};
    for (final entry in entries.entries) {
      if (entry.value.isEmpty) {
        out[entry.key] = '';
        continue;
      }
      final wrapped = rawEntries[_wireKey(entry.key)]?.toString() ?? '';
      if (!isOxVaultWrapped(wrapped) ||
          wrapped.length <= oxVaultPrefix.length) {
        throw OxVaultException(
          '原生凭据加密未返回有效密文（slot=${entry.key}）',
          code: 'INVALID_CIPHERTEXT',
        );
      }
      out[entry.key] = wrapped;
    }
    return out;
  }

  @override
  Future<Map<String, OxUnwrapItem>> unwrapBatch(
    Map<String, String> entries,
  ) async {
    if (entries.isEmpty) return const <String, OxUnwrapItem>{};
    final Map<dynamic, dynamic>? resp;
    try {
      resp = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'unwrapBatch',
        <String, dynamic>{'entries': _wireEntries(entries)},
      );
    } on MissingPluginException {
      throw _missingChannelException();
    } on PlatformException catch (e) {
      throw OxVaultException(e.message ?? '原生凭据解密调用异常', code: e.code);
    } catch (e) {
      throw _unavailableBindingException(e);
    }

    if (resp == null || resp['ok'] != true) {
      final code = resp?['code']?.toString() ?? 'UNWRAP_FAILED';
      final error = resp?['error']?.toString() ?? '原生凭据解密失败';
      throw OxVaultException(error, code: code);
    }

    final rawEntries = resp['entries'];
    if (rawEntries is! Map) {
      throw const OxVaultException(
        '原生凭据解密返回结构缺失 entries',
        code: 'INVALID_RESPONSE',
      );
    }

    final out = <String, OxUnwrapItem>{};
    for (final key in entries.keys) {
      final item = rawEntries[_wireKey(key)];
      if (item is! Map) {
        out[key] = const OxUnwrapItem(
          status: OxUnwrapStatus.corrupted,
          error: '缺失解密结果条目',
        );
        continue;
      }
      final statusStr = item['status']?.toString() ?? '';
      final rawValue = item['value'];
      String value;
      try {
        value = rawValue is Uint8List
            ? utf8.decode(rawValue)
            : rawValue?.toString() ?? '';
      } on FormatException {
        out[key] = const OxUnwrapItem(
          status: OxUnwrapStatus.corrupted,
          error: '解封内容不是有效的 UTF-8 文本',
        );
        continue;
      }
      final error = item['error']?.toString() ?? '';
      final status = switch (statusStr) {
        'ok' => OxUnwrapStatus.ok,
        'plaintext' => OxUnwrapStatus.plaintext,
        'empty' => OxUnwrapStatus.empty,
        _ => OxUnwrapStatus.corrupted,
      };
      out[key] = OxUnwrapItem(status: status, value: value, error: error);
    }
    return out;
  }

  OxVaultException _missingChannelException() {
    if (_supported) {
      return OxVaultException(
        '$_storeName的原生凭据通道（orionekox/vault）未注册',
        code: 'CHANNEL_MISSING',
      );
    }
    return OxVaultException(
      '当前平台（${Platform.operatingSystem}）未提供系统凭据通道（orionekox/vault）',
      code: 'UNSUPPORTED_PLATFORM',
    );
  }

  OxVaultException _unavailableBindingException(Object error) {
    if (!_supported) {
      return OxVaultException(
        '当前平台（${Platform.operatingSystem}）未启用系统凭据通道',
        code: 'UNSUPPORTED_PLATFORM',
      );
    }
    final detail = error.toString();
    if (detail.contains('Binding has not yet been initialized')) {
      return OxVaultException(
        'Flutter 平台通道尚未初始化，无法访问$_storeName的凭据通道',
        code: 'BINDING_UNINITIALIZED',
      );
    }
    return OxVaultException(
      '无法访问$_storeName：$error',
      code: 'CHANNEL_UNAVAILABLE',
    );
  }
}

/// 状态字典中的凭据槽位提取、落盘脱敏封装与内存还原编解码器。
///
/// 覆盖范围：
/// - `providers[*].apiKey` -> `provider:<id>:apiKey`
/// - `agents[*].harnessToken`（含旧键 `harness_token`） -> `agent:<id>:harnessToken`
/// - `agents[*].harnessCustomHeaders` -> `agent:<id>:harnessCustomHeaders`
/// - `agents[*].harnessKeyPool` -> `agent:<id>:harnessKeyPool`
/// - `agents[*].apiKey`（含旧键 `api_key`） -> `agent:<id>:apiKey`
/// - `mcpServers[*].headers` -> `mcp:<id>:headers`
/// - `mcpServers[*].env` -> `mcp:<id>:env`
class OxStateSecretCodec {
  const OxStateSecretCodec._();

  static const List<String> _agentSecretFields = <String>[
    'harnessToken',
    'harnessCustomHeaders',
    'harnessKeyPool',
  ];

  static String providerBraveSlot(String id) => 'provider:$id:braveSearchKey';
  static String providerHeadersSlot(String id) => 'provider:$id:customHeaders';

  static String providerApiKeySlot(String id) => 'provider:$id:apiKey';
  static String agentHarnessTokenSlot(String id) => 'agent:$id:harnessToken';
  static String agentCustomHeadersSlot(String id) =>
      'agent:$id:harnessCustomHeaders';
  static String agentKeyPoolSlot(String id) => 'agent:$id:harnessKeyPool';
  static String agentLegacyApiKeySlot(String id) => 'agent:$id:apiKey';
  static String mcpHeadersSlot(String id) => 'mcp:$id:headers';
  static String mcpEnvSlot(String id) => 'mcp:$id:env';
  static String mcpOAuthSlot(String id) => 'mcp:$id:oauth';
  static String customVaultSlot(String id) => 'customVault:$id:secret';
  static const networkProxyPasswordSlot = 'networkProxy:password';
  static const networkProxyTailscaleAuthKeySlot =
      'networkProxy:tailscaleAuthKey';
  static const _mcpSecretFields = ['headers', 'env', 'oauth'];

  static String _mcpSlot(String id, String field) => 'mcp:$id:$field';

  static Set<String> slotsForProvider(String id) => <String>{
    providerApiKeySlot(id),
    providerBraveSlot(id),
    providerHeadersSlot(id),
  };

  static Set<String> slotsForAgent(String id) => <String>{
    agentHarnessTokenSlot(id),
    agentCustomHeadersSlot(id),
    agentKeyPoolSlot(id),
    agentLegacyApiKeySlot(id),
  };

  static Set<String> slotsForMcpServer(String id) => <String>{
    mcpHeadersSlot(id),
    mcpEnvSlot(id),
    mcpOAuthSlot(id),
  };

  /// 深拷贝 JSON 状态对象，隔离读写两侧的可变集合引用。
  static Map<String, dynamic> deepCopyMap(Map<dynamic, dynamic> source) {
    return <String, dynamic>{
      for (final entry in source.entries)
        entry.key.toString(): deepCopyValue(entry.value),
    };
  }

  /// 深拷贝任意 JSON 值。
  static dynamic deepCopyValue(dynamic value) {
    if (value is Map) return deepCopyMap(value);
    if (value is List) {
      return <dynamic>[for (final item in value) deepCopyValue(item)];
    }
    return value;
  }

  /// 递归比较两个 JSON 结构值是否相等。
  static bool deepEquals(dynamic a, dynamic b) {
    if (identical(a, b)) return true;
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final key in a.keys) {
        if (!b.containsKey(key) || !deepEquals(a[key], b[key])) {
          return false;
        }
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!deepEquals(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  /// 从状态字典提取所有凭据槽位的当前原始字符串（可为空串、明文或 `ox1:` 密文）。
  static Map<String, String> extractSlots(Map<String, dynamic> state) {
    final out = <String, String>{};

    final providers = state['providers'];
    if (providers is List) {
      for (var i = 0; i < providers.length; i++) {
        final item = providers[i];
        if (item is! Map) continue;
        final id = _entityId(item, i);
        final apiKey = _str(item['apiKey']);
        out[providerApiKeySlot(id)] = apiKey;
        if (item.containsKey('braveSearchKey')) {
          out[providerBraveSlot(id)] = _str(item['braveSearchKey']);
        }
        out[providerHeadersSlot(id)] = _encodeMapOrRawSecret(
          item['customHeaders'] ?? item['headers'],
        );
      }
    }

    final agents = state['agents'];
    if (agents is List) {
      for (var i = 0; i < agents.length; i++) {
        final item = agents[i];
        if (item is! Map) continue;
        final id = _entityId(item, i);
        final token = _firstNonEmpty(
          item['harnessToken'],
          item['harness_token'],
        );
        out[agentHarnessTokenSlot(id)] = token;
        out[agentCustomHeadersSlot(id)] = _str(item['harnessCustomHeaders']);
        out[agentKeyPoolSlot(id)] = _str(item['harnessKeyPool']);
        if (item.containsKey('apiKey') || item.containsKey('api_key')) {
          out[agentLegacyApiKeySlot(id)] = _firstNonEmpty(
            item['apiKey'],
            item['api_key'],
          );
        }
      }
    }

    final mcpServers = state['mcpServers'];
    if (mcpServers is List) {
      for (var i = 0; i < mcpServers.length; i++) {
        final item = mcpServers[i];
        if (item is! Map) continue;
        final id = _entityId(item, i);
        for (final field in _mcpSecretFields) {
          if (item.containsKey(field)) {
            out[_mcpSlot(id, field)] = _encodeMapOrRawSecret(item[field]);
          }
        }
      }
    }

    if (state['customVaultEntries'] case final List<dynamic> entries) {
      for (final (index, item) in entries.indexed) {
        if (item is Map) {
          out[customVaultSlot(_entityId(item, index))] = _str(item['secret']);
        }
      }
    }

    if (state['networkProxy'] case final Map<dynamic, dynamic> netProxy) {
      if (netProxy.containsKey('password')) {
        out[networkProxyPasswordSlot] = _str(netProxy['password']);
      }
      if (netProxy['tailscale'] case final Map<dynamic, dynamic> ts) {
        if (ts.containsKey('authKey')) {
          out[networkProxyTailscaleAuthKeySlot] = _str(ts['authKey']);
        }
      }
    }

    return out;
  }

  /// 生成可安全落盘的字典，并强制断言结果中不存在任何未加密明文凭据。
  static Map<String, dynamic> buildDiskSafeState(
    Map<String, dynamic> state, {
    required String Function(String slotKey, String currentValue)
    resolveDiskValue,
  }) {
    final copy = deepCopyMap(state);

    final providers = copy['providers'];
    if (providers is List) {
      for (var i = 0; i < providers.length; i++) {
        final item = providers[i];
        if (item is! Map<String, dynamic>) continue;
        final id = _entityId(item, i);
        final slot = providerApiKeySlot(id);
        final hadApiKey = item.containsKey('apiKey');
        final resolved = _checkedDiskSecret(
          slot,
          resolveDiskValue(slot, _str(item['apiKey'])),
        );
        if (hadApiKey || resolved.isNotEmpty) {
          item['apiKey'] = resolved;
        }
        final braveSlot = providerBraveSlot(id);
        final brave = _checkedDiskSecret(braveSlot,
          resolveDiskValue(braveSlot, _str(item.remove('braveSearchKey'))),
        );
        if (brave.isNotEmpty) item['braveSearchKey'] = brave;
        final rawHeaders = _encodeMapOrRawSecret(item.remove('headers'));
        final headers = _encodeMapOrRawSecret(item.remove('customHeaders'));
        final headersSlot = providerHeadersSlot(id);
        final sealedHeaders = _checkedDiskSecret(
          headersSlot,
          resolveDiskValue(headersSlot, headers.isEmpty ? rawHeaders : headers),
        );
        if (sealedHeaders.isNotEmpty) item['customHeaders'] = sealedHeaders;
      }
    }

    final agents = copy['agents'];
    if (agents is List) {
      for (var i = 0; i < agents.length; i++) {
        final item = agents[i];
        if (item is! Map<String, dynamic>) continue;
        final id = _entityId(item, i);
        final hadTokenKey =
            item.containsKey('harnessToken') ||
            item.containsKey('harness_token');
        final rawToken = _firstNonEmpty(
          item['harnessToken'],
          item['harness_token'],
        );
        item.remove('harness_token');
        final tokenSlot = agentHarnessTokenSlot(id);
        final resolvedToken = _checkedDiskSecret(
          tokenSlot,
          resolveDiskValue(tokenSlot, rawToken),
        );
        if (hadTokenKey || resolvedToken.isNotEmpty) {
          item['harnessToken'] = resolvedToken;
        }

        for (final field in _agentSecretFields) {
          if (field == 'harnessToken') continue;
          final hadField = item.containsKey(field);
          final slot = field == 'harnessCustomHeaders'
              ? agentCustomHeadersSlot(id)
              : agentKeyPoolSlot(id);
          final resolvedField = _checkedDiskSecret(
            slot,
            resolveDiskValue(slot, _str(item[field])),
          );
          if (hadField || resolvedField.isNotEmpty) {
            item[field] = resolvedField;
          }
        }

        if (item.containsKey('apiKey') || item.containsKey('api_key')) {
          final rawKey = _firstNonEmpty(item['apiKey'], item['api_key']);
          item.remove('api_key');
          final slot = agentLegacyApiKeySlot(id);
          final resolved = _checkedDiskSecret(
            slot,
            resolveDiskValue(slot, rawKey),
          );
          if (resolved.isEmpty) {
            item.remove('apiKey');
          } else {
            item['apiKey'] = resolved;
          }
        }
      }
    }

    final mcpServers = copy['mcpServers'];
    if (mcpServers is List) {
      for (var i = 0; i < mcpServers.length; i++) {
        final item = mcpServers[i];
        if (item is! Map<String, dynamic>) continue;
        final id = _entityId(item, i);
        for (final field in _mcpSecretFields) {
          if (!item.containsKey(field)) continue;
          final slot = _mcpSlot(id, field);
          final encoded = _encodeMapOrRawSecret(item[field]);
          final resolved = _checkedDiskSecret(
            slot,
            resolveDiskValue(slot, encoded),
          );
          if (resolved.isEmpty) {
            item.remove(field);
          } else {
            item[field] = resolved;
          }
        }
      }
    }

    if (copy['customVaultEntries'] case final List<dynamic> entries) {
      for (final (index, item) in entries.indexed) {
        if (item is! Map<String, dynamic>) continue;
        final slot = customVaultSlot(_entityId(item, index));
        item['secret'] = _checkedDiskSecret(slot, resolveDiskValue(slot, _str(item['secret'])));
      }
    }

    if (copy['networkProxy'] case final Map<String, dynamic> netProxy) {
      if (netProxy.containsKey('password')) {
        final resolved = _checkedDiskSecret(
          networkProxyPasswordSlot,
          resolveDiskValue(networkProxyPasswordSlot, _str(netProxy['password'])),
        );
        if (resolved.isEmpty) {
          netProxy.remove('password');
        } else {
          netProxy['password'] = resolved;
        }
      }
      if (netProxy['tailscale'] case final Map<String, dynamic> ts) {
        if (ts.containsKey('authKey')) {
          final resolved = _checkedDiskSecret(
            networkProxyTailscaleAuthKeySlot,
            resolveDiskValue(
              networkProxyTailscaleAuthKeySlot,
              _str(ts['authKey']),
            ),
          );
          if (resolved.isEmpty) {
            ts.remove('authKey');
          } else {
            ts['authKey'] = resolved;
          }
        }
      }
    }
    assertNoPlaintextSecrets(copy);
    return copy;
  }

  /// 将磁盘字典还原为内存态字典（密文槽位替换为已解锁明文，MCP 字典字段还原为 Map）。
  static Map<String, dynamic> hydrateLogicalState(
    Map<String, dynamic> diskState, {
    required String Function(String slotKey, String rawDiskValue)
    resolveMemoryValue,
  }) {
    final copy = deepCopyMap(diskState);

    final providers = copy['providers'];
    if (providers is List) {
      for (var i = 0; i < providers.length; i++) {
        final item = providers[i];
        if (item is! Map<String, dynamic>) continue;
        final id = _entityId(item, i);
        final slot = providerApiKeySlot(id);
        final hadApiKey = item.containsKey('apiKey');
        final resolved = resolveMemoryValue(slot, _str(item['apiKey']));
        if (hadApiKey || resolved.isNotEmpty) {
          item['apiKey'] = resolved;
        }
        final brave = resolveMemoryValue(
          providerBraveSlot(id), _str(item.remove('braveSearchKey')),
        );
        if (brave.isNotEmpty) item['braveSearchKey'] = brave;
        final rawHeaders = _encodeMapOrRawSecret(item.remove('headers'));
        final headers = _encodeMapOrRawSecret(item.remove('customHeaders'));
        final decoded = decodeSecretMap(
          resolveMemoryValue(
            providerHeadersSlot(id),
            headers.isEmpty ? rawHeaders : headers,
          ),
        );
        if (decoded.isNotEmpty) item['customHeaders'] = decoded;
      }
    }

    final agents = copy['agents'];
    if (agents is List) {
      for (var i = 0; i < agents.length; i++) {
        final item = agents[i];
        if (item is! Map<String, dynamic>) continue;
        final id = _entityId(item, i);
        final hadTokenKey =
            item.containsKey('harnessToken') ||
            item.containsKey('harness_token');
        final rawToken = _firstNonEmpty(
          item['harnessToken'],
          item['harness_token'],
        );
        item.remove('harness_token');
        final resolvedToken = resolveMemoryValue(
          agentHarnessTokenSlot(id),
          rawToken,
        );
        if (hadTokenKey || resolvedToken.isNotEmpty) {
          item['harnessToken'] = resolvedToken;
        }

        final hadCustomHeaders = item.containsKey('harnessCustomHeaders');
        final resolvedHeaders = resolveMemoryValue(
          agentCustomHeadersSlot(id),
          _str(item['harnessCustomHeaders']),
        );
        if (hadCustomHeaders || resolvedHeaders.isNotEmpty) {
          item['harnessCustomHeaders'] = resolvedHeaders;
        }

        final hadKeyPool = item.containsKey('harnessKeyPool');
        final resolvedPool = resolveMemoryValue(
          agentKeyPoolSlot(id),
          _str(item['harnessKeyPool']),
        );
        if (hadKeyPool || resolvedPool.isNotEmpty) {
          item['harnessKeyPool'] = resolvedPool;
        }
        if (item.containsKey('apiKey') || item.containsKey('api_key')) {
          final rawKey = _firstNonEmpty(item['apiKey'], item['api_key']);
          item.remove('api_key');
          final resolved = resolveMemoryValue(
            agentLegacyApiKeySlot(id),
            rawKey,
          );
          if (resolved.isEmpty) {
            item.remove('apiKey');
          } else {
            item['apiKey'] = resolved;
          }
        }
      }
    }

    final mcpServers = copy['mcpServers'];
    if (mcpServers is List) {
      for (var i = 0; i < mcpServers.length; i++) {
        final item = mcpServers[i];
        if (item is! Map<String, dynamic>) continue;
        final id = _entityId(item, i);
        for (final field in _mcpSecretFields) {
          if (!item.containsKey(field)) continue;
          final slot = _mcpSlot(id, field);
          final raw = _encodeMapOrRawSecret(item[field]);
          final resolved = resolveMemoryValue(slot, raw);
          final decodedMap = decodeSecretMap(resolved);
          if (decodedMap.isEmpty) {
            item.remove(field);
          } else {
            item[field] = decodedMap;
          }
        }
      }
    }

    if (copy['customVaultEntries'] case final List<dynamic> entries) {
      for (final (index, item) in entries.indexed) {
        if (item is! Map<String, dynamic>) continue;
        item['secret'] = resolveMemoryValue(customVaultSlot(_entityId(item, index)), _str(item['secret']));
      }
    }

    if (copy['networkProxy'] case final Map<String, dynamic> netProxy) {
      if (netProxy.containsKey('password')) {
        final resolved = resolveMemoryValue(
          networkProxyPasswordSlot,
          _str(netProxy['password']),
        );
        if (resolved.isEmpty) {
          netProxy.remove('password');
        } else {
          netProxy['password'] = resolved;
        }
      }
      if (netProxy['tailscale'] case final Map<String, dynamic> ts) {
        if (ts.containsKey('authKey')) {
          final resolved = resolveMemoryValue(
            networkProxyTailscaleAuthKeySlot,
            _str(ts['authKey']),
          );
          if (resolved.isEmpty) {
            ts.remove('authKey');
          } else {
            ts['authKey'] = resolved;
          }
        }
      }
    }
    return copy;
  }

  /// 生成用于备份导出的状态副本：
  /// 保留磁盘设备绑定密文，不解封为明文，并剥离任何未加密明文凭据。
  static Map<String, dynamic> sanitizeForBackupExport(
    Map<String, dynamic> state,
  ) {
    return buildDiskSafeState(
      state,
      resolveDiskValue: (_, value) => isOxVaultWrapped(value) ? value : '',
    );
  }

  /// 校验磁盘字典中不含任何未封装的明文凭据。
  static void assertNoPlaintextSecrets(Map<String, dynamic> diskState) {
    final slots = extractSlots(diskState);
    for (final entry in slots.entries) {
      if (entry.value.isNotEmpty && !isOxVaultWrapped(entry.value)) {
        throw OxVaultException(
          '拒绝将未加密凭据写入磁盘槽位：${entry.key}',
          code: 'PLAINTEXT_FORBIDDEN',
        );
      }
    }
  }

  static Map<String, String> decodeSecretMap(dynamic raw) {
    if (raw is Map) {
      return <String, String>{
        for (final e in raw.entries)
          if (e.key.toString().trim().isNotEmpty)
            e.key.toString(): e.value?.toString() ?? '',
      };
    }
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty || isOxVaultWrapped(trimmed)) {
        return const <String, String>{};
      }
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          return <String, String>{
            for (final e in decoded.entries)
              if (e.key.toString().trim().isNotEmpty)
                e.key.toString(): e.value?.toString() ?? '',
          };
        }
      } catch (_) {}
    }
    return const <String, String>{};
  }

  static String _encodeMapOrRawSecret(dynamic raw) {
    if (raw == null) return '';
    if (raw is String) return raw;
    if (raw is Map) {
      final cleaned = <String, String>{};
      final keys = raw.keys.map((k) => k.toString()).toList()..sort();
      for (final k in keys) {
        if (k.trim().isEmpty) continue;
        cleaned[k] = raw[k]?.toString() ?? '';
      }
      if (cleaned.isEmpty) return '';
      return jsonEncode(cleaned);
    }
    return '';
  }

  static String _checkedDiskSecret(String slotKey, String resolved) {
    if (resolved.isEmpty) return '';
    if (!isOxVaultWrapped(resolved)) {
      throw OxVaultException(
        '凭据尚未完成加密封装，禁止明文落盘（slot=$slotKey）',
        code: 'PLAINTEXT_FORBIDDEN',
      );
    }
    return resolved;
  }

  static String _entityId(Map<dynamic, dynamic> item, int index) {
    final id = item['id']?.toString().trim() ?? '';
    return id.isEmpty ? 'idx_$index' : id;
  }

  static String _str(dynamic value) => value is String ? value : '';

  static String _firstNonEmpty(dynamic primary, dynamic legacy) {
    final p = _str(primary);
    if (p.isNotEmpty) return p;
    return _str(legacy);
  }
}
