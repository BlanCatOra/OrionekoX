import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/backup/ox_operit_role_importer.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_chat/ox_chat.dart';
import 'java_memory_import_page.dart';

enum ExportScope { all, selectedAgent, settingsOnly }

class BackupPage extends StatefulWidget {
  const BackupPage({super.key, this.providers});

  /// 全局状态容器；传入后导出与预检走真实服务。
  final OxAppProviders? providers;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  static const _filePicker = MethodChannel('orionekox/file_picker');

  ExportScope _scope = ExportScope.all;
  bool _importing = false;
  bool _importDone = false;
  String? _importSummary;
  String? _importWarning;
  bool _importingOperit = false;
  String? _operitStatus;

  /// 最近一次预检结果；没有 providers 时为 null。
  OxBackupPreflight? _preflight;

  /// 最近一次导出结果文本与真实快照内容。
  String? _exportMessage;
  String? _lastExportJson;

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
      setState(() {
        _exportMessage = '预览模式：未连接真实数据';
        _lastExportJson = null;
      });
      return;
    }
    final scope = switch (_scope) {
      ExportScope.all => OxBackupScope.all,
      ExportScope.selectedAgent => OxBackupScope.selectedAgent,
      ExportScope.settingsOnly => OxBackupScope.settingsOnly,
    };
    try {
      final json = providers.backupService.exportJson(
        scope,
        agentId: providers.currentAgentId,
      );
      setState(() {
        _exportMessage = '已生成快照 ${json.length} 字节';
        _lastExportJson = json;
      });
    } on OxMemoryStorageException catch (error) {
      setState(() {
        _exportMessage = error.message;
        _lastExportJson = null;
      });
    }
  }

  Future<void> _pasteBackupFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text ?? '';
    if (raw.trim().isEmpty) {
      if (mounted) OxToast.show(context, '剪贴板为空');
      return;
    }
    _backupCtrl.text = raw;
    _runPreflight();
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
          message: e is OxMemoryStorageException
              ? e.message
              : '导入失败：${providers.lastCredentialError ?? '备份内容无法解析或凭据无法加密'}',
        );
      });
    }
  }

  Future<void> _importOperitRoles() async {
    final providers = widget.providers;
    if (providers == null || _importing || _importingOperit) return;
    setState(() {
      _importingOperit = true;
      _operitStatus = null;
    });
    try {
      final documents = await _filePicker.invokeListMethod<String>(
        'pickOperitRoleDocuments',
      );
      if (!mounted || documents == null || documents.isEmpty) return;

      final plan = await compute(OxOperitRoleImporter.parseDocuments, documents);
      if (!mounted) return;
      if (plan.cards.isEmpty) {
        setState(() => _operitStatus = '文件中没有可导入的角色卡');
        return;
      }
      final confirmed = await OxDialog.confirm(
        context,
        title: '导入 Operit 角色卡',
        message: '已读取 ${plan.cards.length} 张角色卡。将新增尚未导入的 Agent，已导入的角色保留本地设定。',
        confirmLabel: '导入角色卡',
      );
      if (!mounted || !confirmed) return;

      final result = await providers.importOperitRoleCards(plan);
      if (!mounted) return;
      setState(() {
        _operitStatus = '已新增 ${result.added} 个 Agent，跳过 ${result.skipped} 张角色卡';
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _operitStatus = error.message);
    } on PlatformException catch (error) {
      if (mounted) setState(() => _operitStatus = error.message ?? '无法读取所选文件');
    } on MissingPluginException {
      if (mounted) setState(() => _operitStatus = '请在 Android 中选择角色卡文件');
    } catch (_) {
      if (mounted) setState(() => _operitStatus = '角色卡保存失败，请检查应用存储后重试');
    } finally {
      if (mounted) setState(() => _importingOperit = false);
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
                        OxSegmentedControl<ExportScope>(
                          items: ExportScope.values
                              .map(
                                (s) => OxSegmentItem<ExportScope>(
                                  value: s,
                                  label: _scopeLabel(s),
                                ),
                              )
                              .toList(),
                          selectedValue: _scope,
                          onChanged: (s) => setState(() => _scope = s),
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
                        if (_lastExportJson != null) ...[
                          SizedBox(height: sp.sm),
                          OxCodeBlockCard(
                            code: _lastExportJson!.length > 640
                                ? '${_lastExportJson!.substring(0, 640)}\n…'
                                : _lastExportJson!,
                            language: 'json',
                            title: 'snapshot.oxbak',
                            showLineNumbers: false,
                            surfaceColor: c.surfaceSubtle,
                            headerColor: c.surfaceMuted,
                            borderColor: c.borderDefault,
                            mutedColor: c.contentSecondary,
                            copyBadgeBg: c.contentPrimary,
                            copyBadgeFg: c.surface,
                            successColor: c.statusSuccess,
                            monoStyle: t.typography.mono,
                            labelStyle: t.typography.label,
                            palette: OxSyntaxPalette.resolve(
                              brightness: t.brightness,
                              themeId: t.id,
                            ),
                            onCopied: () {
                              // 复制完整未截断 JSON 快照至剪贴板
                              Clipboard.setData(
                                ClipboardData(text: _lastExportJson!),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(height: sp.sectionGap),
                  OxCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '导入前预检报告',
                                style: t.typography.sectionTitle,
                              ),
                            ),
                            if (widget.providers != null)
                              OxButton(
                                label: '粘贴快照',
                                icon: Icons.content_paste_rounded,
                                tone: OxButtonTone.ghost,
                                size: OxButtonSize.compact,
                                onPressed: _pasteBackupFromClipboard,
                              ),
                          ],
                        ),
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
                            onPressed: _importingOperit ? null : _confirmAndImport,
                          ),
                      ],
                    ),
                  ),
                  if (widget.providers != null) ...[
                    SizedBox(height: sp.sectionGap),
                    OxListTile(
                      title: '导入旧版记忆',
                      subtitle: 'Java 版 L2/L3 记忆目录或本地备份 ZIP',
                        showChevron: true,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => JavaMemoryImportPage(
                              providers: widget.providers!,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: sp.sectionGap),
                    OxCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Operit 角色卡', style: t.typography.sectionTitle),
                          SizedBox(height: sp.xs),
                          Text(
                            '从角色卡 JSON、SQLite 角色库或 ZIP 新增 Agent。',
                            style: t.typography.bodyMuted,
                          ),
                          SizedBox(height: sp.md),
                          OxButton(
                            label: _importingOperit ? '正在处理角色卡' : '选择角色卡文件',
                            expanded: true,
                            onPressed: _importing || _importingOperit
                                ? null
                                : _importOperitRoles,
                          ),
                          if (_operitStatus != null) ...[
                            SizedBox(height: sp.sm),
                            Text(_operitStatus!, style: t.typography.bodyMuted),
                          ],
                        ],
                      ),
                    ),
                  ],
                  SizedBox(height: sp.sectionGap),
                  Text('历史备份', style: t.typography.sectionTitle),
                  SizedBox(height: sp.sm),
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: widget.providers == null
                        ? OxListTile(
                            leading: Icon(
                              Icons.archive_outlined,
                              size: 19,
                              color: c.inkMuted,
                            ),
                            title: 'orionekox_20261113.oxbak',
                            subtitle: '全部数据 · 4.2 MB（演示数据）',
                            trailing: const OxBadge(label: '可恢复'),
                            showDivider: false,
                            onTap: _confirmAndImport,
                          )
                        : OxListTile(
                            leading: Icon(
                              Icons.history_rounded,
                              size: 19,
                              color: c.inkMuted,
                            ),
                            title: '没有历史备份记录',
                            subtitle: '当前版本不扫描本地备份文件；'
                                '需要恢复时请点上方「粘贴快照」或直接粘贴备份内容预检。',
                            showDivider: false,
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

    return RepaintBoundary(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
        decoration: BoxDecoration(
          color: c.actionSurface,
          border: Border(
            bottom: BorderSide(color: c.border.withValues(alpha: 0.78)),
          ),
        ),
        child: inner,
      ),
    );
  }
}
