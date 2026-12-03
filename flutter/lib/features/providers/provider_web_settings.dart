import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/providers/ox_web_settings.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

String describeWebSettings(OxWebSettings settings, String endpoint) {
  final active = oxEffectiveWeb(settings, endpoint);
  return '搜索 · ${active.search.label}\n读取 · ${active.fetch.label}';
}

Future<OxWebSettings?> pickWebSettings(
  BuildContext context,
  OxWebSettings settings,
  String endpoint,
) {
  final official = oxOfficialWebBase(endpoint);
  OxWebEngine initial(OxWebEngine engine) =>
      engine == OxWebEngine.provider && !official ? OxWebEngine.auto : engine;
  var search = initial(settings.search);
  var fetch = initial(settings.fetch);
  var instance = settings.instance;
  String? error;
  final automatic = oxEffectiveWeb(oxAutoWeb, endpoint);
  return OxSheet.show<OxWebSettings>(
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
            field(false),
            OxButton(
              label: '确定',
              onPressed: () {
                if (search == OxWebEngine.searxng &&
                    oxSearxEndpoint(instance) == null) {
                  update(() => error = '请输入 HTTPS 或本机 HTTP 地址，不含账号和查询参数。');
                  return;
                }
                Navigator.of(context).pop((
                  search: search,
                  fetch: fetch,
                  instance: oxSearxEndpoint(instance) == null ? '' : instance,
                ));
              },
            ),
          ],
        );
      },
    ),
  );
}
