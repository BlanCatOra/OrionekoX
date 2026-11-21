import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class MessageDetailPage extends StatefulWidget {
  const MessageDetailPage({super.key, this.runtime, this.messageId});

  /// 聊天运行时；传入后显示该消息的真实详情。
  final OxChatRuntimeController? runtime;

  /// 目标消息标识。
  final String? messageId;

  @override
  State<MessageDetailPage> createState() => _MessageDetailPageState();
}

class _MessageDetailPageState extends State<MessageDetailPage> {
  bool _showRawMarkdown = false;

  @override
  void initState() {
    super.initState();
    widget.runtime?.addListener(_onRuntimeChanged);
  }

  @override
  void dispose() {
    widget.runtime?.removeListener(_onRuntimeChanged);
    super.dispose();
  }

  void _onRuntimeChanged() {
    if (mounted) setState(() {});
  }

  /// 目标消息；没有 runtime 或找不到时为空。
  OxChatMessage? get _message {
    final runtime = widget.runtime;
    final id = widget.messageId;
    if (runtime == null || id == null) return null;
    final idx = runtime.messages.indexWhere((m) => m.id == id);
    return idx == -1 ? null : runtime.messages[idx];
  }

  /// 副标题：有真实消息时显示它的标识与后端。
  String get _subtitle {
    final msg = _message;
    if (msg == null) return 'msg_094 · gemini-2.5-pro · 1.84s';
    final backend = msg.backend.isEmpty ? '本地' : msg.backend;
    return '${msg.id} · $backend · ${msg.deliveryState}';
  }

  /// 正文：真实消息优先，其次演示文本。
  String get _body {
    final msg = _message;
    if (msg == null) {
      return _showRawMarkdown
          ? '## 校验结果\n- 已迁移至 `material_ui`\n- 360dp 窄屏无溢出'
          : '校验结果：已迁移至 material_ui，360dp 窄屏无溢出。';
    }
    return _showRawMarkdown ? msg.rawMarkdown : msg.text;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final msg = _message;

    return OxPageScaffold(
      title: '消息详情',
      subtitle: _subtitle,
      children: [
        OxCard(
          highlighted: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Agent 当时做了什么与花了多少', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OxBadge(
                    label: msg != null && msg.inputTokens > 0
                        ? '输入 ${msg.inputTokens} tok'
                        : '输入 1,420 tok',
                    tone: OxBadgeTone.neutral,
                  ),
                  OxBadge(
                    label: msg != null && msg.outputTokens > 0
                        ? '输出 ${msg.outputTokens} tok'
                        : '输出 386 tok',
                    tone: OxBadgeTone.accent,
                  ),
                  OxBadge(
                    label: msg != null
                        ? (msg.deliveryState.isEmpty ? '已完成' : msg.deliveryState)
                        : '耗时 1.84s',
                    tone: OxBadgeTone.success,
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              Text(
                msg != null && msg.toolChain.isNotEmpty
                    ? '1. 接收系统指令与会话上下文\n'
                        '2. 执行 ${msg.toolChain.length} 次工具调用\n'
                        '3. 生成最终结构化回复'
                    : '1. 接收系统指令与 3 条置顶记忆\n2. 调用 workspace_reader 读取 ox_tokens.dart\n3. 生成最终结构化回复',
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('正文内容', style: t.typography.sectionTitle)),
                  OxButton(
                    label: _showRawMarkdown ? '渲染视图' : '原始 Markdown',
                    tone: OxButtonTone.ghost,
                    onPressed: () =>
                        setState(() => _showRawMarkdown = !_showRawMarkdown),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              Container(
                width: double.infinity,
                padding: _showRawMarkdown
                    ? EdgeInsets.all(sp.sm)
                    : EdgeInsets.zero,
                decoration: _showRawMarkdown
                    ? BoxDecoration(
                        color: t.colors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(t.radius.sm),
                        border: Border.all(color: t.colors.borderSubtle),
                      )
                    : null,
                child: Text(
                  _body,
                  style:
                      _showRawMarkdown ? t.typography.mono : t.typography.body,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (msg != null && msg.toolChain.isNotEmpty)
                for (final trace in msg.toolChain)
                  OxListTile(
                    leading: Icon(
                      Icons.handyman_outlined,
                      size: 18,
                      color: t.colors.inkMuted,
                    ),
                    title: '工具调用：${trace.toolName}',
                    subtitle: trace.outputSummary.isEmpty
                        ? '尚无结果'
                        : trace.outputSummary,
                    trailing: OxBadge(
                      label: trace.success ? '成功' : '失败',
                      tone: trace.success
                          ? OxBadgeTone.success
                          : OxBadgeTone.warning,
                    ),
                  )
              else
                OxListTile(
                  leading: Icon(
                    Icons.handyman_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: '工具调用：workspace_reader',
                  subtitle: '读取 lib/core/design_tokens/ox_tokens.dart · 42ms',
                  trailing:
                      const OxBadge(label: '成功', tone: OxBadgeTone.success),
                ),
              if (msg != null && msg.attachments.isNotEmpty)
                for (final a in msg.attachments)
                  OxListTile(
                    leading: Icon(
                      Icons.attach_file_rounded,
                      size: 18,
                      color: t.colors.inkMuted,
                    ),
                    title: '附件：${a.name}',
                    subtitle: '${a.kind.name} · ${a.sizeLabel}',
                  ),
              OxListTile(
                leading: Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: t.colors.inkMuted,
                ),
                title: '采样参数',
                subtitle: 'temperature=0.3 · thinking=medium',
                showDivider: false,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
