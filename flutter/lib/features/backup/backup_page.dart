import 'dart:async' show unawaited;
import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/backup/ox_backup_documents.dart';
import 'package:orionekox/core/services/backup/ox_legacy_local_backup.dart';
import 'package:orionekox/core/services/backup/ox_external_backup_documents.dart';
import 'package:orionekox/core/services/backup/ox_backup_workspace.dart';
import 'package:orionekox/core/services/backup/ox_backup_waifu.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/backup/ox_backup_history.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/settings/ox_data_usage.dart' show formatBytes;
import 'package:orionekox/core/services/backup/ox_operit_role_importer.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_chat/ox_chat.dart';
import 'java_memory_import_page.dart';

part 'workspace_backup_picker.dart';

enum ExportScope { all, selectedAgent, settingsOnly }

class BackupPage extends StatefulWidget {
  const BackupPage({super.key, this.providers}) : _firstSetupArchive = null;

  const BackupPage.forFirstSetup({
    super.key,
    required OxAppProviders providers,
    required String archive,
  }) : providers = providers, _firstSetupArchive = archive;

  /// 全局状态容器；传入后导出与预检走真实服务。
  final OxAppProviders? providers;
  final String? _firstSetupArchive;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  static const _filePicker = MethodChannel('orionekox/file_picker');

  ExportScope _scope = ExportScope.all;
  bool _importing = false;
  bool _exporting = false;
  String? _exportAgentId;
  int _exportRevision = 0;
  List<OxWorkspaceFile> _workspaceFiles = const [];
  bool _preflighting = false;
  int _previewRevision = 0;
  bool _importDone = false;
  String? _importSummary;
  String? _importWarning;
  String? _importError;
  Set<String> _missingCredentialSlots = const {};
  String? _workflowImport;
  bool _importingOperit = false;
  String? _operitStatus;

  /// 最近一次预检结果；没有 providers 时为 null。
  OxBackupPreflight? _preflight;

  /// 最近一次导出结果文本与真实快照内容。
  String? _exportMessage;
  OxBackupDocument? _lastDocument;
  String? get _lastExportJson => _lastDocument?.json;
  String _lastScopeLabel = '';
  List<OxBackupReceipt> _receipts = const [];
  bool _historyUnavailable = false;
  bool _historyDamaged = false;
  bool get _fromFirstSetup => widget._firstSetupArchive != null;

  OxBackupHistory? get _history {
    final path = widget.providers?.persistence?.filePath;
    return path == null || path.isEmpty ? null : OxBackupHistory(path);
  }

  @override
  void initState() {
    super.initState();
    if (widget._firstSetupArchive case final archive?) {
      _loadArchive(archive, fromFile: true);
    } else {
      _readHistory();
    }
  }

  @override
  void didUpdateWidget(BackupPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.providers != oldWidget.providers) {
      _exportRevision++;
      _workspaceFiles = const [];
      _lastDocument = null;
      _exportMessage = null;
      if (_workflowImport != null) {
        _workflowImport = null;
        _importDone = false;
        _importSummary = null;
        _importWarning = null;
      }
      _readHistory();
    }
  }

  void _readHistory() {
    try {
      _receipts = _history?.recent() ?? const [];
      _historyUnavailable = false;
      _historyDamaged = false;
    } catch (error) {
      _receipts = const [];
      _historyUnavailable = true;
      _historyDamaged = OxBackupHistory.isDamaged(error);
    }
  }

  Future<void> _clearHistory() async {
    final provider = widget.providers;
    final confirmed = await OxDialog.confirm(
      context,
      title: '清除导出记录？',
      message: '已导出的文件仍保存在所选位置。',
      confirmLabel: '清除记录',
    );
    if (!mounted || !confirmed || widget.providers != provider) return;
    try {
      _history?.clear();
      setState(_readHistory);
    } catch (_) {
      OxToast.show(context, '无法清除记录，请重试');
    }
  }

  Future<void> _rebuildHistory() async {
    final provider = widget.providers;
    final history = _history;
    if (history == null) return;
    final confirmed = await OxDialog.confirm(
      context,
      title: '重建导出记录库？',
      message: '原记录库会归档到资料目录。已导出的备份文件保存在原位置。',
      confirmLabel: '重建记录库',
    );
    if (!mounted || !confirmed || widget.providers != provider) return;
    try {
      final rebuilt = history.rebuildDamagedIndex();
      setState(_readHistory);
      if (rebuilt) OxToast.show(context, '导出记录库已重建');
    } catch (_) {
      setState(_readHistory);
      OxToast.show(context, '无法重建导出记录，请检查资料目录后重试');
    }
  }

  /// 大备份只展示预检报告，保留原文供确认后导入。
  final TextEditingController _backupCtrl = TextEditingController();
  String? _loadedArchive;
  String _inputLabel = '';
  String? _externalSummary;
  OxStagedLegacyLocalBackup? _stagedBackup;
  bool _choosingDocument = false;
  static const _maxEditorLength = 32 * 1024;
  // 给 Android 剪贴板的 UTF-16 文本和 Binder 包装预留空间。
  static const _androidClipboardLimit = 256 * 1024;
  String get _incoming => _loadedArchive ?? _backupCtrl.text;

  @override
  void dispose() {
    _replaceStagedBackup(null);
    _backupCtrl.dispose();
    super.dispose();
  }

  void _replaceStagedBackup(OxStagedLegacyLocalBackup? backup) {
    final previous = _stagedBackup;
    _stagedBackup = backup;
    if (previous != null && !identical(previous, backup)) {
      unawaited(previous.close());
    }
  }

  OxAgentSummary? _exportAgent(OxAppProviders app) =>
      app.activeAgentById(_exportAgentId ?? app.currentAgentId);

  void _setExportTarget(ExportScope scope, String? agentId) {
    setState(() {
      _scope = scope;
      _exportAgentId = agentId;
      _workspaceFiles = const [];
      _exportRevision++;
      _exportMessage = null;
      _lastDocument = null;
    });
  }

  Future<void> _pickExportAgent(OxAppProviders app) async {
    final agents = app.agents;
    final selected = _exportAgent(app);
    final id = await OxSheet.show<String>(
      context,
      title: '选择要导出的 Agent',
      child: Builder(builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final agent in agents)
            OxListTile(
              title: agent.name,
              leading: OxAvatar(name: agent.name, avatarSpec: agent.avatar, size: 32),
              selected: agent.id == selected?.id,
              onTap: () => Navigator.of(sheet).pop(agent.id),
            ),
        ],
      )),
    );
    if (!mounted || id == null || widget.providers != app || _scope != ExportScope.selectedAgent) return;
    if (id != selected?.id && app.activeAgentById(id) != null) {
      _setExportTarget(ExportScope.selectedAgent, id);
    }
  }

  Future<void> _pickWorkspace(OxAppProviders app) async {
    final revision = _exportRevision;
    final agent = _scope == ExportScope.selectedAgent ? _exportAgent(app)?.id : null;
    final result = await _chooseWorkspaceFiles(
      context,
      _workspaceChoices(app),
      _workspaceFiles,
      (file) => file.ownerId.isEmpty
          ? '共享'
          : app.workspaceAgent(file.ownerId)?.name ?? '',
    );
    if (!mounted ||
        result == null ||
        _exportRevision != revision ||
        widget.providers != app ||
        (_scope == ExportScope.selectedAgent && agent != _exportAgent(app)?.id)) {
      return;
    }
    setState(() {
      _workspaceFiles = result;
      _exportRevision++;
      _lastDocument = null;
      _exportMessage = null;
    });
  }

  List<OxWorkspaceFile> _workspaceChoices(OxAppProviders app) {
    if (_scope == ExportScope.settingsOnly) return const [];
    if (_scope == ExportScope.selectedAgent) {
      final agent = _exportAgent(app);
      return agent == null ? const [] : app.workspaceStore.filesForOwner(agent.id);
    }
    return app.workspaceStore.allFiles.where(
      (file) => file.ownerId.isEmpty || app.workspaceAgent(file.ownerId) != null,
    ).toList();
  }

  List<Widget> _workspaceExportRows(OxAppProviders app) {
    final choices = _workspaceChoices(app).where(OxBackupWorkspace.eligible);
    if (choices.isEmpty && _workspaceFiles.isEmpty) return const [];
    final title = switch (_scope) {
      ExportScope.selectedAgent => '专属工作区文本',
      _ => choices.any((file) => file.ownerId.isNotEmpty)
          ? '工作区文本'
          : '共享工作区文本',
    };
    return [
      OxListTile(
        title: title,
        subtitle: _workspaceFiles.isEmpty ? '未选择' : '已选 ${_workspaceFiles.length} 份',
        showChevron: true,
        onTap: _exporting ? null : () => _pickWorkspace(app),
      ),
    ];
  }

  /// 执行导出：有 providers 时生成真实快照。
  Future<void> _export() async {
    if (_exporting) return;
    final providers = widget.providers;
    if (providers == null) {
      setState(() {
        _exportMessage = '预览模式：未连接真实数据';
        _lastDocument = null;
      });
      return;
    }
    final choice = _scope;
    final agent = _exportAgent(providers);
    if (choice == ExportScope.selectedAgent && agent == null) return;
    final agentId = agent?.id ?? '';
    final revision = _exportRevision;
    final scope = switch (choice) {
      ExportScope.all => OxBackupScope.all,
      ExportScope.selectedAgent => OxBackupScope.selectedAgent,
      ExportScope.settingsOnly => OxBackupScope.settingsOnly,
    };
    setState(() => _exporting = true);
    try {
      final document = await providers.backupService.exportDocument(
        scope,
        agentId: agentId,
        workspaceFiles: _workspaceFiles,
      );
      if (!mounted || revision != _exportRevision || widget.providers != providers ||
          (choice == ExportScope.selectedAgent && _exportAgent(providers)?.id != agentId)) {
        return;
      }
      final missing = document.missingPhotos;
      setState(() {
        _exportMessage = [
          '已生成快照 ${document.size} 字节',
          if (_workspaceFiles.isNotEmpty)
            '含 ${_workspaceFiles.length} 份${_workspaceFiles.any((file) => file.ownerId.isNotEmpty) ? '工作区文本' : '共享文本'}',
          if (missing > 0) '$missing 张头像的原图不可读取',
          if (document.missingWallpaper) '缺少壁纸原图',
          if (document.missingCompanionPhotos > 0) '${document.missingCompanionPhotos} 张陪伴形象缺少原图',
          if (document.waifuFiles > 0) '含 ${document.waifuFiles} 份切句规则',
          if (document.unavailableWaifu > 0) '跳过 ${document.unavailableWaifu} 份无效或无法读取的切句规则',
        ].join('，');
        _lastDocument = document;
        _lastScopeLabel = choice == ExportScope.selectedAgent ? agent!.name : scope.label;
      });
    } catch (error) {
      if (mounted && revision == _exportRevision && widget.providers == providers) {
        setState(() {
          _exportMessage = switch (error) {
            OxMemoryStorageException() => error.message,
            FormatException() => error.message,
            _ => '无法读取备份资料，请检查可用空间和读取权限后重试。',
          };
          _lastDocument = null;
        });
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _loadArchive(
    String raw, {
    required bool fromFile,
    String? label,
    String? externalSummary,
    OxStagedLegacyLocalBackup? stagedBackup,
  }) {
    _importDone = false;
    _externalSummary = externalSummary;
    _replaceStagedBackup(stagedBackup);
    if (fromFile || raw.length > _maxEditorLength) {
      _loadedArchive = raw;
      _inputLabel = label ?? (fromFile ? '已读取备份文件' : '已粘贴快照');
      _backupCtrl.clear();
    } else {
      _loadedArchive = null;
      _backupCtrl.text = raw;
    }
    _runPreflight();
  }

  void _editBackup(String raw) {
    if (raw.length > _maxEditorLength) {
      _loadArchive(raw, fromFile: false);
      return;
    }
    _importDone = false;
    _runPreflight();
  }

  Future<void> _pasteBackupFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted) return;
      final raw = data?.text ?? '';
      if (raw.trim().isEmpty) {
        OxToast.show(context, '剪贴板为空');
        return;
      }
      _loadArchive(raw, fromFile: false);
    } on PlatformException {
      if (mounted) OxToast.show(context, '无法读取剪贴板，可选择备份文件');
    }
  }

  Future<void> _pickExternalSource() async {
    final source = await OxSheet.show<OxExternalBackupSource>(
      context,
      title: '选择备份来源',
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final source in OxExternalBackupSource.values)
              OxListTile(
                title: source.label,
                leading: const Icon(Icons.archive_outlined),
                showChevron: true,
                onTap: () => Navigator.of(sheet).pop(source),
              ),
          ],
        ),
      ),
    );
    if (mounted && source != null) {
      await _selectDocument(save: false, external: source);
    }
  }

  Future<OxExternalBackupDocument?> _openExternalSource(
    OxExternalBackupSource source,
  ) async {
    if (source != OxExternalBackupSource.legacyLocalBackup) {
      return OxExternalBackupDocuments.open(source);
    }
    final local = await OxExternalBackupDocuments.listLegacyLocalBackups();
    if (!mounted) return null;
    if (local.isEmpty) return OxExternalBackupDocuments.open(source);
    final path = await OxSheet.show<String>(
      context,
      title: '本机旧备份',
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            OxListTile(
              title: '从文件选择 ZIP',
              leading: const Icon(Icons.folder_open_outlined),
              showChevron: true,
              onTap: () => Navigator.of(sheet).pop(''),
            ),
            for (final backup in local)
              OxListTile(
                title: backup.name,
                subtitle: formatBytes(backup.bytes),
                leading: const Icon(Icons.archive_outlined),
                showChevron: true,
                onTap: () => Navigator.of(sheet).pop(backup.path),
              ),
          ],
        ),
      ),
    );
    if (path == null || !mounted) return null;
    return path.isEmpty
        ? OxExternalBackupDocuments.open(source)
        : OxExternalBackupDocuments.read(path, source);
  }

  Future<void> _selectDocument({
    required bool save,
    OxExternalBackupSource? external,
  }) async {
    if (_choosingDocument || _importing || _importingOperit) return;
    final snapshot = _lastDocument;
    final history = _history;
    final provider = widget.providers;
    final scope = _lastScopeLabel;
    if (save && snapshot == null) return;
    setState(() => _choosingDocument = true);
    try {
      if (save) {
        final saved = await OxBackupDocuments.saveWithLocation(snapshot!.json);
        if (saved == null) return;
        var feedback = '已保存备份文件';
        try {
          history?.record(name: saved.name, scope: scope, bytes: snapshot.size, destination: saved.path);
        } catch (_) {
          feedback = '已保存备份文件，导出记录写入失败';
        }
        if (mounted && widget.providers == provider) {
          setState(_readHistory);
          OxToast.show(context, feedback);
        }
      } else if (external != null) {
        final document = await _openExternalSource(external);
        if (document == null) return;
        if (!mounted || widget.providers != provider) {
          await document.stagedFiles?.close();
          return;
        }
        _loadArchive(
          document.json,
          fromFile: true,
          label: external == OxExternalBackupSource.legacyLocalBackup
              ? external.label
              : '${external.label} 备份',
          stagedBackup: document.stagedFiles,
          externalSummary: [
            if (document.agentName case final name?)
              name
            else if (document.agents > 0)
              '${document.agents} 个 Agent',
            if (document.hasLegacyMemory) '1 份旧记忆',
            if (document.providers > 0) '${document.providers} 个 Provider',
            if (document.conversations > 0) '${document.conversations} 段会话',
            if (document.groups > 0) '${document.groups} 个旧群聊',
            if (document.memoryRecords > 0) '${document.memoryRecords} 条旧记忆',
            if (document.hasHomeLayout) '含首页布局',
            if (document.appearancePresets > 0)
              '${document.appearancePresets} 个外观预设',
            if (document.unavailableAppearanceAssets > 0)
              '${document.unavailableAppearanceAssets} 项外观素材缺少原件',
            if (document.mcpServers > 0) '${document.mcpServers} 个停用的 MCP',
            if (document.attachments > 0) '${document.attachments} 份附件原件',
            if (document.missingAttachments > 0)
              '${document.missingAttachments} 份附件缺少原件',
            if (document.unavailableCredentials > 0)
              '${document.unavailableCredentials} 项凭据需重新配置',
            for (final entry in document.unreadableSections)
              '$entry读取失败',
            if (document.skills > 0) '${document.skills} 个技能',
          ].join(' · '),
        );
      } else {
        final input = await OxBackupDocuments.open();
        if (mounted && input != null) _loadArchive(input, fromFile: true);
      }
    } on FormatException catch (error) {
      if (mounted) OxToast.show(context, error.message);
    } catch (_) {
      if (mounted) {
        OxToast.show(context, save ? '无法写入备份文件，请检查所选位置' : '无法读取备份文件，请检查文件和读取权限');
      }
    } finally {
      if (mounted) setState(() => _choosingDocument = false);
    }
  }

  /// 执行预检：只读核对，不写入。
  Future<void> _runPreflight() async {
    final providers = widget.providers;
    if (providers == null) return;
    final revision = ++_previewRevision;
    final input = _incoming;
    if (input.trim().isEmpty) {
      setState(() {
        _preflighting = false;
        _preflight = null;
        _importError = null;
      });
      return;
    }
    setState(() {
      _preflighting = true;
      _preflight = null;
      _importError = null;
    });
    final result = await providers.backupService.preflightDocument(
      input,
      stagedBackup: _stagedBackup,
    );
    if (!mounted || revision != _previewRevision) return;
    setState(() {
      _preflight = result;
      _preflighting = false;
    });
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

  void _showWaifuReview(OxWaifuBackupReview review) {
    final rows = review.details;
    OxSheet.show<void>(
      context,
      title: '切句规则预检',
      bodyHandlesScroll: true,
      child: ListView.builder(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: rows.length,
        itemBuilder: (_, index) {
          final row = rows[index];
          return OxListTile(title: row.name, subtitle: '${row.id} · ${row.result}');
        },
      ),
    );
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
    if (_preflighting || _importing || _choosingDocument) return;
    final raw = _incoming;
    await _runPreflight();
    if (!mounted || _incoming != raw) return;
    final preflight = _preflight;
    if (preflight == null || !preflight.ok) return;

    final ok = await OxDialog.confirm(
      context,
      title: '确认执行导入',
      message: [
        if (_externalSummary case final summary?) ...[
          summary,
          if (preflight.conflicts > 0) '将覆盖 ${preflight.conflicts} 项已有资料。',
          if (preflight.missingSources > 0) '缺少 ${preflight.missingSources} 份原件。',
        ] else if (preflight.settingsOnly)
          '将更新 ${preflight.conflicts} 项设置。'
        else
          '将覆盖 ${preflight.conflicts} 项，保留本地 ${preflight.preservedLocal} 项，跳过 ${preflight.missingSources} 项缺失。',
        if (preflight.missingWallpaper) '缺少壁纸原图，保留本机壁纸。',
        if (preflight.workflowSummary.isNotEmpty) preflight.workflowSummary,
        if (preflight.terminalHistorySummary.isNotEmpty) preflight.terminalHistorySummary,
        if (preflight.chatSourceSummary.isNotEmpty) preflight.chatSourceSummary,
        if (preflight.chatChanges.entries > 0) preflight.chatChanges.summary(),
        ...preflight.memoryDeletion.summary,
        if (preflight.workspace case final workspace?) workspace.summary,
        if (preflight.waifu case final rules?) rules.summary,
      ].join('\n'),
      confirmLabel: '开始导入',
      destructive: true,
    );
    if (!ok || !mounted || _incoming != raw) return;

    setState(() {
      _importing = true;
      _importDone = false;
      _importSummary = null;
      _importWarning = null;
      _workflowImport = null;
    });
    try {
      final importRes = await providers.importBackupJson(
        raw,
        completeFirstSetup: _fromFirstSetup,
        stagedBackup: _stagedBackup,
        reviewedWorkspace: preflight.workspace,
        reviewedWaifu: preflight.waifu,
        reviewedChatSources: preflight.chatSourceCopies,
        reviewedChatChanges: preflight.chatChanges,
        reviewedMemoryDeletion: preflight.memoryDeletion,
      );
      if (!mounted) return;
      _replaceStagedBackup(null);
      setState(() {
        _importing = false;
        _importDone = true;
        _importSummary = _externalSummary != null
            ? '备份已合并'
            : preflight.settingsOnly
            ? '已更新 ${preflight.conflicts} 项设置'
            : '导入完成：已处理 ${preflight.entries} 项，覆盖 ${preflight.conflicts} 项';
        if (preflight.chatChanges.entries > 0) {
          _importSummary = '$_importSummary。${preflight.chatChanges.summary(applied: true)}';
        }
        _importWarning = importRes.warningMessage;
        _missingCredentialSlots = importRes.missingCredentialSlots;
      });
    } catch (e) {
      if (!mounted) return;
      if (e is OxWorkflowBackupPending) {
        _replaceStagedBackup(null);
        setState(() {
          _importing = false;
          _importDone = true;
          _importSummary = '备份已保存';
          _importWarning = _fromFirstSetup
              ? [e.message, ?e.warning].join('\n')
              : e.warning;
          _workflowImport = e.importId;
        });
        return;
      }
      if (_fromFirstSetup && providers.onboardingCompleted) {
        _replaceStagedBackup(null);
        setState(() {
          _importing = false;
          _importDone = true;
          _importError = switch (e) {
            OxMemoryStorageException() => e.message,
            FormatException() => e.message,
            _ => '部分资料待恢复，请重新打开应用后重试。',
          };
        });
        return;
      }
      if (e is OxVaultException) {
        setState(() {
          _importing = false;
          _importError = e.message;
        });
        return;
      }
      if (e is FormatException &&
          (e is OxWaifuBackupChanged ||
           e is OxWorkspaceBackupChanged ||
           e is OxBackupChatSourcesChanged ||
           e is OxBackupChatChanged ||
           e is OxBackupMemoryDeletionChanged ||
           e is OxBackupPreferencesChanged)) {
        setState(() => _importing = false);
        await _runPreflight();
        if (mounted) OxToast.show(context, e.message);
        return;
      }
      setState(() {
        _importing = false;
        _importDone = false;
        _preflight = OxBackupPreflight(
          ok: false,
          message: switch (e) {
            OxMemoryStorageException() => e.message,
            FormatException() => e.message,
            FileSystemException() => '无法保存备份资料，请检查可用空间和写入权限后重试',
            _ => providers.lastCredentialError ?? '导入失败，请检查备份后重试',
          },
        );
      });
    }
  }

  void _resumeWorkflowImport(OxAppProviders app, String id) {
    try {
      app.ensureWorkflowBackupRestored(expectedImport: id);
      if (mounted) OxToast.show(context, '工作流已恢复');
    } on FormatException catch (error) {
      if (mounted) OxToast.show(context, error.message);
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

  Widget _buildFirstSetupReceipt(OxThemeTokens t, OxAppProviders app) {
    final missing = _missingCredentialSlots;
    final needsModel = !app.hasConfiguredProvider;
    final credentials = [
      for (final provider in app.providers) ...[
        if (missing.contains(OxStateSecretCodec.providerApiKeySlot(provider.id)) ||
            (provider.selectedModel.trim().isNotEmpty &&
                provider.endpoint.trim().isNotEmpty &&
                !provider.hasConfiguredEndpoint &&
                provider.authType.trim().toLowerCase() != 'custom'))
          '模型服务「${provider.name}」的 API Key',
        if (missing.contains(OxStateSecretCodec.providerHeadersSlot(provider.id)) ||
            (provider.selectedModel.trim().isNotEmpty &&
                provider.endpoint.trim().isNotEmpty &&
                !provider.hasConfiguredEndpoint &&
                provider.authType.trim().toLowerCase() == 'custom'))
          '模型服务「${provider.name}」的认证请求头',
      ],
      for (final agent in [...app.agents, ...app.archivedAgents])
        if (OxStateSecretCodec.slotsForAgent(agent.id).any(missing.contains))
          'Agent「${agent.name}」的连接凭据',
      for (final server in app.mcpServers)
        if (OxStateSecretCodec.slotsForMcpServer(server.id).any(missing.contains) ||
            (server.usesOAuth && server.oauth == null))
          'MCP「${server.name}」的认证凭据',
      for (final entry in app.customVaultEntries)
        if (missing.contains(OxStateSecretCodec.customVaultSlot(entry.id)))
          '保险箱「${entry.name}」',
    ];
    final sp = t.spacing;
    return Scaffold(
      backgroundColor: t.colors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(sp.pageHorizontal),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      header: true,
                      liveRegion: true,
                      child: Text(
                        _workflowImport != null || _importError != null
                            ? '备份已保存'
                            : '备份已恢复',
                        style: t.typography.sectionTitle,
                      ),
                    ),
                    if (_importError case final error?) ...[
                      SizedBox(height: sp.sm),
                      Text(error, style: t.typography.bodyMuted),
                    ],
                    if (_importWarning case final warning?) ...[
                      SizedBox(height: sp.sm),
                      Text(warning, style: t.typography.bodyMuted),
                    ],
                    if (credentials.isNotEmpty) ...[
                      SizedBox(height: sp.sm),
                      Text('在设置中补齐凭据', style: t.typography.cardTitle),
                      for (final detail in credentials)
                        Text(detail, style: t.typography.body),
                    ] else if (needsModel) ...[
                      SizedBox(height: sp.sm),
                      Text(
                        '可在设置中配置模型服务。',
                        style: t.typography.bodyMuted,
                      ),
                    ],
                    SizedBox(height: sp.md),
                    OxButton(
                      label: '进入应用',
                      expanded: true,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final app = widget.providers;
    if (_fromFirstSetup && _importDone && app != null) {
      return _buildFirstSetupReceipt(t, app);
    }
    final agent = app == null ? null : _exportAgent(app);

    final page = Scaffold(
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
                  if (!_fromFirstSetup) OxCard(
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
                          onChanged: (scope) {
                            if (scope == _scope) return;
                            _setExportTarget(scope, _exportAgentId ?? widget.providers?.currentAgentId);
                          },
                        ),
                        if (_scope == ExportScope.settingsOnly) ...[
                          SizedBox(height: sp.sm),
                          Text('外观、动效、启动页、语言与通知偏好', style: t.typography.bodyMuted),
                        ],
                        if (_scope == ExportScope.selectedAgent && app != null)
                          OxListTile(
                            title: agent?.name ?? '选择 Agent',
                            leading: agent == null ? null : OxAvatar(name: agent.name, avatarSpec: agent.avatar, size: 30),
                            showChevron: app.agents.length > 1 || agent == null,
                            onTap: app.agents.length > 1 || agent == null ? () => _pickExportAgent(app) : null,
                          ),
                        if (_scope != ExportScope.settingsOnly && app != null)
                          ..._workspaceExportRows(app),
                        SizedBox(height: sp.md),
                        OxButton(
                          label: _exporting ? '正在生成备份' : '导出为 .oxbak',
                          expanded: true,
                          onPressed: _exporting || (_scope == ExportScope.selectedAgent && app != null && agent == null)
                              ? null : _export,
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
                            copyText: _lastExportJson,
                            showCopyButton: !Platform.isAndroid ||
                                _lastExportJson!.length <= _androidClipboardLimit,
                          ),
                          SizedBox(height: sp.sm),
                          OxButton(
                            label: '保存 .oxbak 文件',
                            icon: Icons.save_outlined,
                            tone: OxButtonTone.secondary,
                            onPressed: _choosingDocument
                                ? null
                                : () => _selectDocument(save: true),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!_fromFirstSetup) SizedBox(height: sp.sectionGap),
                  OxCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('导入前预检报告', style: t.typography.sectionTitle),
                        if (widget.providers != null)
                          Wrap(
                            spacing: sp.sm,
                            children: [
                              OxButton(
                                label: '选择备份文件',
                                icon: Icons.folder_open_outlined,
                                tone: OxButtonTone.ghost,
                                size: OxButtonSize.compact,
                                onPressed: _choosingDocument || _importing
                                    ? null : () => _selectDocument(save: false),
                              ),
                              if (!_fromFirstSetup) OxButton(
                                label: '导入其他格式',
                                icon: Icons.move_to_inbox_outlined,
                                tone: OxButtonTone.ghost,
                                size: OxButtonSize.compact,
                                onPressed: _choosingDocument || _importing || _importingOperit
                                    ? null
                                    : _pickExternalSource,
                              ),
                              if (!_fromFirstSetup) OxButton(
                                label: '粘贴快照',
                                icon: Icons.content_paste_rounded,
                                tone: OxButtonTone.ghost,
                                size: OxButtonSize.compact,
                                onPressed: _importing ? null : _pasteBackupFromClipboard,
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
                          if (_loadedArchive != null)
                            OxListTile(
                              title: _inputLabel,
                              subtitle: _externalSummary,
                              subtitleMaxLines: null,
                              trailing: _fromFirstSetup ? null : OxButton(
                                label: '清除',
                                tone: OxButtonTone.ghost,
                                size: OxButtonSize.compact,
                                onPressed: _importing
                                    ? null
                                    : () => setState(() {
                                        _loadedArchive = null;
                                        _externalSummary = null;
                                        _replaceStagedBackup(null);
                                        _previewRevision++;
                                        _preflighting = false;
                                        _preflight = null;
                                        _importError = null;
                                        _importDone = false;
                                      }),
                              ),
                            )
                          else
                            OxTextField(
                              controller: _backupCtrl,
                              hint: '粘贴备份内容后预检',
                              mono: true,
                              maxLines: 4,
                              onChanged: _editBackup,
                            ),
                          SizedBox(height: sp.sm),
                          if (_preflight == null)
                            Text(
                              _preflighting ? '正在核对备份内容…' : '选择文件或粘贴备份内容后自动核对。',
                              style: t.typography.bodyMuted,
                            )
                          else if (!_preflight!.ok && _fromFirstSetup)
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                _preflight!.message,
                                style: t.typography.body.copyWith(color: c.statusError),
                              ),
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
                                if (_preflight!.waifu case final rules?) ...[
                                  Text(rules.summary, style: t.typography.body),
                                  OxButton(
                                    label: '查看各 Agent 切句规则',
                                    tone: OxButtonTone.ghost,
                                    size: OxButtonSize.compact,
                                    onPressed: () => _showWaifuReview(rules),
                                  ),
                                ],
                                if (_preflight!.workspace case final workspace?)
                                  Text(workspace.summary, style: t.typography.body),
                                if (_preflight!.workflowSummary.isNotEmpty)
                                  Text(_preflight!.workflowSummary, style: t.typography.body),
                                if (_preflight!.terminalHistorySummary.isNotEmpty)
                                  Text(_preflight!.terminalHistorySummary, style: t.typography.body),
                                if (_preflight!.chatChanges.entries > 0)
                                  Text(_preflight!.chatChanges.summary(), style: t.typography.body),
                                if (_preflight!.chatSourceSummary.isNotEmpty)
                                  Text(_preflight!.chatSourceSummary, style: t.typography.body),
                                for (final summary in _preflight!.memoryDeletion.summary)
                                  Text(summary, style: t.typography.body),
                                if (_preflight!.hasWallpaper)
                                  const OxBadge(label: '自定义壁纸', tone: OxBadgeTone.success),
                                if (_preflight!.missingWallpaper)
                                  const OxBadge(label: '缺少原图，保留本机壁纸', tone: OxBadgeTone.warning),
                                if (_preflight!.photoCount > 0)
                                  OxBadge(
                                    label: '照片头像 ${_preflight!.photoCount} 张',
                                    tone: OxBadgeTone.success,
                                  ),
                                if (_preflight!.missingPhotos > 0)
                                  OxBadge(
                                    label: '${_preflight!.missingPhotos} 张头像缺图，保留本机头像',
                                    tone: OxBadgeTone.warning,
                                  ),
                                if (_externalSummary == null)
                                  OxBadge(
                                    label: '可导入 ${_preflight!.entries} 项',
                                    tone: OxBadgeTone.success,
                                  ),
                                if (_externalSummary == null || _preflight!.conflicts > 0)
                                  OxBadge(
                                    label: _preflight!.settingsOnly
                                        ? '更新 ${_preflight!.conflicts} 项设置'
                                        : '冲突 ${_preflight!.conflicts} 项',
                                    tone: _preflight!.conflicts > 0
                                        ? OxBadgeTone.warning
                                        : OxBadgeTone.neutral,
                                  ),
                                if (!_preflight!.settingsOnly)
                                  OxBadge(
                                    label: '保留本地 ${_preflight!.preservedLocal} 项',
                                    tone: OxBadgeTone.neutral,
                                  ),
                                if (_preflight!.missingSources > 0)
                                  OxBadge(
                                    label: '缺失 ${_preflight!.missingSources} 项',
                                    tone: OxBadgeTone.danger,
                                  ),
                              ],
                            ),
                        ],
                        SizedBox(height: sp.md),
                        if (app != null)
                          ListenableBuilder(
                            listenable: app,
                            builder: (context, _) {
                              final pending = app.pendingWorkflowImport;
                              if (pending == null) return const SizedBox.shrink();
                              return Padding(
                                padding: EdgeInsets.only(bottom: sp.sm),
                                child: Wrap(
                                  spacing: sp.sm,
                                  runSpacing: sp.sm,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    const OxBadge(label: '工作流待恢复', tone: OxBadgeTone.warning),
                                    OxButton(
                                      label: '继续恢复工作流', size: OxButtonSize.compact,
                                      tone: OxButtonTone.secondary,
                                      onPressed: _importing ? null : () => _resumeWorkflowImport(app, pending),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        if (_importError case final error?) ...[
                          Text(error, style: t.typography.body.copyWith(color: t.colors.danger)),
                          SizedBox(height: sp.sm),
                        ],
                        if (_importing)
                          const OxLoadingState(
                            title: '正在导入归档',
                            progress: 0.85,
                          )
                        else if (_importDone) ...[
                          if (_workflowImport case final id? when app != null)
                            ListenableBuilder(
                              listenable: app,
                              builder: (context, _) => OxBadge(
                                label: app.workflowBackupApplied(id) ? '导入完成' : '备份已保存',
                                tone: _importWarning == null ? OxBadgeTone.success : OxBadgeTone.warning,
                              ),
                            )
                          else
                            OxBadge(
                              label: app == null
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
                            label: _importError == null ? '按预检方案导入' : '重试导入',
                            expanded: true,
                            onPressed: _importingOperit || _preflighting ||
                                (app != null && _preflight?.ok != true)
                                ? null : _confirmAndImport,
                          ),
                      ],
                    ),
                  ),
                  if (!_fromFirstSetup && widget.providers != null) ...[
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
                  if (!_fromFirstSetup) ...[
                    SizedBox(height: sp.sectionGap),
                    ..._exportHistory(t),
                  ],
                  SizedBox(height: sp.xl),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return _fromFirstSetup ? PopScope(canPop: !_importing, child: page) : page;
  }

  String? _exportFolder(OxBackupReceipt receipt) {
    final path = receipt.destination;
    if (path == null) return null;
    final parent = File(path).parent.path;
    final separator = Platform.pathSeparator;
    final parts = parent.split(separator).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return parent;
    final peers = {
      for (final other in _receipts)
        if (other.name == receipt.name && other.destination != null)
          File(other.destination!).parent.path,
    }..remove(parent);
    for (var depth = 1; depth < parts.length; depth++) {
      final suffix = parts.skip(parts.length - depth).join(separator);
      if (!peers.any((folder) => folder == suffix || folder.endsWith('$separator$suffix'))) return suffix;
    }
    return parent;
  }

  Future<void> _showExportLocation(OxBackupReceipt receipt) => OxSheet.show<void>(
    context,
    title: '保存位置',
    child: Builder(builder: (sheet) {
      final t = OxThemeScope.of(sheet);
      return SelectableText(receipt.destination!, style: t.typography.body);
    }),
  );

  List<Widget> _exportHistory(OxThemeTokens t) {
    final iconColor = t.colors.inkMuted;
    final preview = widget.providers == null;
    final children = <Widget>[];
    if (preview) {
      children.add(OxListTile(
        leading: Icon(Icons.archive_outlined, size: 19, color: iconColor),
        title: 'orionekox_20261113.oxbak',
        subtitle: '全部数据 · 4.2 MB（演示数据）',
        trailing: const OxBadge(label: '可恢复'),
        showDivider: false,
        onTap: _confirmAndImport,
      ));
    } else if (_receipts.isEmpty) {
      children.add(OxListTile(
        leading: Icon(Icons.history_rounded, size: 19, color: iconColor),
        title: _historyDamaged
            ? '导出记录库已损坏'
            : _historyUnavailable ? '暂时无法读取导出记录' : '没有历史备份记录',
        showDivider: false,
      ));
      if (_historyUnavailable) {
        children.add(Padding(
          padding: EdgeInsetsDirectional.only(start: t.spacing.md, end: t.spacing.md, bottom: t.spacing.md),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(
              spacing: t.spacing.sm,
              runSpacing: t.spacing.sm,
              children: [
                OxButton(
                  label: '重新读取', size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary, onPressed: () => setState(_readHistory),
                ),
                if (_historyDamaged)
                  OxButton(
                    label: '重建记录库', size: OxButtonSize.compact,
                    onPressed: _rebuildHistory,
                  ),
              ],
            ),
          ),
        ));
      }
    } else {
      final dates = MaterialLocalizations.of(context);
      for (final receipt in _receipts) {
        final time = dates.formatTimeOfDay(TimeOfDay.fromDateTime(receipt.savedAt),
            alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
        final folder = _exportFolder(receipt);
        children.add(OxListTile(
          leading: Icon(Icons.archive_outlined, size: 19, color: iconColor),
          title: receipt.name.isEmpty ? '备份文件' : receipt.name,
          subtitle: [if (folder != null) folder, receipt.scope, formatBytes(receipt.bytes),
            receipt.savedAt.toIso8601String().split('T').first, time].join(' · '),
          showChevron: folder != null,
          onTap: folder == null ? null : () => _showExportLocation(receipt),
          showDivider: receipt != _receipts.last,
        ));
      }
    }
    return [
      Row(children: [
        Expanded(child: Text('最近导出', style: t.typography.sectionTitle)),
        if (_receipts.isNotEmpty)
          IconButton(
            tooltip: '清除导出记录',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: _clearHistory,
          ),
      ]),
      SizedBox(height: t.spacing.sm),
      OxCard(padding: EdgeInsets.zero, child: Column(children: children)),
    ];
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final inner = SizedBox(
      height: sp.topBarHeight,
      child: Row(
        children: [
          if (_fromFirstSetup && _importing)
            const SizedBox(width: 48)
          else
            const OxTopBarBackAction(),
          Expanded(
            child: Text(
              _fromFirstSetup ? '从备份恢复' : '备份与导入导出',
              style: t.typography.topBarTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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
