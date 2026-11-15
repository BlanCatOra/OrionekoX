import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class DangerZonePage extends StatelessWidget {
  const DangerZonePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '危险区域',
      subtitle: '每项操作均不可撤销',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('清空全部会话与缓存', style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text('影响：删除 28 个会话历史与附件，保留 Agent 与 API 凭据。',
                  style: t.typography.bodyMuted),
              SizedBox(height: sp.sm),
              OxButton(
                label: '清空会话数据',
                tone: OxButtonTone.danger,
                onPressed: () => OxDialog.confirm(
                  context,
                  title: '确认清空会话数据',
                  message: '此操作不可恢复，但会保留你的 Agent 与密钥。',
                  destructive: true,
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
              Text('重置整个应用', style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text('影响：删除全部会话、记忆、Agent、凭据并回到首次引导。',
                  style: t.typography.bodyMuted),
              SizedBox(height: sp.sm),
              OxButton(
                label: '重置应用',
                tone: OxButtonTone.danger,
                onPressed: () => OxDialog.confirm(
                  context,
                  title: '确认重置应用',
                  message: '所有本地数据将被永久抹除，请确保已完成 .oxbak 备份。',
                  destructive: true,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
