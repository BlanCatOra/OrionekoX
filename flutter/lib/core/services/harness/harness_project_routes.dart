part of 'harness_desktop_host.dart';

class OxDesktopProjectRoute {
  const OxDesktopProjectRoute({
    required this.name,
    required this.backend,
    this.model = '',
    this.profile = 'official',
  });

  final String name, backend, model, profile;

  static OxDesktopProjectRoute? read(Object? raw) {
    if (raw
        case {
          'name': final String name,
          'backend': final String backend,
          'model': final String model,
          'profile': final String profile,
        }
        when name.isNotEmpty &&
            oxHarnessSupports(backend) &&
            profile.isNotEmpty) {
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

class OxDesktopProjectRoutesUnsupported extends OxHarnessException {
  const OxDesktopProjectRoutesUnsupported()
    : super('此项目的 Host 版本较旧。请退出仍在使用该项目的客户端后重试。');
}

extension OxDesktopHarnessProjectRoutes on OxDesktopHarnessHost {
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
      fields: {
        ...route.toJson(),
        if (makeDefault != null) 'make_default': makeDefault,
      },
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
    final reply = await host.request(
      'route.resolve',
      fields: {if (name != null) 'name': name},
    );
    if (reply.containsKey('route') && reply['route'] == null && name == null) {
      return null;
    }
    return OxDesktopProjectRoute.read(reply['route']) ??
        (throw const OxHarnessException('本机 Host 返回的项目路由无效。'));
  }
}

String _projectRouteError(Object? code) => switch (code) {
  'invalid_route' => '项目路由参数无效，请检查名称、后端和模型。',
  'route_not_found' => '项目路由已移除，请刷新列表。',
  'route_storage_unavailable' => '无法访问项目路由，请检查本机存储与目录权限。',
  _ => '本机 Host 无法处理项目路由，请检查桌面应用版本后重试。',
};
