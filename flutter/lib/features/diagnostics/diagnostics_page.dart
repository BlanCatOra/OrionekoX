import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  bool _showPayload = false;
  bool _showLogs = false;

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
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        const OxListTile(
                          title: '运行指标',
                          subtitle: '59.8 FPS · 内存 118 MB · 本地库 18.4 MB',
                          trailing: OxBadge(
                            label: '正常',
                            tone: OxBadgeTone.success,
                          ),
                        ),
                        Divider(color: c.border, height: 1),
                        OxListTile(
                          title: '版本与更新',
                          subtitle: 'OrionekoX v0.9.4 (Flutter 3.50)',
                          trailing: OxButton(
                            label: '检查更新',
                            tone: OxButtonTone.ghost,
                            onPressed: () {},
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.md),
                  OxCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OxListTile(
                          title: '请求检查器（默认收起）',
                          subtitle: '查看实际发送给模型的完整负载',
                          trailing: OxBadge(
                            label: _showPayload ? '收起' : '展开',
                            tone: OxBadgeTone.accent,
                          ),
                          onTap: () => setState(() => _showPayload = !_showPayload),
                        ),
                        if (_showPayload) ...[
                          SizedBox(height: sp.sm),
                          Text(
                            '{"model":"gemini-2.5-pro","temperature":0.3,"tools":["web_search"]}',
                            style: t.typography.mono,
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(height: sp.md),
                  OxCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OxListTile(
                          title: '脱敏日志查看与导出',
                          subtitle: 'API Key 与个人路径已自动打码',
                          trailing: OxBadge(
                            label: _showLogs ? '收起' : '展开',
                            tone: OxBadgeTone.accent,
                          ),
                          onTap: () => setState(() => _showLogs = !_showLogs),
                        ),
                        if (_showLogs) ...[
                          SizedBox(height: sp.sm),
                          Text(
                            '[19:12:04] POST /v1beta/models/gemini-2.5-pro -> 200 (184ms)\n[19:12:09] auth_header=Bearer sk-***REDACTED***',
                            style: t.typography.mono,
                          ),
                          SizedBox(height: sp.sm),
                          OxButton(
                            label: '导出脱敏日志',
                            tone: OxButtonTone.secondary,
                            onPressed: () {},
                          ),
                        ],
                      ],
                    ),
                  ),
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
                  '开发者诊断',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '技术细节默认折叠',
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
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
}
