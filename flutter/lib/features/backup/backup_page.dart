import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

enum ExportScope { all, selectedAgent, settingsOnly }

class BackupPage extends StatefulWidget {
  const BackupPage({super.key, this.providers});

  /// 全局状态容器；传入后导出与预检走真实服务。
  final OxAppProviders? providers;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  ExportScope _scope = ExportScope.all;
  bool _importing = false;
  bool _importDone = false;
  String? _importSummary;
  String? _importWarning;

  /// 最近一次预检结果；没有 providers 时为 null。
  OxBackupPreflight? _preflight;

  /// 最近一次导出结果文本。
  String? _exportMessage;

  /// 备份输入框：真实预检与导入都读它。
  final TextEditingController _backupCtrl = TextEditingController();

  @override
  void dispose() {
    _backupCtrl.dispose();
    super.dispose();
  }

  /// 执行导出：有 providers 时生成真实快照。
  void _export() {
    final providers = widget.providers;
    if (providers == null) {
      setState(() => _exportMessage = '预览模式：未连接真实数据');
      return;
    }
    final scope = switch (_scope) {
      ExportScope.all => OxBackupScope.all,
      ExportScope.selectedAgent => OxBackupScope.selectedAgent,
      ExportScope.settingsOnly => OxBackupScope.settingsOnly,
    };
    final json = providers.backupService.exportJson(
      scope,
      agentId: providers.currentAgentId,
    );
    setState(() {
      _exportMessage = '已生成快照 ${json.length} 字节';
    });
  }

  /// 执行预检：只读核对，不写入。
  void _runPreflight() {
    final providers = widget.providers;
    if (providers == null) return;
    final result = providers.backupService.preflight(_backupCtrl.text);
    setState(() => _preflight = result);
  }

  String _scopeLabel(ExportScope s) {
    switch (s) {
      case ExportScope.all:
        return '全部数据';
      case ExportScope.selectedAgent:
        return '指定 Agent';
      case ExportScope.settingsOnly:
        return '仅设置';
    }
  }

  Future<void> _confirmAndImport() async {
    final providers = widget.providers;
    if (providers == null) {
      // 预览模式：保留原有演示流程。
      final ok = await OxDialog.confirm(
        context,
        title: '确认执行导入',
        message: '预览模式：未连接真实数据。',
        confirmLabel: '开始导入',
        destructive: true,
      );
      if (!ok || !mounted) return;
      setState(() {
        _importing = true;
        _importDone = false;
      });
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
      setState(() {
        _importing = false;
        _importDone = true;
      });
      return;
    }

    // 先预检，再按实际影响提示。
    final preflight = providers.backupService.preflight(_backupCtrl.text);
    setState(() => _preflight = preflight);
    if (!preflight.ok) return;

    final ok = await OxDialog.confirm(
      context,
      title: '确认执行导入',
      message: '将覆盖 ${preflight.conflicts} 项，保留本地 ${preflight.preservedLocal} 项，'
          '跳过 ${preflight.missingSources} 项缺失。',
      confirmLabel: '开始导入',
      destructive: true,
    );
    if (!ok || !mounted) return;

    setState(() {
      _importing = true;
      _importDone = false;
      _importSummary = null;
      _importWarning = null;
    });
    try {
      final importRes = await providers.importBackupJson(_backupCtrl.text);
      if (!mounted) return;
      setState(() {
        _importing = false;
        _importDone = true;
        _importSummary =
            '导入完成：已处理 ${preflight.entries} 项，覆盖 ${preflight.conflicts} 项';
        _importWarning = importRes.warningMessage;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _importDone = false;
        _preflight = OxBackupPreflight(
          ok: false,
          message: '导入失败：${providers.lastCredentialError ?? '备份内容无法解析或凭据无法加密'}',
        );
      });
    }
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
              child: SingleChildScrollView(
                padding: EdgeInsets.all(sp.pageHorizontal),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                  OxCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('导出配置与归档', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        Wrap(
                          spacing: sp.sm,
                          runSpacing: sp.sm,
                          children: ExportScope.values.map((s) {
                            return OxButton(
                              label: _scopeLabel(s),
                              tone: _scope == s
                                  ? OxButtonTone.primary
                                  : OxButtonTone.secondary,
                              onPressed: () => setState(() => _scope = s),
                            );
                          }).toList(),
                        ),
                        SizedBox(height: sp.md),
                        OxButton(
                          label: '导出为 .oxbak',
                          expanded: true,
                          onPressed: _export,
                        ),
                        if (_exportMessage != null) ...[
                          SizedBox(height: sp.sm),
                          Text(
                            _exportMessage!,
                            style: t.typography.bodyMuted,
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(height: sp.sectionGap),
                  OxCard(
                    highlighted: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('导入前预检报告', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        if (widget.providers == null)
                          const Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OxBadge(
                                label: '格式 .oxbak v2',
                                tone: OxBadgeTone.success,
                              ),
                              OxBadge(
                                label: '冲突 2 项',
                                tone: OxBadgeTone.warning,
                              ),
                              OxBadge(
                                label: '缺失原件 1 项',
                                tone: OxBadgeTone.danger,
                              ),
                            ],
                          )
                        else ...[
                          OxTextField(
                            controller: _backupCtrl,
                            hint: '粘贴备份内容后预检',
                            mono: true,
                            maxLines: 4,
                            onChanged: (_) => _runPreflight(),
                          ),
                          SizedBox(height: sp.sm),
                          if (_preflight == null)
                            Text(
                              '尚未预检：粘贴备份内容后自动核对。',
                              style: t.typography.bodyMuted,
                            )
                          else if (!_preflight!.ok)
                            OxBadge(
                              label: _preflight!.message,
                              tone: OxBadgeTone.danger,
                            )
                          else
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OxBadge(
                                  label: '可导入 ${_preflight!.entries} 项',
                                  tone: OxBadgeTone.success,
                                ),
                                OxBadge(
                                  label: '冲突 ${_preflight!.conflicts} 项',
                                  tone: _preflight!.conflicts > 0
                                      ? OxBadgeTone.warning
                                      : OxBadgeTone.neutral,
                                ),
                                OxBadge(
                                  label: '保留本地 ${_preflight!.preservedLocal} 项',
                                  tone: OxBadgeTone.neutral,
                                ),
                                OxBadge(
                                  label: '缺失 ${_preflight!.missingSources} 项',
                                  tone: _preflight!.missingSources > 0
                                      ? OxBadgeTone.danger
                                      : OxBadgeTone.neutral,
                                ),
                              ],
                            ),
                        ],
                        SizedBox(height: sp.md),
                        if (_importing)
                          const OxLoadingState(
                            title: '正在导入归档',
                            progress: 0.85,
                          )
                        else if (_importDone) ...[
                          OxBadge(
                            label: widget.providers == null
                                ? '导入完成：已合并 12 项，覆盖 2 项'
                                : (_importSummary ?? '导入完成'),
                            tone: _importWarning != null
                                ? OxBadgeTone.warning
                                : OxBadgeTone.success,
                          ),
                          if (_importWarning != null) ...[
                            SizedBox(height: sp.sm),
                            Text(
                              _importWarning!,
                              style: t.typography.bodyMuted,
                            ),
                          ],
                        ] else
                          OxButton(
                            label: '按预检方案导入',
                            expanded: true,
                            onPressed: _confirmAndImport,
                          ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.sectionGap),
                  Text('历史备份', style: t.typography.sectionTitle),
                  SizedBox(height: sp.sm),
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: widget.providers == null
                        ? OxListTile(
                            title: 'orionekox_20261113.oxbak',
                            subtitle: '全部数据 · 4.2 MB（演示数据）',
                            trailing: const OxBadge(label: '可恢复'),
                            onTap: _confirmAndImport,
                          )
                        : OxListTile(
                            title: '没有历史备份记录',
                            subtitle: '当前版本不扫描本地备份文件；'
                                '需要恢复时请用上方「选择备份文件」手动指定。',
                          ),
                  ),
                  SizedBox(height: sp.xl),
                  ],
                ),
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
          const OxTopBarBackAction(),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '备份与导入导出',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '导入前显式预检冲突与覆盖范围',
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
}
