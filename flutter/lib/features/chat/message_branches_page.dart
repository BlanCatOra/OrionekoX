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

  /// 目标消息；没有 runtime 或找不到时为空。
  OxChatMessage? get _message {
    final runtime = widget.runtime;
    final id = widget.messageId;
    if (runtime == null || id == null) return null;
    final idx = runtime.messages.indexWhere((m) => m.id == id);
    return idx == -1 ? null : runtime.messages[idx];
  }

  /// 分支列表：有真实消息时用它的分支，否则用演示数据。
  List<String> get _branches => _message?.branches ?? _demoBranches;

  int _demoActiveBranch = 1;

  /// 当前分支下标。
  int get _activeBranch => _message?.branchIndex ?? _demoActiveBranch;

  /// 切换分支：有真实消息时写回 runtime。
  void _selectBranch(int index) {
    final runtime = widget.runtime;
    final id = widget.messageId;
    if (runtime != null && id != null) {
      runtime.selectBranch(id, index);
    } else {
      setState(() => _demoActiveBranch = index);
    }
    OxToast.show(
      context,
      '已切换至版本 ${String.fromCharCode(65 + index)}',
      tone: OxToastTone.info,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    return OxPageScaffold(
      title: '消息分支对比',
      subtitle: '共 ${_branches.length} 个重新生成版本',
      children: [
        ...List<Widget>.generate(_branches.length, (i) {
          final active = i == _activeBranch;
          final label = '版本 ${String.fromCharCode(65 + i)}';
          final text = _branches[i];
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              highlighted: active,
              onTap: () => _selectBranch(i),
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
                    child: Text(text, style: t.typography.body),
                  ),
                  SizedBox(height: sp.xs),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OxButton(
                      label: '复制此版本',
                      icon: Icons.copy_rounded,
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: () {
                        unawaited(Clipboard.setData(ClipboardData(text: text)));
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
