import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/about/accessibility_page.dart';
import 'package:orionekox/features/about/feedback_logs_page.dart';
import 'package:orionekox/features/about/shortcuts_page.dart';
import 'package:orionekox/features/about/update_check_page.dart';
import 'package:orionekox/features/appearance/font_settings_page.dart';
import 'package:orionekox/features/appearance/motion_settings_page.dart';
import 'package:orionekox/features/appearance/theme_editor_page.dart';
import 'package:orionekox/features/appearance/theme_presets_page.dart';
import 'package:orionekox/features/appearance/wallpaper_page.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/data_security/data_security_hub_page.dart';
import 'package:orionekox/features/data_security/permissions_page.dart';
import 'package:orionekox/features/integrations/mcp_servers_page.dart';
import 'package:orionekox/features/integrations/skills_manage_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';
import 'package:orionekox/features/terminal/file_transfer_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';
import 'package:orionekox/features/terminal/terminal_settings_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

void main() {
  group('v4.2.0 全站 21 个次级功能页 × 4 套主题 × 360dp × 1.5x 字号零溢出测试', () {
    final themes = <String, OxThemeTokens>{
      'paperInk': OxThemes.paperInk,
      'obsidianGlass': OxThemes.obsidianGlass,
      'terminalMono': OxThemes.terminalMono,
      'orreryAstral': OxThemes.orreryAstral,
    };

    for (final entry in themes.entries) {
      testWidgets(
        '${entry.key} 全部 21 个功能页 360dp × 1.5x 零溢出零异常',
        timeout: const Timeout(Duration(seconds: 30)),
        (tester) async {
          tester.view.physicalSize = const Size(360, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final providers = OxAppProviders();
          final terminalCtrl = OxTerminalController();
          addTearDown(() {
            terminalCtrl.dispose();
            providers.dispose();
          });

          final scaled = entry.value.copyWith(
            typography: entry.value.typography.scaled(1.5),
          );

          final pages = <({String name, Widget page})>[
            (
              name: 'ThemePresetsPage',
              page: ThemePresetsPage(controller: providers.themeController),
            ),
            (
              name: 'MotionSettingsPage',
              page: MotionSettingsPage(providers: providers),
            ),
            (
              name: 'WallpaperPage',
              page: WallpaperPage(providers: providers),
            ),
            (
              name: 'FontSettingsPage',
              page: FontSettingsPage(providers: providers),
            ),
            (
              name: 'ThemeEditorPage',
              page: ThemeEditorPage(providers: providers),
            ),
            (
              name: 'TerminalSessionPage',
              page: TerminalSessionPage(
                providers: providers,
                controller: terminalCtrl,
              ),
            ),
            (
              name: 'TerminalSettingsPage',
              page: TerminalSettingsPage(
                providers: providers,
                controller: terminalCtrl,
              ),
            ),
            (
              name: 'TerminalHistoryPage',
              page: TerminalHistoryPage(providers: providers),
            ),
            (
              name: 'FileTransferPage',
              page: FileTransferPage(providers: providers),
            ),
            (
              name: 'WorkspacePage',
              page: WorkspacePage(providers: providers),
            ),
            (
              name: 'DataSecurityHubPage',
              page: DataSecurityHubPage(providers: providers),
            ),
            (
              name: 'PermissionsPage',
              page: PermissionsPage(providers: providers),
            ),
            (
              name: 'CrossPlatformPage',
              page: CrossPlatformPage(providers: providers),
            ),
            (
              name: 'MemoryWorkbenchPage',
              page: MemoryWorkbenchPage(providers: providers),
            ),
            (
              name: 'UpdateCheckPage',
              page: const UpdateCheckPage(),
            ),
            (
              name: 'ShortcutsPage',
              page: const ShortcutsPage(),
            ),
            (
              name: 'FeedbackLogsPage',
              page: FeedbackLogsPage(providers: providers),
            ),
            (
              name: 'AccessibilityPage',
              page: AccessibilityPage(providers: providers),
            ),
            (
              name: 'NotificationsPage',
              page: NotificationsPage(providers: providers),
            ),
            (
              name: 'SkillsManagePage',
              page: SkillsManagePage(providers: providers),
            ),
            (
              name: 'McpServersPage',
              page: McpServersPage(providers: providers),
            ),
          ];

          final errors = <String>[];
          final prevOnError = FlutterError.onError;
          String currentPage = '';
          FlutterError.onError = (details) {
            errors.add(
              '[${entry.key}/$currentPage] ${details.exceptionAsString()}',
            );
          };

          try {
            for (final item in pages) {
              currentPage = item.name;
              await tester.pumpWidget(
                MediaQuery(
                  data: const MediaQueryData(size: Size(360, 800)),
                  child: OxThemeScope(
                    tokens: scaled,
                    child: OxMotionScope(
                      config: const OxMotionConfig(reduceMotion: true),
                      child: MaterialApp(
                        home: item.page,
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump(const Duration(milliseconds: 150));
            }
            // 卸载页面以清理所有子页内部定时器
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
          } finally {
            FlutterError.onError = prevOnError;
          }

          expect(errors, isEmpty, reason: errors.join('\n'));
        },
      );
    }
  });
}
