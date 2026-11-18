import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 危险区域。
///
/// 「清空会话数据」会真正删除全部会话与缓存，只保留一个空会话；
/// 会话数来自真实运行时，未传 runtime 时显示「未知」而不是占位数字。
class DangerZonePage extends StatefulWidget {
  const DangerZonePage({super.key, this.runtime});

  /// 聊天运行时；传入后清空会真正生效。
  final OxChatRuntimeController? runtime;

  @override
  State<DangerZonePage> createState() => _DangerZonePageState();
}

class _DangerZonePageState extends State<DangerZonePage> {
  @override
  void initState() {
    super.initState();
    widget.runtime?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.runtime?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 当前会话数；未传 runtime 时为 -1。
  int get _sessionCount => widget.runtime?.sessions.length ?? -1;

  /// 清空会话数据；有 runtime 时真正执行。
  Future<void> _clearSessions() async {
    final runtime = widget.runtime;
    final confirmed = await OxDialog.confirm(
      context,
      title: '确认清空会话数据',
      message: runtime == null
          ? '此操作不可恢复，但会保留你的 Agent 与密钥。'
          : '将删除 $_sessionCount 个会话及其附件引用，保留 Agent 与密钥。'
              '此操作不可恢复。',
      destructive: true,
    );
    if (confirmed != true) return;
    if (runtime == null) return;
    runtime.clearAllSessions();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final count = _sessionCount;
    final hasLive = widget.runtime != null;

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
              Text(
                count < 0
                    ? '影响：删除全部会话历史与附件，保留 Agent 与 API 凭据。'
                    : '影响：删除 $count 个会话历史与附件，保留 Agent 与 API 凭据。',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: sp.sm),
              OxButton(
                label: '清空会话数据',
                tone: OxButtonTone.danger,
                onPressed: hasLive ? _clearSessions : null,
              ),
              if (!hasLive) ...[
                SizedBox(height: sp.xs),
                Text(
                  '未接入聊天运行时，无法执行清空。',
                  style: t.typography.bodyMuted,
                ),
              ],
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
              Text(
                '影响：删除全部会话、记忆、Agent、凭据并回到首次引导。',
                style: t.typography.bodyMuted,
              ),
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
