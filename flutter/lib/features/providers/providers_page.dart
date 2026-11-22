import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/providers/ox_provider_probe.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart' show OxMaterialBevelFrame, oxGlassEnabled;

class ProvidersPage extends StatefulWidget {
  const ProvidersPage({super.key, this.providersState});

  final OxAppProviders? providersState;

  @override
  State<ProvidersPage> createState() => _ProvidersPageState();
}

class _ProvidersPageState extends State<ProvidersPage> {
  late final OxAppProviders _store;
  late final bool _ownsStore;

  int _selectedProviderIndex = 0;
  bool _saving = false;
  bool? _lastSaveOk;
  String _lastSaveDetail = '';
  String? _testingProviderId;
  bool get _testing => _testingProviderId == _current.id;
  bool? _lastTestOk;
  String _lastTestDetail = '';

  late String _draftProtocol;
  late String _draftEndpoint;
  late String _draftApiKey;
  late String _draftModel;
  late String _thinkingLevel;
  late int _maxTokens;
  double? _temperature;
  double? _topP;
  int? _topK;
  double _presencePenalty = 0.0;
  double _frequencyPenalty = 0.0;
  int? _detectedMaxOutput;
  List<String> _fetchedModels = const <String>[];
  String _modelFilter = '';
  late int _timeoutSec;
  late int _maxRetries;
  bool _advancedOpen = false;
  int _endpointErrorEpoch = 0;
  String? _endpointErrorText;

  final TextEditingController _endpointCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();
  final TextEditingController _modelCtrl = TextEditingController();
  final TextEditingController _modelFilterCtrl = TextEditingController();
  final TextEditingController _maxTokensCtrl = TextEditingController();
  final TextEditingController _topKCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ownsStore = widget.providersState == null;
    _store = widget.providersState ?? OxAppProviders();
    final activeId = _store.activeProvider?.id ?? _store.activeProviderId;
    final activeIdx = _store.providers.indexWhere((p) => p.id == activeId);
    _selectedProviderIndex = activeIdx >= 0 ? activeIdx : 0;
    // 空列表时没有可同步的 Provider，跳过草稿初始化。
    if (_store.providers.isNotEmpty) {
      _syncDraftFromSelected();
    }
  }

  @override
  void dispose() {
    _endpointCtrl.dispose();
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    _modelFilterCtrl.dispose();
    _maxTokensCtrl.dispose();
    _topKCtrl.dispose();
    if (_ownsStore) {
      _store.dispose();
    }
    super.dispose();
  }

  /// 当前选中的 Provider。
  ///
  /// 索引可能因外部删除而越界（本页不监听 store 变化），
  /// 因此夹紧到有效范围，避免 RangeError。
  OxProviderConfig get _current {
    final list = _store.providers;
    if (list.isEmpty) {
      throw StateError('尚未配置可用的模型服务商');
    }
    final idx = _selectedProviderIndex.clamp(0, list.length - 1);
    return list[idx];
  }

  bool get _hasUnsavedDraft {
    if (_store.providers.isEmpty) return false;
    final p = _current;
    return _draftProtocol != p.protocol ||
        _draftEndpoint.trim() != p.endpoint.trim() ||
        _draftApiKey.trim() != p.apiKey.trim() ||
        _draftModel.trim() != p.selectedModel.trim() ||
        _thinkingLevel != p.thinkingLevel ||
        _maxTokens != p.maxTokens ||
        _temperature != p.temperature ||
        _topP != p.topP ||
        (_topK ?? 0) != p.topK ||
        (_presencePenalty - p.presencePenalty).abs() > 0.005 ||
        (_frequencyPenalty - p.frequencyPenalty).abs() > 0.005 ||
        _timeoutSec != p.timeoutSec ||
        _maxRetries != p.maxRetries;
  }

  void _syncDraftFromSelected() {
    final p = _current;
    _draftProtocol = p.protocol;
    _draftEndpoint = p.endpoint;
    _draftApiKey = p.apiKey;
    _draftModel = p.selectedModel;
    _thinkingLevel = p.thinkingLevel;
    _maxTokens = p.maxTokens;
    _temperature = p.temperature;
    _topP = p.topP;
    _topK = p.topK > 0 ? p.topK : null;
    _presencePenalty = p.presencePenalty;
    _frequencyPenalty = p.frequencyPenalty;
    _detectedMaxOutput = null;
    _fetchedModels = const <String>[];
    _modelFilter = '';
    _modelFilterCtrl.clear();
    _timeoutSec = p.timeoutSec;
    _maxRetries = p.maxRetries;
    _endpointCtrl.text = _draftEndpoint;
    _apiKeyCtrl.text = _draftApiKey;
    _modelCtrl.text = _draftModel;
    _maxTokensCtrl.text = _maxTokens > 0 ? '$_maxTokens' : '';
    _topKCtrl.text = (_topK != null && _topK! > 0) ? '$_topK' : '';
  }

  OxProviderConfig _draftProvider() {
    final trimmedModel = _draftModel.trim();
    final updatedModels = <String>{
      if (trimmedModel.isNotEmpty) trimmedModel,
      ..._fetchedModels,
      ..._current.models,
    }.toList();
    return _current.copyWith(
      protocol: _draftProtocol,
      endpoint: _draftEndpoint.trim(),
      apiKey: _draftApiKey.trim(),
      selectedModel: trimmedModel,
      models: updatedModels,
      thinkingLevel: _thinkingLevel,
      maxTokens: _maxTokens,
      temperature: _temperature,
      clearTemperature: _temperature == null,
      topP: _topP,
      clearTopP: _topP == null,
      topK: _topK,
      clearTopK: _topK == null,
      presencePenalty: _presencePenalty,
      frequencyPenalty: _frequencyPenalty,
      timeoutSec: _timeoutSec,
      maxRetries: _maxRetries,
    );
  }

  Future<bool> _saveCurrentProvider() async {
    if (_saving) return false;
    final updated = _draftProvider();
    setState(() {
      _saving = true;
      _lastSaveOk = null;
      _lastSaveDetail = '';
    });
    final ok = await _store.saveProvider(updated);
    if (!mounted) return ok;
    setState(() {
      _saving = false;
      _lastSaveOk = ok;
      if (ok) {
        _lastTestOk = null;
        _lastSaveDetail = updated.apiKey.isNotEmpty ? '凭据已加密保存' : '配置已保存';
      } else {
        _lastSaveDetail = _store.lastCredentialError ?? '凭据加密保存失败，原配置未变更';
      }
    });
    return ok;
  }

  Future<void> _runTest() async {
    if (_testingProviderId != null || _saving) return;
    final target = _draftProvider();
    final trimmedEp = target.endpoint.trim();
    if (trimmedEp.isEmpty ||
        (!trimmedEp.startsWith('http://') && !trimmedEp.startsWith('https://'))) {
      setState(() {
        _endpointErrorText = '请填写以 https:// 或 http:// 开头的有效接口地址';
        _endpointErrorEpoch += 1;
      });
      return;
    }
    setState(() {
      _endpointErrorText = null;
      _testingProviderId = target.id;
      _lastTestOk = null;
      _lastTestDetail = '';
    });

    final result = await probeOxProviderDetailed(
      protocolId: target.protocol,
      endpoint: target.endpoint,
      apiKey: target.apiKey,
      authType: target.authType,
      authHeaderName: target.authHeaderName,
      customHeaders: target.customHeaders,
      timeout: Duration(seconds: target.timeoutSec),
    );
    if (!mounted) return;
    setState(() {
      _testingProviderId = null;
      if (_store.providers.isEmpty || _current.id != target.id) return;
      _lastTestOk = result.ok;
      _lastTestDetail = result.detail;
      if (result.ok && result.models.isNotEmpty) {
        _fetchedModels = result.models;
        if (_draftModel.trim().isEmpty ||
            !result.models.contains(_draftModel.trim())) {
          if (_draftModel.trim().isEmpty) {
            _draftModel = result.models.first;
            _modelCtrl.text = _draftModel;
          }
        }
      }
      if (result.maxOutputTokens != null && result.maxOutputTokens! > 0) {
        _detectedMaxOutput = result.maxOutputTokens;
      }
    });
  }

  Future<void> _openAddProviderSheet() async {
    const templates = <({
      String label,
      String name,
      String endpoint,
      String model,
      String protocol,
    })>[
      (
        label: 'DeepSeek',
        name: 'DeepSeek',
        endpoint: 'https://api.deepseek.com/v1',
        model: 'deepseek-flash',
        protocol: 'openai',
      ),
      (
        label: 'OpenRouter',
        name: 'OpenRouter',
        endpoint: 'https://openrouter.ai/api/v1',
        model: 'openai/gpt-6.2-sol',
        protocol: 'openai',
      ),
      (
        label: '硅基流动',
        name: '硅基流动 SiliconFlow',
        endpoint: 'https://api.siliconflow.cn/v1',
        model: 'deepseek-ai/DeepSeek-V4.1-Flash',
        protocol: 'openai',
      ),
      (
        label: 'Ollama',
        name: '本地 Ollama',
        endpoint: 'http://127.0.0.1:11434/v1',
        model: 'qwen3-coder:30b',
        protocol: 'openai',
      ),
      (
        label: 'LM Studio',
        name: '本地 LM Studio',
        endpoint: 'http://127.0.0.1:1234/v1',
        model: 'local-model',
        protocol: 'openai',
      ),
    ];

    await OxSheet.show<void>(
      context,
      title: '新增自定义服务商',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: '本地 Ollama'),
          TextEditingController(text: 'http://127.0.0.1:11434/v1'),
          TextEditingController(),
          TextEditingController(text: 'qwen3-coder:30b'),
        ],
        builder: (sheetCtx, ctrls) {
          final nameCtrl = ctrls[0];
          final endpointCtrl = ctrls[1];
          final keyCtrl = ctrls[2];
          final modelCtrl = ctrls[3];
          final t = OxThemeScope.of(sheetCtx);
          final c = t.colors;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '常用真实上游模板',
                style: t.typography.label.copyWith(
                  color: c.contentSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tpl in templates)
                    OxButton(
                      label: tpl.label,
                      tone: OxButtonTone.secondary,
                      size: OxButtonSize.compact,
                      onPressed: () {
                        nameCtrl.text = tpl.name;
                        endpointCtrl.text = tpl.endpoint;
                        modelCtrl.text = tpl.model;
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              OxTextField(
                label: '服务商名称',
                controller: nameCtrl,
                showClearButton: true,
              ),
              const SizedBox(height: 10),
              OxTextField(
                label: 'API Base URL',
                controller: endpointCtrl,
                mono: true,
                showClearButton: true,
              ),
              const SizedBox(height: 10),
              OxTextField(
                label: 'API Key（本地免鉴权可留空）',
                controller: keyCtrl,
                obscureText: true,
              ),
              const SizedBox(height: 10),
              OxTextField(
                label: '默认模型 (model)',
                controller: modelCtrl,
                mono: true,
                showClearButton: true,
              ),
              const SizedBox(height: 14),
              OxButton(
                label: '创建并启用',
                expanded: true,
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  final endpoint = endpointCtrl.text.trim();
                  final model = modelCtrl.text.trim();
                  if (name.isEmpty || endpoint.isEmpty || model.isEmpty) return;
                  final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
                  final cfg = OxProviderConfig(
                    id: id,
                    name: name,
                    endpoint: endpoint,
                    models: <String>[model],
                    selectedModel: model,
                    protocol: 'openai',
                    apiKey: keyCtrl.text.trim(),
                    isCustom: true,
                  );
                  await _store.saveProvider(cfg);
                  _store.setActiveProvider(id);
                  if (mounted) {
                    setState(() {
                      _selectedProviderIndex = _store.providers.length - 1;
                      _syncDraftFromSelected();
                    });
                  }
                  if (sheetCtx.mounted) {
                    Navigator.of(sheetCtx).pop();
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final providers = _store.providers;

    // 没有 Provider 时不渲染依赖 _current 的卡片，避免读取越界。
    if (providers.isEmpty) {
      return Scaffold(
        backgroundColor: c.canvas,
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: [
              _buildTopBar(t, hasProviders: false),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(sp.pageHorizontal),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '还没有服务商配置。添加一个后才能测试连接与选择模型。',
                          style: t.typography.bodyMuted,
                          textAlign: TextAlign.center,
                        ),
                        SizedBox(height: sp.md),
                        OxButton(
                          label: '+ 新增服务商',
                          onPressed: _openAddProviderSheet,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return OxUnsavedChangesGuard(
      hasUnsavedChanges: _hasUnsavedDraft,
      title: '放弃未保存的服务商配置？',
      message: '当前服务商的连接地址、密钥或模型改动尚未保存，离开后将还原为上次保存内容。',
      onDiscard: _syncDraftFromSelected,
      child: Scaffold(
        backgroundColor: c.canvas,
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: [
              _buildTopBar(t),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(sp.pageHorizontal),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  if (_lastSaveOk == false) ...[
                    OxErrorState(
                      whatHappened: _lastSaveDetail,
                      howToFix: '核对系统安全存储状态后重试；既有有效凭据已保留。',
                      onRetry: () {
                        _saveCurrentProvider();
                      },
                    ),
                    SizedBox(height: sp.md),
                  ] else if (_lastSaveOk == true) ...[
                    OxCard(
                      child: Row(
                        children: [
                          Expanded(child: Text(_lastSaveDetail)),
                          const OxBadge(
                            label: '已保存',
                            tone: OxBadgeTone.success,
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: sp.md),
                  ],
                  OxAnimatedSize(
                    duration: OxMotionSpec.moveDuration,
                    curve: OxMotionSpec.moveCurve,
                    alignment: Alignment.topCenter,
                    child: (_testing || _lastTestOk != null)
                        ? Padding(
                            padding: EdgeInsets.only(bottom: sp.md),
                            child: _testing
                                ? const OxBlueFlutedGlassBanner(
                                    label: '正在校验端点与可用模型…',
                                  )
                                : (_lastTestOk == true
                                    ? OxCard(
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                _lastTestDetail,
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
                                        howToFix:
                                            '核对接口地址、端口与 API Key 是否正确，或切换其他服务商。',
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
                          '服务商',
                          style: t.typography.label.copyWith(
                            fontWeight: FontWeight.w600,
                            color: c.contentSecondary,
                            letterSpacing: 0.35,
                          ),
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: '添加自定义服务商',
                        child: InkWell(
                          borderRadius: t.radius.controlBorderRadius,
                          onTap: _openAddProviderSheet,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.add_rounded,
                                  size: 16,
                                  color: c.contentPrimary,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '自定义',
                                  style: t.typography.label.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: c.contentPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  OxChoiceChipGroup<int>(
                    scrollable: false,
                    compact: true,
                    items: List<OxSegmentItem<int>>.generate(
                      providers.length,
                      (i) => OxSegmentItem<int>(
                        value: i,
                        label: providers[i].name,
                      ),
                    ),
                    selectedValue: _selectedProviderIndex,
                    onChanged: (i) {
                      setState(() {
                        _selectedProviderIndex = i;
                        _lastSaveOk = null;
                        _lastSaveDetail = '';
                        _lastTestOk = null;
                        _syncDraftFromSelected();
                      });
                      // 仅当目标服务商已配置或当前尚无任何已配置服务商时切换活跃源，避免误切回未配置默认项。
                      if (providers[i].isConfigured ||
                          !_store.hasConfiguredProvider) {
                        _store.setActiveProvider(providers[i].id);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  _buildEndpointCard(t),
                  const SizedBox(height: 16),
                  _buildProtocolAndAdvancedCard(t),
                  SizedBox(
                    height: OxKeyboardGeometry.of(context)
                        .scrollBottomPadding(sp.xl),
                  ),
                    ],
                  ),
                ),
              ),
              _buildBottomActionBar(t),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomActionBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        sp.sm + 2,
        sp.pageHorizontal,
        sp.sm + 2 + bottomInset,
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
      child: Row(
        children: [
          Expanded(
            child: OxButton(
              label: '测试连接',
              tone: OxButtonTone.secondary,
              expanded: true,
              onPressed: (_testingProviderId != null || _saving)
                  ? null
                  : _runTest,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: OxButton(
              label: '保存',
              tone: OxButtonTone.primary,
              expanded: true,
              busy: _saving,
              onPressed: _saving
                  ? null
                  : () {
                      _saveCurrentProvider();
                    },
            ),
          ),
        ],
      ),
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
              '模型与服务商',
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

    if (oxGlassEnabled && t.glass.blurSigma > 0) {
      return ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: bar,
        ),
      );
    }

    return bar;
  }

  Widget _buildCapabilityStrip(OxThemeTokens t) {
    final c = t.colors;
    final items = <({String label, IconData icon, bool active})>[
      (
        label: '工具调用',
        icon: Icons.build_outlined,
        active: _current.supportsTools,
      ),
      (
        label: '视觉读图',
        icon: Icons.visibility_outlined,
        active: _current.supportsVision,
      ),
      (
        label: '深度思考',
        icon: Icons.psychology_outlined,
        active: _current.supportsThinking,
      ),
      (
        label: '长上下文',
        icon: Icons.article_outlined,
        active: _current.supportsLongContext,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '支持能力',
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
              Container(
                constraints: const BoxConstraints(minHeight: 26),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: c.surfaceMuted,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      item.icon,
                      size: 13,
                      color: item.active ? c.contentPrimary : c.contentSecondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      item.label,
                      style: t.typography.label.copyWith(
                        fontSize: t.typography.sp(11.5, max: 16.0),
                        fontWeight: FontWeight.w500,
                        color: item.active ? c.contentPrimary : c.contentSecondary,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildEndpointCard(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      key: ValueKey<String>('provider_form_${_current.id}'),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('连接配置', style: t.typography.sectionTitle),
          const SizedBox(height: 10),
          _buildCapabilityStrip(t),
          const SizedBox(height: 18),
          OxErrorShake(
            shakeEpoch: _endpointErrorEpoch,
            errorText: _endpointErrorText,
            errorColor: t.colors.statusError,
            child: OxTextField(
              label: '接口地址',
              hint: 'https://api.openai.com/v1',
              controller: _endpointCtrl,
              mono: true,
              showClearButton: true,
              onChanged: (v) => setState(() {
                _draftEndpoint = v;
                if (_endpointErrorText != null &&
                    (v.trim().startsWith('http://') ||
                        v.trim().startsWith('https://'))) {
                  _endpointErrorText = null;
                }
              }),
            ),
          ),
          const SizedBox(height: 14),
          OxTextField(
            label: 'API 密钥',
            hint: '粘贴你的 API Key（sk-...）',
            controller: _apiKeyCtrl,
            obscureText: true,
            onChanged: (v) => setState(() => _draftApiKey = v),
          ),
          SizedBox(height: sp.md),
          OxTextField(
            label: '默认模型',
            hint: '输入或从上游拉取模型 ID',
            controller: _modelCtrl,
            mono: true,
            showClearButton: true,
            onChanged: (v) => setState(() => _draftModel = v),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  _fetchedModels.isNotEmpty
                      ? '上游可用模型 (${_fetchedModels.length})'
                      : '常用模型',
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
                label: _testing ? '拉取中…' : '拉取上游模型',
                icon: Icons.cloud_download_outlined,
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: (_testingProviderId != null || _saving)
                    ? null
                    : _runTest,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Builder(
            builder: (_) {
              final allModels = <String>{
                ..._fetchedModels,
                ..._current.models,
              }.toList();
              final q = _modelFilter.trim().toLowerCase();
              final filtered = q.isEmpty
                  ? allModels
                  : allModels
                        .where((m) => m.toLowerCase().contains(q))
                        .toList();
              final shown = filtered.take(24).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (allModels.length > 6) ...[
                    OxTextField(
                      hint: '筛选模型（共 ${allModels.length} 个）',
                      controller: _modelFilterCtrl,
                      prefixIcon: Icons.search_rounded,
                      showClearButton: true,
                      onChanged: (v) => setState(() => _modelFilter = v),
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
                        });
                        _saveCurrentProvider();
                      },
                    ),
                ],
              );
            },
          ),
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
      onTap: () => setState(() => _draftProtocol = protoId),
      child: AnimatedContainer(
        duration: OxMotionScope.of(context).microDuration,
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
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
          OxProviderRegistry.displayNameOf(protoId),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: t.typography.label.copyWith(
            fontSize: t.typography.sp(11.0, max: 15.0),
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? c.accentInk : c.contentPrimary,
          ),
        ),
      ),
    );
  }

  String _protocolUpstreamSpec(String protoId) {
    return switch (protoId) {
      'openai-responses' =>
        'POST /responses · Authorization: Bearer · 输出上限字段 max_output_tokens；GPT-6/5/o 系列自动省略不兼容采样项，非推理模型不发 reasoning',
      'anthropic' =>
        'POST /messages · x-api-key · Claude 5.x 使用 output_config.effort 并自动省略采样项；旧代启用 thinking 自动省略 temperature/top_k',
      'gemini' =>
        'POST /models/{model}:streamGenerateContent?alt=sse · x-goog-api-key · Gemini 4/3 使用分档 thinkingLevel，旧代 Gemini 2.5 使用整数 thinkingBudget',
      _ =>
        'POST /chat/completions · Authorization: Bearer · GPT-6/5/o 系列自动切换 max_completion_tokens 并省略采样项；非推理模型不发 reasoning_effort/top_k',
    };
  }

  Widget _buildProtocolAndAdvancedCard(OxThemeTokens t) {
    final sp = t.spacing;
    final c = t.colors;
    final isDark = t.brightness == Brightness.dark;
    final protoLabel = OxProviderRegistry.displayNameOf(_draftProtocol);
    final thinkingCn = switch (_thinkingLevel) {
      'none' => '关闭推理',
      'minimal' => '极低推理',
      'low' => '轻度推理',
      'medium' => '中等推理',
      'high' => '深度推理',
      'xhigh' => '极高推理',
      'max' => '最大推理',
      _ => '推理自动',
    };
    final maxTokensLabel = _maxTokens <= 0
        ? (_detectedMaxOutput != null ? '自动 (上限 $_detectedMaxOutput)' : '自动')
        : '$_maxTokens';
    return OxCard(
      padding: EdgeInsets.zero,
      child: OxElasticAccordion(
        title: '协议与高级参数',
        subtitle: '$protoLabel · $thinkingCn · 超时 $_timeoutSec 秒',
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
            const SizedBox(height: 10),
            OxMaterialBevelFrame(
              backgroundColor: c.surfaceSubtle,
              borderRadius: 10,
              isDark: isDark,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              child: Text(
                _protocolUpstreamSpec(_draftProtocol),
                style: t.typography.mono.copyWith(
                  fontSize: t.typography.sp(11.5, max: 16.0),
                  height: 1.45,
                  color: c.contentSecondary,
                ),
              ),
            ),
            SizedBox(height: sp.md),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    '单次最大输出',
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
            OxChoiceChipGroup<int>(
              compact: true,
              items: <OxSegmentItem<int>>[
                const OxSegmentItem(value: 0, label: '自动'),
                const OxSegmentItem(value: 4096, label: '4K'),
                const OxSegmentItem(value: 8192, label: '8K'),
                const OxSegmentItem(value: 16384, label: '16K'),
                const OxSegmentItem(value: 32768, label: '32K'),
                const OxSegmentItem(value: 65536, label: '64K'),
                const OxSegmentItem(value: 128000, label: '128K'),
                if (_detectedMaxOutput != null &&
                    !const <int>{
                      4096,
                      8192,
                      16384,
                      32768,
                      65536,
                      128000,
                    }.contains(_detectedMaxOutput))
                  OxSegmentItem(
                    value: _detectedMaxOutput!,
                    label: '上游 $_detectedMaxOutput',
                  ),
              ],
              selectedValue: _maxTokens,
              onChanged: (tokens) {
                setState(() {
                  _maxTokens = tokens;
                  _maxTokensCtrl.text = tokens > 0 ? '$tokens' : '';
                });
                _saveCurrentProvider();
              },
            ),
            const SizedBox(height: 8),
            OxTextField(
              hint: '自定义最大输出 Token（留空为自动，如 32768）',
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
            SizedBox(height: sp.md),
            Text('思考强度', style: t.typography.label),
            SizedBox(height: sp.xs + 2),
            OxChoiceChipGroup<String>(
              compact: true,
              items: const <OxSegmentItem<String>>[
                OxSegmentItem(value: 'auto', label: '自动'),
                OxSegmentItem(value: 'none', label: '关闭'),
                OxSegmentItem(value: 'minimal', label: '极简'),
                OxSegmentItem(value: 'low', label: '低'),
                OxSegmentItem(value: 'medium', label: '中'),
                OxSegmentItem(value: 'high', label: '高'),
                OxSegmentItem(value: 'xhigh', label: '极高'),
                OxSegmentItem(value: 'max', label: '最大'),
              ],
              selectedValue: _thinkingLevel,
              onChanged: (level) {
                setState(() => _thinkingLevel = level);
                _saveCurrentProvider();
              },
            ),
            SizedBox(height: sp.md),
            Divider(height: 1, color: c.borderSubtle),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text('采样参数预设', style: t.typography.label),
                ),
                Text(
                  (_temperature == null && _topP == null)
                      ? '当前：均衡自动'
                      : (_temperature != null && (_temperature! - 0.2).abs() < 0.05)
                          ? '当前：精准严谨'
                          : (_temperature != null &&
                                  (_temperature! - 1.1).abs() < 0.05)
                              ? '当前：创意发散'
                              : '当前：自定义',
                  style: t.typography.topBarSubtitle.copyWith(
                    color: c.contentSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OxButton(
                  label: '均衡自动',
                  tone: (_temperature == null && _topP == null)
                      ? OxButtonTone.tintedCapsule
                      : OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () {
                    setState(() {
                      _temperature = null;
                      _topP = null;
                      _presencePenalty = 0.0;
                      _frequencyPenalty = 0.0;
                    });
                    _saveCurrentProvider();
                  },
                ),
                OxButton(
                  label: '精准严谨',
                  tone: (_temperature != null && (_temperature! - 0.2).abs() < 0.05)
                      ? OxButtonTone.tintedCapsule
                      : OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () {
                    setState(() {
                      _temperature = 0.2;
                      _topP = 0.85;
                    });
                    _saveCurrentProvider();
                  },
                ),
                OxButton(
                  label: '创意发散',
                  tone: (_temperature != null && (_temperature! - 1.1).abs() < 0.05)
                      ? OxButtonTone.tintedCapsule
                      : OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () {
                    setState(() {
                      _temperature = 1.1;
                      _topP = 0.95;
                    });
                    _saveCurrentProvider();
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '采样温度 (Temperature)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.cardTitle,
                      ),
                      Text(
                        _temperature == null
                            ? '跟随模型上游默认值'
                            : (_temperature! <= 0.35
                                  ? '低随机性 · 适合代码与事实分析'
                                  : (_temperature! >= 1.0
                                        ? '高随机性 · 适合写作与创意发散'
                                        : '均衡自然 · 适合日常通用对话')),
                        style: t.typography.topBarSubtitle,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OxSwitch(
                  value: _temperature != null,
                  semanticLabel: '自定义 Temperature',
                  onChanged: (on) {
                    setState(() => _temperature = on ? 0.7 : null);
                    _saveCurrentProvider();
                  },
                ),
              ],
            ),
            if (_temperature != null) ...[
              const SizedBox(height: 6),
              OxParameterSlider(
                label: '当前温度',
                value: _temperature!.clamp(0.0, 2.0),
                min: 0.0,
                max: 2.0,
                divisions: 40,
                defaultValue: 0.7,
                valueLabel: _temperature!.toStringAsFixed(2),
                lowHint: '0.0 确定保守',
                highHint: '2.0 高度发散',
                onChanged: (v) => setState(() => _temperature = v),
                onChangeEnd: (_) => _saveCurrentProvider(),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '核采样 (Top P)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.cardTitle,
                      ),
                      Text(
                        _topP == null
                            ? '跟随模型上游默认值'
                            : '仅从累计概率前 ${(_topP! * 100).round()}% 的词元中采样',
                        style: t.typography.topBarSubtitle,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OxSwitch(
                  value: _topP != null,
                  semanticLabel: '自定义 Top P',
                  onChanged: (on) {
                    setState(() => _topP = on ? 0.95 : null);
                    _saveCurrentProvider();
                  },
                ),
              ],
            ),
            if (_topP != null) ...[
              const SizedBox(height: 6),
              OxParameterSlider(
                label: '当前阈值',
                value: _topP!.clamp(0.05, 1.0),
                min: 0.05,
                max: 1.0,
                divisions: 19,
                defaultValue: 0.95,
                valueLabel: _topP!.toStringAsFixed(2),
                lowHint: '0.05 极窄集中',
                highHint: '1.00 全量候选',
                onChanged: (v) => setState(() => _topP = v),
                onChangeEnd: (_) => _saveCurrentProvider(),
              ),
            ],
            const SizedBox(height: 10),
            OxParameterSlider(
              label: '话题新颖度 (Presence Penalty)',
              value: _presencePenalty.clamp(-2.0, 2.0),
              min: -2.0,
              max: 2.0,
              divisions: 40,
              defaultValue: 0.0,
              valueLabel: _presencePenalty == 0
                  ? '0.00 (默认)'
                  : _presencePenalty.toStringAsFixed(2),
              description: '正值鼓励切入新话题，0 表示不干预上游默认行为',
              lowHint: '-2.0 聚焦当前',
              highHint: '+2.0 鼓励新意',
              onChanged: (v) => setState(() => _presencePenalty = v),
              onChangeEnd: (_) => _saveCurrentProvider(),
            ),
            const SizedBox(height: 10),
            OxParameterSlider(
              label: '复读抑制 (Frequency Penalty)',
              value: _frequencyPenalty.clamp(-2.0, 2.0),
              min: -2.0,
              max: 2.0,
              divisions: 40,
              defaultValue: 0.0,
              valueLabel: _frequencyPenalty == 0
                  ? '0.00 (默认)'
                  : _frequencyPenalty.toStringAsFixed(2),
              description: '正值降低高频词重复出现的概率，改善长文复读',
              lowHint: '-2.0 允许重复',
              highHint: '+2.0 抑制复读',
              onChanged: (v) => setState(() => _frequencyPenalty = v),
              onChangeEnd: (_) => _saveCurrentProvider(),
            ),
            const SizedBox(height: 10),
            OxTextField(
              label: 'Top K',
              hint: '留空为自动（OpenAI/Claude 思考模式自动省略）',
              controller: _topKCtrl,
              mono: true,
              keyboardType: TextInputType.number,
              onChanged: (v) {
                final parsed = int.tryParse(v.trim());
                setState(() {
                  _topK = (parsed != null && parsed > 0) ? parsed : null;
                });
              },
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
                  value: _timeoutSec.clamp(15, 180),
                  min: 15,
                  max: 180,
                  step: 15,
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
                  minValueWidth: 52,
                  semanticLabel: '请求超时时间',
                  decrementSemanticLabel: '减少超时时间',
                  incrementSemanticLabel: '增加超时时间',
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
                  value: _maxRetries.clamp(0, 5),
                  min: 0,
                  max: 5,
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
                  minValueWidth: 52,
                  semanticLabel: '失败重试次数',
                  decrementSemanticLabel: '减少重试次数',
                  incrementSemanticLabel: '增加重试次数',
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
