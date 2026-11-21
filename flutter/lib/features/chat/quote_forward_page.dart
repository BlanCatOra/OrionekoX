import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class QuoteForwardPage extends StatefulWidget {
  const QuoteForwardPage({super.key, this.runtime});

  /// 聊天运行时；传入后引用与目标会话都来自真实数据。
  final OxChatRuntimeController? runtime;

  @override
  State<QuoteForwardPage> createState() => _QuoteForwardPageState();
}

class _QuoteForwardPageState extends State<QuoteForwardPage> {
  /// 选中的目标会话标识；空表示未选。
  String _targetSessionId = '';
  String _demoTarget = '架构审阅会话';
  final TextEditingController _noteController = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.runtime?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.runtime?.removeListener(_onChanged);
    _noteController.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 被引用的消息：优先高亮消息，其次最后一条助手消息。
  OxChatMessage? get _quoted {
    final runtime = widget.runtime;
    if (runtime == null) return null;
    final highlighted = runtime.highlightedMessageId;
    if (highlighted != null) {
      final idx = runtime.messages.indexWhere((m) => m.id == highlighted);
      if (idx >= 0) return runtime.messages[idx];
    }
    for (var i = runtime.messages.length - 1; i >= 0; i--) {
      if (!runtime.messages[i].isUser) return runtime.messages[i];
    }
    return null;
  }

  /// 引用文本：真实消息正文，没有时为空。
  String get _quoteText => _quoted?.text ?? '';

  /// 可转发的目标会话（排除当前会话）。
  List<OxChatSessionMeta> get _targets {
    final runtime = widget.runtime;
    if (runtime == null) return const <OxChatSessionMeta>[];
    return runtime.sessions
        .where((s) => s.id != runtime.activeSessionId)
        .toList();
  }

  /// 执行转发：把引用与附加说明作为新消息发到目标会话。
  ///
  /// 只切换会话并写入草稿，不自动发送——发送仍由用户在聊天页确认。
  void _forward() {
    final runtime = widget.runtime;
    if (runtime == null || _targetSessionId.isEmpty) return;
    final quote = _quoteText;
    final note = _noteController.text.trim();
    final body = StringBuffer();
    if (quote.isNotEmpty) body.writeln('> $quote');
    if (note.isNotEmpty) body.writeln(note);
    runtime.switchSession(_targetSessionId);
    runtime.saveDraft(body.toString().trim());
    Navigator.of(context).maybePop();
  }

  /// 目标会话显示名。
  String get _targetLabel {
    if (widget.runtime == null) return _demoTarget;
    if (_targetSessionId.isEmpty) return '未选择';
    final match = _targets.where((s) => s.id == _targetSessionId);
    return match.isEmpty ? '未选择' : match.first.title;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    const demoTargets = <String>['架构审阅会话', '日常整理会话', '新开独立会话'];

    return OxPageScaffold(
      title: '引用与转发',
      subtitle: '选择片段并发送到目标会话',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.format_quote_rounded,
                    size: 16,
                    color: t.colors.accentInk,
                  ),
                  SizedBox(width: sp.xs),
                  Text('已选引用片段', style: t.typography.label),
                ],
              ),
              SizedBox(height: sp.sm),
              Container(
                width: double.infinity,
                padding: EdgeInsets.only(left: sp.sm),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: t.colors.accentInk.withValues(alpha: 0.65),
                      width: 2.5,
                    ),
                  ),
                ),
                child: Text(
                  widget.runtime == null
                      ? '“OxGlassSurface 的 tier 必须是 OxGlassBlurTier 枚举，不能传整数。”'
                      : (_quoteText.isEmpty ? '当前没有可引用的消息' : '“$_quoteText”'),
                  style: t.typography.body,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: OxTextField(
            label: '附加说明',
            controller: _noteController,
            maxLines: 3,
          ),
        ),
        SizedBox(height: sp.md),
        Text('目标会话', style: t.typography.sectionTitle),
        SizedBox(height: sp.sm),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: widget.runtime == null
                ? [
                    for (var i = 0; i < demoTargets.length; i++)
                      OxListTile(
                        leading: Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 18,
                          color: demoTargets[i] == _demoTarget
                              ? t.colors.accentInk
                              : t.colors.inkMuted,
                        ),
                        title: demoTargets[i],
                        trailing: demoTargets[i] == _demoTarget
                            ? const OxBadge(
                                label: '已选',
                                tone: OxBadgeTone.accent,
                              )
                            : null,
                        showDivider: i < demoTargets.length - 1,
                        onTap: () => setState(() => _demoTarget = demoTargets[i]),
                      ),
                  ]
                : _targets.isEmpty
                    ? <Widget>[
                        OxListTile(
                          leading: Icon(
                            Icons.chat_bubble_outline_rounded,
                            size: 18,
                            color: t.colors.inkMuted,
                          ),
                          title: '没有其他会话可转发',
                          subtitle: '先创建另一个会话再回来。',
                          showDivider: false,
                        ),
                      ]
                    : [
                        for (var i = 0; i < _targets.length; i++)
                          OxListTile(
                            leading: Icon(
                              Icons.chat_bubble_outline_rounded,
                              size: 18,
                              color: _targets[i].id == _targetSessionId
                                  ? t.colors.accentInk
                                  : t.colors.inkMuted,
                            ),
                            title: _targets[i].title,
                            trailing: _targets[i].id == _targetSessionId
                                ? const OxBadge(
                                    label: '已选',
                                    tone: OxBadgeTone.accent,
                                  )
                                : null,
                            showDivider: i < _targets.length - 1,
                            onTap: () => setState(
                              () => _targetSessionId = _targets[i].id,
                            ),
                          ),
                      ],
          ),
        ),
        SizedBox(height: sp.lg),
        OxButton(
          label: '转发到「$_targetLabel」',
          expanded: true,
          onPressed: widget.runtime == null
              ? () => Navigator.of(context).maybePop()
              : (_targetSessionId.isEmpty
                  ? null
                  : () => _forward()),
        ),
      ],
    );
  }
}
