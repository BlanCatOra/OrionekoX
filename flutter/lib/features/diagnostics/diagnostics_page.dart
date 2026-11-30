import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/services/settings/ox_diagnostics_service.dart';
import 'package:orionekox/core/services/settings/ox_frame_telemetry.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({
    super.key,
    this.providers,
    this.onOpenDeepLink,
  });

  final OxAppProviders? providers;
  final ValueChanged<String>? onOpenDeepLink;

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  List<OxDiagnosticItem> _items = const <OxDiagnosticItem>[];
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final service = widget.providers?.diagnosticsService;
    if (service == null) return;
    setState(() => _refreshing = true);
    final items = await service.runAll();
    if (!mounted) return;
    setState(() {
      _items = items;
      _refreshing = false;
    });
  }

  OxBadgeTone _toneOf(OxDiagnosticStatus status) {
    return switch (status) {
      OxDiagnosticStatus.ok => OxBadgeTone.success,
      OxDiagnosticStatus.warn => OxBadgeTone.warning,
      OxDiagnosticStatus.fail => OxBadgeTone.danger,
      OxDiagnosticStatus.unknown => OxBadgeTone.neutral,
    };
  }

  void _copyReport() {
    final frameSnap = OxFrameTelemetry.instance.snapshot();
    final lines = <String>[
      'OrionekoX $oxAppVersionLabel Diagnostics',
      'Frames: ${frameSnap.summaryLine}',
      for (final item in _items)
        '- [${item.status.label}] ${item.title}: ${item.detail}',
    ];
    Clipboard.setData(ClipboardData(text: lines.join('\n')));
    OxToast.show(context, '已复制脱敏诊断报告');
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final frameSnap = OxFrameTelemetry.instance.snapshot();

    return OxPageScaffold(
      title: '开发者诊断',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('帧率采样', style: t.typography.sectionTitle),
                  ),
                  OxBadge(
                    label: frameSnap.totalFrames == 0
                        ? '待采样'
                        : (frameSnap.jankRatio <= 0.05 ? '流畅' : '偏卡'),
                    tone: frameSnap.totalFrames == 0
                        ? OxBadgeTone.neutral
                        : (frameSnap.jankRatio <= 0.05
                            ? OxBadgeTone.success
                            : OxBadgeTone.warning),
                  ),
                  SizedBox(width: sp.xs),
                  OxIconButton(
                    icon: Icons.restart_alt_rounded,
                    semanticLabel: '重置帧采样',
                    tooltip: '重置帧采样',
                    onPressed: () => setState(OxFrameTelemetry.instance.reset),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              Text(
                frameSnap.summaryLine,
                style: t.typography.mono.copyWith(
                  fontSize: t.typography.sp(12.0, max: 16.6),
                  color: c.contentSecondary,
                ),
              ),
              SizedBox(height: sp.md),
              Row(
                children: [
                  Expanded(
                    child: OxButton(
                      label: _refreshing ? '检测中…' : '重新检测',
                      tone: OxButtonTone.primary,
                      size: OxButtonSize.compact,
                      expanded: true,
                      onPressed: _refreshing ? null : _refresh,
                    ),
                  ),
                  SizedBox(width: sp.sm),
                  Expanded(
                    child: OxButton(
                      label: '复制脱敏报告',
                      tone: OxButtonTone.secondary,
                      size: OxButtonSize.compact,
                      expanded: true,
                      onPressed: _copyReport,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        if (_items.isEmpty)
          OxCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  _refreshing ? '正在检测本机环境…' : '暂无检测项',
                  style: t.typography.bodyMuted,
                ),
              ),
            ),
          )
        else
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < _items.length; i++)
                  OxListTile(
                    title: _items[i].title,
                    subtitle: _items[i].detail,
                    showDivider: i < _items.length - 1,
                    trailing: OxBadge(
                      label: _items[i].status.label,
                      tone: _toneOf(_items[i].status),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
