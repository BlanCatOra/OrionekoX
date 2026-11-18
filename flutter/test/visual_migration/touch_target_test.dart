import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 触摸目标校验：可点控件的实际触控高度须达到设计令牌值。
///
/// 背景：`OxComponentTokens.buttonMinHeight` 定义为 48.0（Android Material
/// 最小触控标准），但 `ox_button.dart` 曾硬编码 44.0 / ghost 40.0，
/// 令牌从未被消费。这组测试锁定「令牌即实际值」。
void main() {
  Widget host(Widget child, {double fontScale = 1.0}) {
    return MaterialApp(
      home: OxThemeHost(
        controller: OxThemeController(OxThemeVariant.paperInk),
        fontScale: fontScale,
        child: Scaffold(body: Center(child: child)),
      ),
    );
  }

  group('触摸目标达到设计令牌', () {
    test('设计令牌 buttonMinHeight 是 48（Material 最小触控标准）', () {
      final t = OxThemes.of(OxThemeVariant.paperInk);
      expect(
        t.components.buttonMinHeight,
        48.0,
        reason: 'Android Material 规定最小触控目标 48dp',
      );
    });

    testWidgets('primary 按钮实际高度不低于令牌值', (tester) async {
      await tester.pumpWidget(
        host(OxButton(label: '保存', onPressed: () {})),
      );
      await tester.pumpAndSettle();

      final size = tester.getSize(find.byType(OxButton));
      final token = OxThemes.of(OxThemeVariant.paperInk).components.buttonMinHeight;
      expect(
        size.height,
        greaterThanOrEqualTo(token),
        reason: 'primary 按钮实际高度 ${size.height} 低于令牌 $token',
      );
    });

    testWidgets('secondary 按钮实际高度不低于令牌值', (tester) async {
      await tester.pumpWidget(
        host(OxButton(
          label: '取消',
          tone: OxButtonTone.secondary,
          onPressed: () {},
        )),
      );
      await tester.pumpAndSettle();

      final size = tester.getSize(find.byType(OxButton));
      final token = OxThemes.of(OxThemeVariant.paperInk).components.buttonMinHeight;
      expect(
        size.height,
        greaterThanOrEqualTo(token),
        reason: 'secondary 按钮实际高度 ${size.height} 低于令牌 $token',
      );
    });

    testWidgets('ghost 按钮实际高度不低于令牌值', (tester) async {
      await tester.pumpWidget(
        host(OxButton(
          label: '跳过',
          tone: OxButtonTone.ghost,
          onPressed: () {},
        )),
      );
      await tester.pumpAndSettle();

      final size = tester.getSize(find.byType(OxButton));
      final token = OxThemes.of(OxThemeVariant.paperInk).components.buttonMinHeight;
      expect(
        size.height,
        greaterThanOrEqualTo(token),
        reason: 'ghost 按钮实际高度 ${size.height} 低于令牌 $token',
      );
    });

    testWidgets('danger 按钮实际高度不低于令牌值', (tester) async {
      await tester.pumpWidget(
        host(OxButton(
          label: '删除',
          tone: OxButtonTone.danger,
          onPressed: () {},
        )),
      );
      await tester.pumpAndSettle();

      final size = tester.getSize(find.byType(OxButton));
      final token = OxThemes.of(OxThemeVariant.paperInk).components.buttonMinHeight;
      expect(
        size.height,
        greaterThanOrEqualTo(token),
        reason: 'danger 按钮实际高度 ${size.height} 低于令牌 $token',
      );
    });

    testWidgets('1.35x 大字号下按钮高度只增不减', (tester) async {
      await tester.pumpWidget(
        host(OxButton(label: '保存', onPressed: () {}), fontScale: 1.0),
      );
      await tester.pumpAndSettle();
      final base = tester.getSize(find.byType(OxButton)).height;

      await tester.pumpWidget(
        host(OxButton(label: '保存', onPressed: () {}), fontScale: 1.35),
      );
      await tester.pumpAndSettle();
      final scaled = tester.getSize(find.byType(OxButton)).height;

      expect(
        scaled,
        greaterThanOrEqualTo(base),
        reason: '放大字号后触控高度不应变小（base $base → scaled $scaled）',
      );
    });

    testWidgets('列表行实际高度不低于 rowMinHeight 令牌', (tester) async {
      await tester.pumpWidget(
        host(OxListTile(
          title: '桥接地址',
          subtitle: 'http://127.0.0.1:8765',
          onTap: () {},
        )),
      );
      await tester.pumpAndSettle();

      final size = tester.getSize(find.byType(OxListTile));
      final token = OxThemes.of(OxThemeVariant.paperInk).components.rowMinHeight;
      expect(
        size.height,
        greaterThanOrEqualTo(token),
        reason: '列表行实际高度 ${size.height} 低于令牌 $token',
      );
    });
  });
}
