import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/container/ox_container_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'terminal_session_page.dart';

class ContainerManagePage extends StatefulWidget {
  const ContainerManagePage({
    super.key,
    this.providers,
    this.installIfMissing = false,
  });

  /// 全局状态容器；传入后显示真实容器状态。
  final OxAppProviders? providers;
  final bool installIfMissing;

  @override
  State<ContainerManagePage> createState() => _ContainerManagePageState();
}

enum _ArchiveStep { checking, confirming }

class _ContainerManagePageState extends State<ContainerManagePage> {
  /// 演示状态：仅在没有 providers 时使用。
  bool _demoRunning = true;

  /// 操作进行中，避免重复触发。
  bool _busy = false;
  _ArchiveStep? _archiveStep;
  bool _loaded = false;
  String? _archiveError;
  final _refreshScope = OxContainerRefreshScope();

  @override
  void initState() {
    super.initState();
    _refresh(installIfMissing: widget.installIfMissing);
  }

  @override
  void dispose() {
    _refreshScope.dispose();
    super.dispose();
  }

  /// 读取真实容器状态。
  Future<void> _refresh({bool installIfMissing = false}) async {
    final service = widget.providers?.containerService;
    if (service == null) return;
    await service.refresh(scope: _refreshScope);
    if (!mounted) return;
    _loaded = true;
    if (installIfMissing && service.state == OxContainerState.none) {
      await _install();
    } else {
      setState(() {});
    }
  }

  /// 安装容器。
  Future<void> _install() async {
    final service = widget.providers?.containerService;
    if (service == null || _busy) return;
    setState(() {
      _busy = true;
      _archiveError = null;
    });
    await service.install(scope: _refreshScope);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _installFromFile() async {
    final service = widget.providers?.containerService;
    final installer = service?.archiveInstaller;
    if (service == null || installer == null || _busy) return;
    setState(() {
      _busy = true;
      _archiveStep = _ArchiveStep.checking;
      _archiveError = null;
    });
    try {
      final archive = await installer.pickArchive();
      if (!mounted || archive == null || ModalRoute.of(context)?.isCurrent == false) return;
      if (service.state.usable || service.state.busy) return;
      setState(() => _archiveStep = _ArchiveStep.confirming);
      final confirmed = await OxDialog.confirm(
        context,
        title: '安装 Ubuntu Base？',
        message: '${archive.name}\n${archive.release}\n已通过官方 SHA-256 校验。',
        confirmLabel: '安装',
      );
      if (!mounted || !confirmed || service.state.usable || service.state.busy) return;
      setState(() => _archiveStep = null);
      await service.install(scope: _refreshScope, archive: archive);
    } on PlatformException catch (error) {
      _archiveError = error.message ?? '无法读取 Ubuntu 归档，请重新选择';
    } catch (error) {
      _archiveError = '无法读取 Ubuntu 归档：$error';
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _archiveStep = null;
        });
      }
    }
  }

  /// 取消安装。
  Future<void> _cancelInstall() async {
    final service = widget.providers?.containerService;
    if (service == null) return;
    await service.cancelInstall();
    if (mounted) setState(() {});
  }

  /// 启动或停止。
  Future<void> _toggleRunning() async {
    final service = widget.providers?.containerService;
    if (service == null) {
      setState(() => _demoRunning = !_demoRunning);
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    if (service.isRunning) {
      await service.stop();
    } else {
      await service.start();
    }
    if (mounted) setState(() => _busy = false);
  }

  OxBadgeTone _stateTone(OxContainerState state) {
    switch (state) {
      case OxContainerState.ready:
        return OxBadgeTone.success;
      case OxContainerState.installing:
        return OxBadgeTone.warning;
      case OxContainerState.error:
        return OxBadgeTone.danger;
      case OxContainerState.none:
        return OxBadgeTone.neutral;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final providers = widget.providers;
    final service = providers?.containerService;

    // 有真实服务时用它的状态，否则用演示状态。
    final state = service?.state ?? OxContainerState.ready;
    final running = service?.isRunning ?? _demoRunning;
    final error = _archiveError ?? service?.error ?? '';
    final diagnostics =
        service?.diagnostics ?? '磁盘占用 1.8 GB · Python 3.12 / Node 22 已就绪';
    final diskSize = RegExp(r'(?:^|; )size=([^;]+)').firstMatch(diagnostics)?.group(1);

    return OxPageScaffold(
      title: providers == null ? '容器管理' : 'Ubuntu 容器',
      children: [
        OxCard(
          highlighted: state.usable && running,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: state.usable && running
                          ? c.accentSoft
                          : c.surfaceMuted,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      Icons.inventory_2_outlined,
                      size: 20,
                      color: state.usable && running
                          ? c.accent
                          : c.contentSecondary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('Ubuntu', style: t.typography.cardTitle),
                  ),
                  const SizedBox(width: 8),
                  OxBadge(
                    label: state.label,
                    tone: _stateTone(state),
                  ),
                ],
              ),
              if (state.usable && diskSize != null) ...[
                SizedBox(height: sp.sm),
                Text('磁盘占用 $diskSize', style: t.typography.bodyMuted),
              ],
              if (providers == null) ...[
                SizedBox(height: sp.sm),
                Text(diagnostics, style: t.typography.bodyMuted),
              ],
              if (error.isNotEmpty) ...[
                SizedBox(height: sp.xs),
                Text(
                  error,
                  style: t.typography.bodyMuted.copyWith(color: c.danger),
                ),
              ],
              SizedBox(height: sp.md),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.sm,
                children: [
                  if (state == OxContainerState.none)
                    OxButton(
                      label: _busy && _archiveStep == null ? '安装中…' : '安装容器',
                      icon: Icons.download_rounded,
                      busy: _busy && _archiveStep == null,
                      onPressed: _busy ? null : _install,
                    ),
                  if (state == OxContainerState.installing)
                    OxButton(
                      label: '取消安装',
                      tone: OxButtonTone.secondary,
                      onPressed: _cancelInstall,
                    ),
                  if (state == OxContainerState.error)
                    OxButton(
                      label: _busy && _archiveStep == null ? '重试中…' : '重试安装',
                      busy: _busy && _archiveStep == null,
                      onPressed: _busy ? null : _install,
                    ),
                  if (_loaded && !state.usable && !state.busy && service?.archiveInstaller != null)
                    OxButton(
                      label: _archiveStep == _ArchiveStep.checking ? '核对归档…' : '从文件安装',
                      icon: Icons.folder_open_outlined,
                      tone: OxButtonTone.secondary,
                      busy: _archiveStep == _ArchiveStep.checking,
                      onPressed: _busy ? null : _installFromFile,
                    ),
                  if (state.usable)
                    OxButton(
                      label: running ? '停止容器' : '启动容器',
                      icon: running
                          ? Icons.stop_rounded
                          : Icons.play_arrow_rounded,
                      busy: _busy,
                      onPressed: _busy ? null : _toggleRunning,
                    ),
                  if (providers != null && state.usable)
                    OxButton(
                      label: '打开 Ubuntu 终端',
                      tone: OxButtonTone.secondary,
                      onPressed: () => Navigator.of(context).push(
                        OxPageRoute<void>(
                          builder: (_) => TerminalSessionPage(
                            providers: providers,
                            ubuntu: true,
                          ),
                        ),
                      ),
                    ),
                  if (providers != null)
                    OxButton(
                      label: '刷新状态',
                      icon: Icons.refresh_rounded,
                      tone: OxButtonTone.secondary,
                      onPressed: _refresh,
                    ),
                  if (state.usable && running)
                    OxButton(
                      label: '重建',
                      tone: OxButtonTone.danger,
                      onPressed: () => OxDialog.confirm(
                        context,
                        title: '重建容器',
                        message: '将清空容器内临时进程并保留挂载工作区。',
                        destructive: true,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
