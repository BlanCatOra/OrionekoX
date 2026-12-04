import 'dart:async' show unawaited;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/providers/ox_provider_model_info.dart';
import 'package:orionekox/core/services/providers/ox_provider_probe.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:orionekox/core/services/providers/ox_web_settings.dart';

import 'provider_web_settings.dart';

typedef _ProviderPreset = ({
  String id,
  String label,
  String name,
  String endpoint,
  String protocol,
});

Map<String, String> get _protocolOptions => {
  for (final id in OxProviderRegistry.selectableProtocolIds)
    id: OxProviderRegistry.shortDisplayNameOf(id),
};

double _scaledLineHeight(TextScaler scaler, TextStyle style) =>
    scaler.scale(style.fontSize ?? 16) * (style.height ?? 1.35);

double _minimumFieldsHeight(OxThemeTokens t, TextScaler scaler) => math.max(
  2 * t.components.buttonMinHeight,
  _scaledLineHeight(scaler, t.typography.body) +
      _scaledLineHeight(scaler, t.typography.label) +
      30,
);

void _revealField(
  FocusNode? focus, {
  ScrollController? owner,
  bool reserveCaretSpace = false,
}) {
  final field = focus?.context;
  if (field == null || !field.mounted) return;
  final position = Scrollable.maybeOf(field, axis: Axis.vertical)?.position;
  final target = field.findRenderObject();
  if (position == null ||
      (owner != null && !owner.positions.contains(position)) ||
      !position.hasContentDimensions ||
      position.viewportDimension <= 0 ||
      target is! RenderBox ||
      !target.hasSize) {
    return;
  }
  final viewport = RenderAbstractViewport.of(target);
  var bounds = target.paintBounds;
  if (reserveCaretSpace &&
      position.viewportDimension < 3 * kMinInteractiveDimension) {
    // 矮视口在开始输入前为光标和折叠选区拖柄留出空间。
    final editor = field.findAncestorStateOfType<EditableTextState>();
    if (editor != null) {
      final padding = editor.widget.scrollPadding;
      var bottom = padding.bottom;
      if (editor.widget.selectionControls case final controls?) {
        final lineHeight = editor.renderEditable.preferredLineHeight;
        final handleHeight = controls.getHandleSize(lineHeight).height;
        final anchor = controls.getHandleAnchor(
          TextSelectionHandleType.collapsed,
          lineHeight,
        );
        bottom = math.max(
          bottom,
          handleHeight / 2 -
              anchor.dy +
              math.max(handleHeight, kMinInteractiveDimension) / 2,
        );
      }
      final freeHeight = math.max(
        0.0,
        position.viewportDimension - bounds.height,
      );
      final top = math.min(padding.top, bottom + freeHeight);
      bottom = math.min(bottom, top + freeHeight);
      bounds = EdgeInsets.only(top: top, bottom: bottom).inflateRect(bounds);
    }
  }
  final leading = viewport.getOffsetToReveal(target, 0, rect: bounds).offset;
  final trailing = viewport.getOffsetToReveal(target, 1, rect: bounds).offset;
  final reveal = trailing <= leading
      ? position.pixels.clamp(trailing, leading)
      : (leading + trailing) / 2;
  final offset = reveal
      .clamp(position.minScrollExtent, position.maxScrollExtent)
      .toDouble();
  if ((offset - position.pixels).abs() > 0.01) position.jumpTo(offset);
}

class ProvidersPage extends StatefulWidget {
  const ProvidersPage({
    super.key,
    this.providersState,
    this.preferCustomEndpoint = false,
  });

  final OxAppProviders? providersState;
  final bool preferCustomEndpoint;

  static Future<String?> showAddProvider(
    BuildContext context, {
    required OxAppProviders providers,
    bool preferCustomEndpoint = false,
  }) {
    return OxSheet.showWithHeader<String>(
      context,
      title: '添加 Provider',
      bodyBuilder: (header) => _AddProviderForm(
        header: header,
        store: providers,
        preferCustomEndpoint: preferCustomEndpoint,
      ),
    );
  }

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
  int _maxTokens = 0;
  int? _contextTokens;
  double? _temperature;
  double? _topP;
  int? _topK;
  double? _presencePenalty;
  double? _frequencyPenalty;
  Map<String, OxProviderModelInfo> _modelCatalog = const {};
  final _capabilityDraft = <String, OxModelCapabilities>{};
  final _modelSettingsDraft = <String, OxProviderModelSettings>{};
  List<String>? _fetchedModels;

  void _cancelProbe() {
    _probe?.cancel();
    _probe = null;
  }

  void _clearCatalog() {
    _cancelProbe();
    _fetchedModels = null;
    _modelCatalog = const {};
    _lastTestOk = null;
    _lastTestDetail = '';
  }

  late int _timeoutSec;
  late int _maxRetries;
  bool _advancedOpen = false;
  OxWebSettings _web = oxAutoWeb;
  String _braveKey = '';
  String? _endpointErrorText;
  OxModelCapabilities _modelCaps = const OxModelCapabilities();

  final TextEditingController _endpointCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();
  final TextEditingController _maxTokensCtrl = TextEditingController();
  final TextEditingController _contextTokensCtrl = TextEditingController();
  final TextEditingController _timeoutCtrl = TextEditingController();
  final TextEditingController _retriesCtrl = TextEditingController();
  final ScrollController _formScroll = ScrollController();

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
    _maxTokensCtrl.dispose();
    _contextTokensCtrl.dispose();
    _timeoutCtrl.dispose();
    _retriesCtrl.dispose();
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

  OxProviderModelSettings get _modelDraft => OxProviderModelSettings(
    contextTokens: _contextTokens,
    maxTokens: _maxTokens,
    thinkingLevel: _thinkingLevel,
    temperature: _temperature,
    topP: _topP,
    topK: _topK,
    presencePenalty: _presencePenalty,
    frequencyPenalty: _frequencyPenalty,
  );

  bool get _hasUnsavedDraft {
    final base = _draftBase;
    if (base == null) return false;
    return _draftProtocol != base.protocol ||
        _draftEndpoint.trim() != base.endpoint.trim() ||
        _draftApiKey.trim() != base.apiKey.trim() ||
        _draftModel != base.selectedModel ||
        _web != base.webPreference ||
        _braveKey != base.braveSearchKey ||
        _timeoutSec != base.timeoutSec ||
        _maxRetries != base.maxRetries ||
        _fetchedModels != null ||
        !mapEquals(_capabilityDraft, base.modelCapabilities) ||
        _modelSettingsDraft.entries.any(
          (entry) => !mapEquals(
            entry.value.toJson(),
            _settingsFor(base, entry.key, base.modelSettings).toJson(),
          ),
        ) ||
        !mapEquals(
          _modelDraft.toJson(),
          _settingsFor(base, _draftModel, base.modelSettings).toJson(),
        );
  }

  OxProviderModelSettings _settingsFor(
    OxProviderConfig base,
    String model,
    Map<String, OxProviderModelSettings> settings,
  ) {
    return settings[model] ??
        (model != base.selectedModel
            ? const OxProviderModelSettings()
            : OxProviderModelSettings(
                maxTokens: base.maxTokens,
                thinkingLevel: base.effectiveReasoningEffort,
                temperature: base.temperature,
                topP: base.topP,
                topK: base.topK > 0 ? base.topK : null,
                presencePenalty: base.presencePenalty == 0
                    ? null
                    : base.presencePenalty,
                frequencyPenalty: base.frequencyPenalty == 0
                    ? null
                    : base.frequencyPenalty,
              ));
  }

  void _syncDraftFromSelected() {
    if (_visibleProviders.isEmpty) return;
    final base = _draftBase = _current;
    _endpointErrorText = null;
    _draftProtocol = base.protocol;
    _draftEndpoint = base.endpoint;
    _draftApiKey = base.apiKey;
    _draftModel = base.selectedModel;
    _web = base.webPreference;
    _braveKey = base.braveSearchKey;
    _clearCatalog();
    _modelCatalog = base.modelCatalog;
    _capabilityDraft
      ..clear()
      ..addAll(base.modelCapabilities);
    _modelSettingsDraft
      ..clear()
      ..addAll(base.modelSettings);
    _timeoutSec = base.timeoutSec;
    _maxRetries = base.maxRetries;
    _endpointCtrl.text = _draftEndpoint;
    _apiKeyCtrl.text = _draftApiKey;
    _timeoutCtrl.text = '$_timeoutSec';
    _retriesCtrl.text = '$_maxRetries';
    _readModelDraft();
  }

  void _syncModelCapabilities() {
    _modelCaps = _current
        .copyWith(
          modelCatalog: _modelCatalog,
          modelCapabilities: _capabilityDraft,
        )
        .capabilitiesForModel(_draftModel);
  }

  void _readModelDraft() {
    final settings = _settingsFor(_current, _draftModel, _modelSettingsDraft);
    _syncModelCapabilities();
    _thinkingLevel = settings.thinkingLevel;
    _maxTokens = settings.maxTokens;
    _contextTokens = settings.contextTokens;
    _temperature = settings.temperature;
    _topP = settings.topP;
    _topK = settings.topK;
    _presencePenalty = settings.presencePenalty;
    _frequencyPenalty = settings.frequencyPenalty;
    _maxTokensCtrl.text = _maxTokens == 0 ? '' : '$_maxTokens';
    _contextTokensCtrl.text = _contextTokens?.toString() ?? '';
  }

  void _chooseModel(String model) {
    if (model == _draftModel) return;
    setState(() {
      if (_draftModel.isNotEmpty) {
        _modelSettingsDraft[_draftModel] = _modelDraft;
      }
      _draftModel = model;
      _readModelDraft();
    });
  }

  bool get _sameEndpoint =>
      _current.endpoint.trim() == _draftEndpoint.trim() &&
      _current.protocol == _draftProtocol &&
      _current.apiKey.trim() == _draftApiKey.trim();

  List<String> get _selectableModels => <String>{
    if (_draftModel.isNotEmpty) _draftModel,
    ...?_fetchedModels,
    if (_fetchedModels == null && _sameEndpoint) ..._current.models,
  }.toList();

  OxProviderConfig _draftProvider() {
    return _current.copyWith(
      protocol: _draftProtocol,
      endpoint: _draftEndpoint.trim(),
      apiKey: _draftApiKey.trim(),
      selectedModel: _draftModel,
      models: _selectableModels,
      userAdded: true,
      supportsTools: _modelCaps.supportsTools,
      supportsVision: _modelCaps.supportsVision,
      supportsThinking: _modelCaps.supportsThinking,
      supportsLongContext: _modelCaps.supportsLongContext,
      modelCatalog: _modelCatalog,
      webSettings: _web,
      braveSearchKey: _braveKey,
      modelCapabilities: Map.of(_capabilityDraft),
      modelSettings: {
        ..._modelSettingsDraft,
        if (_draftModel.isNotEmpty) _draftModel: _modelDraft,
      },
      timeoutSec: _timeoutSec,
      maxRetries: _maxRetries,
    );
  }

  Future<bool> _saveCurrentProvider({bool unfocus = true}) async {
    if (_saving || _visibleProviders.isEmpty) return false;
    final updated = _draftProvider();
    if (unfocus) FocusManager.instance.primaryFocus?.unfocus();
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
        _timeoutCtrl.text = '$_timeoutSec';
        _retriesCtrl.text = '$_maxRetries';
        _fetchedModels = null;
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
        (!trimmedEp.startsWith('http://') &&
            !trimmedEp.startsWith('https://'))) {
      setState(() {
        _endpointErrorText = '请填写以 https:// 或 http:// 开头的有效 Base URL';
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
        _modelCatalog = result.modelInfo;
        _fetchedModels = result.models;
        _syncModelCapabilities();
      }
    });
  }

  Future<void> _deleteCurrentProvider() async {
    if (_saving || _visibleProviders.isEmpty) return;
    final target = _current;
    final confirmed = await OxDialog.confirm(
      context,
      title: '删除 Provider',
      message: _store.providerRemovalMessage(target),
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
        _selectedProviderIndex = _selectedProviderIndex.clamp(
          0,
          remaining.length - 1,
        );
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
      if (!mounted || save == null || _draftProviderId != original) {
        return false;
      }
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
    FocusManager.instance.primaryFocus?.unfocus();
    final providerId = await ProvidersPage.showAddProvider(
      context,
      providers: _store,
      preferCustomEndpoint: widget.preferCustomEndpoint,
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
              final topBarHeight =
                  t.spacing.topBarHeight + MediaQuery.paddingOf(context).top;
              final actionHeight =
                  t.components.buttonMinHeight + 2 * (t.spacing.sm + 2) + 1;
              final minimumBody = _minimumFieldsHeight(
                t,
                MediaQuery.textScalerOf(context),
              );
              final inlineActions =
                  keyboardVisible &&
                  constraints.maxHeight <
                      topBarHeight + actionHeight + minimumBody;
              if (keyboardVisible && hasProviders) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  final focus = FocusManager.instance.primaryFocus;
                  if (focus?.context
                          ?.findAncestorWidgetOfExactType<EditableText>() !=
                      null) {
                    _revealField(focus, owner: _formScroll);
                  }
                });
              }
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
    final testFeedback = _lastTestOk != null;
    final credentialError = _store.lastCredentialError;
    final showCredentialError =
        credentialError != null &&
        credentialError.isNotEmpty &&
        (_lastSaveOk != false || credentialError != _lastSaveDetail);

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
          if (showCredentialError)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: OxErrorState(
                whatHappened: credentialError,
                howToFix: '请检查设备锁屏与密钥库状态，重新保存后即可恢复加密存储。',
                onRetry: _store.clearCredentialError,
              ),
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
          OxSelectField(
            label: 'Provider',
            options: {
              for (final provider in providers) provider.id: provider.name,
            },
            value: _current.id,
            searchHint: providers.length > 6 ? '搜索 Provider' : null,
            onChanged: _saving ? null : _selectProvider,
          ),
          const SizedBox(height: 16),
          _buildEndpointCard(t),
          const SizedBox(height: 16),
          _buildProtocolAndAdvancedCard(t),
          if (inlineActions) ...[SizedBox(height: sp.md), _buildEditActions(t)],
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
      child: _buildEditActions(t),
    );
  }

  Widget _buildEditActions(OxThemeTokens t) {
    final ok = _lastSaveOk;
    final showResult = ok != null && (!ok || !_hasUnsavedDraft);
    final color = ok == true ? t.colors.statusSuccess : t.colors.statusError;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        OxAnimatedSize(
          duration: OxMotionScope.of(context).scale(OxMotionSpec.enterDuration),
          curve: OxMotionSpec.enterCurve,
          alignment: Alignment.bottomCenter,
          child: showResult
              ? Padding(
                  padding: EdgeInsets.only(bottom: t.spacing.xs),
                  child: Semantics(
                    liveRegion: true,
                    child: Row(
                      children: [
                        Icon(
                          ok == true
                              ? Icons.check_circle_outline
                              : Icons.error_outline,
                          size: t.components.iconSm,
                          color: color,
                        ),
                        SizedBox(width: t.spacing.xs),
                        Expanded(
                          child: Text(
                            _lastSaveDetail,
                            style: t.typography.bodyMuted.copyWith(color: color),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        OxButton(
          label: '保存',
          expanded: true,
          busy: _saving,
          onPressed: _saving ? null : _saveCurrentProvider,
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

  Widget _buildEndpointCard(OxThemeTokens t) {
    final sp = t.spacing;
    final testing = _probe != null;
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OxTextField(
            label: 'Base URL',
            hint: 'https://api.example.com/v1',
            controller: _endpointCtrl,
            mono: true,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            showClearButton: true,
            errorText: _endpointErrorText,
            onChanged: (value) => setState(() {
              if (_draftEndpoint.trim() != value.trim()) _clearCatalog();
              _draftEndpoint = value;
              _endpointErrorText = null;
            }),
          ),
          SizedBox(height: sp.md),
          OxTextField(
            label: 'API Key',
            controller: _apiKeyCtrl,
            mono: true,
            obscureText: true,
            onChanged: (value) => setState(() {
              if (_draftApiKey.trim() != value.trim()) _clearCatalog();
              _draftApiKey = value;
            }),
          ),
          SizedBox(height: sp.md),
          OxSelectField(
            label: '协议',
            options: _protocolOptions,
            value: _draftProtocol,
            onChanged: _saving
                ? null
                : (value) => setState(() {
                    _clearCatalog();
                    _draftProtocol = value;
                    _syncModelCapabilities();
                  }),
          ),
          SizedBox(height: sp.lg),
          OxSelectField(
            key: ValueKey(_current.id),
            label: '默认模型',
            value: _draftModel,
            options: {
              for (final model in _selectableModels)
                model: _modelCatalog[model]?.name ?? model,
            },
            searchHint: '搜索模型',
            showIdentifiers: true,
            onChanged: _saving ? null : _chooseModel,
          ),
          SizedBox(height: sp.sm),
          Row(
            children: [
              Expanded(
                child: OxButton(
                  label: testing ? '取消测试' : '测试连接',
                  tone: OxButtonTone.secondary,
                  onPressed: _saving
                      ? null
                      : testing
                      ? () => setState(_cancelProbe)
                      : _runTest,
                ),
              ),
              SizedBox(width: sp.sm),
              Expanded(
                child: OxButton(
                  label: '手动添加',
                  tone: OxButtonTone.ghost,
                  onPressed: _saving
                      ? null
                      : () async {
                          final id = await OxDialog.prompt(
                            context,
                            title: '添加模型',
                            label: '模型 ID',
                          );
                          if (mounted && id != null && id.isNotEmpty) {
                            _chooseModel(id);
                          }
                        },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildToggleSliderParam({
    required String label,
    required double? value,
    required double initial,
    required double min,
    required double max,
    required ValueChanged<double?> onChanged,
    String Function(double)? format,
  }) {
    final t = OxThemeScope.of(context);
    final enabled = value != null;
    var preview = value ?? initial;
    return Column(
      key: ValueKey(label),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxListTile(
          title: label,
          horizontalPadding: 0,
          showDivider: false,
          trailing: OxSwitch(
            value: enabled,
            semanticLabel: '自定义 $label',
            onChanged: _saving
                ? null
                : (next) => onChanged(next ? initial : null),
          ),
        ),
        OxCollapsible(
          expanded: enabled,
          child: ExcludeFocus(
            excluding: !enabled,
            child: ExcludeSemantics(
              excluding: !enabled,
              child: IgnorePointer(
                ignoring: !enabled,
                child: Padding(
                  padding: EdgeInsets.only(bottom: t.spacing.xs),
                  child: StatefulBuilder(
                    builder: (_, update) => OxParameterSlider(
                      label: label,
                      value: preview,
                      min: min,
                      max: max,
                      formatValue: format ?? (n) => n.toStringAsFixed(2),
                      onChanged: (next) => update(() => preview = next),
                      onChangeEnd: (next) {
                        if (enabled && !_saving) onChanged(next);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildProtocolAndAdvancedCard(OxThemeTokens t) {
    final sp = t.spacing;
    final c = t.colors;
    final catalog = _modelCatalog[_draftModel];
    final levelOptions = <String, String>{
      'auto': '上游默认',
      if (_modelCaps.supportsThinking)
        for (final level in _modelCaps.supportedThinkingLevels)
          if (level != 'auto') level: level,
      if (_thinkingLevel != 'auto') _thinkingLevel: _thinkingLevel,
    };

    Widget limit(
      String label,
      String hint,
      TextEditingController controller,
      ValueChanged<String> update,
    ) {
      return OxTextField(
        label: label,
        hint: hint,
        controller: controller,
        mono: true,
        showClearButton: true,
        keyboardType: TextInputType.number,
        onChanged: (value) => setState(() => update(value)),
      );
    }

    Widget pair(Widget first, Widget second) => LayoutBuilder(
      builder: (context, constraints) {
        final glyphWidth = MediaQuery.textScalerOf(context)
            .scale(t.typography.label.fontSize ?? 12);
        final requiredWidth = 2 * (glyphWidth * 9 + sp.md * 2) + sp.sm;
        if (constraints.maxWidth < requiredWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: sp.sm,
            children: [first, second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: sp.sm,
          children: [
            Expanded(child: first),
            Expanded(child: second),
          ],
        );
      },
    );

    Widget capability(String label, bool active, OxModelCapabilities next) {
      return OxListTile(
        title: label,
        horizontalPadding: 0,
        showDivider: false,
        trailing: OxSwitch(
          value: active,
          semanticLabel: label,
          onChanged: _saving || _draftModel.isEmpty
              ? null
              : (_) => setState(() {
                  _capabilityDraft[_draftModel] = next;
                  _modelCaps = next;
                }),
        ),
      );
    }

    return OxCard(
      padding: EdgeInsets.zero,
      child: OxElasticAccordion(
        title: '协议与高级参数',
        expanded: _advancedOpen,
        titleStyle: t.typography.cardTitle,
        chevronColor: c.contentSecondary,
        dividerColor: c.borderSubtle,
        headerPadding: EdgeInsets.symmetric(
          horizontal: sp.cardPadding,
          vertical: sp.md,
        ),
        bodyPadding: EdgeInsets.fromLTRB(
          sp.cardPadding,
          sp.sm,
          sp.cardPadding,
          sp.md,
        ),
        onToggle: () => setState(() => _advancedOpen = !_advancedOpen),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            pair(
              limit(
                '上下文容量',
                catalog?.contextTokens?.toString() ?? '未提供',
                _contextTokensCtrl,
                (value) {
                  final count = int.tryParse(value);
                  _contextTokens = count != null && count > 0 ? count : null;
                },
              ),
              limit(
                '最大输出',
                catalog?.outputTokens?.toString() ?? '上游默认',
                _maxTokensCtrl,
                (value) {
                  final count = int.tryParse(value);
                  _maxTokens = count != null && count > 0 ? count : 0;
                },
              ),
            ),
            SizedBox(height: sp.lg),
            Text('模型能力', style: t.typography.label),
            capability(
              'Tools',
              _modelCaps.supportsTools,
              _modelCaps.copyWith(supportsTools: !_modelCaps.supportsTools),
            ),
            capability(
              'Vision',
              _modelCaps.supportsVision,
              _modelCaps.copyWith(supportsVision: !_modelCaps.supportsVision),
            ),
            capability(
              'Thinking',
              _modelCaps.supportsThinking,
              _modelCaps.copyWith(
                supportsThinking: !_modelCaps.supportsThinking,
                supportedThinkingLevels:
                    _modelCaps.supportedThinkingLevels.length > 1
                    ? _modelCaps.supportedThinkingLevels
                    : const ['auto', 'none', 'low', 'medium', 'high'],
              ),
            ),
            if (_capabilityDraft.containsKey(_draftModel))
              OxListTile(
                title: '恢复自动识别',
                horizontalPadding: 0,
                showDivider: false,
                trailing: Icon(
                  Icons.restart_alt_rounded,
                  color: c.contentSecondary,
                ),
                onTap: _saving
                    ? null
                    : () => setState(() {
                        _capabilityDraft.remove(_draftModel);
                        _syncModelCapabilities();
                      }),
              ),
            if (_modelCaps.supportsThinking) ...[
              SizedBox(height: sp.sm),
              OxSelectField(
                label: 'Thinking Effort',
                value: _thinkingLevel,
                options: levelOptions,
                onChanged: _saving
                    ? null
                    : (level) => setState(() => _thinkingLevel = level),
              ),
            ],
            SizedBox(height: sp.lg),
            Divider(height: 1, color: c.borderSubtle),
            SizedBox(height: sp.sm),
            _buildToggleSliderParam(
              label: 'Temperature',
              value: _temperature,
              initial: 0.7,
              min: 0,
              max: _draftProtocol == 'anthropic' ? 1 : 2,
              onChanged: (value) => setState(() => _temperature = value),
            ),
            _buildToggleSliderParam(
              label: 'Top P',
              value: _topP,
              initial: 0.95,
              min: 0,
              max: 1,
              onChanged: (value) => setState(() => _topP = value),
            ),
            if (_draftProtocol == 'anthropic' || _draftProtocol == 'gemini')
              _buildToggleSliderParam(
                label: 'Top K',
                value: _topK?.toDouble(),
                initial: 40,
                min: 1,
                max: 200,
                format: (value) => '${value.round()}',
                onChanged: (value) => setState(() => _topK = value?.round()),
              ),
            if (_draftProtocol == 'openai') ...[
              _buildToggleSliderParam(
                label: 'Presence Penalty',
                value: _presencePenalty,
                initial: 0,
                min: -2,
                max: 2,
                onChanged: (value) => setState(() => _presencePenalty = value),
              ),
              _buildToggleSliderParam(
                label: 'Frequency Penalty',
                value: _frequencyPenalty,
                initial: 0,
                min: -2,
                max: 2,
                onChanged: (value) => setState(() => _frequencyPenalty = value),
              ),
            ],
            SizedBox(height: sp.lg),
            pair(
              limit('请求超时（秒）', '30', _timeoutCtrl, (value) {
                _timeoutSec = int.tryParse(value)?.clamp(5, 600) ?? 30;
              }),
              limit('失败重试次数', '2', _retriesCtrl, (value) {
                _maxRetries = int.tryParse(value)?.clamp(0, 20) ?? 2;
              }),
            ),
            SizedBox(height: sp.lg),
            OxListTile(
              title: '联网服务',
              subtitle: describeWebSettings(
                _web, _draftEndpoint, hasBraveKey: oxBraveKeyValid(_braveKey),
              ),
              subtitleMaxLines: null,
              horizontalPadding: 0,
              showDivider: false,
              showChevron: true,
              onTap: _saving ? null : () async {
                final provider = _draftProviderId;
                final endpoint = _draftEndpoint;
                final choice = await pickWebSettings(
                  context, _web, endpoint, braveKey: _braveKey, chatKey: _draftApiKey,
                );
                if (!mounted || choice == null || _saving ||
                    provider != _draftProviderId || endpoint != _draftEndpoint) return;
                setState(() {
                  _web = choice.settings;
                  _braveKey = choice.braveKey;
                });
              },
            ),
            if (_draftApiKey.trim().isNotEmpty &&
                oxOfficialWebBase(_draftEndpoint) &&
                _draftProviderId != null &&
                _store.providers.any((p) => p.id == _draftProviderId))
              OxListTile(
                title: '作为共享工具来源',
                subtitle: _store.sharedToolProviderId == _draftProviderId &&
                        _store.sharedToolCapabilities.isNotEmpty
                    ? '已开启 ${_store.sharedToolCapabilities.length} 项共享工具能力'
                    : '关闭（启用后其他模型可调用此 DeepSeek 账号的工具接口）',
                subtitleMaxLines: 2,
                horizontalPadding: 0,
                showDivider: false,
                showChevron: true,
                onTap: _saving
                    ? null
                    : () => _pickSharedToolCapabilities(
                        context,
                        _draftProviderId!,
                      ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickSharedToolCapabilities(
    BuildContext context,
    String providerId,
  ) async {
    const items = <(String, String)>[
      ('web_search', '网页搜索'),
      ('web_fetch', '网页读取'),
      ('ocr', '图片 OCR'),
      ('stt', '语音识别（STT）'),
      ('tts', '语音合成（TTS）'),
    ];
    final providers = _store;
    var active = providers.sharedToolProviderId == providerId;
    var selected = active
        ? Set<String>.of(providers.sharedToolCapabilities)
        : Set<String>.of(OxAppProviders.sharedDeepSeekCapabilities);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        final t = OxThemeScope.of(sheetContext);
        final sp = t.spacing;
        return StatefulBuilder(
          builder: (ctx, setSheetState) => SafeArea(
            child: Padding(
              padding: EdgeInsets.all(sp.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('作为共享工具来源', style: t.typography.sectionTitle),
                  SizedBox(height: sp.xs),
                  Text(
                    '启用后，其他模型调用对应工具时会消耗此 DeepSeek 账号余额，并向 DeepSeek 发送搜索词、网页地址、图片或音频；默认关闭。',
                    style: t.typography.bodyMuted,
                  ),
                  SizedBox(height: sp.sm),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('启用共享工具服务', style: t.typography.cardTitle),
                    value: active,
                    onChanged: (value) => setSheetState(() {
                      active = value;
                      if (value && selected.isEmpty) {
                        selected = Set<String>.of(
                          OxAppProviders.sharedDeepSeekCapabilities,
                        );
                      }
                    }),
                  ),
                  if (active)
                    for (final item in items)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(item.$2, style: t.typography.body),
                        value: selected.contains(item.$1),
                        onChanged: (enabled) => setSheetState(() {
                          if (enabled) {
                            selected.add(item.$1);
                          } else {
                            selected.remove(item.$1);
                          }
                        }),
                      ),
                  SizedBox(height: sp.md),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OxButton(
                        label: '取消',
                        tone: OxButtonTone.ghost,
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                      SizedBox(width: sp.sm),
                      OxButton(
                        label: '保存',
                        tone: OxButtonTone.primary,
                        onPressed: () {
                          providers.setSharedToolProvider(
                            providerId: active ? providerId : '',
                            capabilities: active ? selected : const {},
                          );
                          Navigator.of(ctx).pop();
                          if (mounted) setState(() {});
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AddProviderForm extends StatefulWidget {
  const _AddProviderForm({
    required this.header,
    required this.store,
    required this.preferCustomEndpoint,
  });

  final Widget header;
  final OxAppProviders store;
  final bool preferCustomEndpoint;

  @override
  State<_AddProviderForm> createState() => _AddProviderFormState();
}

typedef _PresetDraft = ({
  String name,
  String endpoint,
  String apiKey,
  String protocol,
  String model,
  OxProviderProbeResult? catalog,
});

class _AddProviderFormState extends State<_AddProviderForm> {
  static const _presets = <_ProviderPreset>[
    (
      id: 'deepseek',
      label: 'DeepSeek',
      name: 'DeepSeek',
      endpoint: 'https://api.deepseek.com/v1',
      protocol: 'openai',
    ),
    (
      id: 'openrouter',
      label: 'OpenRouter',
      name: 'OpenRouter',
      endpoint: 'https://openrouter.ai/api/v1',
      protocol: 'openai',
    ),
    (
      id: 'opencode_zen',
      label: 'OpenCode Zen',
      name: 'OpenCode Zen',
      endpoint: 'https://opencode.ai/zen/v1',
      protocol: 'openai',
    ),
    (
      id: 'xai',
      label: 'xAI',
      name: 'xAI',
      endpoint: 'https://api.x.ai/v1',
      protocol: 'openai',
    ),
    (
      id: 'kimi_code',
      label: 'Kimi Code',
      name: 'Kimi Code',
      endpoint: 'https://api.kimi.com/coding/v1',
      protocol: 'openai',
    ),
    (
      id: 'zcode_glm',
      label: 'Z.ai (GLM)',
      name: 'Z.ai (GLM)',
      endpoint: 'https://api.z.ai/api/paas/v4',
      protocol: 'openai',
    ),
    (
      id: 'openai_responses',
      label: 'OpenAI',
      name: 'OpenAI',
      endpoint: 'https://api.openai.com/v1',
      protocol: 'openai-responses',
    ),
    (
      id: 'anthropic',
      label: 'Anthropic',
      name: 'Anthropic',
      endpoint: 'https://api.anthropic.com/v1',
      protocol: 'anthropic',
    ),
    (
      id: 'gemini',
      label: 'Gemini',
      name: 'Gemini',
      endpoint: 'https://generativelanguage.googleapis.com/v1beta',
      protocol: 'gemini',
    ),
    (
      id: 'ollama_local',
      label: 'Ollama',
      name: 'Ollama',
      endpoint: 'http://127.0.0.1:11434/v1',
      protocol: 'openai',
    ),
    (
      id: '',
      label: '自定义',
      name: '',
      endpoint: '',
      protocol: OxProviderRegistry.newProviderProtocolId,
    ),
  ];

  final _drafts = <String, _PresetDraft>{};
  late _ProviderPreset _preset;
  late String _protocol;
  final _name = TextEditingController();
  final _endpoint = TextEditingController();
  final _key = TextEditingController();
  final _nameFocus = FocusNode();
  final _endpointFocus = FocusNode();
  final _keyFocus = FocusNode();
  final _modelControls = GlobalKey();
  String _model = '';
  String? _nameError;
  String? _endpointError;
  String? _modelError;
  String? _saveError;
  bool _saving = false;
  bool _focusRevealPending = false;
  OxProviderProbe? _probe;
  OxProviderProbeResult? _catalog;

  OxProviderConfig? get _presetConfig => widget.store.visibleProviders
      .where((configuration) => configuration.id == _preset.id)
      .firstOrNull;

  OxProviderConfig? get _savedConnection {
    final current = _presetConfig;
    return current != null &&
            current.endpoint.trim() == _endpoint.text.trim() &&
            current.protocol == _protocol
        ? current
        : null;
  }

  String get _apiKey => _key.text.trim().isNotEmpty
      ? _key.text.trim()
      : (_savedConnection?.apiKey ?? '');

  List<String> get _models => <String>{
    if (_model.isNotEmpty) _model,
    if (_catalog?.ok == true)
      ..._catalog!.models
    else
      ...?_savedConnection?.models,
  }.toList();

  @override
  void initState() {
    super.initState();
    for (final focus in [_nameFocus, _endpointFocus, _keyFocus]) {
      focus.addListener(_revealFocusedField);
    }
    _applyPreset(
      _presets.firstWhere(
        (preset) =>
            preset.id ==
            (widget.preferCustomEndpoint ? '' : 'openai_responses'),
      ),
    );
  }

  @override
  void dispose() {
    _probe?.cancel();
    _drafts.clear();
    _key.clear();
    _name.dispose();
    _endpoint.dispose();
    _key.dispose();
    _nameFocus.dispose();
    _endpointFocus.dispose();
    _keyFocus.dispose();
    super.dispose();
  }

  void _clearCatalog() {
    _probe?.cancel();
    _probe = null;
    _catalog = null;
    _saveError = null;
  }

  void _applyPreset(_ProviderPreset next) {
    _clearCatalog();
    _preset = next;
    final draft = _drafts.remove(next.id);
    final saved = _presetConfig;
    _name.text = draft?.name ?? saved?.name ?? next.name;
    _endpoint.text = draft?.endpoint ?? saved?.endpoint ?? next.endpoint;
    _protocol = draft?.protocol ?? saved?.protocol ?? next.protocol;
    _model = draft?.model ?? saved?.selectedModel ?? '';
    _key.text = draft?.apiKey ?? '';
    _catalog = draft?.catalog;
    _nameError = null;
    _endpointError = null;
    _modelError = null;
  }

  void _selectPreset(String id) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _drafts[_preset.id] = (
        name: _name.text,
        endpoint: _endpoint.text,
        apiKey: _key.text,
        protocol: _protocol,
        model: _model,
        catalog: _catalog?.ok == true ? _catalog : null,
      );
      _applyPreset(_presets.firstWhere((preset) => preset.id == id));
    });
  }

  bool _validEndpoint() {
    final endpoint = _endpoint.text.trim();
    try {
      OxProviderProtocol.parseHttpUri(endpoint, endpoint);
      return true;
    } on FormatException {
      setState(() => _endpointError = '请输入 http:// 或 https:// 地址。');
      _endpointFocus.requestFocus();
      return false;
    }
  }

  Future<void> _loadModels() async {
    if (_saving || _probe != null || !_validEndpoint()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final saved = _savedConnection;
    final probe = OxProviderProbe();
    setState(() {
      _probe = probe;
      _catalog = null;
      _endpointError = null;
    });
    final result = await probe.run(
      protocolId: _protocol,
      endpoint: _endpoint.text.trim(),
      apiKey: _apiKey,
      authType: saved?.authType ?? '',
      authHeaderName: saved?.authHeaderName ?? '',
      customHeaders: saved?.customHeaders ?? const {},
      timeout: Duration(seconds: saved?.timeoutSec ?? 30),
    );
    if (!mounted || !identical(_probe, probe)) return;
    setState(() {
      _probe = null;
      _catalog = result;
    });
    if (result.ok && result.models.isNotEmpty) {
      _revealModelControls();
    }
  }

  void _revealModelControls() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _nameFocus.hasFocus ||
          _endpointFocus.hasFocus ||
          _keyFocus.hasFocus) {
        return;
      }
      if (_modelControls.currentContext case final controls?) {
        unawaited(Scrollable.ensureVisible(
          controls,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: OxMotionScope.of(context).scale(OxMotionSpec.enterDuration),
          curve: OxMotionSpec.enterCurve,
        ));
      }
    });
  }

  void _revealFocusedField() {
    if (_focusRevealPending) return;
    _focusRevealPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusRevealPending = false;
      if (!mounted) return;
      final focus = FocusManager.instance.primaryFocus;
      if (focus != _nameFocus &&
          focus != _endpointFocus &&
          focus != _keyFocus) {
        return;
      }
      _revealField(focus, reserveCaretSpace: true);
    });
  }

  Future<void> _addModelId() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final value = await OxDialog.prompt(context, title: '添加模型', label: '模型 ID');
    if (mounted && value != null && value.isNotEmpty) {
      setState(() {
        _model = value;
        _modelError = null;
      });
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = '请填写名称。');
      _nameFocus.requestFocus();
      return;
    }
    if (!_validEndpoint()) return;
    if (_model.isEmpty) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _modelError = '请选择或填写模型。');
      _revealModelControls();
      return;
    }

    final id = _preset.id.isNotEmpty
        ? _preset.id
        : 'custom_${DateTime.now().microsecondsSinceEpoch}';
    final saved = _savedConnection;
    final models = _models;
    final endpoint = _endpoint.text.trim();
    final catalog = _catalog;
    final modelInfo = catalog?.ok == true
        ? catalog!.modelInfo
        : saved?.modelCatalog;
    final config =
        (saved ??
                OxProviderConfig(
                  id: id,
                  name: name,
                  endpoint: endpoint,
                  models: models,
                  selectedModel: _model,
                  isCustom: _preset.id.isEmpty || _preset.id == 'ollama_local',
                  supportsVision: OxModelCapabilities.inferForModel(_model)
                      .supportsVision,
                ))
            .copyWith(
              name: name,
              endpoint: endpoint,
              models: models,
              selectedModel: _model,
              protocol: _protocol,
              apiKey: _apiKey,
              modelCatalog: modelInfo,
              userAdded: true,
            );

    FocusManager.instance.primaryFocus?.unfocus();
    _probe?.cancel();
    setState(() {
      _probe = null;
      _saving = true;
      _saveError = null;
    });
    final ok = await widget.store.saveProvider(config);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(id);
    } else {
      setState(() {
        _saving = false;
        _saveError = widget.store.lastCredentialError ?? '保存失败，请重试。';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final catalog = _catalog;
    final modelInfo =
        catalog?.modelInfo ?? _savedConnection?.modelCatalog ?? const {};
    final modelOptions = {
      for (final id in _models) id: modelInfo[id]?.name ?? id,
    };
    final error = _modelError ?? _saveError;
    final feedback =
        error ?? catalog?.detail ?? (_probe == null ? null : '正在读取模型');
    final fields = Column(
      // 切换预设时重置密钥显示状态和输入框的撤销历史。
      key: ValueKey(_preset.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxSelectField(
          label: 'Provider',
          options: {for (final preset in _presets) preset.id: preset.label},
          value: _preset.id,
          searchHint: '搜索 Provider',
          onChanged: _saving ? null : _selectPreset,
        ),
        SizedBox(height: sp.md),
        OxTextField(
          label: '名称',
          controller: _name,
          focusNode: _nameFocus,
          enabled: !_saving,
          textInputAction: TextInputAction.next,
          errorText: _nameError,
          onChanged: (_) {
            if (_nameError != null) {
              setState(() => _nameError = null);
            }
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
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.next,
          errorText: _endpointError,
          onChanged: (_) => setState(() {
            _clearCatalog();
            _endpointError = null;
          }),
        ),
        SizedBox(height: sp.sm),
        OxTextField(
          label: 'API Key',
          hint: _savedConnection?.apiKey.isNotEmpty == true ? '已加密保存' : null,
          controller: _key,
          focusNode: _keyFocus,
          enabled: !_saving,
          obscureText: true,
          onChanged: (_) => setState(_clearCatalog),
        ),
        SizedBox(height: sp.md),
        OxSelectField(
          label: '协议',
          options: _protocolOptions,
          value: _protocol,
          onChanged: _saving
              ? null
              : (protocol) => setState(() {
                  _clearCatalog();
                  _protocol = protocol;
                }),
        ),
        SizedBox(height: sp.md),
        OxButton(
          label: _probe == null ? '测试连接' : '取消测试',
          tone: OxButtonTone.secondary,
          expanded: true,
          onPressed: _saving
              ? null
              : _probe == null
              ? _loadModels
              : () => setState(_clearCatalog),
        ),
        if (modelOptions.isNotEmpty) ...[
          SizedBox(height: sp.md),
          OxSelectField(
            label: '默认模型',
            value: _model,
            options: modelOptions,
            placeholder: '选择模型',
            showIdentifiers: true,
            searchHint: '搜索模型',
            onChanged: _saving
                ? null
                : (value) => setState(() {
                    _model = value;
                    _modelError = null;
                  }),
          ),
        ],
        Align(
          key: _modelControls,
          alignment: AlignmentDirectional.centerStart,
          child: OxButton(
            label: '手动添加',
            tone: OxButtonTone.ghost,
            onPressed: _saving ? null : _addModelId,
          ),
        ),
      ],
    );
    final footer = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 1, color: t.colors.borderSubtle),
        if (feedback != null)
          Padding(
            padding: EdgeInsets.only(top: sp.sm),
            child: Semantics(
              liveRegion: true,
              child: Text(
                feedback,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: t.typography.bodyMuted.copyWith(
                  color: error != null || catalog?.ok == false
                      ? t.colors.statusError
                      : catalog?.ok == true
                      ? t.colors.statusSuccess
                      : t.colors.contentSecondary,
                ),
              ),
            ),
          ),
        SizedBox(height: sp.sm),
        OxButton(
          label: _presetConfig == null ? '添加并启用' : '更新并启用',
          expanded: true,
          busy: _saving,
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
    final scaler = MediaQuery.textScalerOf(context);
    double lineHeight(TextStyle style) => _scaledLineHeight(scaler, style);
    final minimumControlHeight = t.components.buttonMinHeight;
    // 固定区按两行标题、三行反馈预留空间，表单正文至少保留一个完整字段。
    final fieldsReserve = _minimumFieldsHeight(t, scaler);
    final headerReserve =
        sp.md +
        16.5 +
        math.max(
          minimumControlHeight,
          2 * lineHeight(t.typography.sectionTitle),
        );
    final footerReserve =
        1 +
        sp.sm +
        math.max(minimumControlHeight, lineHeight(t.typography.body) + 20) +
        (feedback == null ? 0 : sp.sm + 3 * lineHeight(t.typography.bodyMuted));

    return PopScope(
      canPop: !_saving,
      child: FocusTraversalGroup(
        policy: WidgetOrderTraversalPolicy(),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final keepHeader =
                constraints.maxHeight >= fieldsReserve + headerReserve;
            final keepFooter =
                constraints.maxHeight >=
                fieldsReserve + headerReserve + footerReserve;
            _revealFocusedField();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (keepHeader) widget.header,
                Expanded(
                  key: const ValueKey('add-provider-scroll'),
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!keepHeader) widget.header,
                        Padding(
                          key: const ValueKey('add-provider-fields'),
                          padding: EdgeInsets.only(bottom: sp.sm),
                          child: fields,
                        ),
                        if (!keepFooter) footer,
                      ],
                    ),
                  ),
                ),
                if (keepFooter) footer,
              ],
            );
          },
        ),
      ),
    );
  }
}
