import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:orionekox/app/ox_providers.dart';

import 'ox_provider_protocol.dart';
import 'ox_provider_registry.dart';

abstract final class OxDeepSeekAppApi {
  @visibleForTesting
  static bool Function(OxProviderConfig provider)? officialOverrideForTest;

  @visibleForTesting
  static Uri Function(OxProviderConfig provider, String action)?
  endpointOverrideForTest;

  static bool isOfficial(OxProviderConfig provider) {
    final override = officialOverrideForTest;
    if (override != null) return override(provider);
    final uri = Uri.tryParse(provider.endpoint.trim());
    return uri?.scheme == 'https' &&
        uri?.host == 'api.deepseek.com' &&
        uri?.port == 443 &&
        uri?.userInfo.isEmpty == true;
  }

  static Uri endpoint(OxProviderConfig provider, String action) {
    final override = endpointOverrideForTest;
    if (override != null) return override(provider, action);
    final base = OxProviderProtocol.parseHttpUri(
      provider.endpoint.trim(),
      provider.endpoint,
    );
    if (base.userInfo.isNotEmpty || base.hasFragment) {
      throw const FormatException('Provider 服务地址无效。');
    }
    if (isOfficial(provider)) {
      return Uri.https(base.host, '/v1/tools/$action');
    }
    final parts = base.pathSegments.where((part) => part.isNotEmpty).toList();
    if (parts.length >= 2 &&
        parts[parts.length - 2] == 'chat' &&
        parts.last == 'completions') {
      parts.removeRange(parts.length - 2, parts.length);
    } else if (parts.isNotEmpty &&
        (parts.last == 'responses' || parts.last == 'messages')) {
      parts.removeLast();
    }
    if (parts.isEmpty) parts.add('v1');
    return appendQueryKeyIfNeeded(
      base.replace(pathSegments: [...parts, 'tools', action]),
      apiKey: provider.apiKey,
      authTypeOverride: provider.authType,
    );
  }

  static Map<String, String> headers(OxProviderConfig provider) =>
      isOfficial(provider)
      ? {'Authorization': 'Bearer ${provider.apiKey}'}
      : OxProviderRegistry.resolve(provider.protocol).buildAuthHeaders(
          apiKey: provider.apiKey,
          authTypeOverride: provider.authType,
          headerName: provider.authHeaderName,
          customHeaders: provider.customHeaders,
        );
}
