import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/providers/ox_web_settings.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

String describeWebSettings(
  OxWebSettings settings,
  String endpoint, {
  bool hasBraveKey = true,
}) {
  final active = oxEffectiveWeb(settings, endpoint);
  final missing = active.search == OxWebEngine.brave && !hasBraveKey;
  final search = missing
      ? '${active.search.label} · 缺少密钥'
      : active.search.label;
  return '搜索 · $search\n读取 · ${active.fetch.label}';
}

class OxWebChoice {
  const OxWebChoice(this.settings, this.braveKey);
  final OxWebSettings settings;
  final String braveKey;
}

Future<OxWebChoice?> pickWebSettings(
  BuildContext context,
  OxWebSettings settings,
  String endpoint, {
  String braveKey = '',
  String chatKey = '',
}) {
  final official = oxOfficialWebBase(endpoint);
  OxWebEngine initial(OxWebEngine engine) =>
      engine == OxWebEngine.provider && !official ? OxWebEngine.auto : engine;
  var search = initial(settings.search);
  var fetch = initial(settings.fetch);
  var instance = settings.instance;
  var token = braveKey;
  String? error;
  final automatic = oxEffectiveWeb(oxAutoWeb, endpoint);
  return OxSheet.show<OxWebChoice>(
    context,
    title: '联网服务',
    child: StatefulBuilder(
      builder: (context, update) {
        Widget field(bool searching) {
          final defaults = searching ? automatic.search : automatic.fetch;
          return OxSelectField(
            label: searching ? '网页搜索' : '网页读取',
            value: (searching ? search : fetch).name,
            options: {
              OxWebEngine.auto.name: '自动 · ${defaults.label}',
              if (official)
                OxWebEngine.provider.name: OxWebEngine.provider.label,
              OxWebEngine.anySearch.name: OxWebEngine.anySearch.label,
              if (searching) OxWebEngine.brave.name: OxWebEngine.brave.label,
              if (searching)
                OxWebEngine.searxng.name: OxWebEngine.searxng.label
              else
                OxWebEngine.direct.name: OxWebEngine.direct.label,
              OxWebEngine.off.name: OxWebEngine.off.label,
            },
            onChanged: (key) => update(() {
              final choice = OxWebEngine.values.byName(key);
              if (searching) {
                search = choice;
              } else {
                fetch = choice;
              }
              error = null;
            }),
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            field(true),
            if (search == OxWebEngine.searxng)
              OxTextField(
                label: '实例地址',
                initialValue: instance,
                hint: 'https://search.example.org',
                keyboardType: TextInputType.url,
                errorText: error,
                onChanged: (value) {
                  instance = value.trim();
                  if (error != null) update(() => error = null);
                },
              ),
            if (search == OxWebEngine.brave)
              OxTextField(
                key: const ValueKey('brave-search-key'),
                label: 'Brave Search API Key',
                obscureText: true,
                initialValue: token,
                errorText: error,
                showClearButton: true,
                onChanged: (value) {
                  token = value.trim();
                  if (error != null) update(() => error = null);
                },
              ),
            if (search == OxWebEngine.brave && braveKey.isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: OxButton(
                  label: '移除密钥并关闭搜索',
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.ghost,
                  onPressed: () => update(() {
                    token = '';
                    error = null;
                    search = OxWebEngine.off;
                  }),
                ),
              ),
            field(false),
            OxButton(
              label: '确定',
              onPressed: () {
                if (search == OxWebEngine.searxng &&
                    oxSearxEndpoint(instance) == null) {
                  update(() => error = '请输入 HTTPS 或本机 HTTP 地址，不含账号和查询参数。');
                  return;
                }
                if (search == OxWebEngine.brave &&
                    (!oxBraveKeyValid(token) || token == chatKey.trim())) {
                  update(() => error = '请填写独立的 Brave 密钥，或选择自动。');
                  return;
                }
                Navigator.of(context).pop(
                  OxWebChoice((
                    search: search,
                    fetch: fetch,
                    instance: oxSearxEndpoint(instance) == null ? '' : instance,
                  ), token),
                );
              },
            ),
          ],
        );
      },
    ),
  );
}
