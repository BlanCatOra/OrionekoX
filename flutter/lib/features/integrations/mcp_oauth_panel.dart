import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_models.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connector_presets.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

class OxMcpOAuthPanel extends StatefulWidget {
  const OxMcpOAuthPanel({
    super.key,
    required this.app,
    required this.preset,
    required this.grant,
    required this.stillCurrent,
    required this.onConnect,
    required this.onBusyChanged,
    this.reauthorize = false,
    this.disabled = false,
  });

  final OxAppProviders app;
  final OxMcpConnectorPreset preset;
  final OxMcpOAuthGrant? grant;
  final bool Function() stillCurrent;
  final Future<void> Function(
    OxMcpOAuthGrant grant,
    bool Function() authorizationCurrent,
  )
  onConnect;
  final ValueChanged<bool> onBusyChanged;
  final bool reauthorize;
  final bool disabled;

  @override
  State<OxMcpOAuthPanel> createState() => _OxMcpOAuthPanelState();
}

class _OxMcpOAuthPanelState extends State<OxMcpOAuthPanel> {
  late final _clientId = TextEditingController(text: widget.grant?.clientId);
  late final _callbackAddress = TextEditingController(
    text: widget.grant?.redirectUri?.toString(),
  );
  final _clientSecret = TextEditingController();
  final _browserAddress = TextEditingController();
  late bool _replacing = widget.reauthorize || widget.grant == null;
  bool? _platformAvailable;
  OxMcpOAuthOperation? _operation;
  Completer<Uri>? _redirect;
  Uri? _authorizeUri;
  String? _userCode;
  String? _message;
  bool _connecting = false;

  bool get _github => widget.preset == OxMcpConnectorPreset.github;
  bool get _slack => widget.preset == OxMcpConnectorPreset.slack;
  bool get _systemAccount =>
      widget.preset == OxMcpConnectorPreset.gmail &&
      widget.app.mcpOAuth.gmailUsesPlatformAccount;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_checkScope);
    if (_systemAccount) unawaited(_checkPlatform());
  }

  @override
  void didUpdateWidget(OxMcpOAuthPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final grant = widget.grant;
    if (grant != null && !identical(grant, oldWidget.grant)) {
      _replacing = false;
      _clientId.text = grant.clientId;
      _callbackAddress.text = grant.redirectUri?.toString() ?? '';
      _clientSecret.clear();
    } else if (widget.reauthorize && !oldWidget.reauthorize) {
      _replacing = true;
    }
  }

  @override
  void dispose() {
    widget.app.removeListener(_checkScope);
    _operation?.cancel();
    _clientId.dispose();
    _callbackAddress.dispose();
    _clientSecret.dispose();
    _browserAddress.dispose();
    super.dispose();
  }

  void _checkScope() {
    if (_operation != null && !widget.stillCurrent()) {
      _cancel('当前连接请求已失效，请重新打开。');
    }
  }

  Future<void> _checkPlatform() async {
    var available = false;
    try {
      available = await widget.app.mcpOAuth.gmailPlatformAvailable();
    } on Exception {
      // 保留手动令牌入口。
    }
    if (mounted) setState(() => _platformAvailable = available);
  }

  void _resetOperation() {
    _operation = null;
    _redirect = null;
    _authorizeUri = null;
    _userCode = null;
    _connecting = false;
    _browserAddress.clear();
  }

  void _cancel(String message) {
    _operation?.cancel();
    setState(() {
      _resetOperation();
      _message = message;
    });
    widget.onBusyChanged(false);
  }

  Future<void> _openBrowser(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // 浏览器启动错误使用界面提示。
    }
    throw const OxMcpOAuthError('无法打开系统浏览器。');
  }

  Future<void> _reopenBrowser() async {
    final uri = _authorizeUri;
    final operation = _operation;
    if (uri == null || operation == null) return;
    try {
      operation.check();
      await _openBrowser(uri);
    } on OxMcpOAuthError catch (error) {
      if (mounted && identical(_operation, operation)) {
        setState(() => _message = error.message);
      }
    }
  }

  Future<Uri> _readRedirect(OxMcpOAuthOperation operation) async {
    operation.check();
    final redirect = Completer<Uri>();
    setState(() => _redirect = redirect);
    final result = await Future.any<Uri?>([
      redirect.future,
      operation.cancelled.then((_) => null),
    ]);
    operation.check();
    return result!;
  }

  void _submitRedirect() {
    final redirect = _redirect;
    final operation = _operation;
    if (redirect == null || operation == null) return;
    if (operation.isCancelled) {
      _cancel('当前连接请求已失效，请重新打开。');
      return;
    }
    final uri = Uri.tryParse(_browserAddress.text.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      setState(() => _message = '请粘贴浏览器返回的完整 HTTPS 地址。');
      return;
    }
    _browserAddress.clear();
    setState(() {
      _message = null;
      _redirect = null;
    });
    redirect.complete(uri);
  }

  Future<void> _start() async {
    if (_operation != null || widget.disabled) return;
    if (!widget.stillCurrent()) {
      setState(() => _message = '当前连接请求已失效，请重新打开。');
      return;
    }

    final stored = _replacing ? null : widget.grant;
    final previous = widget.grant;
    final clientId = _systemAccount ? '' : _clientId.text.trim();
    final redirect = _slack ? Uri.tryParse(_callbackAddress.text.trim()) : null;
    final suppliedSecret = _clientSecret.text.trim();
    final retainedSecret =
        previous != null &&
            previous.clientId == clientId &&
            previous.redirectUri == redirect
        ? previous.clientSecret
        : '';
    final secret = suppliedSecret.isEmpty ? retainedSecret : suppliedSecret;
    if (stored == null) {
      if (_systemAccount && _platformAvailable != true) return;
      if (!_systemAccount && clientId.isEmpty) {
        setState(() => _message = '请填写已登记的 Client ID。');
        return;
      }
      if (!_github && !_systemAccount && secret.isEmpty) {
        setState(() => _message = '请填写 Client Secret。');
        return;
      }
      if (_slack && !OxMcpOAuthGrant.validSlackRedirect(redirect)) {
        setState(() => _message = '请填写已登记的 HTTPS 回调地址。');
        return;
      }
    }

    final operation = OxMcpOAuthOperation(
      stillCurrent: () => mounted && widget.stillCurrent(),
    );
    FocusScope.of(context).unfocus();
    setState(() {
      _operation = operation;
      _message = null;
      _connecting = stored != null;
    });
    widget.onBusyChanged(true);
    try {
      final grant =
          stored ??
          await widget.app.mcpOAuth.authorize(
            widget.preset,
            clientId: clientId,
            clientSecret: _github || _systemAccount ? '' : secret,
            redirectUri: redirect,
            operation: operation,
            present: (uri, {userCode}) async {
              operation.check();
              setState(() {
                _authorizeUri = uri;
                _userCode = userCode;
              });
              if (userCode == null) await _openBrowser(uri);
              operation.check();
            },
            readRedirect: _slack ? () => _readRedirect(operation) : null,
          );
      operation.check();
      if (grant.preset != widget.preset) {
        throw const OxMcpOAuthError('授权服务与所选服务不一致。');
      }
      setState(() {
        _connecting = true;
        _authorizeUri = null;
        _userCode = null;
      });
      await widget.onConnect(grant, () => !operation.isCancelled);
    } on OxMcpOAuthError catch (error) {
      if (mounted && identical(_operation, operation)) {
        setState(() => _message = error.message);
      }
    } on Exception {
      if (mounted && identical(_operation, operation)) {
        setState(() => _message = '账号授权未完成，请重试。');
      }
    } finally {
      if (mounted && identical(_operation, operation)) {
        setState(_resetOperation);
        widget.onBusyChanged(false);
      }
    }
  }

  Widget _button(String label, VoidCallback? run, {bool secondary = false}) =>
      OxButton(
        label: label,
        onPressed: run,
        tone: secondary ? OxButtonTone.secondary : OxButtonTone.primary,
      );

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final grant = widget.grant;
    final pending = _operation != null;
    final showAccount = grant != null && !_replacing;
    final userCode = _userCode;
    final canAuthorize = !_systemAccount || _platformAvailable == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: t.spacing.sm,
      children: [
        if (pending) ...[
          if (userCode != null) ...[
            Text('登录代码', style: t.typography.label),
            SelectableText(userCode, style: t.typography.mono),
          ] else if (_authorizeUri != null && _redirect == null)
            Text('等待浏览器授权', style: t.typography.label),
          if (_redirect != null)
            OxTextField(
              label: '浏览器返回地址',
              helperText: '粘贴授权后浏览器地址栏里的完整地址。',
              controller: _browserAddress,
              obscureText: true,
              showPasswordToggle: false,
            ),
          Wrap(
            spacing: t.spacing.sm,
            runSpacing: t.spacing.xs,
            children: [
              if (_redirect != null)
                _button('提交回调', _submitRedirect)
              else if (_authorizeUri != null)
                _button('打开浏览器', _reopenBrowser)
              else
                OxButton(label: _connecting ? '正在连接' : '正在授权', busy: true),
              if (_redirect != null && _authorizeUri != null)
                _button('打开浏览器', _reopenBrowser, secondary: true),
              if (userCode != null)
                _button(
                  '复制代码',
                  () => Clipboard.setData(ClipboardData(text: userCode)),
                  secondary: true,
                ),
              if (!_connecting)
                _button('取消授权', () => _cancel('已取消授权。'), secondary: true),
            ],
          ),
        ] else if (showAccount) ...[
          Text('账号 · ${grant.accountLabel}', style: t.typography.label),
          if (grant.workspaceLabel.isNotEmpty)
            Text(
              '工作区 · ${grant.workspaceLabel}',
              style: t.typography.bodyMuted,
            ),
          Wrap(
            spacing: t.spacing.sm,
            runSpacing: t.spacing.xs,
            children: [
              _button('重连', widget.disabled ? null : _start),
              _button(
                '更换账号',
                widget.disabled
                    ? null
                    : () => setState(() {
                        _replacing = true;
                        _message = null;
                      }),
                secondary: true,
              ),
            ],
          ),
        ] else ...[
          if (_systemAccount)
            Text(switch (_platformAvailable) {
              null => '正在检查系统账号服务。',
              false => '系统账号授权暂不可用，可使用手动令牌。',
              true => '授权时将打开系统 Google 账号选择。',
            }, style: t.typography.bodyMuted)
          else ...[
            if (_github)
              Text('使用已启用 Device Flow 的应用。', style: t.typography.bodyMuted),
            if (_slack)
              Text(
                '使用 Slack Marketplace 或内部应用。',
                style: t.typography.bodyMuted,
              ),
            OxTextField(
              label: 'Client ID',
              controller: _clientId,
              enabled: !widget.disabled,
            ),
            if (!_github)
              OxTextField(
                label: 'Client Secret',
                controller: _clientSecret,
                obscureText: true,
                showPasswordToggle: false,
                hint: grant?.clientSecret.isNotEmpty == true
                    ? '使用已保存的密钥'
                    : null,
                enabled: !widget.disabled,
              ),
            if (_slack)
              OxTextField(
                label: '已登记的 HTTPS 回调地址',
                controller: _callbackAddress,
                keyboardType: TextInputType.url,
                enabled: !widget.disabled,
              ),
          ],
          _button(
            widget.reauthorize
                ? '重新授权'
                : _systemAccount
                ? '选择账号'
                : '授权账号',
            widget.disabled || !canAuthorize ? null : _start,
          ),
        ],
        if (_message case final message?)
          Semantics(
            liveRegion: true,
            child: Text(message, style: t.typography.bodyMuted),
          ),
      ],
    );
  }
}
