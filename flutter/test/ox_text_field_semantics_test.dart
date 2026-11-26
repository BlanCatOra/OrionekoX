import 'dart:ui' show SemanticsAction;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';

void _activate() {}

void main() {
  testWidgets('每个输入只提供一个可编辑节点并保留标签与密钥操作', (tester) async {
    final theme = OxThemeController();
    addTearDown(theme.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: theme,
          child: const Scaffold(
            body: Column(
              children: [
                Row(
                  children: [
                    Text('设备'),
                    OxButton(label: '输入地址', onPressed: _activate),
                  ],
                ),
                OxTextField(hint: '搜索模型', initialValue: 'local'),
                OxTextField(label: '模块名称', hint: '输入名称', initialValue: '摘要'),
                OxTextField(
                  label: '连接口令',
                  obscureText: true,
                  initialValue: 'abc',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final nodes = tester.semantics.simulatedAccessibilityTraversal();
    final fields = nodes.where((n) => n.flagsCollection.isTextField);
    expect(fields, hasLength(3));
    expect(
      fields.every((n) => n.getSemanticsData().hasAction(SemanticsAction.tap)),
      isTrue,
    );
    expect(fields.where((n) => n.label.contains('模块名称')).single.value, '摘要');
    final password = fields.where((n) => n.label.contains('连接口令')).single;
    expect(fields.where((n) => n.label == '搜索模型').single.value, 'local');
    expect(
      nodes.where((n) => n.label == '输入地址' && n.flagsCollection.isButton),
      hasLength(1),
    );
    expect(password.flagsCollection.isObscured, isTrue);
    expect(password.value, isNot(contains('abc')));
    expect(
      nodes.where((n) => n.label == '显示密钥' && n.flagsCollection.isButton),
      hasLength(1),
    );
    tester.semantics.performAction(
      find.semantics.byLabel('显示密钥'),
      SemanticsAction.tap,
    );
    await tester.pump();
    final revealed = tester.semantics
        .simulatedAccessibilityTraversal()
        .singleWhere(
          (n) => n.flagsCollection.isTextField && n.label.contains('连接口令'),
        );
    expect(revealed.flagsCollection.isObscured, isFalse);
    expect(revealed.value, 'abc');
  });
}
