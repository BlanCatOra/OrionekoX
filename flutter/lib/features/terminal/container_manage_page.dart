import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class ContainerManagePage extends StatefulWidget {
  const ContainerManagePage({super.key});

  @override
  State<ContainerManagePage> createState() => _ContainerManagePageState();
}

class _ContainerManagePageState extends State<ContainerManagePage> {
  bool _running = true;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '容器管理',
      subtitle: 'ghcr.io/orionekox/runtime:v0.9',
      children: [
        OxCard(
          highlighted: _running,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('沙箱容器状态', style: t.typography.cardTitle)),
                  OxBadge(
                    label: _running ? '运行中' : '已停止',
                    tone: _running ? OxBadgeTone.success : OxBadgeTone.neutral,
                  ),
                ],
              ),
              SizedBox(height: sp.xs),
              Text('磁盘占用 1.8 GB · Python 3.12 / Node 22 已就绪',
                  style: t.typography.bodyMuted),
              SizedBox(height: sp.md),
              Wrap(
                spacing: sp.sm,
                children: [
                  OxButton(
                    label: _running ? '停止容器' : '启动容器',
                    onPressed: () => setState(() => _running = !_running),
                  ),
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
