import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/settings/desktop_project_routes_page.dart';
import 'package:orionekox/features/settings/harness_backend_discovery_notice.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';
import 'package:orionekox/features/settings/harness_pairing_sheet.dart';

String? get oxAvailableLocalHarness => kIsWeb ? null : switch (defaultTargetPlatform) {
  TargetPlatform.linux || TargetPlatform.windows => oxDesktopHarnessEndpoint,
  TargetPlatform.android => oxContainerHarnessEndpoint,
  _ => null,
};

String oxLocalHarnessLabel(String endpoint) =>
    endpoint == oxDesktopHarnessEndpoint
        ? (defaultTargetPlatform == TargetPlatform.windows ? '本机 Windows' : '本机 Linux')
        : '本机 Ubuntu';

bool _isLocalEndpoint(String endpoint) =>
    endpoint == oxContainerHarnessEndpoint || endpoint == oxDesktopHarnessEndpoint;

class HarnessConnectionPage extends StatefulWidget {
  const HarnessConnectionPage({
    super.key,
    required this.providers,
    this.agentId,
    this.remoteEndpointDraft,
    this.preferLocal = false,
    this.verifyReconnection,
  });

  final OxAppProviders providers;
  final String? agentId;
  final bool preferLocal;
  final Future<void> Function(OxHarnessConnectionConfig, OxHarnessCall)? verifyReconnection;

  /// 从设备页打开时为待配置地址，手动填写时为空串。
  final String? remoteEndpointDraft;

  static Future<bool?> openRemoteDraft(
    BuildContext context,
    OxAppProviders providers, {
    String endpoint = '',
  }) {
    final agentId = providers.currentAgentId;
    return Navigator.of(context).push<bool>(
      OxPageRoute<bool>(
        builder: (_) => HarnessConnectionPage(
          providers: providers,
          agentId: agentId,
          remoteEndpointDraft: endpoint,
        ),
      ),
    );
  }

  @override
  State<HarnessConnectionPage> createState() => _HarnessConnectionPageState();
}

class _HarnessConnectionPageState extends State<HarnessConnectionPage> {
  static const List<Map<String, String>> _authModes = <Map<String, String>>[
    <String, String>{'id': 'bearer', 'label': 'Bearer 令牌'},
    <String, String>{'id': 'header', 'label': '自定义请求头'},
    <String, String>{'id': 'custom', 'label': 'JSON 多头'},
    <String, String>{'id': 'none', 'label': '无鉴权'},
  ];

  late String _targetAgentId;
  late OxAgentSummary _savedAgent;
  late String _harness;
  late String _authType;
  late String _transport;
  late String _permissionMode;
  final _pairingFocus = FocusNode(skipTraversal: true);
  String? _credentialTarget;
  String? _localEndpoint;
  bool get _local => _localEndpoint != null;
  bool get _available => !_local || _localEndpoint == oxAvailableLocalHarness;
  bool get _desktopLocal => _localEndpoint == oxDesktopHarnessEndpoint && _available;
  late bool _editingHost;
  OxHarnessCall? _backendRequest;
  OxHarnessCall? _modelRequest;
  OxHarnessCall? _workspaceRequest;
  String? _workspaceMessage;
  String? _listedWorkspace;
  OxHarnessCall? _pairingRequest;
  OxHarnessCall? _reconnectionRequest;
  String? _reconnectionToken;
  String? _modelMessage;
  OxHarnessBackendDiscovery? _backendDiscovery;
  List<String>? get _installedBackends => _backendDiscovery?.backends;
  String? _backendMessage;
  bool _manualBackends = false;
  int _hostRevision = 0;
  // 清单与测试按发起顺序对比。测试结果绑定完整的连接草稿。
  int _checkSequence = 0;
  int _backendScanSequence = 0;
  final _backendChecks =
      <String, ({int sequence, OxHarnessCapability capability})>{};

  final _endpointCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();
  Key _tokenFieldKey = UniqueKey();
  final _headerNameCtrl = TextEditingController();
  final _customHeadersCtrl = TextEditingController();
  final _keyPoolCtrl = TextEditingController();
  final _cwdCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _harnessAgentCtrl = TextEditingController();
  final _compactCmdCtrl = TextEditingController();

  bool _saving = false;
  bool _targetUnavailable = false;
  int _targetRevision = 0;
  String? _saveErrorMessage;
  String? _connectionCodeError;

  @override
  void initState() {
    super.initState();
    widget.providers.addListener(_checkTarget);
    _bindTarget();
  }

  void _bindTarget() {
    _targetRevision++;
    _saving = false;
    _saveErrorMessage = null;
    _connectionCodeError = null;
    _targetAgentId = widget.agentId ?? widget.providers.currentAgentId;
    final agent = widget.providers.agents
        .where((a) => a.id == _targetAgentId)
        .firstOrNull;
    _targetUnavailable = agent == null;
    if (agent != null) {
      _savedAgent = agent;
      _loadDraft(widget.remoteEndpointDraft);
    } else {
      _clearBackendList();
    }
  }

  void _checkTarget() {
    if (widget.agentId == null && _targetAgentId != widget.providers.currentAgentId) {
      setState(_bindTarget);
      return;
    }
    if (!_targetUnavailable &&
        !widget.providers.agents.any((a) => a.id == _targetAgentId)) {
      setState(() {
        _clearBackendList();
        _targetUnavailable = true;
      });
    }
  }

  @override
  void didUpdateWidget(covariant HarnessConnectionPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.providers, widget.providers) &&
        oldWidget.agentId == widget.agentId &&
        oldWidget.remoteEndpointDraft == widget.remoteEndpointDraft &&
        oldWidget.verifyReconnection == widget.verifyReconnection &&
        oldWidget.preferLocal == widget.preferLocal) {
      return;
    }
    oldWidget.providers.removeListener(_checkTarget);
    widget.providers.addListener(_checkTarget);
    _bindTarget();
  }

  void _loadDraft(String? remoteEndpoint) {
    _clearBackendList();
    final savedEndpoint = _savedAgent.harnessEndpoint;
    _harness = _savedAgent.harness;
    final savedLocal = _isLocalEndpoint(savedEndpoint);
    _localEndpoint = null;
    if (remoteEndpoint == null) {
      if (savedLocal) {
        _localEndpoint = savedEndpoint;
      } else if (widget.preferLocal) {
        _localEndpoint = oxAvailableLocalHarness;
      }
    }
    _editingHost = remoteEndpoint != null || oxHarnessSupports(_harness) ||
        (widget.preferLocal && _local);
    _endpointCtrl.text = remoteEndpoint ?? (savedLocal ? '' : savedEndpoint);
    _credentialTarget = _local ? null : OxAppProviders.harnessCredentialTarget(_endpointCtrl.text);
    final sameTarget = _local
        ? _localEndpoint == savedEndpoint
        : _credentialTarget != null &&
            _credentialTarget == OxAppProviders.harnessCredentialTarget(savedEndpoint);
    _loadHostSettings(sameTarget || (remoteEndpoint == null && !_local) ? _savedAgent : null);
  }

  void _loadHostSettings(OxAgentSummary? agent, {bool clearCredentials = false}) {
    final credentials = clearCredentials ? null : agent;
    _reconnectionToken = null;
    _tokenFieldKey = UniqueKey();
    _authType = _normalizeAuthType(_local ? 'bearer' : credentials?.harnessAuthType ?? 'bearer');
    _transport = _local ? '' : agent?.harnessTransport ?? '';
    _permissionMode = agent?.harnessPermissionMode ?? '';
    _tokenCtrl.text = _local ? '' : credentials?.harnessToken ?? '';
    _headerNameCtrl.text = _local ? '' : credentials?.harnessHeaderName ?? '';
    _customHeadersCtrl.text = _local ? '' : credentials?.harnessCustomHeaders ?? '';
    _keyPoolCtrl.text = _local ? '' : credentials?.harnessKeyPool ?? '';
    _listedWorkspace = agent?.harnessCwd;
    _cwdCtrl.text = _listedWorkspace ?? '';
    _modelCtrl.text = agent?.harnessModel ?? '';
    _harnessAgentCtrl.text = agent?.harnessAgent ?? '';
    _compactCmdCtrl.text = agent?.harnessCompactCommand ?? '';
  }

  void _updateCredentialTarget(String address) {
    final nextTarget = OxAppProviders.harnessCredentialTarget(address);
    if (nextTarget != _credentialTarget) {
      _loadHostSettings(widget.verifyReconnection == null ? null : _savedAgent, clearCredentials: true);
      _credentialTarget = nextTarget;
    }
  }

  bool get _replacingRemoteHost => widget.verifyReconnection != null &&
      _credentialTarget != OxAppProviders.harnessCredentialTarget(_savedAgent.harnessEndpoint);

  bool get _canUseRemoteDraft =>
      !_replacingRemoteHost ||
      (_reconnectionToken != null &&
          _buildDraftConnectionConfig().pairedDeviceToken == _reconnectionToken);

  bool get _canSave =>
      !_saving &&
      !_targetUnavailable &&
      _canUseRemoteDraft &&
      (widget.verifyReconnection == null || (_editingHost && !_local && _credentialTarget != null)) &&
      (!_editingHost || (_available && _backendSelected &&
          (_local || !_isLocalEndpoint(_endpointCtrl.text.trim())))) &&
      (widget.remoteEndpointDraft == null ||
          (!_local && _credentialTarget != null));

  @override
  void dispose() {
    _pairingFocus.dispose();
    _workspaceRequest?.cancel();
    _pairingRequest?.cancel();
    _reconnectionRequest?.cancel();
    _backendRequest?.cancel();
    _modelRequest?.cancel();
    widget.providers.removeListener(_checkTarget);
    _endpointCtrl.dispose();
    _tokenCtrl.dispose();
    _headerNameCtrl.dispose();
    _customHeadersCtrl.dispose();
    _keyPoolCtrl.dispose();
    _cwdCtrl.dispose();
    _modelCtrl.dispose();
    _harnessAgentCtrl.dispose();
    _compactCmdCtrl.dispose();
    super.dispose();
  }

  String _normalizeAuthType(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'header':
        return 'header';
      case 'custom':
        return 'custom';
      case 'none':
        return 'none';
      case 'bearer':
      default:
        return 'bearer';
    }
  }

  OxAgentSummary _buildDraftAgent() {
    if (!_editingHost) return _savedAgent.copyWith(harness: _harness);
    return _savedAgent.copyWith(
      harness: _harness,
      harnessEndpoint: _localEndpoint ?? _endpointCtrl.text.trim(),
      harnessToken: _tokenCtrl.text.trim(),
      harnessAuthType: _authType,
      harnessHeaderName: _headerNameCtrl.text.trim(),
      harnessCustomHeaders: _customHeadersCtrl.text.trim(),
      harnessKeyPool: _keyPoolCtrl.text.trim(),
      harnessTransport: _transport,
      harnessPermissionMode: _permissionMode,
      harnessCwd: _listedWorkspace ?? _cwdCtrl.text.trim(),
      harnessModel: _modelCtrl.text.trim(),
      harnessAgent: _harnessAgentCtrl.text.trim(),
      harnessCompactCommand: _compactCmdCtrl.text.trim(),
    );
  }

  OxHarnessConnectionConfig _buildDraftConnectionConfig() {
    return widget.providers.resolveHarnessConfig(_buildDraftAgent());
  }

  /// 该后端是否走宿主桥接。
  ///
  /// 必须用服务层的 `oxHarnessSupports`（基于 `oxHarnessBridgeBackends` 集合），
  /// 不能用 `_harness != 'api'`——那会把 oxlinux（本地容器）、device（点对点
  /// 设备）、lan（局域网服务）三个非桥接后端误判为桥接，让它们显示「宿主桥接」
  /// 标签与全部桥接配置卡片。
  bool get _isBridgeBackend => oxHarnessSupports(_harness) &&
      (widget.remoteEndpointDraft == null || _harness != 'fake');

  bool get _savedKiroConnection {
    final savedEndpoint = _savedAgent.harnessEndpoint;
    return _savedAgent.harness == oxKiroHarnessBackend &&
        (_local
            ? _localEndpoint == savedEndpoint
            : _credentialTarget != null &&
                  _credentialTarget ==
                      OxAppProviders.harnessCredentialTarget(savedEndpoint));
  }

  bool get _canSelectKiro =>
      _localEndpoint != oxContainerHarnessEndpoint &&
      (_savedKiroConnection ||
          _installedBackends?.contains(oxKiroHarnessBackend) == true ||
          (_harness == oxKiroHarnessBackend && _selectedBackendPassedStartup));

  bool get _selectedBackendPassedStartup {
    final check = _checkAfterScan(_buildDraftConnectionConfig());
    return check?.state == OxHarnessCapabilityState.ready ||
        check?.authentication == OxHarnessAuthentication.signedOut;
  }

  bool get _backendSelected {
    if (!_isBridgeBackend) return false;
    if (_harness == oxKiroHarnessBackend) return _canSelectKiro;
    final discovery = _backendDiscovery;
    return _manualBackends ||
        discovery == null ||
        discovery.backends.contains(_harness) ||
        discovery.diagnostics.any((issue) => issue.backend == _harness) ||
        _selectedBackendPassedStartup;
  }

  bool get _canReadBackends =>
      !_saving &&
      !_targetUnavailable &&
      _editingHost &&
      _available &&
      _canUseRemoteDraft &&
      _backendRequest == null &&
      (_local || _credentialTarget != null);

  void _clearWorkspaceRequest() {
    _workspaceRequest?.cancel();
    _workspaceRequest = null;
    _workspaceMessage = null;
  }

  Future<void> _pickWorkspace() async {
    if (!_canReadBackends || _workspaceRequest != null) return;
    final call = OxHarnessCall();
    bool current() =>
        mounted && identical(call, _workspaceRequest) && !call.isCancelled &&
        !_targetUnavailable && ModalRoute.of(context)?.isCurrent != false;
    setState(() {
      _clearModels();
      _workspaceMessage = null;
      _workspaceRequest = call;
    });
    try {
      final String? path;
      if (_desktopLocal) {
        path = await OxFilePickerService.pickDesktopArchive(directory: true);
      } else {
        final paths = await widget.providers.harnessService.workspaces(
          _buildDraftConnectionConfig(), call: call,
        );
        if (!mounted || !current()) return;
        if (paths == null || paths.isEmpty) {
          setState(() => _workspaceMessage = paths == null
              ? '此版本的 Host 支持手动填写工作目录。' : '主机未列出工作目录，可手动填写。');
          return;
        }
        path = await showOxSearchPicker(
          context,
          title: '主机工作目录',
          choices: {for (final path in paths) path: path},
          selectedId: _cwdCtrl.text,
          searchHint: '搜索路径',
          emptyLabel: '没有匹配的目录',
        );
      }
      if (path case final selected? when current()) {
        setState(() {
          if (_desktopLocal) {
            _clearBackendList();
          } else {
            _clearModels();
          }
          _listedWorkspace = selected;
          _cwdCtrl.text = selected;
        });
      }
    } on OxHarnessException catch (error) {
      if (current()) setState(() => _workspaceMessage = error.message);
    } catch (_) {
      if (current()) setState(() => _workspaceMessage = '无法打开工作目录，请重新选择或手动填写。');
    } finally {
      if (mounted && identical(_workspaceRequest, call)) {
        setState(() => _workspaceRequest = null);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onTop = ModalRoute.isCurrentOf(context);
    if (_desktopLocal && onTop == false) {
      _clearWorkspaceRequest();
    }
  }

  void _clearModels() {
    _modelRequest?.cancel();
    _modelRequest = null;
    _modelMessage = null;
  }

  Future<void> _pickHostModel() async {
    if (_modelRequest != null || _workspaceRequest != null || !_canReadBackends || !_backendSelected) return;
    final call = OxHarnessCall();
    final config = _buildDraftConnectionConfig();
    bool current() => mounted && !call.isCancelled && identical(_modelRequest, call) &&
        ModalRoute.of(context)?.isCurrent != false && !_targetUnavailable;
    setState(() {
      _modelRequest = call;
      _modelMessage = null;
    });
    try {
      final models = await widget.providers.harnessService.modelCatalog(config, call: call);
      if (!mounted || !current()) return;
      if (models == null || models.isEmpty) {
        setState(() => _modelMessage = models == null
            ? '此版本的 Host 支持手动填写模型。'
            : 'CLI 返回的模型清单为空。');
        return;
      }
      final selected = await showOxModelPicker(
        context, title: '主机模型', selectedId: _modelCtrl.text.trim(),
        models: {'': '跟随默认', ...models},
      );
      if (selected != null && current()) _modelCtrl.text = selected;
    } on OxHarnessException catch (error) {
      if (current()) setState(() => _modelMessage = error.message);
    } finally {
      if (mounted && identical(_modelRequest, call)) setState(() => _modelRequest = null);
    }
  }

  void _clearBackendList() {
    _reconnectionRequest?.cancel();
    _pairingRequest?.cancel();
    _pairingRequest = null;
    _clearWorkspaceRequest();
    _clearModels();
    _hostRevision++;
    _backendRequest?.cancel();
    _backendRequest = null;
    _backendDiscovery = null;
    _backendMessage = null;
    _backendChecks.clear();
    _manualBackends = false;
  }

  Future<void> _readInstalledBackends() async {
    if (!_canReadBackends) return;
    final call = OxHarnessCall();
    final sequence = ++_checkSequence;
    setState(() {
      _backendRequest = call;
      _backendMessage = null;
    });
    bool current() =>
        mounted &&
        !_targetUnavailable &&
        !call.isCancelled &&
        identical(_backendRequest, call) &&
        ModalRoute.of(context)?.isActive != false;
    try {
      final discovery = await widget.providers.harnessService.discoverBackends(
        _buildDraftConnectionConfig(),
        call: call,
      );
      if (!current()) return;
      setState(() {
        _backendRequest = null;
        _backendDiscovery = discovery;
        _backendScanSequence = sequence;
        _manualBackends = discovery == null;
        if (discovery == null) {
          _backendMessage = '主机未提供 CLI 清单，请手动选择。';
        } else if (discovery.backends.isEmpty && discovery.diagnostics.isEmpty) {
          _backendMessage = '主机上未找到支持的 CLI。';
        }
      });
      if (discovery != null &&
          discovery.backends.contains(_harness) &&
          !discovery.diagnostics.any((issue) => issue.backend == _harness)) {
        final config = _buildDraftConnectionConfig();
        final capability = widget.providers.harnessService.capabilityOf(config);
        if (_hasConnectionProblem(capability, null)) _testConnection();
      }
    } on OxHarnessException catch (error) {
      if (!current()) return;
      setState(() {
        _backendRequest = null;
        _backendMessage = error.message;
      });
    }
  }

  String get _source =>
      !_editingHost ? _harness : (_localEndpoint ?? 'remote');

  void _selectSource(String source) {
    if (source == _source) return;
    setState(() {
      _clearBackendList();
      _saveErrorMessage = null;
      _connectionCodeError = null;
      _editingHost = _isLocalEndpoint(source) || source == 'remote';
      if (!_editingHost) {
        _harness = source;
        return;
      }
      final previous = _localEndpoint;
      _localEndpoint = _isLocalEndpoint(source) ? source : null;
      if (previous != _localEndpoint) _loadHostSettings(null);
      _credentialTarget = _local ? null : OxAppProviders.harnessCredentialTarget(_endpointCtrl.text);
    });
  }

  void _selectBackend(String id) {
    if (_harness == id) return;
    _clearWorkspaceRequest();
    _clearModels();
    _modelCtrl.clear();
    _harnessAgentCtrl.clear();
    _compactCmdCtrl.clear();
    _permissionMode = '';
    _harness = id;
  }

  Future<void> _openUbuntuContainer() async {
    final target = _targetRevision;
    final host = _hostRevision;
    final selected = await Navigator.of(context).push<OxUbuntuCliSelection>(
      OxPageRoute<OxUbuntuCliSelection>(
        builder: (_) => ContainerManagePage(
          providers: widget.providers,
          selectCli: true,
          workingDirectory: _listedWorkspace ?? _cwdCtrl.text,
        ),
      ),
    );
    if (!mounted ||
        selected == null ||
        _targetUnavailable ||
        target != _targetRevision ||
        host != _hostRevision ||
        _localEndpoint != oxContainerHarnessEndpoint ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    setState(() {
      _clearBackendList();
      _backendDiscovery = OxHarnessBackendDiscovery(
        backends: selected.installed,
      );
      _selectBackend(selected.backend);
    });
  }

  void _onDraftFieldEdited() {
    setState(() {
      _clearBackendList();
      _saveErrorMessage = null;
      _connectionCodeError = null;
    });
  }

  void _useBearerToken(String token) {
    if (_tokenCtrl.text != token) _tokenFieldKey = UniqueKey();
    _tokenCtrl.text = token;
    _authType = 'bearer';
    _headerNameCtrl.clear();
    _customHeadersCtrl.clear();
    _keyPoolCtrl.clear();
    _connectionCodeError = null;
    _saveErrorMessage = null;
  }

  Future<void> _openHostPairing({OxHarnessPairingInvite? invite}) async {
    final currentEndpoint = _credentialTarget;
    final endpoint = invite?.endpoint ?? currentEndpoint;
    if (endpoint == null) return;
    final revision = _hostRevision;
    final target = _targetRevision;
    bool sameTarget() => mounted && !_targetUnavailable && !_local &&
        _editingHost && target == _targetRevision && revision == _hostRevision &&
        _credentialTarget == currentEndpoint;
    _pairingFocus.requestFocus();
    final receipt = await OxSheet.show<OxHostPairingReceipt>(context,
      title: '与 Ox Host 配对',
      child: HarnessPairingSheet(endpoint: endpoint, initialCode: invite?.code ?? '', redeem: (code, name, call) async {
        if (!sameTarget()) throw OxHarnessException('连接设置已更改，请重新打开配对。');
        _pairingRequest = call;
        try {
          return await widget.providers.harnessService.redeemPairing(
              endpoint, code: code, name: name, call: call);
        } finally {
          if (identical(_pairingRequest, call)) _pairingRequest = null;
        }
      }),
    );
    if (!mounted || !sameTarget()) return;
    _pairingFocus.requestFocus();
    if (receipt == null) return;
    setState(() {
      _clearBackendList();
      if (invite != null) {
        _updateCredentialTarget(endpoint);
        _endpointCtrl.text = endpoint;
      }
      _useBearerToken(receipt.token);
      _reconnectionToken = receipt.token;
    });
    OxToast.show(context, '已配对「${receipt.name}」。保存后用于此 Agent。');
  }

  Future<void> _pasteConnectionCode() async {
    final revision = ++_hostRevision;
    bool canPaste() =>
        mounted &&
        !_targetUnavailable &&
        !_saving &&
        revision == _hostRevision &&
        ModalRoute.of(context)?.isCurrent != false &&
        !_local &&
        _editingHost;
    try {
      final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
      if (!canPaste()) return;
      final code = clipboard?.text?.trim() ?? '';
      if (code.startsWith(oxHarnessPairingInvitePrefix)) {
        final invite = parseOxHarnessPairingInvite(code);
        await _openHostPairing(invite: invite);
        return;
      }
      if (widget.verifyReconnection != null) {
        throw const FormatException('请使用电脑上的一次性配对码或配对邀请。');
      }
      final entry = parseOxHarnessConnectionCode(code);
      setState(() {
        _clearBackendList();
        _updateCredentialTarget(entry.endpoint);
        _endpointCtrl.text = entry.endpoint;
        _useBearerToken(entry.token);
      });
    } on FormatException catch (error) {
      if (!canPaste()) return;
      setState(() => _connectionCodeError = error.message);
    } on PlatformException {
      if (!canPaste()) return;
      setState(() => _connectionCodeError = '无法读取剪贴板。');
    }
  }

  void _testConnection() {
    if (_saving || _targetUnavailable || !_canUseRemoteDraft) return;
    final config = _buildDraftConnectionConfig();
    final service = widget.providers.harnessService;
    if (!config.isConfigured ||
        (!_local && _credentialTarget == null) ||
        service.pendingHealth(config) != null) {
      return;
    }
    final revision = _hostRevision;
    final sequence = ++_checkSequence;
    service.health(config).then((result) {
      final capability = result.capability;
      if (!mounted ||
          revision != _hostRevision ||
          !identical(service.capabilityOf(config), capability) ||
          (capability.state != OxHarnessCapabilityState.ready &&
              capability.state != OxHarnessCapabilityState.failed)) {
        return;
      }
      setState(() {
        _backendChecks[config.memoryBinding] = (
          sequence: sequence,
          capability: capability,
        );
      });
    }).ignore();
    setState(() {});
  }

  OxHarnessCapability? _checkAfterScan(OxHarnessConnectionConfig config) {
    final check = _backendChecks[config.memoryBinding];
    return check != null && check.sequence > _backendScanSequence
        ? check.capability
        : null;
  }

  List<OxHarnessBackendIssue> _visibleBackendIssues(
    OxHarnessConnectionConfig config,
  ) =>
      _backendDiscovery?.diagnostics.where((issue) {
        if (oxHarnessBackendIssueStatus(issue) == null) return false;
        // 切换 CLI 时会清空该后端专用的运行参数。
        final issueConfig = issue.backend == config.harness
            ? config
            : config.copyWith(
                harness: issue.backend,
                model: '',
                agent: '',
                openCodeApprovalOwner: '',
              );
        final capability = _checkAfterScan(issueConfig);
        if (capability == null) return true;
        if (capability.authentication == OxHarnessAuthentication.signedOut) {
          return issue.state == 'login_required';
        }
        if (capability.state == OxHarnessCapabilityState.failed) return false;
        return issue.state == 'login_required' &&
            capability.authentication == OxHarnessAuthentication.unknown;
      }).toList() ??
      const [];

  bool _hasConnectionProblem(
    OxHarnessCapability? capability,
    OxHarnessBackendIssue? issue,
  ) =>
      issue != null ||
      capability?.state == OxHarnessCapabilityState.failed ||
      capability?.authentication == OxHarnessAuthentication.signedOut;

  Future<void> _saveAndClose() async {
    if (!_canSave) return;
    final revision = _targetRevision;
    final providers = widget.providers;
    final original = _savedAgent;
    final updated = _buildDraftAgent();
    final config = providers.resolveHarnessConfig(updated);
    final savingHost = _editingHost;
    final hostRevision = _hostRevision;
    OxHarnessBackendIssue? lookupIssue() =>
        _visibleBackendIssues(config)
            .where((issue) => issue.backend == config.harness)
            .firstOrNull;
    final draftIssue = savingHost ? lookupIssue() : null;

    setState(() {
      _clearWorkspaceRequest();
      _backendRequest?.cancel();
      _backendRequest = null;
      _saving = true;
      _saveErrorMessage = null;
    });

    late OxAgentSummary saved;
    try {
      if (_replacingRemoteHost) {
        final call = _reconnectionRequest = OxHarnessCall();
        await widget.verifyReconnection!(providers.resolveHarnessConfig(updated), call);
        if (!mounted || _targetUnavailable || revision != _targetRevision) return;
        call.throwIfCancelled();
      }
      saved = await providers.saveHarnessConnection(original, updated);
    } catch (error) {
      if (!mounted || _targetUnavailable || revision != _targetRevision) return;
      setState(() {
        _saving = false;
        _saveErrorMessage = error is OxHarnessException
            ? error.message
            : '无法核验或保存主机连接，请检查地址和网络。';
      });
      return;
    } finally {
      _reconnectionRequest = null;
    }
    if (!mounted || _targetUnavailable || revision != _targetRevision) return;
    _savedAgent = saved;
    _saving = false;
    if (savingHost &&
        providers.resolveHarnessConfig(saved).memoryBinding ==
            config.memoryBinding &&
        _hasConnectionProblem(
          providers.harnessService.capabilityOf(config),
          hostRevision == _hostRevision ? lookupIssue() : draftIssue,
        )) {
      OxToast.show(
        context,
        '已保存连接配置。${oxHarnessLabel(saved.harness)} 尚未就绪。',
        tone: OxToastTone.warning,
      );
    }
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _loadDraft(null));
    }
  }

  void _cancelAndDiscard() {
    _clearBackendList();
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(false);
    } else {
      setState(() {
        _loadDraft(widget.remoteEndpointDraft);
        _saveErrorMessage = null;
        _connectionCodeError = null;
      });
    }
  }

  String _backendDisplayName(String id) {
    if (id == 'api') return '本地 Provider (API)';
    return oxHarnessLabel(id);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);

    if (_targetUnavailable) {
      return const OxPageScaffold(
        title: 'Harness 连接',
        children: [
          OxErrorState(whatHappened: '此助手已删除或归档。', howToFix: '请在助手列表选择要配置的助手。'),
        ],
      );
    }

    final config = _editingHost && _available
        ? _buildDraftConnectionConfig()
        : null;
    final service = config == null ? null : widget.providers.harnessService;
    return FutureBuilder<OxHarnessHealthResult>(
      future: config != null && _backendSelected
          ? service!.pendingHealth(config)
          : null,
      builder: (context, snapshot) {
        final capability = config != null && _backendSelected
            ? service!.capabilityOf(config)
            : null;
        final issues = config == null
            ? const <OxHarnessBackendIssue>[]
            : _visibleBackendIssues(config);
        final selectedIssue = capability == null
            ? null
            : issues
                  .where((issue) => issue.backend == capability.harness)
                  .firstOrNull;
        final hasProblem = _hasConnectionProblem(capability, selectedIssue);
        return _buildPage(
          t,
          hasProblem: hasProblem,
          backendCard: config == null ? null : _buildBackendCard(t, issues),
          healthCard: capability == null
              ? null
              : _buildHealthStatus(
                  t,
                  capability,
                  selectedIssue,
                  hasProblem: hasProblem,
                  testing: snapshot.connectionState == ConnectionState.waiting,
                ),
        );
      },
    );
  }

  Widget _buildPage(
    OxThemeTokens t, {
    required bool hasProblem,
    required Widget? backendCard,
    required Widget? healthCard,
  }) {
    final sp = t.spacing;
    return OxPageScaffold(
      title: 'Harness 连接',
      subtitle: _savedAgent.name,
      onBack: _cancelAndDiscard,
      trailing: OxButton(
        label: hasProblem ? '保存配置' : '保存',
        tone: OxButtonTone.primary,
        size: OxButtonSize.compact,
        busy: _saving,
        onPressed: _canSave ? _saveAndClose : null,
      ),
      children: [
        if (_saveErrorMessage != null) ...[
          OxErrorState(
            whatHappened: _saveErrorMessage!,
            howToFix: '当前填写的内容已保留。',
            onRetry: _saveAndClose,
          ),
          SizedBox(height: sp.md),
        ],
        _buildConnectionCard(t),
        if (backendCard != null) ...[SizedBox(height: sp.md), backendCard],
        if (healthCard != null) ...[SizedBox(height: sp.md), healthCard],
        if (_editingHost && _available && (_backendSelected || _desktopLocal)) ...[
          SizedBox(height: sp.md),
          _buildRuntimeCard(t),
        ],
      ],
    );
  }

  Widget _buildBackendCard(
    OxThemeTokens t,
    List<OxHarnessBackendIssue> issues,
  ) {
    final sp = t.spacing;
    final choices = <String>{
      if (_manualBackends)
        ...oxHarnessBridgeBackends.where(
          (id) =>
              (id != oxKiroHarnessBackend || _canSelectKiro) &&
              (widget.remoteEndpointDraft == null || id != 'fake'),
        )
      else
        ...?_installedBackends?.where(
          (id) => id != oxKiroHarnessBackend || _canSelectKiro,
        ),
      for (final issue in issues)
        if (issue.backend != oxKiroHarnessBackend || _canSelectKiro)
          issue.backend,
      if (_backendSelected) _harness,
    };
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('执行后端', style: t.typography.sectionTitle)),
              if (_backendSelected)
                const OxBadge(label: '宿主桥接', tone: OxBadgeTone.accent),
            ],
          ),
          SizedBox(height: sp.sm),
          Wrap(
            spacing: sp.xs,
            runSpacing: sp.xs,
            children: [
              OxButton(
                label: '读取已安装 CLI',
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                busy: _backendRequest != null,
                onPressed: _canReadBackends ? _readInstalledBackends : null,
              ),
              if (!_manualBackends)
                OxButton(
                  label: '手动选择 CLI',
                  tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                          _backendRequest?.cancel();
                          _backendRequest = null;
                          _backendMessage = null;
                          _manualBackends = true;
                        }),
                ),
            ],
          ),
          if (_backendMessage != null) ...[
            SizedBox(height: sp.sm),
            Semantics(
              liveRegion: true,
              child: Text(_backendMessage!, style: t.typography.bodyMuted),
            ),
          ],
          if (choices.isNotEmpty) ...[
            SizedBox(height: sp.sm),
            OxSelectField(
              label: 'CLI',
              options: {for (final id in choices) id: _backendDisplayName(id)},
              optionSubtitles: oxHarnessBackendOptionStatus(
                OxHarnessBackendDiscovery(
                  backends: _installedBackends ?? const [],
                  diagnostics: issues,
                ),
              ),
              value: choices.contains(_harness) ? _harness : null,
              searchHint: choices.length > 6 ? '搜索 CLI' : null,
              onChanged: (id) {
                setState(() => _selectBackend(id));
                if (id == oxKiroHarnessBackend) _testConnection();
              },
            ),
          ],
          OxHarnessBackendDiscoveryNotice(
            diagnostics: issues
                .where((issue) => !choices.contains(issue.backend))
                .toList(),
            ubuntu: _localEndpoint == oxContainerHarnessEndpoint,
          ),
        ],
      ),
    );
  }

  Widget _buildHealthStatus(
    OxThemeTokens t,
    OxHarnessCapability capability,
    OxHarnessBackendIssue? issue, {
    required bool hasProblem,
    required bool testing,
  }) {
    final sp = t.spacing;
    final c = t.colors;
    final hasEndpoint = capability.state != OxHarnessCapabilityState.unconfigured;
    final OxBadgeTone badgeTone;
    final String badgeLabel;
    final String? statusDetail;
    final Color detailColor;

    final kiro = capability.harness == oxKiroHarnessBackend;
    final ubuntu = _localEndpoint == oxContainerHarnessEndpoint;
    final showAuthentication =
        !testing &&
        issue == null &&
        hasEndpoint &&
        (!kiro ||
            capability.authentication == OxHarnessAuthentication.signedIn) &&
        (capability.state != OxHarnessCapabilityState.failed ||
            capability.authentication != OxHarnessAuthentication.unknown) &&
        capability.state != OxHarnessCapabilityState.unprobed;
    if (testing) {
      badgeTone = OxBadgeTone.accent;
      badgeLabel = '测试中';
      statusDetail = '正在连接${_local ? oxLocalHarnessLabel(_localEndpoint!) : '远端主机'}…';
      detailColor = c.inkSecondary;
    } else if (!hasEndpoint) {
      badgeTone = OxBadgeTone.neutral;
      badgeLabel = '未配置';
      statusDetail = '请先填写桥接地址后再测试连接。';
      detailColor = c.inkMuted;
    } else if (issue != null) {
      badgeTone = issue.state == 'startup_failed'
          ? OxBadgeTone.danger
          : OxBadgeTone.warning;
      badgeLabel = oxHarnessBackendIssueStatus(issue) ?? '待处理';
      statusDetail = oxHarnessBackendIssueDescription(issue, ubuntu: ubuntu);
      detailColor = c.inkSecondary;
    } else if (capability.state == OxHarnessCapabilityState.unprobed) {
      badgeTone = OxBadgeTone.warning;
      badgeLabel = '未测试';
      statusDetail = '配置已填写，尚未探测当前端点连通性。';
      detailColor = c.inkSecondary;
    } else if (capability.state == OxHarnessCapabilityState.discovered) {
      badgeTone = OxBadgeTone.warning;
      badgeLabel = '已发现';
      statusDetail = capability.discoveryNote;
      detailColor = c.inkSecondary;
    } else if (capability.authentication == OxHarnessAuthentication.signedOut) {
      badgeTone = OxBadgeTone.warning;
      badgeLabel = '待登录';
      if (kiro) {
        statusDetail = capability.error;
      } else {
        final command = oxHarnessBackendLoginCommand(
          capability.harness,
          ubuntu: ubuntu,
        );
        final terminal = ubuntu ? 'Ubuntu 终端' : '主机终端';
        statusDetail = command == null
            ? '在 CLI 中完成登录后重试。'
            : '在$terminal运行 $command';
      }
      detailColor = c.inkSecondary;
    } else if (capability.state == OxHarnessCapabilityState.ready) {
      badgeTone = OxBadgeTone.success;
      badgeLabel = '就绪';
      statusDetail = capability.summary;
      detailColor = c.success;
    } else {
      badgeTone = OxBadgeTone.danger;
      badgeLabel = '连接失败';
      final err = capability.error.trim().isNotEmpty
          ? capability.error.trim()
          : '连接握手失败';
      statusDetail = err;
      detailColor = c.danger;
    }

    return OxCard(
      highlighted: badgeTone == OxBadgeTone.success,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('连接状态', style: t.typography.sectionTitle)),
              OxBadge(label: badgeLabel, tone: badgeTone),
            ],
          ),
          if (statusDetail != null) ...[
            SizedBox(height: sp.xs + 2),
            Semantics(
              container: true,
              liveRegion: true,
              child: testing
                  ? OxBlueFlutedGlassBanner(label: statusDetail)
                  : SelectionArea(
                      child: Text(
                        statusDetail,
                        style: t.typography.body.copyWith(color: detailColor),
                      ),
                    ),
            ),
          ],
          if (showAuthentication) ...[
            SizedBox(height: sp.xs),
            Text(capability.authentication.label, style: t.typography.body),
          ],
          if (hasProblem && !testing && _canSave) ...[
            SizedBox(height: sp.xs),
            Text('保存后仍需修复并测试连接。', style: t.typography.bodyMuted),
          ],
          SizedBox(height: sp.sm),
          OxButton(
            label: '测试连接',
            tone: OxButtonTone.secondary,
            size: OxButtonSize.compact,
            onPressed: hasEndpoint &&
                    !_saving &&
                    !testing &&
                    (_local || _credentialTarget != null)
                ? _testConnection
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionCard(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.remoteEndpointDraft == null ? '连接方式' : '远端主机',
            style: t.typography.sectionTitle,
          ),
          SizedBox(height: sp.sm),
          if (widget.remoteEndpointDraft == null)
            OxSegmentedControl<String>(
              stackWhenNarrow: true,
              items: [
                OxSegmentItem(value: 'api', label: _backendDisplayName('api')),
                if (!_editingHost && _harness != 'api')
                  OxSegmentItem(
                    value: _harness,
                    label: _backendDisplayName(_harness),
                  ),
                const OxSegmentItem(value: 'remote', label: '远端主机'),
                if (oxAvailableLocalHarness case final local?)
                  OxSegmentItem(value: local, label: oxLocalHarnessLabel(local)),
                if (_editingHost && _local && !_available)
                  OxSegmentItem(value: _localEndpoint!, label: oxLocalHarnessLabel(_localEndpoint!)),
              ],
              selectedValue: _source,
              onChanged: _selectSource,
            ),
          if (_editingHost && !_available)
            Text('此配置来自另一种系统。请选择此设备的连接方式。', style: t.typography.bodyMuted),
          if (_editingHost && _available && _localEndpoint == oxContainerHarnessEndpoint) ...[
            SizedBox(height: sp.sm),
            OxListTile(
              title: 'Ubuntu 容器',
              showChevron: true,
              onTap: _openUbuntuContainer,
            ),
          ],
          if (_editingHost && !_local) ...[
            if (widget.remoteEndpointDraft != null &&
                _savedAgent.harnessEndpoint.isNotEmpty &&
                _credentialTarget != OxAppProviders.harnessCredentialTarget(_savedAgent.harnessEndpoint))
              Text(
                '请为新主机单独填写鉴权和运行参数。',
                style: t.typography.bodyMuted,
              ),
            SizedBox(height: sp.sm),
            OxTextField(
              label: '桥接地址',
              hint: '127.0.0.1:8765 或 https://host.example.com',
              controller: _endpointCtrl,
              errorText: _connectionCodeError,
              mono: true,
              onChanged: (address) {
                _updateCredentialTarget(address);
                _onDraftFieldEdited();
              },
            ),
            SizedBox(height: sp.xs),
            if (_replacingRemoteHost && !_canUseRemoteDraft)
              Text('在新地址完成一次性配对后可保存。', style: t.typography.bodyMuted),
            Wrap(spacing: sp.sm, runSpacing: sp.xs, children: [
              Focus(
                focusNode: _pairingFocus,
                child: OxButton(
                  label: '使用配对码',
                  tone: OxButtonTone.tintedCapsule,
                  size: OxButtonSize.compact,
                  onPressed: !_saving && _credentialTarget != null ? _openHostPairing : null,
                ),
              ),
              OxButton(
                label: '粘贴连接码',
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                onPressed: _saving ? null : _pasteConnectionCode,
              ),
            ]),
            SizedBox(height: sp.md),
            Text(
              '鉴权方式',
              style: t.typography.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            SizedBox(height: sp.xs),
            OxSegmentedControl<String>(
              stackWhenNarrow: true,
              items: _authModes
                  .map(
                    (mode) => OxSegmentItem<String>(
                      value: mode['id']!,
                      label: mode['label']!,
                    ),
                  )
                  .toList(),
              selectedValue: _authType,
              onChanged: (id) {
                if (_authType == id) return;
                setState(() {
                  _clearBackendList();
                  _authType = id;
                });
              },
            ),
            if (_authType == 'header') ...[
              SizedBox(height: sp.sm),
              OxTextField(
                label: '请求头名称',
                hint: 'X-API-Key',
                controller: _headerNameCtrl,
                mono: true,
                onChanged: (_) => _onDraftFieldEdited(),
              ),
            ],
            if (_authType == 'bearer' || _authType == 'header') ...[
              SizedBox(height: sp.sm),
              OxTextField(
                key: _tokenFieldKey,
                label: '访问令牌 (token)',
                hint: '输入桥接访问令牌',
                controller: _tokenCtrl,
                obscureText: true,
                mono: true,
                onChanged: (_) => _onDraftFieldEdited(),
              ),
            ],
            if (_authType == 'custom') ...[
              SizedBox(height: sp.sm),
              OxTextField(
                label: '自定义请求头 (JSON)',
                hint: '{"Authorization": "Token ..."}',
                controller: _customHeadersCtrl,
                maxLines: 3,
                mono: true,
                onChanged: (_) => _onDraftFieldEdited(),
              ),
            ],
            if (_authType != 'none') ...[
              SizedBox(height: sp.sm),
              OxTextField(
                label: '多 Key 轮询池（可选）',
                hint: '逗号或换行分隔多个 token',
                controller: _keyPoolCtrl,
                maxLines: 2,
                mono: true,
                onChanged: (_) => _onDraftFieldEdited(),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildRuntimeCard(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('运行参数', style: t.typography.sectionTitle),
          if (_local && _harness == 'opencode') ...[
            SizedBox(height: sp.sm),
            OxListTile(
              title: '在 Ox 中审批工具',
              subtitle: '在聊天中处理 OpenCode 项目要求确认的调用。',
              horizontalPadding: 0,
              trailing: OxSwitch(
                value: _permissionMode == oxOpenCodeApprovalMode,
                semanticLabel: '在 Ox 中审批工具',
                onChanged: (enabled) => setState(() {
                  _permissionMode = enabled ? oxOpenCodeApprovalMode : '';
                }),
              ),
            ),
          ],
          SizedBox(height: sp.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: OxTextField(
                  label: '工作目录',
                  hint: _desktopLocal ? '留空使用应用工作目录' : '/workspace/project',
                  controller: _cwdCtrl,
                  mono: true,
                  onChanged: (_) => setState(() {
                    _listedWorkspace = null;
                    if (_desktopLocal) {
                      _clearBackendList();
                    } else {
                      _clearWorkspaceRequest();
                      _clearModels();
                    }
                  }),
                ),
              ),
              IconButton(
                tooltip: _desktopLocal ? '选择本机工作目录' : '从主机选择工作目录',
                icon: const Icon(Icons.folder_open_rounded),
                onPressed: _canReadBackends && _workspaceRequest == null
                    ? _pickWorkspace : null,
              ),
            ],
          ),
          if (_workspaceRequest != null)
            Text('正在读取工作目录…', style: t.typography.bodyMuted),
          if (_workspaceMessage != null)
            Semantics(
              liveRegion: true,
              child: Text(_workspaceMessage!, style: t.typography.bodyMuted),
            ),
          if (widget.providers.desktopHarnessHost case final host? when _desktopLocal) ...[
            SizedBox(height: sp.sm),
            OxListTile(
              title: '项目路由',
              subtitle: '为此工作目录设置常用 CLI 和默认模型。',
              horizontalPadding: 0,
              showChevron: true,
              showDivider: false,
              onTap: _saving ? null : () => oxPushPage<void>(
                context,
                OxDesktopProjectRoutesPage(
                  host: host,
                  directory: _cwdCtrl.text.trim(),
                  initialBackend: _harness,
                ),
              ),
            ),
          ],
          if (_backendSelected) ...[
            SizedBox(height: sp.sm),
            OxTextField(
              label: '指定模型 (model)',
              hint: '留空使用后端默认模型',
              controller: _modelCtrl,
              mono: true,
              onChanged: (_) => setState(_clearModels),
            ),
            if (oxHarnessCatalogBackends.contains(_harness))
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: OxButton(
                  label: _modelRequest == null ? '从主机选择模型' : '正在读取模型',
                  icon: Icons.manage_search_rounded, tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed: _modelRequest == null && _workspaceRequest == null && _canReadBackends && _backendSelected
                      ? _pickHostModel : null,
                ),
              ),
            if (_modelMessage != null)
              Semantics(
                liveRegion: true,
                child: Text(_modelMessage!, style: t.typography.bodyMuted),
              ),
            if (_harness != oxKiroHarnessBackend) ...[
              SizedBox(height: sp.sm),
              OxTextField(
                label: '目标 Agent 名称',
                hint: 'OpenClaw 等多 Agent 后端使用',
                controller: _harnessAgentCtrl,
                mono: true,
                onChanged: (_) => setState(() {}),
              ),
              SizedBox(height: sp.sm),
              OxTextField(
                label: 'Compact 命令模板',
                hint: '可选，支持 {session} 与 {cwd} 占位符',
                controller: _compactCmdCtrl,
                mono: true,
                onChanged: (_) => setState(() {}),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
