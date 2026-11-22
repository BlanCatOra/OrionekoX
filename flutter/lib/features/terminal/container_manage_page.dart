import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/container/ox_container_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class ContainerManagePage extends StatefulWidget {
  const ContainerManagePage({super.key, this.providers});

  /// 全局状态容器；传入后显示真实容器状态。
  final OxAppProviders? providers;

  @override
  State<ContainerManagePage> createState() => _ContainerManagePageState();
}

class _ContainerManagePageState extends State<ContainerManagePage> {
  /// 演示状态：仅在没有 providers 时使用。
  bool _demoRunning = true;

  /// 操作进行中，避免重复触发。
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  /// 读取真实容器状态。
  Future<void> _refresh() async {
    final service = widget.providers?.containerService;
    if (service == null) return;
    await service.refresh();
    if (mounted) setState(() {});
  }

  /// 安装容器。
  Future<void> _install() async {
    final service = widget.providers?.containerService;
    if (service == null || _busy) return;
    setState(() => _busy = true);
    await service.install();
    if (mounted) setState(() => _busy = false);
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

  /// 按实际运行环境状态说明系统限制。
  ///
  /// 安装与恢复不会自动重放用户命令——这是设计保证，不是限制，
  /// 但用户需要知道「装好之后不会自动跑上次的命令」。
  String _limitationText(OxContainerState state, bool running) {
    switch (state) {
      case OxContainerState.none:
        return '未安装：容器内命令不可用。安装过程不会执行任何用户命令。';
      case OxContainerState.installing:
        return '安装中：此阶段不接受命令，取消后回到未安装。';
      case OxContainerState.error:
        return '容器不可用：需重试安装。已保存的终端历史不会被自动重放。';
      case OxContainerState.ready:
        return running
            ? '运行中：恢复会话不会自动重放上次的命令，需手动执行。'
            : '已就绪但未启动：启动后才能执行容器内命令。';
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
    final error = service?.error ?? '';
    final diagnostics =
        service?.diagnostics ?? '磁盘占用 1.8 GB · Python 3.12 / Node 22 已就绪';

    return OxPageScaffold(
      title: '容器管理',
      subtitle: providers == null
          ? 'ghcr.io/orionekox/runtime:v0.9'
          : '本机隔离沙箱 · proot 运行时',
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
                    child: Text('沙箱容器状态', style: t.typography.cardTitle),
                  ),
                  const SizedBox(width: 8),
                  OxBadge(
                    label: state.label,
                    tone: _stateTone(state),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: c.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: c.borderDefault,
                    width: 0.75,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    for (final seg in diagnostics.contains('; ')
                        ? diagnostics.split('; ')
                        : <String>[diagnostics])
                      Text(
                        seg.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.mono.copyWith(
                          fontSize: t.typography.sp(11.5, max: 15.9),
                          height: 1.52,
                          color: c.contentPrimary,
                        ),
                      ),
                  ],
                ),
              ),
              if (error.isNotEmpty) ...[
                SizedBox(height: sp.xs),
                Text(
                  error,
                  style: t.typography.bodyMuted.copyWith(color: c.danger),
                ),
              ],
              // 系统限制按实际状态显示。
              if (providers != null) ...[
                SizedBox(height: sp.sm),
                Text(
                  _limitationText(state, running),
                  style: t.typography.bodyMuted,
                ),
              ],
              SizedBox(height: sp.md),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.sm,
                children: [
                  if (state == OxContainerState.none)
                    OxButton(
                      label: _busy ? '安装中…' : '安装容器',
                      icon: Icons.download_rounded,
                      busy: _busy,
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
                      label: _busy ? '重试中…' : '重试安装',
                      busy: _busy,
                      onPressed: _busy ? null : _install,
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
        SizedBox(height: sp.md),
        OxCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.shield_outlined,
                  size: 18,
                  color: c.contentSecondary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('隔离与挂载策略', style: t.typography.cardTitle),
                    SizedBox(height: sp.xxs),
                    Text(
                      '容器仅挂载当前工作区目录，隔离运行时状态与历史归档相互独立。',
                      style: t.typography.bodyMuted,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
