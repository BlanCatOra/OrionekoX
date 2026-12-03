import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';
import 'package:orionekox/features/appearance/widgets/shader_backdrop_panel.dart';
import 'package:ox_glass/ox_glass.dart';

const _channel = MethodChannel('orionekox/display');
final _android = TargetPlatformVariant.only(TargetPlatform.android);

Future<void> _show(
  WidgetTester tester, {
  OxBackdropMode backdrop = OxBackdropMode.blur,
  OxAppearanceConfig config = const OxAppearanceConfig(),
  ValueChanged<int>? select,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: OxGlassScope(
        mode: backdrop,
        child: OxThemeScope(
          tokens: OxThemes.obsidianGlass,
          child: Scaffold(
            body: SingleChildScrollView(
              child: ShaderBackdropPanel(
                config: config,
                onChanged: (_) {},
                onRefreshRateChanged: select,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('当前页重试读取刷新率，等待期间只发起一次查询', (tester) async {
    var reads = 0;
    final pending = Completer<List<int>>();
    var value = -1;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      expect(call.method, 'supportedRefreshRates');
      reads++;
      if (reads == 1) throw MissingPluginException();
      return pending.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await _show(tester, select: (hz) => value = hz);
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('未能读取刷新率档位'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(reads, 2);
    expect(find.text('重试'), findsNothing);
    pending.complete([60, 90, 120]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('120 Hz'));
    expect(value, 120);
    expect(reads, 2);
    expect(tester.takeException(), isNull);
  }, variant: _android);

  testWidgets('单档显示器显示可用频率', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (_) async => [75]);
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await _show(tester, select: (_) => fail('单档无切换操作'));
    await tester.pumpAndSettle();
    expect(find.text('仅支持 75 Hz'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
  }, variant: _android);

  testWidgets('省电及不透明模式的材质标本跳过背景模糊', (tester) async {
    final specimen = find.byType(ShaderBackdropPanel);
    final filters = find.descendant(
      of: specimen,
      matching: find.byType(BackdropFilter),
    );
    await _show(
      tester,
      config: const OxAppearanceConfig(
        glassTier: OxGlassPerformanceTier.balancedStatic,
      ),
    );
    expect(filters, findsNothing);
    await _show(tester, backdrop: OxBackdropMode.opaque);
    expect(filters, findsNothing);
    await _show(tester);
    expect(filters, findsOneWidget);
  });
}
