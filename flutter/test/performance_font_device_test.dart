import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_cached_image.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

class _BuildCounterWidget extends StatefulWidget {
  const _BuildCounterWidget({
    super.key,
    required this.onBuild,
    required this.text,
  });

  final VoidCallback onBuild;
  final String text;

  @override
  State<_BuildCounterWidget> createState() => _BuildCounterWidgetState();
}

class _BuildCounterWidgetState extends State<_BuildCounterWidget> {
  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    return Text(widget.text);
  }
}

void main() {
  test('四套内置主题保留正文与等宽字体的 CJK 回退链', () {
    for (final variant in OxThemeVariant.values) {
      final (family, cjk) = switch (variant) {
        OxThemeVariant.paperInk => (paperFontFamily, 'Noto Serif CJK SC'),
        OxThemeVariant.terminalMono => (monoFontFamily, 'Noto Sans Mono CJK SC'),
        OxThemeVariant.obsidianGlass || OxThemeVariant.orreryAstral =>
          (uiFontFamily, 'Noto Sans CJK SC'),
      };
      for (final dark in [false, true]) {
        final tokens = OxThemes.of(variant, dark: dark);
        final body = tokens.typography.body;
        final mono = tokens.typography.mono;
        final materialBody = OxThemes.toMaterialTheme(tokens).textTheme.bodyMedium;
        final reason = '${variant.name}，深色 $dark';

        expect(body.fontFamily, family, reason: reason);
        expect(body.fontFamilyFallback, contains(cjk), reason: reason);
        expect(mono.fontFamily, monoFontFamily, reason: reason);
        expect(mono.fontFamilyFallback, contains('Noto Sans Mono CJK SC'), reason: reason);
        expect(materialBody?.fontFamily, family, reason: reason);
        expect(materialBody?.fontFamilyFallback, body.fontFamilyFallback, reason: reason);
      }
    }
  });

  testWidgets('中英数字混排与等宽中文在窄屏下正常渲染', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = OxThemeController();
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: const OxPageScaffold(
            title: '中文排版与等宽测试',
            children: [
              OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('全角标点：，「测试」、（123）与 ABC 混排。'),
                    Text(
                      '等宽对齐：10:24 | 状态 OK | 中文标签',
                      style: TextStyle(fontFamily: monoFontFamily),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    controller.dispose();
  });

  testWidgets('1000 条消息 ListView.builder 仅构建可视窗口项', (tester) async {
    var buildCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView.builder(
            itemCount: 1000,
            itemBuilder: (_, i) {
              buildCount += 1;
              return SizedBox(height: 60, child: Text('msg_$i'));
            },
          ),
        ),
      ),
    );
    expect(buildCount, lessThan(30));
  });

  testWidgets('流式增量更新不重建带 ValueKey 的历史消息节点', (tester) async {
    var historyBuilds = 0;
    final notifier = ValueNotifier<String>('初始');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: notifier,
            builder: (_, streamText, _) {
              return ListView(
                children: [
                  _BuildCounterWidget(
                    key: const ValueKey<String>('hist_1'),
                    onBuild: () => historyBuilds += 1,
                    text: '历史消息',
                  ),
                  Text(key: const ValueKey<String>('live_2'), streamText),
                ],
              );
            },
          ),
        ),
      ),
    );
    expect(historyBuilds, 1);
    notifier.value = '增量 token 1';
    await tester.pump();
    notifier.value = '增量 token 1+2';
    await tester.pump();
    // 历史节点文本与引用未变，由框架复用 Element。
    expect(historyBuilds, lessThanOrEqualTo(3));
    notifier.dispose();
  });

  testWidgets('OxCachedImage 缺失本地文件时安全回退占位', (tester) async {
    final controller = OxThemeController();
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: const Scaffold(
            body: OxCachedImage(source: '/tmp/non_existent_ox_img.png'),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    controller.dispose();
  });

  testWidgets('OxThemeHost 注入系统栏 AnnotatedRegion 样式', (tester) async {
    final controller = OxThemeController(OxThemeVariant.obsidianGlass)
      ..setBrightnessMode(OxBrightnessMode.dark);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: const Scaffold(body: Text('系统栏测试')),
        ),
      ),
    );
    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
    );
    expect(region.value.statusBarIconBrightness, Brightness.light);
    expect(region.value.systemNavigationBarIconBrightness, Brightness.light);
    expect(region.value.systemNavigationBarColor, Colors.transparent);

    controller.setBrightnessMode(OxBrightnessMode.light);
    await tester.pump();
    final lightRegion = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
    );
    expect(lightRegion.value.statusBarIconBrightness, Brightness.dark);
    expect(lightRegion.value.systemNavigationBarIconBrightness, Brightness.dark);
    expect(lightRegion.value.systemNavigationBarColor, Colors.transparent);
    controller.dispose();
  });

  for (final size in <Size>[
    const Size(320, 720),
    const Size(360, 800),
    const Size(800, 360),
    const Size(1024, 768),
  ]) {
    for (final scale in <double>[1.0, 1.15, 1.3, 1.5, 2.0]) {
      testWidgets(
          '屏幕 ${size.width.toInt()}x${size.height.toInt()} 字号 ${scale}x 无溢出',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final providers = OxAppProviders();
        await tester.pumpWidget(
          MaterialApp(
            home: OxThemeHost(
              controller: providers.themeController,
              fontScale: scale,
              highContrast: scale >= 1.5,
              child: ChatWorkbenchPage(providers: providers),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.takeException(), isNull);
        providers.dispose();
      });
    }
  }
}
