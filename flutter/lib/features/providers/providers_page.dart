import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

class _ProviderConfig {
  _ProviderConfig({
    required this.name,
    required this.endpoint,
    required this.models,
    required this.supportsTools,
    required this.supportsVision,
    required this.supportsThinking,
    required this.supportsLongContext,
    this.isCustom = false,
  });

  final String name;
  String endpoint;
  final List<String> models;
  final bool supportsTools;
  final bool supportsVision;
  final bool supportsThinking;
  final bool supportsLongContext;
  final bool isCustom;
}

class ProvidersPage extends StatefulWidget {
  const ProvidersPage({super.key});

  @override
  State<ProvidersPage> createState() => _ProvidersPageState();
}

class _ProvidersPageState extends State<ProvidersPage> {
  int _selectedProviderIndex = 0;
  bool _testing = false;
  bool? _lastTestOk;
  String _thinkingLevel = 'medium';
  int _timeoutSec = 30;
  int _maxRetries = 2;

  final List<_ProviderConfig> _providers = <_ProviderConfig>[
    _ProviderConfig(
      name: 'Google Gemini',
      endpoint: 'https://generativelanguage.googleapis.com/v1beta',
      models: <String>['gemini-2.5-pro', 'gemini-2.5-flash'],
      supportsTools: true,
      supportsVision: true,
      supportsThinking: true,
      supportsLongContext: true,
    ),
    _ProviderConfig(
      name: 'Anthropic Claude',
      endpoint: 'https://api.anthropic.com/v1',
      models: <String>['claude-3-7-sonnet', 'claude-3-5-haiku'],
      supportsTools: true,
      supportsVision: true,
      supportsThinking: true,
      supportsLongContext: true,
    ),
    _ProviderConfig(
      name: '本地 Ollama',
      endpoint: 'http://127.0.0.1:11434/v1',
      models: <String>['qwen2.5-coder:14b'],
      supportsTools: true,
      supportsVision: false,
      supportsThinking: false,
      supportsLongContext: false,
      isCustom: true,
    ),
  ];

  _ProviderConfig get _current => _providers[_selectedProviderIndex];

  Future<void> _runTest() async {
    setState(() {
      _testing = true;
      _lastTestOk = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    setState(() {
      _testing = false;
      _lastTestOk = !_current.isCustom;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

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
                    children: List<Widget>.generate(_providers.length, (i) {
                      return OxButton(
                        label: _providers[i].name,
                        tone: i == _selectedProviderIndex
                            ? OxButtonTone.primary
                            : OxButtonTone.secondary,
                        onPressed: () => setState(() {
                          _selectedProviderIndex = i;
                          _lastTestOk = null;
                        }),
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
                    const OxCard(
                      highlighted: true,
                      child: Row(
                        children: [
                          Expanded(child: Text('连接成功 · 延迟 184ms')),
                          OxBadge(label: '可用', tone: OxBadgeTone.success),
                        ],
                      ),
                    )
                  else if (_lastTestOk == false)
                    OxErrorState(
                      whatHappened: '无法访问 ${_current.endpoint}',
                      howToFix: '确认本地推理服务已启动并监听对应端口，或切换到云端服务商。',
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
                  _current.name,
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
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
          Text('当前模型能胜任什么', style: t.typography.sectionTitle),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('连接配置', style: t.typography.sectionTitle),
          SizedBox(height: sp.sm),
          OxTextField(
            label: 'API Endpoint',
            initialValue: _current.endpoint,
            mono: true,
            onChanged: (v) => _current.endpoint = v,
          ),
          SizedBox(height: sp.sm),
          const OxTextField(
            label: 'API Key',
            initialValue: 'sk-••••••••••••',
            obscureText: true,
          ),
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
                onPressed: () => setState(() => _thinkingLevel = level),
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
              onPressed: () => setState(() => _timeoutSec = _timeoutSec == 30 ? 60 : 30),
            ),
          ),
          OxListTile(
            title: '失败重试次数',
            subtitle: '最多 $_maxRetries 次',
            trailing: OxButton(
              label: '+1',
              tone: OxButtonTone.ghost,
              onPressed: () => setState(() => _maxRetries = (_maxRetries + 1) % 4),
            ),
          ),
        ],
      ),
    );
  }
}
