import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/container/ox_container_service.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'terminal_session_page.dart';

typedef OxUbuntuCliSelection = ({String backend, List<String> installed});

class ContainerManagePage extends StatefulWidget {
  const ContainerManagePage({
    super.key,
    this.providers,
    this.installIfMissing = false,
    this.terminalBridge,
    this.selectCli = false,
    this.workingDirectory,
  });

  /// 全局状态容器；传入后显示真实容器状态。
  final OxAppProviders? providers;
  final bool installIfMissing;
  final bool selectCli;
  final String? workingDirectory;
  @visibleForTesting
  final OxTerminalBridge? terminalBridge;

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
  OxHarnessCall? _cliRequest;
  List<String>? _installedClis;
  String? _cliMessage;
  bool? _claudeSessionReady;
  bool _terminalOpen = false;

  @override
  void initState() {
    super.initState();
    _refresh(installIfMissing: widget.installIfMissing);
  }

  @override
  void didUpdateWidget(ContainerManagePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.providers != widget.providers) {
      _forgetCliResults();
      _loaded = false;
      _refresh();
    }
  }

  void _forgetCliResults() {
    _cliRequest?.cancel();
    _cliRequest = null;
    _installedClis = null;
    _cliMessage = null;
    _claudeSessionReady = null;
  }

  @override
  void dispose() {
    _cliRequest?.cancel();
    _refreshScope.dispose();
    super.dispose();
  }

  /// 读取真实容器状态。
  Future<void> _refresh({bool installIfMissing = false}) async {
    final service = widget.providers?.containerService;
    if (service == null) return;
    await service.refresh(scope: _refreshScope);
    if (!mounted || service != widget.providers?.containerService) return;
    _loaded = true;
    if (!service.state.usable) _forgetCliResults();
    if (installIfMissing && service.state == OxContainerState.none) {
      await _install();
    } else {
      setState(() {});
    }
    if (mounted &&
        widget.selectCli &&
        service.state.usable &&
        _installedClis == null) {
      await _detectClis(reportFailure: false);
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

  Future<void> _detectClis({bool reportFailure = true}) async {
    final providers = widget.providers;
    if (providers == null ||
        !providers.containerService.state.usable ||
        _busy ||
        _cliRequest != null) {
      return;
    }
    final call = OxHarnessCall();
    setState(() {
      _cliRequest = call;
      _installedClis = null;
      _cliMessage = null;
      _claudeSessionReady = null;
    });
    bool current() =>
        mounted &&
        identical(providers, widget.providers) &&
        identical(call, _cliRequest) &&
        !call.isCancelled;
    try {
      final installed = await providers.harnessService.installedBackends(
        const OxHarnessConnectionConfig(
          harness: 'generic',
          endpoint: oxContainerHarnessEndpoint,
        ),
        call: call,
      );
      if (!current()) return;
      bool? claudeSessionReady;
      if (installed?.contains('claude') == true) {
        try {
          final cap = await providers.harnessService.nativeSessionCapabilities(
            const OxHarnessConnectionConfig(
              harness: 'claude',
              endpoint: oxContainerHarnessEndpoint,
            ),
            cwd: '/root',
            call: call,
          );
          if (cap.canBrowse) {
            claudeSessionReady = true;
          } else if (cap.state == 'sdk_required') {
            claudeSessionReady = false;
          }
        } on OxHarnessException {
          // CLI 清单可单独使用，会话组件检测可重试。
        }
      }
      if (!current()) return;
      setState(() {
        _installedClis = installed?.where(OxUbuntuCliLaunch.canOpen).toList();
        _claudeSessionReady = claudeSessionReady;
        if (installed == null && reportFailure) {
          _cliMessage = '当前 Ubuntu 桥接未提供 CLI 清单。';
        }
      });
    } on Exception catch (error) {
      if (!current() || !reportFailure) return;
      setState(() {
        _cliMessage = error is OxHarnessException
            ? error.message
            : '无法检测 Ubuntu 的 CLI，请在终端检查 Python 3 后重试。';
      });
    } finally {
      if (mounted && identical(call, _cliRequest)) {
        setState(() => _cliRequest = null);
      }
    }
  }

  String _cliDirectory(OxAppProviders providers) {
    final agent = providers.currentAgent;
    final path = (widget.workingDirectory ??
            (agent.harnessEndpoint == oxContainerHarnessEndpoint
                ? providers.resolveHarnessConfig(agent).cwd
                : ''))
        .trim();
    if (path.isEmpty) return '/root/workspace';
    if (path == '~') return '/root';
    if (path.startsWith('~/')) return '/root/${path.substring(2)}';
    return path.startsWith('/') ? path : '/root/$path';
  }

  Future<void> _openUbuntuTerminal({OxUbuntuCliLaunch? cli}) async {
    final providers = widget.providers;
    if (providers == null ||
        !providers.containerService.state.usable ||
        _busy ||
        _terminalOpen) {
      return;
    }
    if (cli != null && !cli.install) {
      if (_installedClis?.contains(cli.backend) != true) return;
      if (cli.directory != _cliDirectory(providers)) {
        setState(() {});
        OxToast.show(context, 'Agent 工作目录已更改，请核对后再打开。');
        return;
      }
      if (cli.shellCommand == null) {
        OxToast.show(context, '工作目录无法用于启动，请在 Agent 设置中检查路径。');
        return;
      }
    }
    _terminalOpen = true;
    try {
      await Navigator.of(context).push(
        OxPageRoute<void>(
          builder: (_) => TerminalSessionPage(
            providers: providers,
            bridge: widget.terminalBridge,
            ubuntu: true,
            ubuntuCli: cli,
            onUbuntuInstallerReady: cli?.install == true ? _detectClis : null,
          ),
        ),
      );
    } finally {
      _terminalOpen = false;
    }
  }

  bool _canInstallCli(String backend) {
    if (_installedClis?.contains(backend) != true) return true;
    return backend == 'claude' && _claudeSessionReady != true;
  }

  Future<void> _chooseInstallation() async {
    if (_busy || _terminalOpen || _cliRequest != null) return;
    final available = OxUbuntuCliLaunch.installLabels.entries
        .where((entry) => _canInstallCli(entry.key))
        .toList();
    if (available.isEmpty) return;
    final backend = await OxSheet.show<String>(
      context,
      title: '安装 CLI',
      child: Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in available)
              OxListTile(
                title: entry.key == 'claude' &&
                        _installedClis?.contains('claude') == true
                    ? '补装 Claude Code 会话组件'
                    : entry.value,
                trailing: const Icon(Icons.download_outlined),
                onTap: () => Navigator.of(context).pop(entry.key),
              ),
          ],
        ),
      ),
    );
    if (!mounted || backend == null) return;
    await _openUbuntuTerminal(cli: OxUbuntuCliLaunch.install(backend));
  }

  Widget _cliCard(BuildContext context, OxAppProviders providers) {
    final t = OxThemeScope.of(context);
    final installed = _installedClis;
    final checking = _cliRequest != null;
    final directory = installed?.isNotEmpty == true
        ? _cliDirectory(providers)
        : null;
    final status =
        _cliMessage ??
        switch (installed) {
          null => null,
          [] => 'Ubuntu 的 PATH 中未找到支持的 CLI。',
          _ => '工作目录 $directory',
        };
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('已安装 CLI', style: t.typography.cardTitle),
          if (status != null) ...[
            SizedBox(height: t.spacing.xs),
            Text(status, style: t.typography.bodyMuted),
          ],
          for (final cli in installed ?? <String>[]) ...[
            SizedBox(height: t.spacing.sm),
            Text(oxHarnessLabel(cli), style: t.typography.label),
            if (cli == 'claude' && _claudeSessionReady == false)
              Text('终端会话组件待安装', style: t.typography.bodyMuted),
            SizedBox(height: t.spacing.xs),
            Wrap(
              spacing: t.spacing.sm,
              runSpacing: t.spacing.xs,
              children: [
                OxButton(
                  label: '打开 CLI',
                  semanticLabel: '打开 ${oxHarnessLabel(cli)}',
                  tone: widget.selectCli
                      ? OxButtonTone.secondary
                      : OxButtonTone.primary,
                  onPressed: _busy
                      ? null
                      : () => _openUbuntuTerminal(
                          cli: OxUbuntuCliLaunch(
                            backend: cli,
                            directory: directory!,
                          ),
                        ),
                ),
                if (OxUbuntuCliLaunch.canLogin(cli))
                  OxButton(
                    label: '登录',
                    semanticLabel: '登录 ${oxHarnessLabel(cli)}',
                    tone: OxButtonTone.secondary,
                    onPressed: _busy
                        ? null
                        : () => _openUbuntuTerminal(
                            cli: OxUbuntuCliLaunch(
                              backend: cli,
                              directory: directory!,
                              login: true,
                            ),
                          ),
                  ),
                if (widget.selectCli)
                  OxButton(
                    label: '选用',
                    semanticLabel: '选用 ${oxHarnessLabel(cli)}',
                    onPressed: _busy || _terminalOpen || checking
                        ? null
                        : () => Navigator.of(context).pop<OxUbuntuCliSelection>((
                            backend: cli,
                            installed: List<String>.unmodifiable(installed!),
                          )),
                  ),
              ],
            ),
          ],
          SizedBox(height: t.spacing.sm),
          Wrap(
            spacing: t.spacing.sm,
            runSpacing: t.spacing.xs,
            children: [
              if (OxUbuntuCliLaunch.installLabels.keys.any(_canInstallCli))
                OxButton(
                  label: '安装 CLI',
                  icon: Icons.download_rounded,
                  tone: OxButtonTone.secondary,
                  onPressed: _busy || checking ? null : _chooseInstallation,
                ),
              OxButton(
                label: checking ? '检测中…' : '检测 CLI',
                icon: Icons.refresh_rounded,
                tone: OxButtonTone.secondary,
                busy: checking,
                onPressed: checking || _busy ? null : _detectClis,
              ),
            ],
          ),
        ],
      ),
    );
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
                      onPressed: _busy ? null : _openUbuntuTerminal,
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
        if (providers != null &&
            state.usable &&
            defaultTargetPlatform == TargetPlatform.android)
          _cliCard(context, providers),
      ],
    );
  }
}
