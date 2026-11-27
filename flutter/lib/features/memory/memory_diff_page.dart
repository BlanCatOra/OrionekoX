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
/// Flutter 记忆文件保存各条记录的当前正文与更新时间。
class MemoryDiffPage extends StatefulWidget {
  const MemoryDiffPage({
    super.key,
    this.providers,
    this.memoryId,
    this.agentId,
    this.layer,
  });

  final String? agentId;
  final String? layer;

  /// 共享状态；传入后读真实记忆。
  final OxAppProviders? providers;

  /// 要查看的记忆 id；为空时取当前 Agent 的第一条。
  final String? memoryId;

  static Future<void> showRecord(
    BuildContext context,
    OxAppProviders providers,
    OxMemoryRecord record,
  ) async {
    await OxSheet.show<void>(
      context,
      title: '当前版本',
      child: ListenableBuilder(
        listenable: providers,
        builder: (context, _) {
          final current = providers.currentAgentId == record.agentId
              ? providers.memoryStore
                    .recordsForLink(
                      record.agentId,
                      id: record.id,
                      layer: record.layer.key,
                    )
                    .singleOrNull
              : null;
          return current == null
              ? const Text('这条记忆当前不可用。')
              : _CurrentMemoryVersion(record: current);
        },
      ),
    );
  }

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
  void didUpdateWidget(MemoryDiffPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.providers == oldWidget.providers) return;
    oldWidget.providers?.removeListener(_onChanged);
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
    final owner = widget.agentId ?? providers.currentAgentId;
    if (owner != providers.currentAgentId) return null;
    return providers.memoryStore
        .recordsForLink(owner, id: widget.memoryId, layer: widget.layer)
        .singleOrNull;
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
              widget.memoryId == null
                  ? '当前 Agent 还没有记忆记录，无法对比版本。'
                  : '这条记忆当前不可用，无法对比版本。',
              style: t.typography.bodyMuted,
            ),
          )
        else if (record != null) ...[
          OxCard(child: _CurrentMemoryVersion(record: record)),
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
                Expanded(child: Text('无历史版本', style: t.typography.cardTitle)),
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

class _CurrentMemoryVersion extends StatelessWidget {
  const _CurrentMemoryVersion({required this.record});
  final OxMemoryRecord record;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    return Column(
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
            OxCopyFeedbackButton.clipboard(
              textToCopy: record.content,
              copiedLabel: '已复制当前记忆',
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
    );
  }
}
