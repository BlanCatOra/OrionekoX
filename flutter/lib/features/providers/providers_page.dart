import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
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
  bool _testing = false;
  bool? _lastTestOk;
  String _lastTestDetail = '';

  late String _draftEndpoint;
  late String _draftApiKey;
  late String _draftModel;
  late String _thinkingLevel;
  late int _timeoutSec;
  late int _maxRetries;

  @override
  void initState() {
    super.initState();
    _ownsStore = widget.providersState == null;
    _store = widget.providersState ?? OxAppProviders();
    final activeIdx = _store.providers.indexWhere(
      (p) => p.id == _store.activeProviderId,
    );
    _selectedProviderIndex = activeIdx >= 0 ? activeIdx : 0;
    _syncDraftFromSelected();
  }

  @override
  void dispose() {
    if (_ownsStore) {
      _store.dispose();
    }
    super.dispose();
  }

  OxProviderConfig get _current => _store.providers[_selectedProviderIndex];

  void _syncDraftFromSelected() {
    final p = _current;
    _draftEndpoint = p.endpoint;
    _draftApiKey = p.apiKey;
    _draftModel = p.selectedModel;
    _thinkingLevel = p.thinkingLevel;
    _timeoutSec = p.timeoutSec;
    _maxRetries = p.maxRetries;
  }

  void _saveCurrentProvider() {
    final trimmedModel = _draftModel.trim();
    final updatedModels = trimmedModel.isEmpty
        ? _current.models
        : <String>{trimmedModel, ..._current.models}.toList();
    final updated = _current.copyWith(
      endpoint: _draftEndpoint.trim(),
      apiKey: _draftApiKey.trim(),
      selectedModel: trimmedModel,
      models: updatedModels,
      thinkingLevel: _thinkingLevel,
      timeoutSec: _timeoutSec,
      maxRetries: _maxRetries,
    );
    _store.upsertProvider(updated);
    setState(() {
      _lastTestOk = null;
    });
  }

  Future<void> _runTest() async {
    _saveCurrentProvider();
    final target = _current;
    if (target.endpoint.trim().isEmpty) {
      setState(() {
        _testing = false;
        _lastTestOk = false;
        _lastTestDetail = 'API Endpoint 不能为空';
      });
      return;
    }

    setState(() {
      _testing = true;
      _lastTestOk = null;
      _lastTestDetail = '';
    });

    final sw = Stopwatch()..start();
    final client = HttpClient()
      ..connectionTimeout = Duration(seconds: target.timeoutSec);
    try {
      final base = target.endpoint.trim();
      final probeUrl = base.endsWith('/') ? '${base}models' : '$base/models';
      final req = await client.getUrl(Uri.parse(probeUrl));
      if (target.apiKey.trim().isNotEmpty) {
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${target.apiKey.trim()}',
        );
      }
      final resp = await req.close().timeout(
            Duration(seconds: target.timeoutSec),
          );
      await resp.drain<void>();
      sw.stop();
      if (!mounted) return;
      final ok = resp.statusCode >= 200 && resp.statusCode < 300;
      setState(() {
        _testing = false;
        _lastTestOk = ok;
        _lastTestDetail = ok
            ? '连接成功 · HTTP ${resp.statusCode} · 延迟 ${sw.elapsedMilliseconds}ms'
            : '端点返回异常状态码 HTTP ${resp.statusCode}';
      });
    } catch (e) {
      sw.stop();
      if (!mounted) return;
      setState(() {
        _testing = false;
        _lastTestOk = false;
        _lastTestDetail = '连接失败：$e';
      });
    } finally {
      client.close(force: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final providers = _store.providers;

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(t),
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(sp.pageHorizontal),
                children: [
                  Text('服务商', style: t.typography.sectionTitle),
                  SizedBox(height: sp.sm),
                  Wrap(
                    spacing: sp.sm,
                    runSpacing: sp.sm,
                    children: List<Widget>.generate(providers.length, (i) {
                      return OxButton(
                        label: providers[i].name,
                        tone: i == _selectedProviderIndex
                            ? OxButtonTone.primary
                            : OxButtonTone.secondary,
                        onPressed: () {
                          setState(() {
                            _selectedProviderIndex = i;
                            _lastTestOk = null;
                            _syncDraftFromSelected();
                          });
                          _store.setActiveProvider(providers[i].id);
                        },
                      );
                    }),
                  ),
                  SizedBox(height: sp.sectionGap),
                  _buildCapabilityFitCard(t),
                  SizedBox(height: sp.md),
                  _buildEndpointCard(t),
                  SizedBox(height: sp.md),
                  if (_testing)
                    const OxLoadingState(
                      title: '连接测试中',
                      stage: '校验端点与模型列表',
                    )
                  else if (_lastTestOk == true)
                    OxCard(
                      highlighted: true,
                      child: Row(
                        children: [
                          Expanded(child: Text(_lastTestDetail)),
                          const OxBadge(label: '可用', tone: OxBadgeTone.success),
                        ],
                      ),
                    )
                  else if (_lastTestOk == false)
                    OxErrorState(
                      whatHappened: _lastTestDetail.isEmpty
                          ? '无法访问 ${_current.endpoint}'
                          : _lastTestDetail,
                      howToFix: '核对 Endpoint 地址、端口与 API Key 是否正确，或切换其他服务商。',
                      onRetry: _runTest,
                    ),
                  SizedBox(height: sp.md),
                  _buildAdvancedCard(t),
                  SizedBox(height: sp.xl),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final inner = SizedBox(
      height: sp.topBarHeight,
      child: Row(
        children: [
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
                  '${_current.name} · $_draftModel',
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          OxButton(
            label: '保存',
            tone: OxButtonTone.primary,
            onPressed: _saveCurrentProvider,
          ),
          SizedBox(width: sp.sm),
          OxButton(
            label: '测试连接',
            tone: OxButtonTone.secondary,
            onPressed: _testing ? null : _runTest,
          ),
        ],
      ),
    );

    if (t.glass.blurSigma > 0) {
      return OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: BorderRadius.zero,
        tintColor: c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: c.glassBorder,
        borderWidth: t.glass.borderWidth,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.live,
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
          OxTextField(
            label: 'API Endpoint',
            initialValue: _draftEndpoint,
            mono: true,
            onChanged: (v) => _draftEndpoint = v,
          ),
          SizedBox(height: sp.sm),
          OxTextField(
            label: 'API Key',
            initialValue: _draftApiKey,
            obscureText: true,
            onChanged: (v) => _draftApiKey = v,
          ),
          SizedBox(height: sp.sm),
          OxTextField(
            label: '默认模型 (model)',
            initialValue: _draftModel,
            mono: true,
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
                    setState(() => _draftModel = m);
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
