import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/providers/ox_provider_probe.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

typedef _ProviderPreset = ({
  String id,
  String label,
  String name,
  String endpoint,
  String model,
  String protocol,
});

class ProvidersPage extends StatefulWidget {
  const ProvidersPage({super.key, this.providersState, this.preferCustomEndpoint = false});

  final OxAppProviders? providersState;
  final bool preferCustomEndpoint;

  @override
  State<ProvidersPage> createState() => _ProvidersPageState();
}

class _ProvidersPageState extends State<ProvidersPage> {
  late final OxAppProviders _store;
  late final bool _ownsStore;
  int _selectedProviderIndex = 0;
  OxProviderConfig? _draftBase;
  String? get _draftProviderId => _draftBase?.id;
  String? _observedActiveId;
  bool _choosingProvider = false;
  String _draftProtocol = OxProviderRegistry.defaultProtocolId;
  String _draftEndpoint = '';
  String _draftApiKey = '';
  String _draftModel = '';
  bool _saving = false;
  bool? _lastSaveOk;
  String _lastSaveDetail = '';
  OxProviderProbe? _probe;
  bool? _lastTestOk;
  String _lastTestDetail = '';
  String _thinkingLevel = 'auto';
  List<String> _supportedThinkingLevels = const <String>[
    'auto',
    'none',
    'minimal',
    'low',
    'medium',
    'high',
    'xhigh',
    'max',
  ];
  bool _customMaxTokens = false;
  bool _nativeToolSearch = false;
  bool _responsesToolSearch = false;
  int _maxTokens = 0;
  double? _temperature;
  double? _topP;
  int? _topK;
  double? _presencePenalty;
  double? _frequencyPenalty;
  Map<String, int> _modelOutputLimits = const {};
  int? get _detectedMaxOutput => _modelOutputLimits[_draftModel.trim()];
  void _cancelProbe() {
    _probe?.cancel();
    _probe = null;
  }

  void _clearCatalog() {
    _cancelProbe();
    _shownModels = _modelPageSize;
    _fetchedModels = const [];
    _modelOutputLimits = const {};
    _lastTestOk = null;
    _lastTestDetail = '';
  }
  List<String> _fetchedModels = const <String>[];
  static const _modelPageSize = 24;
  int _shownModels = _modelPageSize;
  String _modelFilter = '';
  late int _timeoutSec;
  late int _maxRetries;
  bool _advancedOpen = false;
  int _endpointErrorEpoch = 0;
  String? _endpointErrorText;
  OxModelCapabilities _modelCaps = const OxModelCapabilities();

  final TextEditingController _endpointCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();
  final TextEditingController _modelCtrl = TextEditingController();
  final TextEditingController _modelFilterCtrl = TextEditingController();
  final TextEditingController _maxTokensCtrl = TextEditingController();
  final ScrollController _formScroll = ScrollController();

  static const _providerPresets = <_ProviderPreset>[
    (
      id: 'deepseek',
      label: 'DeepSeek',
      name: 'DeepSeek',
      endpoint: 'https://api.deepseek.com/v1',
      model: 'deepseek-chat',
      protocol: 'openai',
    ),
    (
      id: 'openrouter',
      label: 'OpenRouter',
      name: 'OpenRouter',
      endpoint: 'https://openrouter.ai/api/v1',
      model: 'openai/gpt-5',
      protocol: 'openai',
    ),
    (
      id: 'opencode_zen',
      label: 'OpenCode Zen',
      name: 'OpenCode Zen',
      endpoint: 'https://opencode.ai/zen/v1',
      model: 'claude-sonnet-4-5',
      protocol: 'openai',
    ),
    (
      id: 'xai',
      label: 'xAI',
      name: 'xAI',
      endpoint: 'https://api.x.ai/v1',
      model: 'grok-4',
      protocol: 'openai',
    ),
    (
      id: 'kimi_code',
      label: 'Kimi Code',
      name: 'Kimi Code',
      endpoint: 'https://api.kimi.com/coding/v1',
      model: 'kimi-for-coding',
      protocol: 'openai',
    ),
    (
      id: 'zcode_glm',
      label: 'Z.ai (GLM)',
      name: 'Z.ai (GLM)',
      endpoint: 'https://api.z.ai/api/paas/v4',
      model: 'glm-4.5',
      protocol: 'openai',
    ),
    (
      id: 'openai_responses',
      label: 'OpenAI',
      name: 'OpenAI',
      endpoint: 'https://api.openai.com/v1',
      model: 'gpt-5',
      protocol: 'openai-responses',
    ),
    (
      id: 'anthropic',
      label: 'Anthropic',
      name: 'Anthropic',
      endpoint: 'https://api.anthropic.com/v1',
      model: 'claude-sonnet-4-5',
      protocol: 'anthropic',
    ),
    (
      id: 'gemini',
      label: 'Gemini',
      name: 'Gemini',
      endpoint: 'https://generativelanguage.googleapis.com/v1beta',
      model: 'gemini-2.5-pro',
      protocol: 'gemini',
    ),
    (
      id: 'ollama_local',
      label: 'Ollama',
      name: 'Ollama',
      endpoint: 'http://127.0.0.1:11434/v1',
      model: 'qwen3-coder:30b',
      protocol: 'openai',
    ),
    (
      id: '',
      label: '自定义',
      name: '',
      endpoint: '',
      model: '',
      protocol: 'openai',
    ),
  ];

  static const List<String> _allThinkingLevels = <String>[
    'auto',
    'none',
    'minimal',
    'low',
    'medium',
    'high',
    'xhigh',
    'max',
  ];

  List<OxProviderConfig> get _visibleProviders => _store.visibleProviders;

  @override
  void initState() {
    super.initState();
    _ownsStore = widget.providersState == null;
    _store = widget.providersState ?? OxAppProviders();
    _store.addListener(_onExternalStoreChanged);
    _timeoutSec = 30;
    _maxRetries = 2;
    final list = _visibleProviders;
    if (list.isNotEmpty) {
      final activeId = _store.activeProvider?.id ?? _store.activeProviderId;
      _observedActiveId = activeId;
      final activeIdx = list.indexWhere((p) => p.id == activeId);
      _selectedProviderIndex = activeIdx >= 0 ? activeIdx : 0;
      _syncDraftFromSelected();
    }
  }

  void _onExternalStoreChanged() {
    if (!mounted) return;
    final list = _visibleProviders;
    if (list.isEmpty) {
      setState(() {
        _selectedProviderIndex = 0;
        _draftBase = null;
        _clearCatalog();
      });
      return;
    }
    final activeId = _store.activeProvider?.id ?? _store.activeProviderId;
    final activeIdx = list.indexWhere((p) => p.id == activeId);
    final edited = list.indexWhere((p) => p.id == _draftProviderId);
    final dirty = _hasUnsavedDraft;
    final keepEditor = edited >= 0 && (_observedActiveId == activeId || dirty);
    _observedActiveId = activeId;
    final fallback = activeIdx >= 0
        ? activeIdx
        : _selectedProviderIndex.clamp(0, list.length - 1);
    final nextIdx = keepEditor ? edited : fallback;
    setState(() {
      _selectedProviderIndex = nextIdx;
      if (list[nextIdx].id != _draftProviderId ||
          (!dirty && !identical(list[nextIdx], _draftBase))) {
        _syncDraftFromSelected();
      }
    });
  }

  @override
  void dispose() {
    _cancelProbe();
    _store.removeListener(_onExternalStoreChanged);
    _endpointCtrl.dispose();
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    _modelFilterCtrl.dispose();
    _maxTokensCtrl.dispose();
    _formScroll.dispose();
    if (_ownsStore) {
      _store.dispose();
    }
    super.dispose();
  }

  OxProviderConfig get _current {
    final list = _visibleProviders;
    if (list.isEmpty) {
      throw StateError('尚未添加 Provider');
    }
    final idx = _selectedProviderIndex.clamp(0, list.length - 1);
    return list[idx];
  }

  bool get _hasUnsavedDraft {
    final p = _draftBase;
    if (p == null) return false;
    final capabilities = p.capabilitiesForModel(_draftModel);

    return _draftProtocol != p.protocol ||
        _draftEndpoint.trim() != p.endpoint.trim() ||
        _draftApiKey.trim() != p.apiKey.trim() ||
        _draftModel.trim() != p.selectedModel.trim() ||
        _modelCaps.supportsTools != capabilities.supportsTools ||
        _modelCaps.supportsVision != capabilities.supportsVision ||
        _modelCaps.supportsThinking != capabilities.supportsThinking ||
        _modelCaps.supportsLongContext != capabilities.supportsLongContext ||
        _thinkingLevel != p.thinkingLevel ||
        _nativeToolSearch != p.nativeToolSearch ||
        _responsesToolSearch != p.responsesToolSearch ||
        _maxTokens != p.maxTokens ||
        _temperature != p.temperature ||
        _topP != p.topP ||
        (_topK ?? 0) != p.topK ||
        ((_presencePenalty ?? 0.0) - p.presencePenalty).abs() > 0.005 ||
        ((_frequencyPenalty ?? 0.0) - p.frequencyPenalty).abs() > 0.005 ||
        _timeoutSec != p.timeoutSec ||
        _maxRetries != p.maxRetries;
  }

  void _syncDraftFromSelected() {
    if (_visibleProviders.isEmpty) return;
    final p = _current;
    _draftBase = p;
    _endpointErrorText = null;
    _draftProtocol = p.protocol;
    _draftEndpoint = p.endpoint;
    _draftApiKey = p.apiKey;
    _draftModel = p.selectedModel;
    _thinkingLevel = p.thinkingLevel;
    _nativeToolSearch = p.nativeToolSearch;
    _responsesToolSearch = p.responsesToolSearch;
    _maxTokens = p.maxTokens;
    _customMaxTokens = p.maxTokens > 0;
    _temperature = p.temperature;
    _topP = p.topP;
    _topK = p.topK > 0 ? p.topK : null;
    _presencePenalty = p.presencePenalty != 0.0 ? p.presencePenalty : null;
    _frequencyPenalty = p.frequencyPenalty != 0.0 ? p.frequencyPenalty : null;
    _clearCatalog();
    _modelFilter = '';
    _modelFilterCtrl.clear();
    _timeoutSec = p.timeoutSec;
    _maxRetries = p.maxRetries;
    _modelCaps = p.capabilitiesForModel(_draftModel);
    _supportedThinkingLevels = _modelCaps.supportedThinkingLevels.isNotEmpty
        ? _modelCaps.supportedThinkingLevels
        : _allThinkingLevels;
    _endpointCtrl.text = _draftEndpoint;
    _apiKeyCtrl.text = _draftApiKey;
    _modelCtrl.text = _draftModel;
    _maxTokensCtrl.text = _maxTokens > 0 ? '$_maxTokens' : '';
  }

  void _syncModelCapabilitiesFor(String modelId) {
    if (_visibleProviders.isEmpty) return;
    _modelCaps = _current.capabilitiesForModel(modelId);
    _supportedThinkingLevels = _modelCaps.supportedThinkingLevels.isNotEmpty
        ? _modelCaps.supportedThinkingLevels
        : _allThinkingLevels;
    if (!_supportedThinkingLevels.contains(_thinkingLevel)) {
      _thinkingLevel = 'auto';
    }
  }

  OxProviderConfig _draftProvider() {
    final trimmedModel = _draftModel.trim();
    final updatedModels = <String>{
      if (trimmedModel.isNotEmpty) trimmedModel,
      ..._fetchedModels,
      ..._current.models,
    }.toList();
    final withCaps = _current.withModelCapabilities(
      trimmedModel,
      _modelCaps.copyWith(supportedThinkingLevels: _supportedThinkingLevels),
    );
    return withCaps.copyWith(
      protocol: _draftProtocol,
      endpoint: _draftEndpoint.trim(),
      apiKey: _draftApiKey.trim(),
      selectedModel: trimmedModel,
      models: updatedModels,
      userAdded: true,
      thinkingLevel: _thinkingLevel,
      nativeToolSearch: _nativeToolSearch,
      responsesToolSearch: _responsesToolSearch,
      maxTokens: _customMaxTokens ? _maxTokens : 0,
      temperature: _temperature,
      clearTemperature: _temperature == null,
      topP: _topP,
      clearTopP: _topP == null,
      topK: _topK,
      clearTopK: _topK == null,
      presencePenalty: _presencePenalty ?? 0.0,
      frequencyPenalty: _frequencyPenalty ?? 0.0,
      timeoutSec: _timeoutSec,
      maxRetries: _maxRetries,
    );
  }

  Future<bool> _saveCurrentProvider({bool unfocus = true}) async {
    if (_saving || _visibleProviders.isEmpty) return false;
    final updated = _draftProvider();
    if (unfocus) FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _lastSaveOk = null;
      _lastSaveDetail = '';
    });
    final ok = await _store.saveProvider(updated);
    if (!mounted) return ok;
    setState(() {
      _saving = false;
      if (_draftProviderId != updated.id) return;
      _lastSaveOk = ok;
      if (ok) {
        _draftBase = _current;
        _lastTestOk = null;
        _lastSaveDetail = updated.apiKey.isNotEmpty ? '凭据已加密保存' : '配置已保存';
      } else {
        _lastSaveDetail = _store.lastCredentialError ?? '凭据加密保存失败，原配置未变更';
      }
    });
    return ok;
  }

  Future<void> _runTest() async {
    if (_probe != null || _saving || _visibleProviders.isEmpty) {
      return;
    }
    final target = _draftProvider();
    final trimmedEp = target.endpoint.trim();
    if (trimmedEp.isEmpty ||
        (!trimmedEp.startsWith('http://') && !trimmedEp.startsWith('https://'))) {
      setState(() {
        _endpointErrorText = '请填写以 https:// 或 http:// 开头的有效 Base URL';
        _endpointErrorEpoch += 1;
      });
      return;
    }
    final probe = OxProviderProbe();
    setState(() {
      _endpointErrorText = null;
      _probe = probe;
      _lastTestOk = null;
      _lastTestDetail = '';
    });

    final result = await probe.run(
      protocolId: target.protocol,
      endpoint: target.endpoint,
      apiKey: target.apiKey,
      authType: target.authType,
      authHeaderName: target.authHeaderName,
      customHeaders: target.customHeaders,
      timeout: Duration(seconds: target.timeoutSec),
    );
    if (!mounted || !identical(probe, _probe)) return;
    setState(() {
      _probe = null;
      if (_visibleProviders.isEmpty || _current.id != target.id) return;
      _lastTestOk = result.ok;
      _lastTestDetail = result.detail;
      if (result.ok) {
        _modelOutputLimits = result.outputTokenLimits;
        _fetchedModels = result.models;
        _shownModels = _modelPageSize;
        if (_draftModel.trim().isEmpty && result.models.isNotEmpty) {
          _draftModel = result.models.first;
          _modelCtrl.text = _draftModel;
          _syncModelCapabilitiesFor(_draftModel);
        }
      }
    });
  }

  Future<void> _restoreThinkingPreset() async {
    if (_saving || _visibleProviders.isEmpty || _draftModel.trim().isEmpty) return;
    final defaults = OxModelCapabilities.inferForModel(_draftModel);
    setState(() {
      _supportedThinkingLevels = defaults.supportedThinkingLevels;
      _modelCaps = _modelCaps.copyWith(supportsThinking: defaults.supportsThinking,
          supportedThinkingLevels: _supportedThinkingLevels);
      if (!_supportedThinkingLevels.contains(_thinkingLevel)) _thinkingLevel = 'auto';
    });
    await _saveCurrentProvider();
  }

  Future<void> _deleteCurrentProvider() async {
    if (_saving || _visibleProviders.isEmpty) return;
    final target = _current;
    final confirmed = await OxDialog.confirm(
      context,
      title: '删除 Provider',
      message: '确认移除「${target.name}」及其本机保存的密钥？',
      confirmLabel: '删除',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    _store.removeProvider(target.id);
    setState(() {
      _lastSaveOk = null;
      _lastTestOk = null;
      final remaining = _visibleProviders;
      if (remaining.isEmpty) {
        _selectedProviderIndex = 0;
      } else {
        _selectedProviderIndex =
            _selectedProviderIndex.clamp(0, remaining.length - 1);
        _syncDraftFromSelected();
      }
    });
    OxToast.show(context, '已删除 ${target.name}', tone: OxToastTone.info);
  }

  Future<bool> _finishDraftBeforeSwitch() async {
    if (_saving || _choosingProvider) return false;
    if (!_hasUnsavedDraft) return true;
    final original = _draftProviderId;
    _choosingProvider = true;
    try {
      final save = await OxSheet.show<bool>(
        context,
        title: '「${_current.name}」有未保存的更改',
        child: Builder(
          builder: (sheet) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxButton(
                label: '保存并继续',
                onPressed: () => Navigator.pop(sheet, true),
              ),
              const SizedBox(height: 8),
              OxButton(
                label: '放弃更改',
                tone: OxButtonTone.danger,
                onPressed: () => Navigator.pop(sheet, false),
              ),
              OxButton(
                label: '继续编辑',
                tone: OxButtonTone.ghost,
                onPressed: () => Navigator.pop(sheet),
              ),
            ],
          ),
        ),
      );
      if (!mounted || save == null || _draftProviderId != original) return false;
      if (save && !await _saveCurrentProvider()) return false;
      return mounted && _draftProviderId == original;
    } finally {
      _choosingProvider = false;
    }
  }

  Future<void> _selectProvider(String id) async {
    if (_draftProviderId == id) return;
    if (!await _finishDraftBeforeSwitch() || !mounted) return;
    final providers = _visibleProviders;
    final index = providers.indexWhere((p) => p.id == id);
    if (index < 0) return;
    setState(() {
      _selectedProviderIndex = index;
      _lastSaveOk = null;
      _lastSaveDetail = '';
      _syncDraftFromSelected();
    });
    if (providers[index].isConfigured || !_store.hasConfiguredProvider) {
      _store.setActiveProvider(id);
    }
  }

  Future<void> _openAddProviderSheet() async {
    if (!await _finishDraftBeforeSwitch() || !mounted) return;
    FocusScope.of(context).unfocus();
    final providerId = await OxSheet.show<String>(
      context,
      title: '添加 Provider',
      child: _AddProviderForm(
        store: _store,
        presets: _providerPresets,
        preferCustomEndpoint: widget.preferCustomEndpoint,
      ),
    );
    if (providerId == null || !mounted) return;
    setState(() {
      final index = _visibleProviders.indexWhere((p) => p.id == providerId);
      _selectedProviderIndex = index >= 0 ? index : 0;
      _lastSaveOk = null;
      _lastTestOk = null;
      _syncDraftFromSelected();
    });
    if (_formScroll.hasClients) _formScroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final motion = OxMotionScope.of(context);
    final hasProviders = _visibleProviders.isNotEmpty;
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;

    return OxUnsavedChangesGuard(
      hasUnsavedChanges: _hasUnsavedDraft,
      message: '当前 Provider 配置尚未保存，退出将放弃本次编辑。',
      confirmLeaveLabel: '放弃更改',
      stayLabel: '继续编辑',
      child: Scaffold(
        backgroundColor: t.colors.canvas,
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final inlineActions =
                  keyboardVisible &&
                  constraints.maxHeight <
                      t.spacing.topBarHeight +
                          t.components.buttonMinHeight +
                          t.spacing.xl * 3;
              return Column(
                children: [
                  _buildTopBar(t, hasProviders: hasProviders),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: motion.scale(OxMotionSpec.enterDuration),
                      switchInCurve: OxMotionSpec.enterCurve,
                      switchOutCurve: OxMotionSpec.exitCurve,
                      layoutBuilder: (current, previous) => Stack(
                        fit: StackFit.expand,
                        children: [...previous, ?current],
                      ),
                      transitionBuilder: _buildStateTransition,
                      child: hasProviders
                          ? KeyedSubtree(
                              key: const ValueKey('provider-editor'),
                              child: _buildProviderEditor(
                                t,
                                inlineActions: inlineActions,
                              ),
                            )
                          : KeyedSubtree(
                              key: const ValueKey('provider-empty'),
                              child: _buildEmptyState(t),
                            ),
                    ),
                  ),
                  if (hasProviders && !inlineActions) _buildBottomActionBar(t),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  static Widget _buildStateTransition(Widget child, Animation<double> fade) {
    return AnimatedBuilder(
      animation: fade,
      child: FadeTransition(opacity: fade, child: child),
      builder: (_, child) {
        final exiting =
            fade.status == AnimationStatus.reverse ||
            fade.status == AnimationStatus.dismissed;
        return IgnorePointer(
          ignoring: exiting,
          child: ExcludeFocus(
            excluding: exiting,
            child: ExcludeSemantics(excluding: exiting, child: child),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState(OxThemeTokens t) {
    final sp = t.spacing;
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: sp.pageHorizontal,
            vertical: sp.md,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - sp.md * 2).clamp(
                0.0,
                double.infinity,
              ),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: OxCard(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '尚未添加 Provider',
                        textAlign: TextAlign.center,
                        style: t.typography.sectionTitle,
                      ),
                      SizedBox(height: sp.md),
                      OxButton(
                        label: '添加 Provider',
                        icon: Icons.add_rounded,
                        expanded: true,
                        onPressed: _saving ? null : _openAddProviderSheet,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildProviderEditor(OxThemeTokens t, {required bool inlineActions}) {
    final c = t.colors;
    final sp = t.spacing;
    final providers = _visibleProviders;
    final saveFeedback =
        _lastSaveOk != null &&
        (_lastSaveOk! ||
            _store.lastCredentialError == null ||
            _store.lastCredentialError != _lastSaveDetail);
    final testFeedback = _lastTestOk != null;

    return SingleChildScrollView(
      controller: _formScroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.symmetric(
        horizontal: sp.pageHorizontal,
        vertical: sp.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_store.lastCredentialError != null &&
              _store.lastCredentialError!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OxErrorState(
                whatHappened: _store.lastCredentialError!,
                howToFix: '请检查设备锁屏与密钥库状态，重新保存后即可恢复加密存储。',
                onRetry: _store.clearCredentialError,
              ),
            ),
          OxAnimatedSize(
            duration: OxMotionScope.of(context)
                .scale(OxMotionSpec.enterDuration),
            curve: OxMotionSpec.enterCurve,
            alignment: Alignment.topCenter,
            child: saveFeedback
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: OxCard(
                      highlighted: _lastSaveOk!,
                      leftAccentColor: _lastSaveOk!
                          ? c.statusSuccess
                          : c.statusError,
                      padding: EdgeInsets.symmetric(
                        horizontal: sp.md,
                        vertical: sp.sm,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _lastSaveDetail.isEmpty
                                  ? (_lastSaveOk! ? '配置已保存' : '保存失败')
                                  : _lastSaveDetail,
                              style: t.typography.body,
                            ),
                          ),
                          SizedBox(width: sp.sm),
                          OxBadge(
                            label: _lastSaveOk! ? '已保存' : '失败',
                            tone: _lastSaveOk!
                                ? OxBadgeTone.success
                                : OxBadgeTone.danger,
                          ),
                        ],
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          OxAnimatedSize(
            duration: OxMotionScope.of(context)
                .scale(OxMotionSpec.enterDuration),
            curve: OxMotionSpec.enterCurve,
            alignment: Alignment.topCenter,
            child: testFeedback
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: (_lastTestOk!
                        ? OxCard(
                            highlighted: true,
                            leftAccentColor: c.statusSuccess,
                            padding: EdgeInsets.symmetric(
                              horizontal: sp.md,
                              vertical: sp.sm,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _lastTestDetail.isEmpty
                                        ? '接口连接正常'
                                        : _lastTestDetail,
                                    style: t.typography.body,
                                  ),
                                ),
                                SizedBox(width: sp.sm),
                                const OxBadge(
                                  label: '可用',
                                  tone: OxBadgeTone.success,
                                ),
                              ],
                            ),
                          )
                        : OxErrorState(
                            whatHappened: _lastTestDetail.isEmpty
                                ? '无法访问 ${_current.endpoint}'
                                : _lastTestDetail,
                            howToFix: '核对 Base URL、协议与 API Key 是否正确。',
                            onRetry: _runTest,
                          )),
                  )
                : const SizedBox.shrink(),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  '已添加的服务商',
                  style: t.typography.label.copyWith(
                    fontWeight: FontWeight.w600,
                    color: c.contentSecondary,
                  ),
                ),
              ),
              OxButton(
                label: '删除',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: _saving ? null : _deleteCurrentProvider,
              ),
              const SizedBox(width: 4),
              OxButton(
                label: '添加',
                icon: Icons.add_rounded,
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                onPressed: _saving ? null : _openAddProviderSheet,
              ),
            ],
          ),
          const SizedBox(height: 8),
          OxChoiceChipGroup<int>(
            scrollable: false,
            compact: true,
            items: List<OxSegmentItem<int>>.generate(
              providers.length,
              (i) => OxSegmentItem<int>(value: i, label: providers[i].name),
            ),
            selectedValue: _selectedProviderIndex,
            onChanged: (i) => _selectProvider(providers[i].id),
          ),
          const SizedBox(height: 16),
          _buildEndpointCard(t),
          const SizedBox(height: 16),
          _buildProtocolAndAdvancedCard(t),
          if (inlineActions) ...[SizedBox(height: sp.md), _buildEditActions()],
        ],
      ),
    );
  }

  Widget _buildBottomActionBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: sp.pageHorizontal,
        vertical: sp.sm + 2,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.borderDefault, width: 1.0)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: c.shadowColor.withValues(alpha: 0.16),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: _buildEditActions(),
    );
  }

  Widget _buildEditActions() {
    return Row(
      children: [
        Expanded(
          child: OxButton(
            label: _probe == null ? '测试连接' : '取消测试',
            tone: OxButtonTone.secondary,
            expanded: true,
            onPressed: _saving ? null : _probe == null ? _runTest : () => setState(_cancelProbe),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OxButton(
            label: '保存',
            tone: OxButtonTone.primary,
            expanded: true,
            busy: _saving,
            onPressed: _saving ? null : _saveCurrentProvider,
          ),
        ),
      ],
    );
  }

  Widget _buildTopBar(OxThemeTokens t, {bool hasProviders = true}) {
    final c = t.colors;
    final sp = t.spacing;
    final configured = hasProviders && _current.isConfigured;

    final topInset = MediaQuery.paddingOf(context).top;
    final bar = Container(
      constraints: BoxConstraints(minHeight: sp.topBarHeight + topInset),
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        topInset + 6,
        sp.pageHorizontal,
        6,
      ),
      decoration: BoxDecoration(
        color: c.canvas,
        border: Border(
          bottom: BorderSide(color: c.borderDefault.withValues(alpha: 0.65)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const OxTopBarBackAction(rightSpacing: 4.0),
          Expanded(
            child: Text(
              'Provider',
              style: t.typography.topBarTitle.copyWith(
                fontWeight: FontWeight.w600,
                height: 1.25,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (hasProviders)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: configured ? c.statusSuccess : c.statusWarning,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  configured ? '已就绪' : '待配置',
                  style: t.typography.label.copyWith(
                    fontWeight: FontWeight.w600,
                    color: configured ? c.statusSuccess : c.statusWarning,
                  ),
                ),
              ],
            ),
        ],
      ),
    );

    if (OxGlassScope.allowsBlur(context) && t.glass.blurSigma > 0) {
      return ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: bar,
        ),
      );
    }

    return bar;
  }

  Widget _buildPerModelCapabilityStrip(OxThemeTokens t) {
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final items = <({
      String key,
      String label,
      IconData icon,
      bool active,
      VoidCallback onToggle,
    })>[
      (
        key: 'tools',
        label: 'Tools',
        icon: Icons.build_outlined,
        active: _modelCaps.supportsTools,
        onToggle: () {
          setState(
            () => _modelCaps = _modelCaps.copyWith(
              supportsTools: !_modelCaps.supportsTools,
            ),
          );
          _saveCurrentProvider();
        },
      ),
      (
        key: 'vision',
        label: 'Vision',
        icon: Icons.visibility_outlined,
        active: _modelCaps.supportsVision,
        onToggle: () {
          setState(
            () => _modelCaps = _modelCaps.copyWith(
              supportsVision: !_modelCaps.supportsVision,
            ),
          );
          _saveCurrentProvider();
        },
      ),
      (
        key: 'thinking',
        label: 'Thinking',
        icon: Icons.psychology_outlined,
        active: _modelCaps.supportsThinking,
        onToggle: () {
          setState(
            () => _modelCaps = _modelCaps.copyWith(
              supportsThinking: !_modelCaps.supportsThinking,
            ),
          );
          _saveCurrentProvider();
        },
      ),
      (
        key: 'long_ctx',
        label: 'Long Context',
        icon: Icons.article_outlined,
        active: _modelCaps.supportsLongContext,
        onToggle: () {
          setState(
            () => _modelCaps = _modelCaps.copyWith(
              supportsLongContext: !_modelCaps.supportsLongContext,
            ),
          );
          _saveCurrentProvider();
        },
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _draftModel.trim().isEmpty
              ? '模型能力（按模型独立配置）'
              : '模型能力 · ${_draftModel.trim()}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.typography.label.copyWith(
            fontWeight: FontWeight.w600,
            color: c.contentSecondary,
          ),
        ),
        const SizedBox(height: 7),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final item in items)
              OxPressScale(
                pressedScale: 0.96,
                onTap: item.onToggle,
                child: AnimatedContainer(
                  duration: OxMotionScope.of(context).microDuration,
                  constraints: const BoxConstraints(minHeight: 30),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: item.active
                        ? c.brandPrimary.withValues(alpha: isDark ? 0.20 : 0.11)
                        : c.surfaceMuted,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: item.active
                          ? c.brandPrimary.withValues(alpha: 0.50)
                          : c.borderSubtle,
                      width: 0.9,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        item.icon,
                        size: 13.5,
                        color: item.active ? c.accentInk : c.contentSecondary,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          item.label,
                          style: t.typography.label.copyWith(
                            fontSize: t.typography.sp(11.5, max: 15.5),
                            fontWeight:
                                item.active ? FontWeight.w600 : FontWeight.w500,
                            color: item.active ? c.accentInk : c.contentSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildEndpointCard(OxThemeTokens t) {
    final sp = t.spacing;
    final provider = _current;
    final testing = _probe != null;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OxErrorShake(
            shakeEpoch: _endpointErrorEpoch,
            child: OxTextField(
              label: 'Base URL',
              hint: 'https://api.deepseek.com/v1',
              controller: _endpointCtrl,
              mono: true,
              showClearButton: true,
              errorText: _endpointErrorText,
              onChanged: (v) {
                setState(() {
                  if (_draftEndpoint.trim() != v.trim()) _clearCatalog();
                  _draftEndpoint = v;
                  if (_endpointErrorText != null) _endpointErrorText = null;
                });
              },
            ),
          ),
          SizedBox(height: sp.md),
          OxTextField(
            label: 'API Key',
            hint: provider.isLocalEndpoint
                ? '本地服务可留空'
                : '输入密钥，本地安全加密保存',
            controller: _apiKeyCtrl,
            mono: true,
            obscureText: true,
            onChanged: (v) => setState(() {
              if (_draftApiKey.trim() != v.trim()) _clearCatalog();
              _draftApiKey = v;
            }),
          ),
          SizedBox(height: sp.md),
          OxTextField(
            label: 'Model',
            hint: '输入模型 ID 或从下方列表选择',
            controller: _modelCtrl,
            mono: true,
            showClearButton: true,
            onChanged: (v) {
              setState(() {
                _draftModel = v;
                _syncModelCapabilitiesFor(v);
              });
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  _fetchedModels.isNotEmpty
                      ? '上游模型 (${_fetchedModels.length})'
                      : '可用模型',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.label.copyWith(
                    fontWeight: FontWeight.w600,
                    color: t.colors.contentSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OxButton(
                label: testing ? '取消拉取' : '拉取上游模型',
                icon: Icons.cloud_download_outlined,
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: _saving ? null : testing ? () => setState(_cancelProbe) : _runTest,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Builder(
            builder: (_) {
              final allModels = <String>{
                ..._fetchedModels,
                ...provider.models,
              }.toList();
              final q = _modelFilter.trim().toLowerCase();
              final filtered = q.isEmpty
                  ? allModels
                  : allModels
                      .where((m) => m.toLowerCase().contains(q))
                      .toList();
              final shown = filtered.take(_shownModels).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (allModels.length > 6) ...[
                    OxTextField(
                      hint: '筛选模型（共 ${allModels.length} 个）',
                      controller: _modelFilterCtrl,
                      prefixIcon: Icons.search_rounded,
                      showClearButton: true,
                      onChanged: (v) => setState(() {
                        _modelFilter = v;
                        _shownModels = _modelPageSize;
                      }),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (shown.isEmpty)
                    Text(
                      '未找到匹配「$_modelFilter」的模型，可直接在上方输入框填写任意模型 ID',
                      style: t.typography.topBarSubtitle,
                    )
                  else
                    OxChoiceChipGroup<String>(
                      compact: true,
                      items: shown
                          .map((m) => OxSegmentItem<String>(value: m, label: m))
                          .toList(),
                      selectedValue: _draftModel,
                      onChanged: (m) {
                        setState(() {
                          _draftModel = m;
                          _modelCtrl.text = m;
                          _syncModelCapabilitiesFor(m);
                        });
                        _saveCurrentProvider();
                      },
                    ),
                  if (shown.length < filtered.length)
                    OxButton(
                      label: '显示更多模型（${shown.length}/${filtered.length}）',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: () => setState(() => _shownModels += _modelPageSize),
                    ),
                ],
              );
            },
          ),
          SizedBox(height: sp.md),
          Divider(height: 1, color: t.colors.borderSubtle),
          SizedBox(height: sp.sm + 2),
          _buildPerModelCapabilityStrip(t),
        ],
      ),
    );
  }

  Widget _buildProtocolGrid(OxThemeTokens t) {
    final c = t.colors;
    final ids = OxProviderRegistry.selectableProtocolIds;
    final rows = <Widget>[];
    for (var i = 0; i < ids.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 8));
      final leftId = ids[i];
      final rightId = i + 1 < ids.length ? ids[i + 1] : null;
      rows.add(
        Row(
          children: <Widget>[
            Expanded(child: _buildProtocolTile(t, c, leftId)),
            const SizedBox(width: 8),
            Expanded(
              child: rightId != null
                  ? _buildProtocolTile(t, c, rightId)
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  Widget _buildProtocolTile(
    OxThemeTokens t,
    OxColorTokens c,
    String protoId,
  ) {
    final selected = _draftProtocol == protoId;
    final isDark = t.brightness == Brightness.dark;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() {
        if (_draftProtocol != protoId) _clearCatalog();
        _draftProtocol = protoId;
      }),
      child: AnimatedContainer(
        duration: OxMotionScope.of(context).microDuration,
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? c.brandPrimary.withValues(alpha: isDark ? 0.18 : 0.10)
              : c.surface,
          borderRadius: t.radius.controlBorderRadius,
          border: Border.all(
            color: selected
                ? c.brandPrimary.withValues(alpha: isDark ? 0.72 : 0.65)
                : c.borderDefault,
            width: selected ? 1.2 : 0.9,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          OxProviderRegistry.shortDisplayNameOf(protoId),
          maxLines: 1,
          softWrap: false,
          textAlign: TextAlign.center,
          style: t.typography.label.copyWith(
            fontSize: t.typography.sp(12.0, max: 15.0),
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? c.accentInk : c.contentPrimary,
          ),
        ),
      ),
    );
  }

  Widget _buildToggleSliderParam({
    required OxThemeTokens t,
    required String title,
    required String subtitle,
    required bool enabled,
    required ValueChanged<bool> onToggle,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required double defaultValue,
    required String Function(double) formatValue,
    required String lowHint,
    required String highHint,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.cardTitle,
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.topBarSubtitle,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OxSwitch(
              value: enabled,
              semanticLabel: '自定义 $title',
              onChanged: onToggle,
            ),
          ],
        ),
        if (enabled) ...[
          const SizedBox(height: 6),
          OxParameterSlider(
            label: title,
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            defaultValue: defaultValue,
            formatValue: formatValue,
            lowHint: lowHint,
            highHint: highHint,
            onChanged: onChanged,
            onChangeEnd: (_) => _saveCurrentProvider(),
          ),
        ],
      ],
    );
  }

  Widget _buildProtocolAndAdvancedCard(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final protoLabel = OxProviderRegistry.shortDisplayNameOf(_draftProtocol);
    final responses = _draftProtocol == 'openai-responses';
    final thinkingLevels = _supportedThinkingLevels;
    final thinkingIndex = thinkingLevels.indexOf(_thinkingLevel);
    final maxTokensLabel = !_customMaxTokens
        ? (_detectedMaxOutput != null ? '上游 ($_detectedMaxOutput)' : '上游')
        : (_maxTokens > 0 ? '$_maxTokens' : '待填写');

    return OxCard(
      padding: EdgeInsets.zero,
      child: OxElasticAccordion(
        title: '协议与高级参数',
        subtitle: '$protoLabel · Thinking: $_thinkingLevel · 超时 ${_timeoutSec}s',
        expanded: _advancedOpen,
        titleStyle: t.typography.cardTitle,
        subtitleStyle: t.typography.topBarSubtitle,
        chevronColor: c.contentSecondary,
        dividerColor: c.borderSubtle,
        headerPadding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        bodyPadding: EdgeInsets.fromLTRB(
          sp.cardPadding,
          sp.sm,
          sp.cardPadding,
          sp.md,
        ),
        onToggle: () => setState(() => _advancedOpen = !_advancedOpen),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('协议', style: t.typography.label),
            SizedBox(height: sp.xs + 2),
            _buildProtocolGrid(t),
            if (_draftProtocol == 'anthropic' || responses) ...[
              SizedBox(height: sp.sm),
              OxListTile(
                title: '工具搜索',
                subtitle: responses
                    ? '按需加载工具定义，续轮使用服务商保存的响应'
                    : '在支持的 Claude 模型上按需加载工具定义',
                showDivider: false,
                trailing: OxSwitch(
                  value: responses ? _responsesToolSearch : _nativeToolSearch,
                  semanticLabel: '工具搜索',
                  onChanged: _saving
                      ? null
                      : (enabled) {
                          setState(() {
                            if (responses) {
                              _responsesToolSearch = enabled;
                            } else {
                              _nativeToolSearch = enabled;
                            }
                          });
                          _saveCurrentProvider();
                        },
                ),
              ),
            ],
            SizedBox(height: sp.md),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    'Max Output Tokens',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.typography.label,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    maxTokensLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: t.typography.mono.copyWith(
                      color: c.contentSecondary,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: sp.xs + 2),
            OxSegmentedControl<bool>(
              items: const <OxSegmentItem<bool>>[
                OxSegmentItem(value: false, label: '上游'),
                OxSegmentItem(value: true, label: '自定义'),
              ],
              selectedValue: _customMaxTokens,
              onChanged: (custom) {
                setState(() {
                  _customMaxTokens = custom;
                  if (!custom) {
                    _maxTokens = 0;
                    _maxTokensCtrl.clear();
                  } else if (_maxTokens <= 0) {
                    _maxTokens = _detectedMaxOutput ?? 0;
                    _maxTokensCtrl.text = _maxTokens > 0 ? '$_maxTokens' : '';
                  }
                });
                if (!custom || _maxTokens > 0) _saveCurrentProvider();
              },
            ),
            if (_customMaxTokens) ...[
              const SizedBox(height: 8),
              OxTextField(
                hint: '输入自定义上限（如 16384）',
                controller: _maxTokensCtrl,
                mono: true,
                keyboardType: TextInputType.number,
                onChanged: (v) {
                  final parsed = int.tryParse(v.trim());
                  setState(() {
                    _maxTokens = (parsed != null && parsed > 0) ? parsed : 0;
                  });
                },
              ),
            ],
            SizedBox(height: sp.md),
            Row(
              children: [
                Expanded(
                  child: Text('Thinking Effort', style: t.typography.label),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _saving || _draftModel.trim().isEmpty ? null : _restoreThinkingPreset,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Text(
                      '恢复模型预设',
                      style: t.typography.topBarSubtitle.copyWith(
                        color: c.accentInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: sp.xs + 2),
            if (thinkingLevels.length > 1)
              OxTactileDetentBar(
                key: ValueKey((_draftProviderId, _draftModel)),
                steps: thinkingLevels,
                selectedIndex: thinkingIndex < 0 ? 0 : thinkingIndex,
                semanticLabel: 'Thinking Effort',
                activeColor: c.brandPrimary,
                trackColor: c.surfaceMuted,
                tickColor: c.inkMuted,
                activeLabelStyle: t.typography.label.copyWith(color: c.accentInk),
                commitOnRelease: true,
                showStepLabels: false,
                onChanged: (index) {
                  if (_saving) return;
                  setState(() => _thinkingLevel = thinkingLevels[index]);
                  _saveCurrentProvider(unfocus: false);
                },
              )
            else if (thinkingLevels.isNotEmpty)
              Text(thinkingLevels.first, style: t.typography.label),
            SizedBox(height: sp.md),
            Divider(height: 1, color: c.borderSubtle),
            const SizedBox(height: 12),
            _buildToggleSliderParam(
              t: t,
              title: 'Temperature',
              subtitle: _temperature == null ? '跟随上游默认' : '默认值 0.70',
              enabled: _temperature != null,
              onToggle: (on) {
                setState(() => _temperature = on ? 0.7 : null);
                _saveCurrentProvider();
              },
              value: _temperature ?? 0.7,
              min: 0.0,
              max: 2.0,
              divisions: 40,
              defaultValue: 0.7,
              formatValue: (v) => v.toStringAsFixed(2),
              lowHint: '0.00',
              highHint: '2.00',
              onChanged: (v) => setState(() => _temperature = v),
            ),
            const SizedBox(height: 12),
            _buildToggleSliderParam(
              t: t,
              title: 'Top P',
              subtitle: _topP == null ? '跟随上游默认' : '默认值 0.95',
              enabled: _topP != null,
              onToggle: (on) {
                setState(() => _topP = on ? 0.95 : null);
                _saveCurrentProvider();
              },
              value: _topP ?? 0.95,
              min: 0.05,
              max: 1.0,
              divisions: 19,
              defaultValue: 0.95,
              formatValue: (v) => v.toStringAsFixed(2),
              lowHint: '0.05',
              highHint: '1.00',
              onChanged: (v) => setState(() => _topP = v),
            ),
            const SizedBox(height: 12),
            _buildToggleSliderParam(
              t: t,
              title: 'Top K',
              subtitle: _topK == null ? '跟随上游默认' : '默认值 40',
              enabled: _topK != null,
              onToggle: (on) {
                setState(() => _topK = on ? 40 : null);
                _saveCurrentProvider();
              },
              value: (_topK ?? 40).toDouble(),
              min: 1.0,
              max: 200.0,
              divisions: 199,
              defaultValue: 40.0,
              formatValue: (v) => v.round().toString(),
              lowHint: '1',
              highHint: '200',
              onChanged: (v) => setState(() => _topK = v.round()),
            ),
            const SizedBox(height: 12),
            _buildToggleSliderParam(
              t: t,
              title: 'Presence Penalty',
              subtitle: _presencePenalty == null ? '跟随上游默认' : '默认值 0.00',
              enabled: _presencePenalty != null,
              onToggle: (on) {
                setState(() => _presencePenalty = on ? 0.0 : null);
                _saveCurrentProvider();
              },
              value: _presencePenalty ?? 0.0,
              min: -2.0,
              max: 2.0,
              divisions: 40,
              defaultValue: 0.0,
              formatValue: (v) => v.toStringAsFixed(2),
              lowHint: '-2.00',
              highHint: '+2.00',
              onChanged: (v) => setState(() => _presencePenalty = v),
            ),
            const SizedBox(height: 12),
            _buildToggleSliderParam(
              t: t,
              title: 'Frequency Penalty',
              subtitle: _frequencyPenalty == null ? '跟随上游默认' : '默认值 0.00',
              enabled: _frequencyPenalty != null,
              onToggle: (on) {
                setState(() => _frequencyPenalty = on ? 0.0 : null);
                _saveCurrentProvider();
              },
              value: _frequencyPenalty ?? 0.0,
              min: -2.0,
              max: 2.0,
              divisions: 40,
              defaultValue: 0.0,
              formatValue: (v) => v.toStringAsFixed(2),
              lowHint: '-2.00',
              highHint: '+2.00',
              onChanged: (v) => setState(() => _frequencyPenalty = v),
            ),
            SizedBox(height: sp.md),
            Divider(height: 1, color: c.borderSubtle),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text('请求超时', style: t.typography.cardTitle),
                ),
                const SizedBox(width: 10),
                OxSpringStepper(
                  value: _timeoutSec.clamp(5, 600),
                  min: 5,
                  max: 600,
                  step: 5,
                  formatValue: (v) => '${v}s',
                  surfaceColor: c.surfaceSubtle,
                  buttonColor: c.surface,
                  borderColor: c.borderDefault,
                  foregroundColor: c.contentPrimary,
                  accentColor: c.brandPrimary,
                  disabledColor: c.contentSecondary.withValues(alpha: 0.35),
                  valueStyle: t.typography.mono.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  minValueWidth: 58,
                  semanticLabel: '请求超时时间',
                  decrementSemanticLabel: '减少超时时间',
                  incrementSemanticLabel: '增加超时时间',
                  onValueTap: () async {
                    final edited = await OxDialog.promptInt(
                      context,
                      title: '自定义请求超时',
                      initialValue: _timeoutSec,
                      min: 5,
                      max: 600,
                      unit: '秒',
                    );
                    if (edited != null && mounted) {
                      setState(() => _timeoutSec = edited);
                      _saveCurrentProvider();
                    }
                  },
                  onChanged: (next) {
                    setState(() => _timeoutSec = next);
                    _saveCurrentProvider();
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: c.borderSubtle),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text('失败重试次数', style: t.typography.cardTitle),
                ),
                const SizedBox(width: 10),
                OxSpringStepper(
                  value: _maxRetries.clamp(0, 20),
                  min: 0,
                  max: 20,
                  step: 1,
                  formatValue: (v) => '$v 次',
                  surfaceColor: c.surfaceSubtle,
                  buttonColor: c.surface,
                  borderColor: c.borderDefault,
                  foregroundColor: c.contentPrimary,
                  accentColor: c.brandPrimary,
                  disabledColor: c.contentSecondary.withValues(alpha: 0.35),
                  valueStyle: t.typography.mono.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  minValueWidth: 58,
                  semanticLabel: '失败重试次数',
                  decrementSemanticLabel: '减少重试次数',
                  incrementSemanticLabel: '增加重试次数',
                  onValueTap: () async {
                    final edited = await OxDialog.promptInt(
                      context,
                      title: '自定义失败重试次数',
                      initialValue: _maxRetries,
                      min: 0,
                      max: 20,
                      unit: '次',
                    );
                    if (edited != null && mounted) {
                      setState(() => _maxRetries = edited);
                      _saveCurrentProvider();
                    }
                  },
                  onChanged: (next) {
                    setState(() => _maxRetries = next);
                    _saveCurrentProvider();
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AddProviderForm extends StatefulWidget {
  const _AddProviderForm({
    required this.store,
    required this.presets,
    required this.preferCustomEndpoint,
  });

  final OxAppProviders store;
  final List<_ProviderPreset> presets;
  final bool preferCustomEndpoint;

  @override
  State<_AddProviderForm> createState() => _AddProviderFormState();
}

class _AddProviderFormState extends State<_AddProviderForm>
    with WidgetsBindingObserver {
  late _ProviderPreset _preset;
  late final TextEditingController _name;
  late final TextEditingController _endpoint;
  late final TextEditingController _model;
  final _key = TextEditingController();
  final _nameFocus = FocusNode();
  final _endpointFocus = FocusNode();
  final _keyFocus = FocusNode();
  final _modelFocus = FocusNode();
  String? _nameError;
  String? _endpointError;
  String? _modelError;
  String? _saveError;
  bool _saving = false;
  double _bottomInset = 0;

  OxProviderConfig? get _presetConfig =>
      widget.store.providers.where((p) => p.id == _preset.id).firstOrNull;

  String get _savedKey {
    final current = _presetConfig;
    if (current == null || current.endpoint.trim() != _endpoint.text.trim()) {
      return '';
    }
    return current.apiKey;
  }

  @override
  void initState() {
    super.initState();
    _preset = widget.preferCustomEndpoint
        ? widget.presets.firstWhere((preset) => preset.id.isEmpty)
        : widget.presets.first;
    _name = TextEditingController(text: _preset.name);
    _endpoint = TextEditingController(text: _preset.endpoint);
    _model = TextEditingController(text: _preset.model);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bottomInset = View.of(context).viewInsets.bottom;
  }

  @override
  void didChangeMetrics() {
    final nextInset = View.of(context).viewInsets.bottom;
    final keyboardRising = nextInset > _bottomInset;
    _bottomInset = nextInset;
    if (!keyboardRising) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final node in [_nameFocus, _endpointFocus, _keyFocus, _modelFocus]) {
        final field = node.context;
        if (node.hasFocus && field != null && field.mounted) {
          Scrollable.ensureVisible(
            field,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
          return;
        }
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _name.dispose();
    _endpoint.dispose();
    _key.dispose();
    _model.dispose();
    _nameFocus.dispose();
    _endpointFocus.dispose();
    _keyFocus.dispose();
    _modelFocus.dispose();
    super.dispose();
  }

  void _selectPreset(String id) {
    if (_saving || id == _preset.id) return;
    final selected = widget.presets.firstWhere((preset) => preset.id == id);
    FocusScope.of(context).unfocus();
    setState(() {
      _preset = selected;
      _name.text = selected.name;
      _endpoint.text = selected.endpoint;
      _model.text = selected.model;
      _key.clear();
      _nameError = null;
      _endpointError = null;
      _modelError = null;
      _saveError = null;
    });
  }

  Future<void> _submit() async {
    if (_saving) return;
    final name = _name.text.trim();
    final endpoint = _endpoint.text.trim();
    final model = _model.text.trim();

    String? endpointError;
    try {
      OxProviderProtocol.parseHttpUri(endpoint, endpoint);
    } on FormatException {
      endpointError = '请输入有效的 http:// 或 https:// 地址。';
    }

    setState(() {
      _nameError = name.isEmpty ? '请填写名称。' : null;
      _endpointError = endpointError;
      _modelError = model.isEmpty ? '请填写默认模型。' : null;
      _saveError = null;
    });
    if (_nameError != null) {
      _nameFocus.requestFocus();
      return;
    }
    if (_endpointError != null) {
      _endpointFocus.requestFocus();
      return;
    }
    if (_modelError != null) {
      _modelFocus.requestFocus();
      return;
    }

    final id = _preset.id.isNotEmpty
        ? _preset.id
        : 'custom_${DateTime.now().microsecondsSinceEpoch}';
    final existing = _presetConfig;
    final models = <String>{model, ...?existing?.models}.toList();
    final capabilities = OxModelCapabilities.inferForModel(model);
    final enteredKey = _key.text.trim();
    final config =
        (existing ??
                OxProviderConfig(
                  id: id,
                  name: name,
                  endpoint: endpoint,
                  models: models,
                  selectedModel: model,
                  isCustom: true,
                ))
            .copyWith(
              name: name,
              endpoint: endpoint,
              models: models,
              selectedModel: model,
              protocol: _preset.protocol,
              apiKey: enteredKey.isEmpty ? _savedKey : enteredKey,
              userAdded: true,
              supportsTools: capabilities.supportsTools,
              supportsVision: capabilities.supportsVision,
              supportsThinking: capabilities.supportsThinking,
              supportsLongContext: capabilities.supportsLongContext,
            );

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final saved = await widget.store.saveProvider(config);
    if (!mounted) return;
    if (saved) {
      Navigator.of(context).pop(id);
      return;
    }
    setState(() {
      _saving = false;
      _saveError = widget.store.lastCredentialError ?? '保存失败，请重试。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final updating = widget.store.visibleProviders.any(
      (p) => p.id == _preset.id,
    );
    return PopScope(
      canPop: !_saving,
      child: FocusTraversalGroup(
        policy: WidgetOrderTraversalPolicy(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IgnorePointer(
              ignoring: _saving,
              child: OxChoiceChipGroup<String>(
                compact: true,
                selectedValue: _preset.id,
                items: [
                  for (final preset in widget.presets)
                    OxSegmentItem(value: preset.id, label: preset.label),
                ],
                onChanged: _selectPreset,
              ),
            ),
            SizedBox(height: sp.md),
            OxTextField(
              label: '名称',
              controller: _name,
              focusNode: _nameFocus,
              enabled: !_saving,
              showClearButton: true,
              textInputAction: TextInputAction.next,
              errorText: _nameError,
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
            ),
            SizedBox(height: sp.sm),
            OxTextField(
              label: 'Base URL',
              hint: 'https://api.example.com/v1',
              controller: _endpoint,
              focusNode: _endpointFocus,
              enabled: !_saving,
              mono: true,
              showClearButton: true,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              errorText: _endpointError,
              onChanged: (_) {
                if (_endpointError != null ||
                    (_presetConfig?.apiKey.isNotEmpty ?? false)) {
                  setState(() => _endpointError = null);
                }
              },
            ),
            SizedBox(height: sp.sm),
            OxTextField(
              label: 'API Key',
              helperText: _savedKey.isEmpty ? '本地免鉴权服务可留空' : '留空会保留已保存的密钥',
              controller: _key,
              focusNode: _keyFocus,
              enabled: !_saving,
              obscureText: true,
              textInputAction: TextInputAction.next,
            ),
            SizedBox(height: sp.sm),
            OxTextField(
              label: '默认模型 (model)',
              controller: _model,
              focusNode: _modelFocus,
              enabled: !_saving,
              mono: true,
              showClearButton: true,
              textInputAction: TextInputAction.done,
              errorText: _modelError,
              onChanged: (_) {
                if (_modelError != null) setState(() => _modelError = null);
              },
            ),
            if (_saveError case final error?) ...[
              SizedBox(height: sp.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: t.typography.body.copyWith(
                    color: t.colors.statusError,
                  ),
                ),
              ),
            ],
            SizedBox(height: sp.md),
            OxButton(
              label: updating ? '更新并启用' : '添加并启用',
              expanded: true,
              busy: _saving,
              onPressed: _saving ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}
