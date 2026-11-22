import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_chat/ox_chat.dart';

/// 记忆版本对比。
///
/// 当前存储只保留每条记忆的最新内容，没有逐条版本链：原生
/// `OxMemoryStore` 的 `previousSummary` 是压缩过程的中间产物，
/// 不落盘也不按条保留。因此本页如实展示当前内容与更新时间，
/// 并明确说明「无历史版本」，不编造 v1/v2 差异。
class MemoryDiffPage extends StatefulWidget {
  const MemoryDiffPage({super.key, this.providers, this.memoryId});

  /// 共享状态；传入后读真实记忆。
  final OxAppProviders? providers;

  /// 要查看的记忆 id；为空时取当前 Agent 的第一条。
  final String? memoryId;

  @override
  State<MemoryDiffPage> createState() => _MemoryDiffPageState();
}

class _MemoryDiffPageState extends State<MemoryDiffPage> {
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
      title: '记忆版本对比',
      subtitle: !hasLive
          ? 'm2 · 示例内容更新'
          : (record == null ? '未找到该记忆' : '${record.layer.label} · 当前版本'),
      children: [
        if (hasLive && record == null)
          OxCard(
            child: Text(
              '当前 Agent 还没有记忆记录，无法对比版本。',
              style: t.typography.bodyMuted,
            ),
          )
        else if (record != null) ...[
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: OxBadge(
                          label: record.updatedAt.isEmpty
                              ? '当前 · 时间未知'
                              : '当前 · ${record.updatedAt}',
                          tone: OxBadgeTone.success,
                        ),
                      ),
                    ),
                    OxCopyFeedbackButton(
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
                      onCopy: () {
                        Clipboard.setData(ClipboardData(text: record.content));
                        OxToast.show(context, '已复制当前记忆内容');
                      },
                    ),
                  ],
                ),
                SizedBox(height: sp.sm),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: t.colors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.colors.borderDefault),
                  ),
                  child: Text(record.content, style: t.typography.mono),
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
                    Icons.history_toggle_off_rounded,
                    size: 19,
                    color: t.colors.contentSecondary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('无历史版本', style: t.typography.cardTitle),
                      SizedBox(height: sp.xs),
                      Text(
                        '当前存储只保留每条记忆的最新内容，不保留逐条版本链，'
                        '因此无法展示旧版本差异。修改记忆会直接覆盖原内容。',
                        style: t.typography.bodyMuted,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: sp.xs,
                  runSpacing: sp.xs,
                  children: const [
                    OxBadge(
                      label: 'v1 · 3 个月前 · 置信 42%',
                      tone: OxBadgeTone.warning,
                    ),
                    OxBadge(
                      label: 'v2 · 当前 · 置信 98%',
                      tone: OxBadgeTone.success,
                    ),
                  ],
                ),
                SizedBox(height: sp.sm),
                OxCodeDiffView.fromUnified(
                  '@@ -1,2 +1,2 @@\n'
                  '-OxGlassSurface(tier: 2)\n'
                  '+OxGlassSurface(tier: OxGlassBlurTier.live)',
                  fileLabel: 'memory.md · m2',
                  palette: OxCodeDiffPalette.resolve(
                    themeId: t.id,
                    brightness: t.brightness,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
