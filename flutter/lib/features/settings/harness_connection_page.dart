import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';

class HarnessConnectionPage extends StatefulWidget {
  const HarnessConnectionPage({
    super.key,
    required this.providers,
    this.agentId,
  });

  final OxAppProviders providers;
  final String? agentId;

  @override
  State<HarnessConnectionPage> createState() => _HarnessConnectionPageState();
}

class _HarnessConnectionPageState extends State<HarnessConnectionPage> {
  static const List<String> _backends = <String>[
    'api',
    'claude',
    'commandcode',
    'opencode',
    'agy',
    'codex',
    'grok',
    'openclaw',
    'hermes',
    'codebuddy',
    'dsh',
    'pi',
    'generic',
    'fake',
  ];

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
  late bool _localContainer;

  late final TextEditingController _endpointCtrl;
  late final TextEditingController _tokenCtrl;
  late final TextEditingController _headerNameCtrl;
  late final TextEditingController _customHeadersCtrl;
  late final TextEditingController _keyPoolCtrl;
  late final TextEditingController _cwdCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _harnessAgentCtrl;
  late final TextEditingController _compactCmdCtrl;

  bool _testing = false;
  bool _saving = false;
  int _probeEpoch = 0;
  String _lastTestedFingerprint = '';
  OxHarnessCapability? _probeCapability;
  String? _probeErrorMessage;
  String? _saveErrorMessage;
  String? _connectionCodeError;

  @override
  void initState() {
    super.initState();
    _targetAgentId = widget.agentId ?? widget.providers.currentAgentId;
    _savedAgent = widget.providers.resolveAgent(_targetAgentId);
    _harness = _savedAgent.harness;
    _authType = _normalizeAuthType(_savedAgent.harnessAuthType);
    _localContainer = _savedAgent.harnessEndpoint == oxContainerHarnessEndpoint;

    _endpointCtrl = TextEditingController(
      text: _localContainer ? '' : _savedAgent.harnessEndpoint,
    );
    _tokenCtrl = TextEditingController(text: _savedAgent.harnessToken);
    _headerNameCtrl = TextEditingController(
      text: _savedAgent.harnessHeaderName,
    );
    _customHeadersCtrl = TextEditingController(
      text: _savedAgent.harnessCustomHeaders,
    );
    _keyPoolCtrl = TextEditingController(text: _savedAgent.harnessKeyPool);
    _cwdCtrl = TextEditingController(text: _savedAgent.harnessCwd);
    _modelCtrl = TextEditingController(text: _savedAgent.harnessModel);
    _harnessAgentCtrl = TextEditingController(text: _savedAgent.harnessAgent);
    _compactCmdCtrl = TextEditingController(
      text: _savedAgent.harnessCompactCommand,
    );

    final initialConfig = _buildDraftConnectionConfig();
    final cached = widget.providers.harnessService.capabilityOf(initialConfig);
    if (cached.state != OxHarnessCapabilityState.unconfigured &&
        cached.state != OxHarnessCapabilityState.unprobed) {
      _probeCapability = cached;
      _lastTestedFingerprint = _configFingerprint(initialConfig);
    }
  }

  @override
  void dispose() {
    _probeEpoch += 1;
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
    return _savedAgent.copyWith(
      harness: _harness,
      harnessEndpoint: _localContainer
          ? oxContainerHarnessEndpoint
          : _endpointCtrl.text.trim(),
      harnessToken: _tokenCtrl.text.trim(),
      harnessAuthType: _authType,
      harnessHeaderName: _headerNameCtrl.text.trim(),
      harnessCustomHeaders: _customHeadersCtrl.text.trim(),
      harnessKeyPool: _keyPoolCtrl.text.trim(),
      harnessCwd: _cwdCtrl.text.trim(),
      harnessModel: _modelCtrl.text.trim(),
      harnessAgent: _harnessAgentCtrl.text.trim(),
      harnessCompactCommand: _compactCmdCtrl.text.trim(),
    );
  }

  OxHarnessConnectionConfig _buildDraftConnectionConfig() {
    return widget.providers.resolveHarnessConfig(_buildDraftAgent());
  }

  /// 使用服务层包含完整鉴权配置的探测指纹。
  String _configFingerprint(OxHarnessConnectionConfig cfg) => cfg.memoryBinding;

  /// 该后端是否走宿主桥接。
  ///
  /// 必须用服务层的 `oxHarnessSupports`（基于 `oxHarnessBridgeBackends` 集合），
  /// 不能用 `_harness != 'api'`——那会把 oxlinux（本地容器）、device（点对点
  /// 设备）、lan（局域网服务）三个非桥接后端误判为桥接，让它们显示「宿主桥接」
  /// 标签与全部桥接配置卡片。
  bool get _isBridgeBackend => oxHarnessSupports(_harness);

  bool get _hasUnsavedChanges {
    final draft = _buildDraftAgent();
    return draft.harness != _savedAgent.harness ||
        draft.harnessEndpoint != _savedAgent.harnessEndpoint ||
        draft.harnessToken != _savedAgent.harnessToken ||
        draft.harnessAuthType != _savedAgent.harnessAuthType ||
        draft.harnessHeaderName != _savedAgent.harnessHeaderName ||
        draft.harnessCustomHeaders != _savedAgent.harnessCustomHeaders ||
        draft.harnessKeyPool != _savedAgent.harnessKeyPool ||
        draft.harnessCwd != _savedAgent.harnessCwd ||
        draft.harnessModel != _savedAgent.harnessModel ||
        draft.harnessAgent != _savedAgent.harnessAgent ||
        draft.harnessCompactCommand != _savedAgent.harnessCompactCommand;
  }

  void _onDraftFieldEdited() {
    setState(() {
      _probeErrorMessage = null;
      _saveErrorMessage = null;
      _connectionCodeError = null;
    });
  }

  Future<void> _pasteConnectionCode() async {
    try {
      final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted || _localContainer || !_isBridgeBackend) return;
      final entry = parseOxHarnessConnectionCode(clipboard?.text ?? '');
      setState(() {
        _endpointCtrl.text = entry.endpoint;
        _tokenCtrl.text = entry.token;
        _authType = 'bearer';
        _keyPoolCtrl.clear();
        _connectionCodeError = null;
        _probeErrorMessage = null;
        _saveErrorMessage = null;
      });
    } catch (_) {
      if (!mounted || _localContainer || !_isBridgeBackend) return;
      setState(() => _connectionCodeError = '连接码无效，请重新从电脑复制。');
    }
  }

  Future<void> _testConnection() async {
    final config = _buildDraftConnectionConfig();
    if (config.endpoint.trim().isEmpty) {
      widget.providers.harnessService.forgetCapability(config);
      setState(() {
        _testing = false;
        _probeCapability = null;
        _probeErrorMessage = null;
        _lastTestedFingerprint = '';
      });
      return;
    }

    final epoch = ++_probeEpoch;
    final fingerprint = _configFingerprint(config);
    setState(() {
      _testing = true;
      _probeErrorMessage = null;
    });

    try {
      final res = await widget.providers.harnessService.health(config);
      if (!mounted || epoch != _probeEpoch) return;
      setState(() {
        _testing = false;
        _probeCapability = res.capability;
        _probeErrorMessage = res.ok ? null : res.message;
        _lastTestedFingerprint = fingerprint;
      });
    } catch (e) {
      if (!mounted || epoch != _probeEpoch) return;
      setState(() {
        _testing = false;
        _probeCapability = null;
        _probeErrorMessage = '$e';
        _lastTestedFingerprint = fingerprint;
      });
    }
  }

  Future<void> _saveAndClose() async {
    if (_saving) return;
    final updated = _buildDraftAgent();
    final oldConfig = widget.providers.resolveHarnessConfig(_savedAgent);
    final newConfig = widget.providers.resolveHarnessConfig(updated);

    setState(() {
      _saving = true;
      _saveErrorMessage = null;
    });

    final ok = await widget.providers.saveAgent(updated);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _saving = false;
        _saveErrorMessage =
            widget.providers.lastCredentialError ?? '凭据加密保存失败，原配置未变更。';
      });
      return;
    }

    if (newConfig.endpoint.trim().isEmpty ||
        _configFingerprint(oldConfig) != _configFingerprint(newConfig)) {
      widget.providers.harnessService.forgetCapability(oldConfig);
    }
    _savedAgent = updated;
    _saving = false;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {});
    }
  }

  void _cancelAndDiscard() {
    _probeEpoch += 1;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop(false);
    } else {
      setState(() {
        _harness = _savedAgent.harness;
        _authType = _normalizeAuthType(_savedAgent.harnessAuthType);
        _localContainer =
            _savedAgent.harnessEndpoint == oxContainerHarnessEndpoint;
        _endpointCtrl.text = _localContainer ? '' : _savedAgent.harnessEndpoint;
        _tokenCtrl.text = _savedAgent.harnessToken;
        _headerNameCtrl.text = _savedAgent.harnessHeaderName;
        _customHeadersCtrl.text = _savedAgent.harnessCustomHeaders;
        _keyPoolCtrl.text = _savedAgent.harnessKeyPool;
        _cwdCtrl.text = _savedAgent.harnessCwd;
        _modelCtrl.text = _savedAgent.harnessModel;
        _harnessAgentCtrl.text = _savedAgent.harnessAgent;
        _compactCmdCtrl.text = _savedAgent.harnessCompactCommand;
        _testing = false;
        _probeErrorMessage = null;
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
    final sp = t.spacing;

    return OxPageScaffold(
      title: 'Harness 连接配置',
      subtitle: '${_savedAgent.name} · ${_backendDisplayName(_harness)}',
      onBack: _cancelAndDiscard,
      trailing: OxButton(
        label: '保存',
        tone: OxButtonTone.primary,
        size: OxButtonSize.compact,
        busy: _saving,
        onPressed: _saving ? null : _saveAndClose,
      ),
      children: [
        if (_saveErrorMessage != null) ...[
          OxErrorState(
            whatHappened: _saveErrorMessage!,
            howToFix: '核对系统安全存储状态后重试；既有有效凭据已保留。',
            onRetry: _saveAndClose,
          ),
          SizedBox(height: sp.md),
        ],
        _buildBackendCard(t),
        if (_isBridgeBackend) ...[
          SizedBox(height: sp.md),
          _buildHealthCard(t),
          SizedBox(height: sp.md),
          _buildConnectionCard(t),
          SizedBox(height: sp.md),
          _buildRuntimeCard(t),
        ],
        SizedBox(height: sp.lg),
        _buildFooterActions(t),
      ],
    );
  }

  Widget _buildBackendCard(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('执行后端', style: t.typography.sectionTitle)),
              OxBadge(
                label: _isBridgeBackend ? '宿主桥接' : '直连模式',
                tone: _isBridgeBackend
                    ? OxBadgeTone.accent
                    : OxBadgeTone.neutral,
              ),
            ],
          ),
          SizedBox(height: sp.sm),
          OxChoiceChipGroup<String>(
            items: _backends
                .map(
                  (id) => OxSegmentItem<String>(
                    value: id,
                    label: _backendDisplayName(id),
                  ),
                )
                .toList(),
            selectedValue: _harness,
            onChanged: (id) {
              if (_harness == id) return;
              _probeEpoch += 1;
              setState(() {
                _harness = id;
                _testing = false;
                _probeCapability = null;
                _probeErrorMessage = null;
                _lastTestedFingerprint = '';
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHealthCard(OxThemeTokens t) {
    final sp = t.spacing;
    final c = t.colors;
    final config = _buildDraftConnectionConfig();
    final currentFp = _configFingerprint(config);
    final hasEndpoint = config.endpoint.trim().isNotEmpty;
    final matchedCached = hasEndpoint && _lastTestedFingerprint == currentFp;
    final effectiveCap = matchedCached
        ? (_probeCapability ??
              widget.providers.harnessService.capabilityOf(config))
        : null;

    final OxBadgeTone badgeTone;
    final String badgeLabel;
    final String statusDetail;
    final Color detailColor;

    if (_testing) {
      badgeTone = OxBadgeTone.accent;
      badgeLabel = '测试中';
      statusDetail = '正在向桥接端点发起健康检查…';
      detailColor = c.inkSecondary;
    } else if (!hasEndpoint) {
      badgeTone = OxBadgeTone.neutral;
      badgeLabel = '未配置';
      statusDetail = '请先填写桥接地址后再测试连接。';
      detailColor = c.inkMuted;
    } else if (effectiveCap == null ||
        effectiveCap.state == OxHarnessCapabilityState.unprobed ||
        effectiveCap.state == OxHarnessCapabilityState.unconfigured) {
      badgeTone = OxBadgeTone.warning;
      badgeLabel = '未测试';
      statusDetail = '配置已填写，尚未探测当前端点连通性。';
      detailColor = c.inkSecondary;
    } else if (effectiveCap.state == OxHarnessCapabilityState.ready) {
      badgeTone = OxBadgeTone.success;
      badgeLabel = '就绪';
      statusDetail = effectiveCap.summary;
      detailColor = c.success;
    } else {
      badgeTone = OxBadgeTone.danger;
      badgeLabel = '失败';
      final err = effectiveCap.error.trim().isNotEmpty
          ? effectiveCap.error.trim()
          : (_probeErrorMessage ?? '连接握手失败');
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
          SizedBox(height: sp.xs + 2),
          Text(
            statusDetail,
            style: t.typography.body.copyWith(color: detailColor),
          ),
          SizedBox(height: sp.sm),
          if (_testing) ...[
            const OxBlueFlutedGlassBanner(label: '正在向桥接端点发起健康检查…'),
            SizedBox(height: sp.sm),
          ],
          OxButton(
            label: _testing ? '正在测试…' : '测试连接',
            tone: OxButtonTone.secondary,
            size: OxButtonSize.compact,
            busy: _testing,
            onPressed: hasEndpoint && !_testing ? _testConnection : null,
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
          Text('连接参数', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          OxChoiceChipGroup<bool>(
            items: const [
              OxSegmentItem<bool>(value: false, label: '远端主机'),
              OxSegmentItem<bool>(value: true, label: '本机 Ubuntu'),
            ],
            selectedValue: _localContainer,
            onChanged: (local) {
              if (local == _localContainer) return;
              setState(() {
                _localContainer = local;
                _probeErrorMessage = null;
              });
            },
          ),
          if (_localContainer) ...[
            SizedBox(height: sp.sm),
            OxListTile(
              title: 'Ubuntu 容器',
              showChevron: true,
              onTap: () => Navigator.of(context).push(
                OxPageRoute<void>(
                  builder: (_) => ContainerManagePage(
                    providers: widget.providers,
                  ),
                ),
              ),
            ),
          ],
          if (!_localContainer) ...[
            SizedBox(height: sp.sm),
            OxButton(
              label: '粘贴连接码',
              tone: OxButtonTone.secondary,
              size: OxButtonSize.compact,
              onPressed: _pasteConnectionCode,
            ),
            SizedBox(height: sp.sm),
            OxTextField(
              label: '桥接地址',
              hint: '127.0.0.1:8765 或 https://host.example.com',
              controller: _endpointCtrl,
              errorText: _connectionCodeError,
              mono: true,
              onChanged: (_) => _onDraftFieldEdited(),
            ),
            SizedBox(height: sp.md),
            Text(
              '鉴权方式',
              style: t.typography.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            SizedBox(height: sp.xs),
            OxChoiceChipGroup<String>(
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
                  _authType = id;
                  _probeErrorMessage = null;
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
          SizedBox(height: sp.sm),
          OxTextField(
            label: '工作目录',
            hint: '/workspace/project',
            controller: _cwdCtrl,
            mono: true,
            onChanged: (_) => setState(() {}),
          ),
          SizedBox(height: sp.sm),
          OxTextField(
            label: '指定模型 (model)',
            hint: '留空使用后端默认模型',
            controller: _modelCtrl,
            mono: true,
            onChanged: (_) => setState(() {}),
          ),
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
      ),
    );
  }

  Widget _buildFooterActions(OxThemeTokens t) {
    final sp = t.spacing;
    return Row(
      children: [
        Expanded(
          child: OxButton(
            label: '取消',
            tone: OxButtonTone.secondary,
            expanded: true,
            onPressed: _cancelAndDiscard,
          ),
        ),
        SizedBox(width: sp.sm),
        Expanded(
          child: OxButton(
            label: _hasUnsavedChanges ? '保存更改' : '保存',
            tone: OxButtonTone.primary,
            expanded: true,
            busy: _saving,
            onPressed: _saving ? null : _saveAndClose,
          ),
        ),
      ],
    );
  }
}
