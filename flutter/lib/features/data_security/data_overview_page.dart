import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_data_usage.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:ox_motion/ox_motion.dart';

/// 数据概览。
///
/// 数字来自真实来源：状态文件字节数、会话数、记忆条数、附件条数。
/// 读不到的项显示「未知」，不填占位数字。
class DataOverviewPage extends StatefulWidget {
  const DataOverviewPage({
    super.key,
    this.providers,
    this.runtime,
    this.readBytes,
  });

  /// 共享状态；传入后统计记忆与状态文件。
  final OxAppProviders? providers;

  /// 聊天运行时；传入后统计会话与附件。
  final OxChatRuntimeController? runtime;

  /// 读取状态文件字节数；测试可注入，默认读真实文件。
  final Future<int> Function(String path)? readBytes;

  @override
  State<DataOverviewPage> createState() => _DataOverviewPageState();
}

class _DataOverviewPageState extends State<DataOverviewPage> {
  OxDataUsage _usage = const OxDataUsage();

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
    widget.runtime?.addListener(_onChanged);
    _refresh();
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    widget.runtime?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 重新读取真实占用。
  Future<void> _refresh() async {
    final providers = widget.providers;
    final runtime = widget.runtime;
    if (providers == null && runtime == null) return;

    final path = providers?.persistence?.filePath ?? '';
    final reader = widget.readBytes ?? readStateFileBytes;
    final bytes = await reader(path);

    var attachments = -1;
    var sessions = -1;
    if (runtime != null) {
      sessions = runtime.sessions.length;
      var count = 0;
      for (final session in runtime.sessions) {
        for (final message in runtime.messagesOf(session.id)) {
          count += message.attachments.length;
        }
      }
      attachments = count;
    }

    final usage = OxDataUsage(
      stateFileBytes: bytes,
      sessionCount: sessions,
      memoryCount: providers?.memoryStore.allRecords.length ?? -1,
      attachmentCount: attachments,
    );
    if (mounted) setState(() => _usage = usage);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final hasLive = widget.providers != null || widget.runtime != null;
    final usage = _usage;

    return OxPageScaffold(
      title: '数据概览',
      subtitle: hasLive
          ? (usage.hasData ? '本地真实占用' : '暂无可读数据')
          : '演示数据',
      children: [
        if (hasLive && !usage.hasData)
          OxCard(
            child: Text(
              '还没有可统计的本地数据。产生会话或记忆后这里会显示真实占用。',
              style: t.typography.bodyMuted,
            ),
          )
        else ...[
          if (usage.hasData) ...[
            OxMaterialBevelFrame(
              backgroundColor: t.colors.surface,
              borderRadius: t.radius.cardBorderRadius.topLeft.x,
              isDark: t.brightness == Brightness.dark,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'LOCAL ARCHIVE FOOTPRINT',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.mono.copyWith(
                            fontSize: 10.2,
                            letterSpacing: 1.0,
                            fontWeight: FontWeight.w600,
                            color: t.colors.contentSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          usage.stateFileLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.display.copyWith(
                            fontSize: 26,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  OxSpringBadge(
                    label: '本机存储',
                    dotColor: t.colors.statusSuccess,
                    backgroundColor: t.colors.surfaceSubtle,
                    foregroundColor: t.colors.contentPrimary,
                    borderColor: t.colors.borderDefault,
                    textStyle: t.typography.label.copyWith(
                      fontSize: 11.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: t.spacing.md),
          ],
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  leading: Icon(
                    Icons.storage_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: '状态文件',
                  subtitle: usage.hasData ? '本地持久化状态快照' : usage.stateFileLabel,
                ),
                OxListTile(
                  leading: Icon(
                    Icons.forum_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: '会话记录',
                  subtitle: usage.sessionCount < 0
                      ? '未知'
                      : '${usage.sessionCount} 个会话',
                ),
                OxListTile(
                  leading: Icon(
                    Icons.auto_stories_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: '长期记忆库',
                  subtitle: usage.memoryCount < 0
                      ? '未知'
                      : '${usage.memoryCount} 条记忆',
                ),
                OxListTile(
                  leading: Icon(
                    Icons.attach_file_rounded,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: '附件',
                  subtitle: usage.attachmentCount < 0
                      ? '未知'
                      : '${usage.attachmentCount} 个附件',
                  showDivider: false,
                ),
              ],
            ),
          ),
        ],
        if (hasLive) ...[
          SizedBox(height: t.spacing.md),
          OxButton(
            label: '重新统计',
            icon: Icons.refresh_rounded,
            tone: OxButtonTone.secondary,
            onPressed: _refresh,
          ),
        ],
      ],
    );
  }
}
