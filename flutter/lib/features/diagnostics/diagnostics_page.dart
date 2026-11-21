import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/services/settings/ox_diagnostics_service.dart';
import 'package:orionekox/core/services/settings/ox_frame_telemetry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/update_check_page.dart';
import 'package:orionekox/features/dev_gallery/component_gallery_page.dart';
import 'package:orionekox/features/dev_gallery/state_gallery_page.dart';
import 'package:orionekox/features/onboarding/onboarding_variants_page.dart';

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({
    super.key,
    this.providers,
    this.onOpenDeepLink,
  });

  /// 全局状态容器；传入后显示真实诊断结果。
  final OxAppProviders? providers;

  /// 深链调试跳转回调。
  final ValueChanged<String>? onOpenDeepLink;

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  bool _showPayload = false;
  bool _showLogs = false;
  bool _showDevTools = false;
  final TextEditingController _deepLinkCtrl = TextEditingController(
    text: 'ox://memory/recall',
  );

  /// 真实诊断结果；没有 providers 时为空。
  List<OxDiagnosticItem> _items = const <OxDiagnosticItem>[];

  /// 是否正在刷新。
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _deepLinkCtrl.dispose();
    super.dispose();
  }

  /// 执行真实诊断。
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
    switch (status) {
      case OxDiagnosticStatus.ok:
        return OxBadgeTone.success;
      case OxDiagnosticStatus.warn:
        return OxBadgeTone.warning;
      case OxDiagnosticStatus.fail:
        return OxBadgeTone.danger;
      case OxDiagnosticStatus.unknown:
        return OxBadgeTone.neutral;
    }
  }

  IconData _statusIcon(OxDiagnosticStatus status) {
    return switch (status) {
      OxDiagnosticStatus.ok => Icons.check_circle_outline_rounded,
      OxDiagnosticStatus.warn => Icons.warning_amber_rounded,
      OxDiagnosticStatus.fail => Icons.error_outline_rounded,
      OxDiagnosticStatus.unknown => Icons.help_outline_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final sectionStyle = t.typography.label.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );

    final frameSnap = OxFrameTelemetry.instance.snapshot();
    final frameTone = frameSnap.totalFrames == 0
        ? OxBadgeTone.neutral
        : (frameSnap.jankRatio <= 0.05
            ? OxBadgeTone.success
            : OxBadgeTone.warning);

    return Scaffold(
      backgroundColor: c.canvas,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(t),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  sp.pageHorizontal,
                  sp.md,
                  sp.pageHorizontal,
                  sp.xxl + 28,
                ),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('运行健康与实时指标', style: sectionStyle),
                      ),
                      OxButton(
                        label: '重置采样',
                        tone: OxButtonTone.ghost,
                        size: OxButtonSize.compact,
                        onPressed: () {
                          OxFrameTelemetry.instance.reset();
                          setState(() {});
                        },
                      ),
                    ],
                  ),
                  SizedBox(height: sp.xs),
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Icon(
                                  Icons.speed_rounded,
                                  size: 20,
                                  color: c.contentSecondary,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '实时帧率与渲染耗时',
                                            style: t.typography.cardTitle,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        OxBadge(
                                          label: frameSnap.totalFrames == 0
                                              ? '待采样'
                                              : (frameSnap.jankRatio <= 0.05
                                                  ? '流畅'
                                                  : '需关注'),
                                          tone: frameTone,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.surfaceSubtle,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: c.borderDefault,
                                          width: 0.75,
                                        ),
                                      ),
                                      child: Text(
                                        frameSnap.summaryLine,
                                        style: t.typography.mono.copyWith(
                                          fontSize: 11.2,
                                          height: 1.5,
                                          color: c.contentPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(
                          height: 1,
                          thickness: 0.7,
                          indent: 48,
                          color: c.borderSubtle,
                        ),
                        if (widget.providers == null) ...[
                          OxListTile(
                            leading: Icon(
                              Icons.monitor_heart_outlined,
                              size: 20,
                              color: c.contentSecondary,
                            ),
                            title: '运行指标',
                            subtitle: '59.8 FPS · 内存 118 MB · 本地库 18.4 MB',
                            trailing: const OxBadge(
                              label: '正常',
                              tone: OxBadgeTone.success,
                            ),
                          ),
                          OxListTile(
                            leading: Icon(
                              Icons.system_update_alt_rounded,
                              size: 20,
                              color: c.contentSecondary,
                            ),
                            title: '版本与更新',
                            subtitle:
                                'OrionekoX $oxAppVersionLabel (Flutter 3.50)',
                            showDivider: false,
                            trailing: OxButton(
                              label: '检查更新',
                              tone: OxButtonTone.tintedCapsule,
                              size: OxButtonSize.compact,
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const UpdateCheckPage(),
                                ),
                              ),
                            ),
                          ),
                        ] else ...[
                          for (var i = 0; i < _items.length; i++) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Icon(
                                      _statusIcon(_items[i].status),
                                      size: 20,
                                      color: c.contentSecondary,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                _items[i].title,
                                                style: t.typography.cardTitle,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            OxBadge(
                                              label: _items[i].status.label,
                                              tone: _toneOf(_items[i].status),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        if (_items[i].detail.contains('; '))
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 7,
                                            ),
                                            decoration: BoxDecoration(
                                              color: c.surfaceSubtle,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: c.borderDefault,
                                                width: 0.75,
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: <Widget>[
                                                for (final seg in _items[i]
                                                    .detail
                                                    .split('; '))
                                                  Text(
                                                    seg.trim(),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: t.typography.mono
                                                        .copyWith(
                                                      fontSize: 11.2,
                                                      height: 1.5,
                                                      color: c.contentPrimary,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          )
                                        else
                                          Text(
                                            _items[i].detail,
                                            style: t.typography.bodyMuted
                                                .copyWith(
                                              fontSize: 12.5,
                                              height: 1.45,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (i < _items.length - 1)
                              Divider(
                                height: 1,
                                thickness: 0.7,
                                indent: 48,
                                color: c.borderSubtle,
                              ),
                          ],
                          if (_items.isEmpty)
                            OxListTile(
                              leading: Icon(
                                Icons.pending_outlined,
                                size: 20,
                                color: c.contentSecondary,
                              ),
                              title: '尚未运行诊断',
                              subtitle:
                                  _refreshing ? '正在检查…' : '点击刷新重新检查',
                              showDivider: false,
                              trailing: OxButton(
                                label: '刷新',
                                tone: OxButtonTone.tintedCapsule,
                                size: OxButtonSize.compact,
                                onPressed: _refresh,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(height: sp.md),
                  Text('请求与日志检视', style: sectionStyle),
                  SizedBox(height: sp.xs),
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OxListTile(
                          leading: Icon(
                            Icons.data_object_rounded,
                            size: 20,
                            color: c.contentSecondary,
                          ),
                          title: '请求检查器',
                          subtitle: '默认折叠，按需查看模型请求负载',
                          showDivider: _showPayload,
                          trailing: OxBadge(
                            label: _showPayload ? '收起' : '展开',
                            tone: OxBadgeTone.accent,
                          ),
                          onTap: () =>
                              setState(() => _showPayload = !_showPayload),
                        ),
                        OxCollapsible(
                          expanded: _showPayload,
                          child: Padding(
                            padding: EdgeInsets.all(sp.cardPadding),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: c.surfaceMuted.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: c.borderDefault.withValues(alpha: 0.65),
                                ),
                              ),
                              child: Text(
                                '{"model":"gemini-2.5-pro","temperature":0.3,"tools":["web_search"]}',
                                style: t.typography.mono.copyWith(fontSize: 12.0),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.sm),
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OxListTile(
                          leading: Icon(
                            Icons.receipt_long_outlined,
                            size: 20,
                            color: c.contentSecondary,
                          ),
                          title: '脱敏日志查看与导出',
                          subtitle: 'API Key 与本机路径自动打码',
                          showDivider: _showLogs,
                          trailing: OxBadge(
                            label: _showLogs ? '收起' : '展开',
                            tone: OxBadgeTone.accent,
                          ),
                          onTap: () => setState(() => _showLogs = !_showLogs),
                        ),
                        OxCollapsible(
                          expanded: _showLogs,
                          child: Padding(
                            padding: EdgeInsets.all(sp.cardPadding),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color:
                                        c.surfaceMuted.withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: c.borderDefault
                                          .withValues(alpha: 0.65),
                                    ),
                                  ),
                                  child: Text(
                                    '[19:12:04] POST /v1beta/models/gemini-2.5-pro -> 200 (184ms)\n[19:12:09] auth_header=Bearer sk-***REDACTED***',
                                    style: t.typography.mono
                                        .copyWith(fontSize: 11.5, height: 1.5),
                                  ),
                                ),
                                SizedBox(height: sp.sm),
                                OxButton(
                                  label: '导出脱敏日志',
                                  icon: Icons.download_outlined,
                                  tone: OxButtonTone.secondary,
                                  size: OxButtonSize.compact,
                                  onPressed: () => OxToast.show(
                                    context,
                                    '脱敏日志导出就绪',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.md),
                  Text('高级调试', style: sectionStyle),
                  SizedBox(height: sp.xs),
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OxListTile(
                          leading: Icon(
                            Icons.developer_mode_rounded,
                            size: 20,
                            color: c.contentSecondary,
                          ),
                          title: '开发者调试与视觉画廊',
                          subtitle:
                              _showDevTools ? '点击收起' : '深链跳转、首用引导与状态画廊',
                          showDivider: _showDevTools,
                          trailing: OxBadge(
                            label: _showDevTools ? '收起' : '展开',
                            tone: OxBadgeTone.neutral,
                          ),
                          onTap: () =>
                              setState(() => _showDevTools = !_showDevTools),
                        ),
                        OxCollapsible(
                          expanded: _showDevTools,
                          child: Column(
                            children: [
                              if (widget.onOpenDeepLink != null)
                                Padding(
                                  padding: EdgeInsets.all(sp.md),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Expanded(
                                        child: OxTextField(
                                          controller: _deepLinkCtrl,
                                          hint: 'ox://memory/recall',
                                          mono: true,
                                        ),
                                      ),
                                      SizedBox(width: sp.sm),
                                      OxButton(
                                        label: '跳转',
                                        size: OxButtonSize.compact,
                                        onPressed: () =>
                                            widget.onOpenDeepLink!(
                                          _deepLinkCtrl.text,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              OxListTile(
                                leading: Icon(
                                  Icons.flag_outlined,
                                  size: 19,
                                  color: c.contentSecondary,
                                ),
                                title: '首用引导方案预览',
                                showChevron: true,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => OnboardingVariantsPage(
                                      providers: widget.providers,
                                    ),
                                  ),
                                ),
                              ),
                              OxListTile(
                                leading: Icon(
                                  Icons.widgets_outlined,
                                  size: 19,
                                  color: c.contentSecondary,
                                ),
                                title: '组件画廊',
                                showChevron: true,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        const OxComponentGalleryPage(),
                                  ),
                                ),
                              ),
                              OxListTile(
                                leading: Icon(
                                  Icons.layers_outlined,
                                  size: 19,
                                  color: c.contentSecondary,
                                ),
                                title: '状态画廊',
                                showChevron: true,
                                showDivider: false,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const OxStateGalleryPage(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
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

    final bar = Container(
      height: sp.topBarHeight,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.actionSurface,
        border: Border(
          bottom: BorderSide(color: c.borderDefault.withValues(alpha: 0.78)),
        ),
      ),
      child: Row(
        children: [
          const OxTopBarBackAction(),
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
          OxButton(
            label: '刷新',
            tone: OxButtonTone.tintedCapsule,
            size: OxButtonSize.compact,
            onPressed: _refreshing ? null : _refresh,
          ),
        ],
      ),
    );

    return RepaintBoundary(child: bar);
  }
}
