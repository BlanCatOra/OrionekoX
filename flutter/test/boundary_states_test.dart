import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_action_guard.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

void main() {
  for (final kind in OxStateKind.values) {
    testWidgets('边界状态 ${kind.name} 正常渲染并保留工作内容', (tester) async {
      var primaryTapped = false;
      final controller = OxThemeController();
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: controller,
            child: Scaffold(
              body: OxBoundaryStateView(
                kind: kind,
                title: '状态标题 ${kind.name}',
                description: '状态说明与下一步引导',
                preservedWork: '草稿与 1 个附件',
                primaryLabel: '执行下一步',
                onPrimary: () => primaryTapped = true,
              ),
            ),
          ),
        ),
      );
      expect(find.text('状态标题 ${kind.name}'), findsOneWidget);
      expect(find.text('已保留：草稿与 1 个附件'), findsOneWidget);
      await tester.tap(find.text('执行下一步'));
      await tester.pump();
      expect(primaryTapped, isTrue);
      controller.dispose();
    });
  }

  testWidgets('OxTextField 区分错误类别并支持密钥显隐', (tester) async {
    final controller = OxThemeController();
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: const Scaffold(
            body: OxTextField(
              label: 'API Key',
              obscureText: true,
              errorKind: OxFieldErrorKind.networkAuth,
              errorText: '密钥已失效或被撤销',
              errorFixHint: '在控制台重新生成密钥后粘贴替换',
            ),
          ),
        ),
      ),
    );
    expect(find.text('[网络/认证] 密钥已失效或被撤销'), findsOneWidget);
    expect(find.text('修复建议：在控制台重新生成密钥后粘贴替换'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pump();
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    controller.dispose();
  });

  test('OxActionGuard 按动作 ID 与版本去重', () {
    final guard = OxActionGuard();
    final v1 = guard.bumpVersion('save_agent');
    expect(guard.tryStart('save_agent', expectedVersion: v1), isTrue);
    expect(guard.tryStart('save_agent', expectedVersion: v1), isFalse);
    guard.cancel('save_agent');
    expect(guard.isResultValid('save_agent', v1), isFalse);
    final v2 = guard.currentVersion('save_agent');
    expect(guard.tryStart('save_agent', expectedVersion: v2), isTrue);
    guard.finish('save_agent');
  });
}
