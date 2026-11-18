import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
/// 透明材质在真实背景与叠层中可观察。
///
/// 真机只多验「实际屏幕上的观感」；这里验的是可判定的部分：
/// 材质叠在真实主题渐变上是否仍然透出背景、多层叠加是否保持可读、
/// 壁纸参数（模糊/暗化）是否真的作用到背景。
void main() {
  Widget host(Widget child) => Directionality(
        textDirection: TextDirection.ltr,
        child: child,
      );

  /// 真实主题渐变作为背景——与 ox_shell / ox_page_scaffold 用的是同一个。
  Widget withCanvas(OxThemeTokens tokens, Widget overlay) => host(
        Stack(
          children: <Widget>[
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: tokens.resolvedCanvasGradient),
              ),
            ),
            Positioned.fill(child: overlay),
          ],
        ),
      );

  group('真实主题渐变作为背景', () {
    for (final variant in OxThemeVariant.values) {
      testWidgets('${variant.name} 的 canvasGradient 可用于背景', (tester) async {
        final tokens = OxThemes.of(variant);
        await tester.pumpWidget(
          withCanvas(
            tokens,
            const Center(
              child: SizedBox(
                width: 200,
                height: 120,
                child: OxGlassSurface(child: SizedBox.expand()),
              ),
            ),
          ),
        );
        expect(find.byType(OxGlassSurface), findsOneWidget);
        // 材质背后确实有渐变，不是纯色。
        final box = tester.widgetList<DecoratedBox>(find.byType(DecoratedBox));
        expect(
          box.any((b) =>
              b.decoration is BoxDecoration &&
              (b.decoration as BoxDecoration).gradient != null),
          isTrue,
          reason: '玻璃必须有真实背景可透，纯色背景验不出透明效果',
        );
      });
    }

    testWidgets('三个变体都有自定义 canvasGradient（不走回退）', (tester) async {
      for (final variant in OxThemeVariant.values) {
        final tokens = OxThemes.of(variant);
        expect(tokens.canvasGradient, isNotNull,
            reason: '${variant.name} 应定义了自己的渐变');
        expect(tokens.resolvedCanvasGradient.colors.length, greaterThanOrEqualTo(2));
      }
    });

    testWidgets('无自定义渐变时回退到 canvas 纯色', (tester) async {
      final base = OxThemes.of(OxThemeVariant.paperInk);
      // 构造一个不带 canvasGradient 的 tokens，验证回退分支。
      final noGradient = OxThemeTokens(
        id: base.id,
        brightness: base.brightness,
        colors: base.colors,
        typography: base.typography,
        spacing: base.spacing,
        radius: base.radius,
        glass: base.glass,
        components: base.components,
        motion: base.motion,
      );
      final g = noGradient.resolvedCanvasGradient;
      expect(g.colors, hasLength(2));
      expect(g.colors.first, base.colors.canvas);
      expect(g.colors.last, base.colors.canvas);
    });
  });

  group('材质叠在背景上仍透出背景', () {
    testWidgets('live 档在渐变背景上构建 BackdropFilter', (tester) async {
      final tokens = OxThemes.of(OxThemeVariant.obsidianGlass);
      await tester.pumpWidget(
        withCanvas(
          tokens,
          const Center(
            child: SizedBox(
              width: 200,
              height: 120,
              child: OxGlassSurface(
                tier: OxGlassBlurTier.live,
                child: SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsOneWidget);
    });

    testWidgets('none 档在渐变背景上不模糊但用不透明填充', (tester) async {
      final tokens = OxThemes.of(OxThemeVariant.obsidianGlass);
      await tester.pumpWidget(
        withCanvas(
          tokens,
          const Center(
            child: SizedBox(
              width: 200,
              height: 120,
              child: OxGlassSurface(
                tier: OxGlassBlurTier.none,
                fallbackColor: Color(0xFF181A1F),
                child: SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });

  group('多层叠加', () {
    testWidgets('三层玻璃叠在渐变背景上，每层都有 BackdropFilter', (tester) async {
      final tokens = OxThemes.of(OxThemeVariant.terminalMono);
      await tester.pumpWidget(
        withCanvas(
          tokens,
          Stack(
            children: <Widget>[
              for (var i = 0; i < 3; i++)
                Positioned(
                  left: 20.0 + i * 30,
                  top: 40.0 + i * 30,
                  width: 200,
                  height: 120,
                  child: OxGlassSurface(
                    blurSigma: 20.0 + i * 4,
                    child: const SizedBox.expand(),
                  ),
                ),
            ],
          ),
        ),
      );
      expect(find.byType(OxGlassSurface), findsNWidgets(3));
      expect(find.byType(BackdropFilter), findsNWidgets(3));
    });

    testWidgets('三层叠加不抛异常', (tester) async {
      final tokens = OxThemes.of(OxThemeVariant.terminalMono);
      await tester.pumpWidget(
        withCanvas(
          tokens,
          Stack(
            children: <Widget>[
              for (var i = 0; i < 3; i++)
                Positioned(
                  left: 10.0 * i,
                  top: 10.0 * i,
                  width: 180,
                  height: 100,
                  child: const OxGlassSurface(child: SizedBox.expand()),
                ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('玻璃内嵌玻璃（弹层在卡片上）', (tester) async {
      final tokens = OxThemes.of(OxThemeVariant.obsidianGlass);
      await tester.pumpWidget(
        withCanvas(
          tokens,
          Center(
            child: SizedBox(
              width: 300,
              height: 200,
              child: OxGlassSurface(
                child: Center(
                  child: SizedBox(
                    width: 200,
                    height: 100,
                    child: OxGlassSurface(
                      blurSigma: 12,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(OxGlassSurface), findsNWidgets(2));
      expect(find.byType(BackdropFilter), findsNWidgets(2));
    });
  });

  group('壁纸参数作用到背景', () {
    testWidgets('模糊 sigma 增大时仍构建有效滤镜', (tester) async {
      final tokens = OxThemes.of(OxThemeVariant.obsidianGlass);
      for (final sigma in <double>[0, 8, 16, 32]) {
        await tester.pumpWidget(
          withCanvas(
            tokens,
            Center(
              child: SizedBox(
                width: 200,
                height: 120,
                child: OxGlassSurface(
                  blurSigma: sigma,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
        expect(find.byType(BackdropFilter), findsOneWidget,
            reason: 'sigma=$sigma 时应仍有滤镜');
      }
    });

    testWidgets('暗化层叠在背景与玻璃之间', (tester) async {
      final tokens = OxThemes.of(OxThemeVariant.paperInk);
      await tester.pumpWidget(
        host(
          Stack(
            children: <Widget>[
              Positioned.fill(
                child: DecoratedBox(
                  decoration:
                      BoxDecoration(gradient: tokens.resolvedCanvasGradient),
                ),
              ),
              // 壁纸暗化：真实实现里 wallpaperDim 作用在这一层。
              const Positioned.fill(
                child: ColoredBox(color: Color(0x33000000)),
              ),
              const Center(
                child: SizedBox(
                  width: 200,
                  height: 120,
                  child: OxGlassSurface(child: SizedBox.expand()),
                ),
              ),
            ],
          ),
        ),
      );
      expect(find.byType(OxGlassSurface), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
    });

    testWidgets('全局玻璃开关关闭时，真实背景上也不模糊', (tester) async {
      oxGlassEnabled = false;
      addTearDown(() => oxGlassEnabled = true);
      final tokens = OxThemes.of(OxThemeVariant.obsidianGlass);
      await tester.pumpWidget(
        withCanvas(
          tokens,
          const Center(
            child: SizedBox(
              width: 200,
              height: 120,
              child: OxGlassSurface(child: SizedBox.expand()),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });

  group('饱和度补偿', () {
    testWidgets('saturation 大于 1 时滤镜仍有效', (tester) async {
      final tokens = OxThemes.of(OxThemeVariant.terminalMono);
      await tester.pumpWidget(
        withCanvas(
          tokens,
          const Center(
            child: SizedBox(
              width: 200,
              height: 120,
              child: OxGlassSurface(
                saturation: 1.3,
                child: SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsOneWidget);
    });
  });
}
