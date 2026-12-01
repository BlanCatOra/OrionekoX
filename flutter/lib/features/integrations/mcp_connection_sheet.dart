import 'dart:convert';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_models.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connector_presets.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import 'mcp_oauth_panel.dart';

OxMcpServerConfig? _findServer(OxAppProviders app, String id) =>
    app.mcpServers.where((server) => server.id == id).firstOrNull;

bool _readyFor(OxAppProviders app, OxMcpServerConfig cfg, String agentId) {
  final catalog = app.mcpChatTools.catalog(cfg.id);
  final expiry = cfg.oauth?.expiresAt;
  return cfg.approved &&
      cfg.agentIds.contains(agentId) &&
      (expiry == null || expiry.isAfter(DateTime.now())) &&
      catalog != null &&
      catalog.ready &&
      cfg.sameGrant(catalog.config) &&
      app.mcpChatTools.blockReason?.call(cfg.id) == null;
}

Future<void> showOxMcpRemotePicker(
  BuildContext context,
  OxAppProviders app,
  String agentId, {
  bool Function()? stillCurrent,
}) async {
  bool current() => context.mounted &&
      app.activeAgentById(agentId) != null && stillCurrent?.call() != false;
  if (!current()) return;
  final choice = await OxSheet.show<String>(
    context,
    title: '添加远端 MCP',
    child: Builder(
      builder: (sheet) => Column(
        children: [
          for (final preset in OxMcpConnectorPreset.values)
            OxListTile(
              title: preset.label,
              subtitle: preset.description,
              showChevron: true,
              onTap: () => Navigator.of(sheet).pop(preset.name),
            ),
          OxListTile(
            title: '自定义 Streamable HTTP',
            showChevron: true,
            showDivider: false,
            onTap: () => Navigator.of(sheet).pop(''),
          ),
        ],
      ),
    ),
  );
  if (choice == null || !current() || !context.mounted) return;
  await showOxMcpConnectionSheet(
    context,
    app: app,
    agentId: agentId,
    preset: OxMcpConnectorPreset.fromId(choice),
    stillCurrent: current,
  );
}

/// 打开指定 Agent 的 MCP 连接授权，工具目录可用后返回现行配置。
Future<OxMcpServerConfig?> showOxMcpConnectionSheet(
  BuildContext context, {
  required OxAppProviders app,
  required String agentId,
  OxMcpConnectorPreset? preset,
  OxMcpServerConfig? connection,
  bool edit = false,
  bool reauthorize = false,
  bool Function()? stillCurrent,
}) async {
  final agent = app.activeAgentById(agentId);
  if (agent == null || !context.mounted || stillCurrent?.call() == false) {
    return null;
  }
  OxMcpServerConfig? current;
  if (connection != null) {
    current = _findServer(app, connection.id);
    if (!identical(current, connection) ||
        (!connection.usesHttp && (edit || !connection.approved)) ||
        (!connection.agentIds.contains(agentId) &&
            !(edit && connection.agentIds.isEmpty)) ||
        (preset != null && connection.connectorPreset != preset)) {
      return null;
    }
  } else if (preset != null) {
    final matches = app.mcpServers.where(
      (cfg) => cfg.agentIds.contains(agentId) && cfg.connectorPreset == preset,
    );
    if (matches.length == 1) current = matches.single;
  }
  if (!edit &&
      !reauthorize &&
      current != null &&
      _readyFor(app, current, agentId)) {
    return current;
  }
  final choice = preset ?? current?.connectorPreset;
  return OxSheet.show<OxMcpServerConfig>(
    context,
    title: edit
        ? '编辑远端 MCP'
        : current?.usesHttp == false
        ? '连接本机 MCP'
        : choice == null
        ? '连接远端 MCP'
        : '连接 ${choice.label}',
    child: _ConnectionForm(
      app: app,
      agent: agent,
      preset: choice,
      initial: current,
      reauthorize: reauthorize,
      stillCurrent: () => context.mounted && stillCurrent?.call() != false,
    ),
  );
}

class _ConnectionForm extends StatefulWidget {
  const _ConnectionForm({
    required this.app,
    required this.agent,
    required this.preset,
    required this.initial,
    required this.reauthorize,
    required this.stillCurrent,
  });

  final OxAppProviders app;
  final OxAgentSummary agent;
  final OxMcpConnectorPreset? preset;
  final OxMcpServerConfig? initial;
  final bool reauthorize;
  final bool Function() stillCurrent;

  @override
  State<_ConnectionForm> createState() => _ConnectionFormState();
}

class _ConnectionFormState extends State<_ConnectionForm> {
  late final _name = TextEditingController(
    text: widget.initial?.name ?? widget.preset?.label,
  );
  late final _endpoint = TextEditingController(text: widget.initial?.endpoint);
  final _credential = TextEditingController();
  late OxMcpServerConfig? _current = widget.initial;
  late bool _accountMode =
      widget.preset != null &&
      (widget.reauthorize ||
          widget.initial == null ||
          widget.initial!.usesOAuth);
  ModalRoute<dynamic>? _route;
  bool _authorizing = false;
  bool _busy = false;
  String? _error;

  bool get _isLocal => widget.initial?.usesHttp == false;

  bool _canContinue() =>
      mounted &&
      _route?.isCurrent != false &&
      widget.stillCurrent() &&
      widget.app.activeAgentById(widget.agent.id) != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    _name.dispose();
    _endpoint.dispose();
    _credential.dispose();
    super.dispose();
  }

  Map<String, dynamic> _parseObject(String text) {
    try {
      final value = jsonDecode(text);
      if (value is Map<String, dynamic>) return value;
    } on FormatException {
      throw const FormatException('请检查 JSON 格式。');
    }
    throw const FormatException('请选择 JSON 对象。');
  }

  Map<String, String> _parseHeaders(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.values.any((header) => header is! String)) {
      throw const FormatException('请求头需要使用 JSON 字符串键值对象。');
    }
    final headers = Map<String, String>.from(value);
    if (!OxMcpServerConfig.validRemoteHeaders(headers)) {
      throw const FormatException('请求头包含无效或保留的名称或值。');
    }
    return headers;
  }

  Future<void> _import() async {
    final raw = await OxSheet.show<String>(
      context,
      title: '导入远端配置',
      child: OxModalControllers(
        create: () => [TextEditingController()],
        builder: (sheet, controllers) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OxTextField(
              label: 'MCP 配置 JSON',
              controller: controllers.single,
              obscureText: true,
              showPasswordToggle: false,
            ),
            OxButton(
              label: '填入表单',
              onPressed: () => Navigator.of(sheet).pop(controllers.single.text),
            ),
          ],
        ),
      ),
    );
    if (raw == null || !mounted || !_canContinue()) return;
    try {
      var config = _parseObject(raw);
      var name = '';
      final servers = config['mcpServers'] ?? config['servers'];
      if (servers != null) {
        if (servers is! Map<String, dynamic>) {
          throw const FormatException('服务器列表需要使用 JSON 对象。');
        }
        final options = {
          for (final entry in servers.entries)
            if (entry.value case final Map<String, dynamic> value
                when value['url'] is String)
              entry.key: value,
        };
        if (options.isEmpty) {
          throw const FormatException('请提供含 url 的 Streamable HTTP 配置。');
        }
        final chosen = options.length == 1
            ? options.keys.single
            : await OxSheet.show<String>(
                context,
                title: '选择远端服务器',
                child: Builder(
                  builder: (sheet) => Column(
                    children: [
                      for (final key in options.keys)
                        OxListTile(
                          title: key,
                          showChevron: true,
                          onTap: () => Navigator.of(sheet).pop(key),
                        ),
                    ],
                  ),
                ),
              );
        if (chosen == null || !_canContinue()) return;
        config = options[chosen]!;
        name = chosen;
      }
      final url = config['url'];
      final transport = config['type'] ?? config['transport'];
      if (url is! String ||
          OxMcpServerConfig.parseRemoteEndpoint(url) == null ||
          (transport != null &&
              !const {
                'http',
                'streamable-http',
                'streamableHttp',
                'streamable_http',
              }.contains(transport))) {
        throw const FormatException('请提供含有效 url 的 Streamable HTTP 配置。');
      }
      final headers = _parseHeaders(config['headers'] ?? <String, dynamic>{});
      setState(() {
        if (name.isNotEmpty) _name.text = name;
        _endpoint.text = url.trim();
        _credential.text = jsonEncode(headers);
        _error = null;
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Map<String, String> _savedHeaders(Uri uri) {
    final old = _current;
    return old?.remoteUri == uri ? old!.headers : const {};
  }

  Map<String, String> _headers(Uri uri) {
    final previous = _savedHeaders(uri);
    final input = _credential.text.trim();
    if (widget.preset == null) {
      return input.isEmpty ? previous : _parseHeaders(_parseObject(input));
    }
    if (input.isEmpty) {
      if (previous.keys.any((key) => key.toLowerCase() == 'authorization')) {
        return previous;
      }
      throw const FormatException('请填写访问令牌。');
    }
    final token = input.replaceFirst(
      RegExp(r'^Bearer(?:\s+|$)', caseSensitive: false),
      '',
    );
    if (token.isEmpty || token.contains(RegExp(r'\s'))) {
      throw const FormatException('请填入有效的访问令牌。');
    }
    return {
      for (final header in previous.entries)
        if (header.key.toLowerCase() != 'authorization')
          header.key: header.value,
      'Authorization': 'Bearer $token',
    };
  }

  OxMcpServerConfig _remoteDraft(OxMcpOAuthGrant? authorization) {
    final old = _current;
    final preset = widget.preset;
    final endpoint = preset?.endpoint ?? _endpoint.text.trim();
    final uri = OxMcpServerConfig.parseRemoteEndpoint(endpoint);
    if (uri == null) {
      throw const FormatException('请填写有效的 HTTP 或 HTTPS 地址。');
    }
    final credentialUnchanged = _credential.text.trim().isEmpty;
    final oauth = authorization ?? (credentialUnchanged ? old?.oauth : null);
    if (oauth == null && old?.usesOAuth == true && credentialUnchanged) {
      throw const FormatException('请重新授权或填写访问令牌。');
    }
    if (oauth != null && (oauth.preset != preset || !oauth.valid)) {
      throw const FormatException('请选择与服务器匹配的账号授权。');
    }
    final headers = oauth == null
        ? _headers(uri)
        : {
            for (final header in _savedHeaders(uri).entries)
              if (header.key.toLowerCase() != 'authorization')
                header.key: header.value,
          };
    final name = _name.text.trim();
    final draft = OxMcpServerConfig(
      id: old?.id ?? 'mcp-${OxMcpServerConfig.newGrant()}',
      name: name.isEmpty ? uri.host : name,
      description: preset?.description ?? old?.description ?? '',
      command: '',
      transport: OxMcpTransport.streamableHttp,
      endpoint: endpoint,
      presetId: preset?.name ?? '',
      headers: headers,
      oauth: oauth,
      agentIds: {widget.agent.id, ...?old?.agentIds},
    );
    if (!OxMcpServerConfig.validRemoteHeaders(headers)) {
      throw const FormatException('请求头包含无效或保留的名称或值。');
    }
    if (!draft.hasTarget) {
      throw const FormatException('此地址需要使用 HTTPS 才能发送凭据。');
    }
    return draft;
  }

  bool _matchesConnection(OxMcpServerConfig current, OxMcpServerConfig stored) {
    final oauth = stored.oauth;
    if (oauth == null) return current.sameGrant(stored);
    final renewed = current.oauth;
    return renewed != null &&
        current.approved &&
        current.launchGrant == stored.launchGrant &&
        setEquals(current.agentIds, stored.agentIds) &&
        current.sameTarget(stored) &&
        current.connectorPreset == stored.connectorPreset &&
        oauth.sameAccount(renewed) &&
        oauth.sameRegistration(renewed);
  }

  Future<void> _connect({
    OxMcpOAuthGrant? oauth,
    bool Function()? authorizationCurrent,
  }) async {
    if (_busy) return;
    bool current() => _canContinue() && authorizationCurrent?.call() != false;
    if (!current()) {
      setState(() => _error = '当前连接请求已失效，请重新打开。');
      return;
    }
    final app = widget.app;
    final old = _current;
    final OxMcpServerConfig draft;
    try {
      draft = _isLocal ? old! : _remoteDraft(oauth);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final reuse =
          _isLocal ||
          (old != null &&
              old.approved &&
              old.oauth != null &&
              old.name == draft.name &&
              old.sameProgram(draft) &&
              setEquals(old.agentIds, draft.agentIds));
      final saved =
          reuse ||
          await app.saveMcpServer(
            draft,
            expected: old,
            approveLaunch: true,
            createOnly: old == null,
            stillCurrent: current,
          );
      if (!mounted) return;
      final stored = saved ? _findServer(app, draft.id) : null;
      if (stored == null ||
          !stored.approved ||
          !stored.agentIds.contains(widget.agent.id) ||
          !setEquals(stored.agentIds, draft.agentIds) ||
          !(reuse ? stored.sameGrant(old!) : stored.sameProgram(draft))) {
        _error = _isLocal ? '本机服务器的授权已更改，请重新打开。' : '无法保存连接，请检查凭据库和 Agent 授权。';
        return;
      }
      _current = stored;
      if (!current()) {
        _error = '当前连接请求已失效，请重新打开。';
        return;
      }
      final connected = await app.connectMcpServer(
        stored.id,
        stillCurrent: current,
      );
      if (!mounted) return;
      final latest = _findServer(app, stored.id);
      final sameConnection =
          latest != null && _matchesConnection(latest, stored);
      if (sameConnection) _current = latest;
      if (!current()) {
        _error = '当前连接请求已失效，请重新打开。';
      } else if (!sameConnection) {
        _error = '服务器授权已更改，请重新打开。';
      } else if (connected && _readyFor(app, latest, widget.agent.id)) {
        Navigator.of(context).pop(latest);
      } else {
        _error =
            app.mcpOAuthFailure(stored.id)?.message ??
            app.mcpChatTools.blockReason?.call(stored.id) ??
            (app.mcpChatTools
                        .catalog(stored.id)
                        ?.process
                        .authorizationRequired ==
                    true
                ? '服务器拒绝授权，请检查凭据和权限。'
                : _isLocal
                ? '连接失败，请检查本机服务器配置后重试。'
                : '连接失败，请检查服务器地址和凭据后重试。');
      }
    } on Exception {
      if (mounted) _error = '连接未完成，请重试。';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _guide(OxMcpConnectorPreset preset) async {
    try {
      if (await launchUrl(
        Uri.parse(preset.guide),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } on Exception {
      // 外部应用不可用时留在表单。
    }
    if (mounted) OxToast.show(context, '无法打开官方指引。');
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final preset = widget.preset;
    final savedCredential =
        _current?.headers.keys.any(
          (name) => preset == null || name.toLowerCase() == 'authorization',
        ) ==
        true;
    final savedAccount = _current?.oauth;
    final reauthorize =
        widget.reauthorize ||
        (_current != null &&
            widget.app.mcpOAuthFailure(_current!.id)?.reauthorize == true);
    final locked = _busy || _authorizing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${_isLocal ? '使用 Agent' : '授权给'} ${widget.agent.name}',
          style: t.typography.label,
        ),
        SizedBox(height: t.spacing.sm),
        if (_isLocal) ...[
          Text(_current!.name, style: t.typography.cardTitle),
          SelectableText(
            [
              _current!.command,
              ..._current!.arguments.map(jsonEncode),
            ].join(' '),
            style: t.typography.mono,
          ),
        ] else ...[
          if (preset == null || widget.initial != null)
            OxTextField(label: '名称', controller: _name, enabled: !locked),
          if (preset == null) ...[
            OxTextField(
              label: '服务器地址',
              controller: _endpoint,
              hint: 'https://example.com/mcp',
              keyboardType: TextInputType.url,
              enabled: !_busy,
            ),
          ] else ...[
            Text(preset.endpoint, style: t.typography.mono),
            OxButton(
              label: '官方配置指引',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: locked ? null : () => _guide(preset),
            ),
            IgnorePointer(
              ignoring: locked,
              child: OxSegmentedControl<bool>(
                items: const [
                  OxSegmentItem(value: true, label: '账号授权'),
                  OxSegmentItem(value: false, label: '手动令牌'),
                ],
                selectedValue: _accountMode,
                onChanged: (accountMode) {
                  if (_busy || _authorizing) return;
                  setState(() {
                    _accountMode = accountMode;
                    _error = null;
                  });
                },
              ),
            ),
            SizedBox(height: t.spacing.sm),
          ],
          if (preset != null && _accountMode)
            OxMcpOAuthPanel(
              app: widget.app,
              preset: preset,
              grant: savedAccount,
              stillCurrent: _canContinue,
              reauthorize: reauthorize,
              disabled: _busy,
              onConnect: (grant, authorizationCurrent) => _connect(
                oauth: grant,
                authorizationCurrent: authorizationCurrent,
              ),
              onBusyChanged: (busy) => setState(() {
                _authorizing = busy;
                if (busy) _error = null;
              }),
            )
          else
            OxTextField(
              label: preset == null ? '请求头（JSON，可选）' : '访问令牌',
              controller: _credential,
              obscureText: true,
              showPasswordToggle: false,
              mono: true,
              enabled: !_busy,
              helperText: savedAccount != null
                  ? '留空保留账号授权，填写令牌可切换凭据。'
                  : savedCredential
                  ? preset == null
                        ? '原地址留空保留凭据，输入 {} 清除。'
                        : '留空保留已保存的令牌。'
                  : preset == null
                  ? '请求头保存在凭据库。'
                  : '填写按官方指引取得的令牌。',
            ),
          if (preset == null)
            OxButton(
              label: '导入 JSON',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: _busy ? null : _import,
            ),
        ],
        if (_error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(error, style: t.typography.bodyMuted),
          ),
        SizedBox(height: t.spacing.sm),
        Wrap(
          spacing: t.spacing.sm,
          runSpacing: t.spacing.xs,
          children: [
            if (!_accountMode)
              OxButton(
                label: _busy
                    ? '正在连接'
                    : _isLocal
                    ? '连接服务器'
                    : '连接并授权',
                onPressed: _busy ? null : _connect,
                busy: _busy,
              ),
            OxButton(
              label: locked ? '关闭' : '取消',
              tone: OxButtonTone.ghost,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ],
    );
  }
}
