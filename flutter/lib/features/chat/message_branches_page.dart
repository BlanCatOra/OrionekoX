import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class MessageBranchesPage extends StatefulWidget {
  const MessageBranchesPage({super.key, this.runtime, this.messageId});

  /// 聊天运行时；传入后显示该消息的真实分支。
  final OxChatRuntimeController? runtime;

  /// 目标消息标识。
  final String? messageId;

  @override
  State<MessageBranchesPage> createState() => _MessageBranchesPageState();
}

class _MessageBranchesPageState extends State<MessageBranchesPage> {
  static const List<String> _demoBranches = <String>[
    '分支 A（17:04）：直接给出修改后的单文件片段，未附带说明。',
    '分支 B（17:06 · 当前）：给出完整令牌层与三套主题适配代码，通过 analyze 校验。',
    '分支 C（17:09）：精简版重构方案，仅保留核心颜色与字号令牌。',
  ];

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

  String? _selectedId;
  int _demoActiveBranch = 1;

  String? get _messageId => _selectedId ?? widget.messageId;

  List<OxReplyVersion> get _versions =>
      widget.runtime?.replyVersions(_messageId ?? '') ??
      [
        for (var i = 0; i < _demoBranches.length; i++)
          (
            agentId: '',
            sessionId: '',
            messageId: '',
            legacyIndex: i,
            deliveryState: 'sent',
            text: _demoBranches[i],
            selected: i == _demoActiveBranch,
          ),
      ];

  @override
  void didUpdateWidget(covariant MessageBranchesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.runtime != widget.runtime) {
      oldWidget.runtime?.removeListener(_onRuntimeChanged);
      widget.runtime?.addListener(_onRuntimeChanged);
    }
    if (oldWidget.runtime != widget.runtime ||
        oldWidget.messageId != widget.messageId) {
      _selectedId = null;
    }
  }

  void _selectBranch(
    String owner,
    String? id,
    OxReplyVersion selected,
    int index,
  ) {
    final runtime = widget.runtime;
    if (runtime != null) {
      if (id == null || !runtime.selectReplyVersion(owner, id, selected)) {
        return;
      }
      setState(() => _selectedId = selected.messageId);
    } else {
      setState(() => _demoActiveBranch = index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final owner = widget.runtime?.activeSessionId ?? '';
    final id = _messageId;
    final versions = _versions;

    return OxPageScaffold(
      title: '消息分支对比',
      children: [
        if (versions.isEmpty) const Text('当前消息没有可比较的回复。'),
        ...List<Widget>.generate(versions.length, (i) {
          final active = versions[i].selected;
          final label = '版本 ${i + 1}';
          final text = versions[i].text;
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              highlighted: active,
              onTap: () => _selectBranch(owner, id, versions[i], i),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.cardTitle,
                        ),
                      ),
                      Text(
                        '${text.length} 字',
                        style: t.typography.mono.copyWith(color: c.inkMuted),
                      ),
                      const SizedBox(width: 8),
                      OxBadge(
                        label: active ? '当前主线' : '切换至此',
                        tone: active ? OxBadgeTone.accent : OxBadgeTone.neutral,
                      ),
                    ],
                  ),
                  SizedBox(height: sp.xs),
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(sp.sm),
                    decoration: BoxDecoration(
                      color: c.surfaceSubtle,
                      borderRadius: BorderRadius.circular(t.radius.sm),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: Text(versions[i].preview, style: t.typography.body),
                  ),
                  SizedBox(height: sp.xs),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OxButton(
                      label: '复制此版本',
                      icon: Icons.copy_rounded,
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: text.isEmpty
                          ? null
                          : () {
                              unawaited(
                                Clipboard.setData(ClipboardData(text: text)),
                              );
                              OxToast.show(
                                context,
                                '已复制$label',
                                tone: OxToastTone.success,
                              );
                            },
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
