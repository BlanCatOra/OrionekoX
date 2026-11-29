import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profile_receipt.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_receipt.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class FirstRequestProfile extends StatefulWidget {
  const FirstRequestProfile(this.receipt, {super.key, this.operit});

  final OxPromptProfileReceipt? receipt;
  final OxOperitPromptReceipt? operit;

  @override
  State<FirstRequestProfile> createState() => _FirstRequestProfileState();
}

class _FirstRequestProfileState extends State<FirstRequestProfile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final receipt = widget.receipt;
    final profile = receipt?.profile;
    final hostContext = receipt?.hostContext == true;
    final placements = receipt?.placements;
    final sentKeys = {for (final row in placements ?? const []) row.key};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: _expanded,
          child: OxListTile(
            title: hostContext ? '本轮提示词配置' : '首次请求提示词配置',
            horizontalPadding: 0,
            showDivider: false,
            trailing: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            onTap: () => setState(() => _expanded = !_expanded),
          ),
        ),
        if (_expanded)
          if (receipt == null)
            Text('本轮提示词配置未记录。', style: t.typography.bodyMuted)
          else if (profile == null)
            Text('本轮未匹配提示词配置。', style: t.typography.bodyMuted)
          else ...[
            Text(
              '${profile.name} · v${profile.version}',
              style: t.typography.label,
            ),
            Text(
              '来源 ${oxProfileMatchLabels[profile.source]!}',
              style: t.typography.bodyMuted,
            ),
            if (hostContext) Text('宿主系统上下文', style: t.typography.bodyMuted),
            SizedBox(height: t.spacing.xs),
            if (receipt.enabledBlocks.isEmpty)
              Text('无启用区块', style: t.typography.bodyMuted)
            else if (placements == null) ...[
              Text(
                '启用区块 ${receipt.enabledBlocks.map((key) => oxProfileBlockNames[key]!).join('、')}',
                style: t.typography.body,
              ),
              Text('预处理已改动消息，最终区块位置未记录。', style: t.typography.bodyMuted),
            ] else ...[
              for (final row in placements)
                Text(
                  [
                    oxProfileBlockNames[row.key]!,
                    if (!hostContext) row.role,
                    switch (row.position) {
                      'before_system' => hostContext ? '基础指令前' : '系统指令前',
                      'before_user' => hostContext ? '上下文末尾' : '本轮输入前',
                      'current_user' => '本轮输入',
                      _ => hostContext ? '基础指令后' : '系统指令后',
                    },
                  ].join(' · '),
                  style: t.typography.body,
                ),
              for (final key in receipt.enabledBlocks)
                if (!sentKeys.contains(key))
                  Text(
                    '${oxProfileBlockNames[key]} · 已启用，本轮未加入',
                    style: t.typography.bodyMuted,
                  ),
            ],
          ],
        if (widget.operit case final operit? when _expanded) ...[
          SizedBox(height: t.spacing.md),
          Text('Operit 预处理', style: t.typography.label),
          for (final hook in operit.hooks)
            Text(
              [
                hook.packageName,
                if (hook.version.isNotEmpty) hook.version,
                hook.family.label,
                hook.hookId,
              ].join(' · '),
              style: t.typography.body,
            ),
          if (operit.planModeFingerprint != null)
            Text('计划提示已发送', style: t.typography.bodyMuted),
          Text(
            [
              '保留 ${operit.changes.kept}',
              if (operit.changes.rewritten > 0)
                '改写 ${operit.changes.rewritten}',
              if (operit.changes.removed > 0) '移除 ${operit.changes.removed}',
              if (operit.changes.added > 0) '新增 ${operit.changes.added}',
              if (operit.changes.reordered) '顺序已调整',
            ].join(' · '),
            style: t.typography.bodyMuted,
          ),
          if (operit.tools case final tools?)
            Text(
              [
                '工具保留 ${tools.kept}',
                if (tools.rewritten > 0) '改写说明 ${tools.rewritten}',
                if (tools.removed > 0) '移除 ${tools.removed}',
                if (tools.reordered) '顺序已调整',
                if (tools.failed > 0) '${tools.failed} 个回调执行失败',
              ].join(' · '),
              style: t.typography.bodyMuted,
            ),
          if (operit.toolCatalog case final catalog?) ...[
            Text(
              catalog.sent.isEmpty
                  ? '无工具声明'
                  : '已发送工具 · ${catalog.sent.join('、')}',
              style: t.typography.body,
            ),
            if (catalog.removed.isNotEmpty)
              Text(
                '已移除工具 · ${catalog.removed.join('、')}',
                style: t.typography.bodyMuted,
              ),
          ],
        ],
      ],
    );
  }
}
