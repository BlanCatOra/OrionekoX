import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_chamfer.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/main.dart';

void main() {
  testWidgets('灰阶深色下 OxSwitch 开/关态滑块对比度达标，终端主题按钮不再为八角切角', (tester) async {
    final controller = OxThemeController(OxThemeVariant.orreryAstral)
      ..setBrightnessMode(OxBrightnessMode.dark);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: OxMotionScope(
          config: const OxMotionConfig(enabled: false),
          child: OxThemeHost(
            controller: controller,
            child: Scaffold(
              body: Column(
                children: [
                  OxSwitch(value: true, onChanged: (_) {}, semanticLabel: '开启开关'),
                  OxSwitch(value: false, onChanged: (_) {}, semanticLabel: '关闭开关'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final switches = tester.widgetList<OxSpringSwitch>(
      find.byType(OxSpringSwitch),
    ).toList();
    expect(switches, hasLength(2));
    final active = switches[0];
    final inactive = switches[1];

    expect(
      OxContrastAudit.contrastRatio(
        active.activeThumbColor ?? active.thumbColor,
        active.activeTrackColor,
      ),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      OxContrastAudit.contrastRatio(
        inactive.thumbColor,
        inactive.inactiveTrackColor,
      ),
      greaterThanOrEqualTo(4.5),
    );

    // 终端主题主按钮不使用 OxChamferClipper。
    controller.select(OxThemeVariant.terminalMono);
    await tester.pumpWidget(
      MaterialApp(
        home: OxMotionScope(
          config: const OxMotionConfig(enabled: false),
          child: OxThemeHost(
            controller: controller,
            child: Scaffold(
              body: OxButton(label: '终端确认', onPressed: () {}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final buttonClippers = tester
        .widgetList<ClipPath>(
          find.descendant(
            of: find.byType(OxButton),
            matching: find.byType(ClipPath),
          ),
        )
        .where((w) => w.clipper is OxChamferClipper);
    expect(buttonClippers, isEmpty);
  });

  testWidgets('在二级页面切换主题与壁纸后，退回聊天页时过往消息和顶栏立即同步刷新', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final dir = Directory.systemTemp.createTempSync('ox_theme_refresh_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    final s = OxChatSessionMeta(
      id: 's_theme',
      title: '主题同步测试',
      agentId: 'ox',
      updatedAt: '2026-12-05T10:00:00Z',
    );
    disk.saveSync({
      'onboardingCompleted': true,
      'activeChatSessionId': 's_theme',
      'chatSessions': [s.toJson()],
      'chatMessages': {
        's_theme': [
          OxChatMessage(id: 'u_old', isUser: true, text: '过往提问').toJson(),
          OxChatMessage(
            id: 'a_old',
            isUser: false,
            turnId: 'u_old',
            text: '这是一条过往回复中的 [主题链接](https://example.com) 与正文。',
          ).toJson(),
        ],
      },
    });

    final providers = OxAppProviders(persistence: disk)
      ..restoreFromDisk()
      ..themeController.select(OxThemeVariant.paperInk)
      ..themeController.setBrightnessMode(OxBrightnessMode.light);
    final router = OxRouter();
    addTearDown(providers.dispose);
    addTearDown(router.dispose);

    await tester.pumpWidget(
      OxApp(persistence: disk, router: router, providers: providers),
    );
    await tester.pumpAndSettle();

    final linkBefore = tester.widget<RichText>(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('主题链接'),
      ),
    );
    Color? linkColor(RichText rich) {
      Color? found;
      rich.text.visitChildren((span) {
        if (span is TextSpan && span.text == '主题链接') {
          found = span.style?.color;
          return false;
        }
        return true;
      });
      return found;
    }

    expect(linkColor(linkBefore), OxThemes.paperInk.colors.accent);

    // 切到外观预设二级页（此时 ChatWorkbenchPage 处于 Offstage + TickerMode(false)）。
    router.pushSubRoute(OxSubRouteId.themePresets);
    await tester.pumpAndSettle();

    providers.applyThemePreset(OxThemeVariant.obsidianGlass);
    providers.themeController.setBrightnessMode(OxBrightnessMode.dark);
    providers.updateWallpaperPreset('深色渐变');
    await tester.pump();

    router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    final linkAfter = tester.widget<RichText>(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('主题链接'),
      ),
    );
    expect(linkColor(linkAfter), OxThemes.obsidianGlass.colors.accent);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
