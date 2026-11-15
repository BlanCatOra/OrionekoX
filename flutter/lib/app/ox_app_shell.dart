import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_app_state.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/about_page.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/appearance/theme_presets_page.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/features/data_security/data_overview_page.dart';
import 'package:orionekox/features/diagnostics/diagnostics_page.dart';
import 'package:orionekox/features/home_shell/variants/paper_ink/home_page.dart';
import 'package:orionekox/features/integrations/mcp_servers_page.dart';
import 'package:orionekox/features/life/variants/obsidian_glass/life_page.dart';
import 'package:orionekox/features/life/variants/paper_ink/life_page.dart';
import 'package:orionekox/features/life/variants/terminal_mono/life_page.dart';
import 'package:orionekox/features/memory/memory_page.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';
import 'package:orionekox/features/tools/tools_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

class OxAppShell extends StatefulWidget {
  const OxAppShell({super.key, required this.appState});

  final OxAppState appState;

  @override
  State<OxAppShell> createState() => _OxAppShellState();
}

class _OxAppShellState extends State<OxAppShell> {
  int _tabIndex = 0;

  void _push(BuildContext context, Widget page) {
    final motion = widget.appState.motion;
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: motion.scale(const Duration(milliseconds: 220)),
        pageBuilder: (_, _, _) => page,
        transitionsBuilder: (_, animation, _, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.appState,
      builder: (context, _) {
        return OxMotionScope(
          config: widget.appState.motion,
          child: OxThemeHost(
            controller: widget.appState.themeController,
            child: Builder(
              builder: (themedContext) {
                final t = OxThemeScope.of(themedContext);
                final c = t.colors;

                return Scaffold(
                  backgroundColor: c.canvas,
                  body: IndexedStack(
                    index: _tabIndex,
                    children: [
                      PaperInkHomePage(
                        onOpenSearch: () => _push(themedContext, const SearchPage()),
                        onOpenAgentEdit: () =>
                            _push(themedContext, const AgentDetailPage()),
                        onSelectSession: (_) => setState(() => _tabIndex = 1),
                      ),
                      const SessionListPage(),
                      const WorkspacePage(),
                      _buildLifeForTheme(t.id),
                      _buildHubMenu(themedContext),
                    ],
                  ),
                  bottomNavigationBar: _buildBottomBar(themedContext),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildLifeForTheme(String id) {
    if (id == 'obsidian_glass') return const ObsidianGlassLifePage();
    if (id == 'terminal_mono') return const TerminalMonoLifePage();
    return const PaperInkLifePage();
  }

  Widget _buildHubMenu(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return SafeArea(
      child: ListView(
        padding: EdgeInsets.all(sp.pageHorizontal),
        children: [
          Row(
            children: [
              Expanded(child: Text('全部模块', style: t.typography.display)),
              OxButton(
                label: '切换主题',
                tone: OxButtonTone.secondary,
                onPressed: () {
                  final values = OxThemeVariant.values;
                  final next = (widget.appState.themeController.value.index + 1) %
                      values.length;
                  widget.appState.themeController.select(values[next]);
                },
              ),
            ],
          ),
          SizedBox(height: sp.md),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: '记忆管理',
                  subtitle: '分层记忆、召回测试与来源追溯',
                  onTap: () => _push(context, const MemoryPage()),
                ),
                OxListTile(
                  title: '全局搜索',
                  subtitle: '跨会话、记忆、文件与设置精确定位',
                  onTap: () => _push(context, const SearchPage()),
                ),
                OxListTile(
                  title: 'Provider 与模型',
                  subtitle: '服务商端点、能力适配与连接测试',
                  onTap: () => _push(context, const ProvidersPage()),
                ),
                OxListTile(
                  title: '通知与后台任务',
                  subtitle: '运行队列、待审批与定时任务',
                  onTap: () => _push(context, const NotificationsPage()),
                ),
                OxListTile(
                  title: '工具与 MCP',
                  subtitle: '权限边界与 MCP 服务器',
                  onTap: () => _push(context, const ToolsPage()),
                ),
                OxListTile(
                  title: 'MCP 服务器管理',
                  subtitle: '添加、测试与工具清单',
                  onTap: () => _push(context, const McpServersPage()),
                ),
                OxListTile(
                  title: '容器与终端管理',
                  subtitle: '运行时镜像、终端参数与文件传输',
                  onTap: () => _push(context, const ContainerManagePage()),
                ),
                OxListTile(
                  title: '外观与主题预设',
                  subtitle: '预设库、壁纸、字体与动效',
                  onTap: () => _push(
                    context,
                    ThemePresetsPage(controller: widget.appState.themeController),
                  ),
                ),
                OxListTile(
                  title: '数据概览与安全',
                  subtitle: '空间占用、隐私、权限与危险区域',
                  onTap: () => _push(context, const DataOverviewPage()),
                ),
                OxListTile(
                  title: '备份与导入导出',
                  subtitle: '导入预检与历史归档恢复',
                  onTap: () => _push(context, const BackupPage()),
                ),
                OxListTile(
                  title: '开发者诊断与关于',
                  subtitle: '请求检查器、脱敏日志与版本',
                  onTap: () => _push(context, const DiagnosticsPage()),
                ),
                OxListTile(
                  title: '关于 OrionekoX',
                  subtitle: '许可协议与致谢',
                  onTap: () => _push(context, const AboutPage()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    const labels = <String>['首页', '会话', '工作区', '生活', '模块'];
    const icons = <IconData>[
      Icons.home_outlined,
      Icons.chat_bubble_outline,
      Icons.folder_open_outlined,
      Icons.spa_outlined,
      Icons.grid_view_outlined,
    ];

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 56,
          child: Row(
            children: List<Widget>.generate(labels.length, (i) {
              final active = i == _tabIndex;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _tabIndex = i),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icons[i],
                        size: 20,
                        color: active ? c.accent : c.inkMuted,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        labels[i],
                        style: t.typography.topBarSubtitle.copyWith(
                          color: active ? c.accent : c.inkMuted,
                          fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
