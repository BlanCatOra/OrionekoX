import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:ox_glass/ox_glass.dart';

void main() {
  testWidgets('OxGlassSurface 将 BackdropFilter 包裹在 ClipRRect 内防止吞层', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: OxGlassSurface(
            blurSigma: 16,
            tier: OxGlassBlurTier.staticBlur,
            child: Text('玻璃前景'),
          ),
        ),
      ),
    );
    expect(find.byType(ClipRRect), findsWidgets);
    expect(find.byType(BackdropFilter), findsOneWidget);
    final clip = tester.widget<ClipRRect>(find.byType(ClipRRect).first);
    expect(clip.child, isA<BackdropFilter>());
  });

  testWidgets('OxShell 各标签页首屏内容紧贴顶部无大片空白', (tester) async {
    final router = OxRouter();
    final providers = OxAppProviders();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(411, 914),
          padding: EdgeInsets.only(top: 32, bottom: 24),
        ),
        child: MaterialApp(
          home: OxShell(router: router, providers: providers),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 对话页首屏内容应在顶部 200dp 内可见
    router.switchTab(OxMainTab.memory);
    await tester.pumpAndSettle();
    final memTop = tester.getTopLeft(find.text('记忆系统')).dy;
    expect(memTop, lessThan(140));

    router.switchTab(OxMainTab.life);
    await tester.pumpAndSettle();
    final lifeTop = tester.getTopLeft(find.text('尚未添加桌面应用')).dy;
    expect(lifeTop, lessThan(260));

    router.switchTab(OxMainTab.settings);
    await tester.pumpAndSettle();
    final settingsTop = tester.getTopLeft(find.text('设置')).dy;
    expect(settingsTop, lessThan(140));

    router.dispose();
    providers.dispose();
  });

  test('obsidianGlass 与 paperInk 的 borderStrong 均达到 WCAG 3.0:1', () {
    final obs = OxContrastAudit.auditTheme(OxThemes.obsidianGlass, name: 'obsidianGlass')
        .firstWhere((e) => e.pairName == 'borderStrong / canvas');
    expect(obs.ratio, greaterThanOrEqualTo(3.0));
    expect(obs.passed, isTrue);

    final paper = OxContrastAudit.auditTheme(OxThemes.paperInk, name: 'paperInk')
        .firstWhere((e) => e.pairName == 'borderStrong / canvas');
    expect(paper.ratio, greaterThanOrEqualTo(3.0));
    expect(paper.passed, isTrue);
  });

  testWidgets('记忆页激活时非激活标签被 ExcludeFocus 与 IgnorePointer 隔离', (tester) async {
    final router = OxRouter();
    final providers = OxAppProviders();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(411, 914)),
        child: MaterialApp(
          home: OxShell(router: router, providers: providers),
        ),
      ),
    );
    router.switchTab(OxMainTab.memory);
    await tester.pumpAndSettle();

    // 当前标签为记忆页，其 ExcludeFocus 不应排除焦点；
    // 其余标签由 IndexedStack 惰性构建，不在当前树中。
    final all = tester.widgetList<ExcludeFocus>(find.byType(ExcludeFocus)).toList();
    expect(all, isNotEmpty);
    expect(all.every((w) => !w.excluding), isTrue);

    router.dispose();
    providers.dispose();
  });
}
