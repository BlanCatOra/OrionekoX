enum OxWebEngine {
  auto('自动'),
  off('关闭'),
  provider('DeepSeek 官方'),
  anySearch('AnySearch · 免密钥'),
  searxng('SearXNG · 自托管'),
  brave('Brave Search'),
  direct('本机直连');

  const OxWebEngine(this.label);
  final String label;
}

typedef OxWebSettings = ({
  OxWebEngine search,
  OxWebEngine fetch,
  String instance,
});

final _deepSeekWebBase = RegExp(
  r'^https://api\.deepseek\.com(?::443)?(?:/(?:v1|anthropic(?:/v1)?)?)?/?$',
  caseSensitive: false,
);

bool oxOfficialWebBase(String value) {
  final text = value.trim();
  if (!_deepSeekWebBase.hasMatch(text)) return false;
  final path = Uri.parse(text).path;
  return const {
    '',
    '/',
    '/v1',
    '/v1/',
    '/anthropic',
    '/anthropic/',
    '/anthropic/v1',
    '/anthropic/v1/',
  }.contains(path);
}

const oxAutoWeb = (
  search: OxWebEngine.auto,
  fetch: OxWebEngine.auto,
  instance: '',
);

OxWebSettings oxEffectiveWeb(OxWebSettings settings, String endpoint) {
  final official = oxOfficialWebBase(endpoint);
  final automatic = official ? oxProviderWeb : oxDefaultWeb;
  OxWebEngine choose(OxWebEngine engine, OxWebEngine fallback) =>
      engine == OxWebEngine.auto ||
          (engine == OxWebEngine.provider && !official)
      ? fallback
      : engine;
  return (
    search: choose(settings.search, automatic.search),
    fetch: choose(settings.fetch, OxWebEngine.direct),
    instance: settings.instance,
  );
}

const oxDefaultWeb = (
  search: OxWebEngine.anySearch,
  fetch: OxWebEngine.direct,
  instance: '',
);
const oxNoWeb = (search: OxWebEngine.off, fetch: OxWebEngine.off, instance: '');
const oxProviderWeb = (
  search: OxWebEngine.provider,
  fetch: OxWebEngine.provider,
  instance: '',
);

OxWebSettings? oxReadWebSettings(Object? value) {
  if (value == null) return null;
  if (value is! Map) return oxNoWeb;
  OxWebEngine read(Object? raw) =>
      OxWebEngine.values.where((e) => e.name == raw).firstOrNull ??
      OxWebEngine.off;
  final search = read(value['search']);
  final fetch = read(value['fetch']);
  final instance = value['instance'];
  return (
    search: search == OxWebEngine.direct ? OxWebEngine.off : search,
    fetch: fetch == OxWebEngine.searxng || fetch == OxWebEngine.brave
        ? OxWebEngine.off
        : fetch,
    instance: instance is String && oxSearxEndpoint(instance) != null
        ? instance
        : '',
  );
}

Uri? oxSearxEndpoint(String value) {
  if (RegExp(r'[\s\\@]').hasMatch(value)) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.port < 1 ||
      uri.port > 65535 ||
      !(uri.isScheme('https') ||
          uri.isScheme('http') &&
              const {'localhost', '127.0.0.1', '::1'}.contains(uri.host))) {
    return null;
  }
  final path = uri.path.replaceFirst(RegExp(r'/+$'), '');
  return uri.replace(path: path.endsWith('/search') ? path : '$path/search');
}

bool oxBraveKeyValid(String value) =>
    value.isNotEmpty &&
    value.length <= 512 &&
    !value.contains(RegExp(r'[:\x00-\x20\x7f-\uffff]'));
