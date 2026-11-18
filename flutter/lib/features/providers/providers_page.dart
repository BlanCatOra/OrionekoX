import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/providers/ox_provider_probe.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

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
  late int _timeoutSec;
  late int _maxRetries;

  final TextEditingController _endpointCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();
  final TextEditingController _modelCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ownsStore = widget.providersState == null;
    _store = widget.providersState ?? OxAppProviders();
    final activeIdx = _store.providers.indexWhere(
      (p) => p.id == _store.activeProviderId,
    );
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
      throw StateError('没有可用的 Provider');
    }
    final idx = _selectedProviderIndex.clamp(0, list.length - 1);
    return list[idx];
  }

  void _syncDraftFromSelected() {
    final p = _current;
    _draftProtocol = p.protocol;
    _draftEndpoint = p.endpoint;
    _draftApiKey = p.apiKey;
    _draftModel = p.selectedModel;
    _thinkingLevel = p.thinkingLevel;
    _timeoutSec = p.timeoutSec;
    _maxRetries = p.maxRetries;
    _endpointCtrl.text = _draftEndpoint;
    _apiKeyCtrl.text = _draftApiKey;
    _modelCtrl.text = _draftModel;
  }

  OxProviderConfig _draftProvider() {
    final trimmedModel = _draftModel.trim();
    final updatedModels = trimmedModel.isEmpty
        ? _current.models
        : <String>{trimmedModel, ..._current.models}.toList();
    return _current.copyWith(
      protocol: _draftProtocol,
      endpoint: _draftEndpoint.trim(),
      apiKey: _draftApiKey.trim(),
      selectedModel: trimmedModel,
      models: updatedModels,
      thinkingLevel: _thinkingLevel,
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
    setState(() {
      _testingProviderId = target.id;
      _lastTestOk = null;
      _lastTestDetail = '';
    });

    final result = await probeOxProvider(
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
    });
  }

  Future<void> _openAddProviderSheet() async {
    await OxSheet.show<void>(
      context,
      title: '新增自定义服务商',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: '自定义 OpenAI'),
          TextEditingController(text: 'http://127.0.0.1:11434/v1'),
          TextEditingController(),
          TextEditingController(text: 'gpt-4.1-mini'),
        ],
        builder: (sheetCtx, ctrls) {
          final nameCtrl = ctrls[0];
          final endpointCtrl = ctrls[1];
          final keyCtrl = ctrls[2];
          final modelCtrl = ctrls[3];
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxTextField(
                label: '服务商名称',
                controller: nameCtrl,
                showClearButton: true,
              ),
              const SizedBox(height: 10),
              OxTextField(
                label: 'API Endpoint',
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

    return Scaffold(
      backgroundColor: c.canvas,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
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
                  AnimatedSize(
                    duration: OxMotionScope.of(context)
                        .scale(const Duration(milliseconds: 180)),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: (_testing || _lastTestOk != null)
                        ? Padding(
                            padding: EdgeInsets.only(bottom: sp.md),
                            child: _testing
                                ? const OxLoadingState(
                                    title: '连接测试中',
                                    stage: '校验端点与模型列表',
                                  )
                                : (_lastTestOk == true
                                    ? OxCard(
                                        highlighted: true,
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(_lastTestDetail),
                                            ),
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
                                            '核对 Endpoint 地址、端口与 API Key 是否正确，或切换其他服务商。',
                                        onRetry: _runTest,
                                      )),
                          )
                        : const SizedBox.shrink(),
                  ),
                  Text('服务商', style: t.typography.sectionTitle),
                  SizedBox(height: sp.sm),
                  Wrap(
                    spacing: sp.sm,
                    runSpacing: sp.sm,
                    children: [
                      ...List<Widget>.generate(providers.length, (i) {
                        return OxButton(
                          label: providers[i].name,
                          tone: i == _selectedProviderIndex
                              ? OxButtonTone.primary
                              : OxButtonTone.secondary,
                          onPressed: () {
                            setState(() {
                              _selectedProviderIndex = i;
                              _lastSaveOk = null;
                              _lastSaveDetail = '';
                              _lastTestOk = null;
                              _syncDraftFromSelected();
                            });
                            _store.setActiveProvider(providers[i].id);
                          },
                        );
                      }),
                      OxButton(
                        label: '+ 自定义',
                        tone: OxButtonTone.ghost,
                        onPressed: _openAddProviderSheet,
                      ),
                    ],
                  ),
                  SizedBox(height: sp.sectionGap),
                  _buildCapabilityFitCard(t),
                  SizedBox(height: sp.md),
                  _buildEndpointCard(t),
                  SizedBox(height: sp.md),
                  _buildAdvancedCard(t),
                  SizedBox(
                    height: OxKeyboardGeometry.of(context)
                        .scrollBottomPadding(sp.xl),
                  ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(OxThemeTokens t, {bool hasProviders = true}) {
    final c = t.colors;
    final sp = t.spacing;
    final inner = SizedBox(
      height: sp.topBarHeight,
      child: Row(
        children: [
          const OxTopBarBackAction(),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '模型与服务商',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  hasProviders ? '${_current.name} · $_draftModel' : '未配置服务商',
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (hasProviders) ...[
            OxButton(
              label: '保存',
              tone: OxButtonTone.primary,
              busy: _saving,
              onPressed: _saving
                  ? null
                  : () {
                      _saveCurrentProvider();
                    },
            ),
            SizedBox(width: sp.sm),
            OxButton(
              label: '测试连接',
              tone: OxButtonTone.secondary,
              onPressed: (_testingProviderId != null || _saving)
                  ? null
                  : _runTest,
            ),
          ],
        ],
      ),
    );

    if (t.glass.blurSigma > 0) {
      return OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: BorderRadius.zero,
        tintColor: c.glassTint,
        fallbackColor: c.surface,
        borderColor: c.glassBorder,
        borderWidth: t.glass.borderWidth,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.none,
        padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
        child: inner,
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: inner,
    );
  }

  Widget _buildCapabilityFitCard(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('当前模型能力支持', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.sm,
            children: [
              OxBadge(
                label: _current.supportsTools ? '工具调用 · 支持' : '工具调用 · 不支持',
                tone: _current.supportsTools
                    ? OxBadgeTone.success
                    : OxBadgeTone.warning,
              ),
              OxBadge(
                label: _current.supportsVision ? '视觉读图 · 支持' : '视觉读图 · 不支持',
                tone: _current.supportsVision
                    ? OxBadgeTone.success
                    : OxBadgeTone.neutral,
              ),
              OxBadge(
                label: _current.supportsThinking ? '深度思考 · 支持' : '深度思考 · 不支持',
                tone: _current.supportsThinking
                    ? OxBadgeTone.accent
                    : OxBadgeTone.neutral,
              ),
              OxBadge(
                label: _current.supportsLongContext ? '长上下文 · 支持' : '长上下文 · 受限',
                tone: _current.supportsLongContext
                    ? OxBadgeTone.success
                    : OxBadgeTone.warning,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEndpointCard(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      key: ValueKey<String>('provider_form_${_current.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('连接配置', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          Text('Protocol', style: t.typography.bodyMuted),
          SizedBox(height: sp.xs),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.sm,
            children: OxProviderRegistry.selectableProtocolIds.map((protoId) {
              return OxButton(
                label: OxProviderRegistry.displayNameOf(protoId),
                tone: _draftProtocol == protoId
                    ? OxButtonTone.primary
                    : OxButtonTone.secondary,
                onPressed: () => setState(() => _draftProtocol = protoId),
              );
            }).toList(),
          ),
          SizedBox(height: sp.sm),
          OxTextField(
            label: 'API Endpoint',
            controller: _endpointCtrl,
            mono: true,
            showClearButton: true,
            onChanged: (v) => _draftEndpoint = v,
          ),
          SizedBox(height: sp.sm),
          OxTextField(
            label: 'API Key',
            controller: _apiKeyCtrl,
            obscureText: true,
            onChanged: (v) => _draftApiKey = v,
          ),
          SizedBox(height: sp.sm),
          OxTextField(
            label: '默认模型 (model)',
            controller: _modelCtrl,
            mono: true,
            showClearButton: true,
            onChanged: (v) => _draftModel = v,
          ),
          if (_current.models.isNotEmpty) ...[
            SizedBox(height: sp.sm),
            Wrap(
              spacing: sp.sm,
              runSpacing: sp.sm,
              children: _current.models.map((m) {
                return OxButton(
                  label: m,
                  tone: _draftModel == m
                      ? OxButtonTone.primary
                      : OxButtonTone.ghost,
                  onPressed: () {
                    setState(() {
                      _draftModel = m;
                      _modelCtrl.text = m;
                    });
                    _saveCurrentProvider();
                  },
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAdvancedCard(OxThemeTokens t) {
    final sp = t.spacing;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('高级参数', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          Wrap(
            spacing: sp.sm,
            runSpacing: sp.sm,
            children: <String>['low', 'medium', 'high'].map((level) {
              return OxButton(
                label: '思考: $level',
                tone: _thinkingLevel == level
                    ? OxButtonTone.primary
                    : OxButtonTone.secondary,
                onPressed: () {
                  setState(() => _thinkingLevel = level);
                  _saveCurrentProvider();
                },
              );
            }).toList(),
          ),
          SizedBox(height: sp.sm),
          OxListTile(
            title: '请求超时',
            subtitle: '$_timeoutSec 秒',
            trailing: OxButton(
              label: _timeoutSec == 30 ? '改为 60s' : '改为 30s',
              tone: OxButtonTone.ghost,
              onPressed: () {
                setState(() => _timeoutSec = _timeoutSec == 30 ? 60 : 30);
                _saveCurrentProvider();
              },
            ),
          ),
          OxListTile(
            title: '失败重试次数',
            subtitle: '最多 $_maxRetries 次',
            trailing: OxButton(
              label: '+1',
              tone: OxButtonTone.ghost,
              onPressed: () {
                setState(() => _maxRetries = (_maxRetries + 1) % 4);
                _saveCurrentProvider();
              },
            ),
          ),
        ],
      ),
    );
  }
}
