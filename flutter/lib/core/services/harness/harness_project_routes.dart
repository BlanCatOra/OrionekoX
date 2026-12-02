part of 'harness_desktop_host.dart';

class OxDesktopProjectRoute {
  const OxDesktopProjectRoute({
    required this.name,
    required this.backend,
    this.model = '',
    this.profile = oxHarnessDefaultProviderProfile,
  });

  final String name, backend, model, profile;

  static OxDesktopProjectRoute? read(Object? raw) {
    if (raw
        case final Map route &&
            {
              'name': final String name,
              'backend': final String backend,
              'model': final String model,
            }
        when name.isNotEmpty && oxHarnessSupports(backend)) {
      final profile = route.containsKey('profile')
          ? route['profile']
          : oxHarnessDefaultProviderProfile;
      if (profile is! String || profile.isEmpty) return null;
      return OxDesktopProjectRoute(
        name: name,
        backend: backend,
        model: model,
        profile: profile,
      );
    }
    return null;
  }

  Map<String, String> toJson() => {
    'name': name,
    'backend': backend,
    'model': model,
    'profile': profile,
  };
}

typedef OxDesktopProjectRouteList = ({
  List<OxDesktopProjectRoute> routes,
  String? defaultName,
});

typedef OxDesktopProviderProfile = ({String id, String label, String source});

const OxDesktopProviderProfile _defaultProviderProfile = (
  id: oxHarnessDefaultProviderProfile,
  label: 'CLI 默认',
  source: 'native-default',
);

class OxDesktopProjectRoutesUnsupported extends OxHarnessException {
  const OxDesktopProjectRoutesUnsupported()
    : super('此项目的 Host 版本较旧。请退出仍在使用该项目的客户端后重试。');
}

class OxDesktopProjectProfileUnavailable extends OxHarnessException {
  const OxDesktopProjectProfileUnavailable()
    : super('所选 Provider 配置已不可用，请重新选择。');
}

class _OxDesktopInvalidProjectRoute extends OxHarnessException {
  const _OxDesktopInvalidProjectRoute() : super('项目路由参数无效，请检查名称、后端和模型。');
}

extension OxDesktopHarnessProjectRoutes on OxDesktopHarnessHost {
  Future<List<OxDesktopProviderProfile>> listProjectProviderProfiles(
    String directory,
    String backend,
  ) async {
    if (!oxHarnessSupports(backend) ||
        backend == 'fake' ||
        backend == 'generic') {
      throw const OxHarnessException('请选择可用于项目路由的 CLI 后端。');
    }
    final host = await _resolveHost(directory);
    final Map<String, dynamic> reply;
    try {
      reply = await host.request(
        'route.profiles',
        fields: {'backend': backend},
      );
    } on OxDesktopProjectRoutesUnsupported {
      return const [_defaultProviderProfile];
    }
    const invalid = OxHarnessException('本机 Host 返回的 Provider 配置列表无效。');
    if (reply['profiles'] case final List<Object?> raw) {
      final profiles = <OxDesktopProviderProfile>[];
      final ids = <String>{};
      for (final row in raw) {
        if (row
            case {
              'id': final String id,
              'label': final String label,
              'source': final String source,
            }
            when id.isNotEmpty &&
                label.isNotEmpty &&
                source.isNotEmpty &&
                ids.add(id)) {
          profiles.add((id: id, label: label, source: source));
        } else {
          throw invalid;
        }
      }
      if (ids.contains(oxHarnessDefaultProviderProfile)) return profiles;
    }
    throw invalid;
  }

  Future<OxDesktopProjectRouteList> listProjectRoutes(String directory) async {
    final host = await _resolveHost(directory);
    final reply = await host.request('route.list');
    if (reply['routes'] case final List<Object?> raw) {
      final routes = raw.map(OxDesktopProjectRoute.read).toList();
      final defaultName = reply['default'];
      if (routes.every((route) => route != null) &&
          (defaultName == null || defaultName is String)) {
        return (
          routes: routes.whereType<OxDesktopProjectRoute>().toList(),
          defaultName: defaultName as String?,
        );
      }
    }
    throw const OxHarnessException('本机 Host 返回的项目路由列表无效。');
  }

  Future<void> saveProjectRoute(
    String directory,
    OxDesktopProjectRoute route, {
    bool? makeDefault,
  }) async {
    final host = await _resolveHost(directory);
    await host.request(
      'route.set',
      fields: {...route.toJson(), 'make_default': ?makeDefault},
    );
  }

  Future<void> removeProjectRoute(String directory, String name) async {
    final host = await _resolveHost(directory);
    await host.request('route.remove', fields: {'name': name});
  }

  Future<OxDesktopProjectRoute?> resolveProjectRoute(
    String directory, {
    String? name,
  }) async {
    final host = await _resolveHost(directory);
    final fields = <String, Object>{'name': ?name};
    Map<String, dynamic> reply;
    var legacyHost = false;
    try {
      reply = await host.request(
        'route.resolve',
        fields: {...fields, 'provider_profiles': true},
      );
    } on _OxDesktopInvalidProjectRoute {
      legacyHost = true;
      reply = await host.request('route.resolve', fields: fields);
    }
    if (reply.containsKey('route') && reply['route'] == null && name == null) {
      return null;
    }
    final route =
        OxDesktopProjectRoute.read(reply['route']) ??
        (throw const OxHarnessException('本机 Host 返回的项目路由无效。'));
    if (legacyHost && route.profile != oxHarnessDefaultProviderProfile) {
      throw _projectRouteError('profile_client_upgrade');
    }
    return route;
  }
}

OxHarnessException _projectRouteError(Object? code) => switch (code) {
  'invalid_action' => const OxDesktopProjectRoutesUnsupported(),
  'invalid_route' => const _OxDesktopInvalidProjectRoute(),
  'route_not_found' => const OxHarnessException('项目路由已移除，请刷新列表。'),
  'route_storage_unavailable' => const OxHarnessException(
    '无法访问项目路由，请检查本机存储与目录权限。',
  ),
  'profile_unavailable' => const OxDesktopProjectProfileUnavailable(),
  'profile_storage_unavailable' => const OxHarnessException(
    '无法读取本机 Provider 配置，请检查配置目录权限。',
  ),
  'profile_client_upgrade' => const OxHarnessException(
    '此项目路由使用命名的 Provider 配置，请更新桌面应用后重试。',
  ),
  _ => const OxHarnessException('本机 Host 无法处理项目路由，请检查桌面应用版本后重试。'),
};
