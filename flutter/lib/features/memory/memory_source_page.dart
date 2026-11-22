import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

/// 记忆来源追溯。
///
/// 展示指定记忆的记录内容、所属层、来源会话与更新时间。
/// 未传 providers 或找不到该 id 时显示空态，不编造来源。
class MemorySourcePage extends StatefulWidget {
  const MemorySourcePage({super.key, this.providers, this.memoryId});

  /// 共享状态；传入后按 id 查真实记忆。
  final OxAppProviders? providers;

  /// 要追溯的记忆 id；为空时取当前 Agent 的第一条。
  final String? memoryId;

  @override
  State<MemorySourcePage> createState() => _MemorySourcePageState();
}

class _MemorySourcePageState extends State<MemorySourcePage> {
  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 目标记忆；找不到时为 null。
  OxMemoryRecord? get _record {
    final providers = widget.providers;
    if (providers == null) return null;
    final records = providers.memoryStore.recordsOf(providers.currentAgentId);
    if (records.isEmpty) return null;
    final id = widget.memoryId;
    if (id == null || id.isEmpty) return records.first;
    for (final r in records) {
      if (r.id == id) return r;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final hasLive = widget.providers != null;
    final record = _record;

    return OxPageScaffold(
      title: '记忆来源追溯',
      subtitle: !hasLive
          ? 'm1 → 示例会话 · 项目资料'
          : (record == null ? '未找到该记忆' : '${record.layer.label} · ${record.id}'),
      children: [
        if (hasLive && record == null)
          OxCard(
            child: Text(
              widget.memoryId == null || widget.memoryId!.isEmpty
                  ? '当前 Agent 还没有记忆记录，无法追溯来源。'
                  : '找不到 id 为 ${widget.memoryId} 的记忆，可能已被删除。',
              style: t.typography.bodyMuted,
            ),
          )
        else if (record != null)
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    OxBadge(
                      label: record.layer.label,
                      tone: OxBadgeTone.accent,
                    ),
                    const Spacer(),
                    OxCopyFeedbackButton.clipboard(
                      textToCopy: record.content,
                      copiedLabel: '已复制摘录',
                      badgeBackgroundColor: t.colors.contentPrimary,
                      badgeTextColor: t.colors.surface,
                      idleIcon: Icon(
                        Icons.copy_rounded,
                        size: 16,
                        color: t.colors.contentSecondary,
                      ),
                      copiedIcon: Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: t.colors.statusSuccess,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: sp.sm),
                OxMaterialBevelFrame(
                  backgroundColor: t.colors.surfaceSubtle,
                  borderRadius: 10,
                  isDark: t.brightness == Brightness.dark,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.only(left: sp.sm),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: t.colors.accentInk.withValues(alpha: 0.72),
                          width: 2.5,
                        ),
                      ),
                    ),
                    child: Text(
                      record.content,
                      style: (t.typography.bodyReading ?? t.typography.body)
                          .copyWith(height: 1.55),
                    ),
                  ),
                ),
                SizedBox(height: sp.sm),
                Row(
                  children: [
                    Icon(
                      Icons.auto_stories_outlined,
                      size: 14,
                      color: t.colors.inkMuted,
                    ),
                    SizedBox(width: sp.xs),
                    Expanded(
                      child: Text(
                        '来源会话：'
                        '${record.sourceSession.isEmpty ? '未记录' : record.sourceSession}'
                        ' · ${record.updatedAt.isEmpty ? '时间未知' : record.updatedAt}',
                        style: t.typography.topBarSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const OxBadge(label: '原话摘录', tone: OxBadgeTone.accent),
                    const Spacer(),
                    OxCopyFeedbackButton.clipboard(
                      textToCopy: '“不要用 package:material_ui/material_ui.dart，Flutter 3.50 已废弃。”',
                      copiedLabel: '已复制摘录',
                      badgeBackgroundColor: t.colors.contentPrimary,
                      badgeTextColor: t.colors.surface,
                      idleIcon: Icon(
                        Icons.copy_rounded,
                        size: 16,
                        color: t.colors.contentSecondary,
                      ),
                      copiedIcon: Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: t.colors.statusSuccess,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: sp.sm),
                OxMaterialBevelFrame(
                  backgroundColor: t.colors.surfaceSubtle,
                  borderRadius: 10,
                  isDark: t.brightness == Brightness.dark,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.only(left: sp.sm),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: t.colors.accentInk.withValues(alpha: 0.72),
                          width: 2.5,
                        ),
                      ),
                    ),
                    child: Text(
                      '“不要用 package:material_ui/material_ui.dart，'
                      'Flutter 3.50 已废弃。”',
                      style: (t.typography.bodyReading ?? t.typography.body)
                          .copyWith(height: 1.55),
                    ),
                  ),
                ),
                SizedBox(height: sp.sm),
                Row(
                  children: [
                    Icon(
                      Icons.auto_stories_outlined,
                      size: 14,
                      color: t.colors.inkMuted,
                    ),
                    SizedBox(width: sp.xs),
                    Expanded(
                      child: Text(
                        '来源文件：项目资料.md · 2026-11-14 17:26',
                        style: t.typography.topBarSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
