import 'dart:ui' show SemanticsAction;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/features/tools/operit_environment_sheet.dart';

void _activate() {}

class _FieldStore extends Fake implements OxOperitPackageStore {
  _FieldStore(this.record);

  final OxInstalledOperitPackage record;

  @override
  OxInstalledOperitPackage? find(String key) =>
      key == record.key ? record : null;
}

void main() {
  testWidgets('字段重绑定后恢复默认掩码，同一密钥重建保留手动显隐', (tester) async {
    final theme = OxThemeController();
    final first = TextEditingController(text: 'fixture-one');
    final second = TextEditingController(text: 'fixture-two');
    addTearDown(theme.dispose);
    addTearDown(first.dispose);
    addTearDown(second.dispose);

    Future<void> show(
      String label,
      TextEditingController controller, {
      bool secret = true,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: theme,
            child: Scaffold(
              body: OxTextField(
                label: label,
                controller: controller,
                obscureText: secret,
              ),
            ),
          ),
        ),
      );
    }

    bool masked() =>
        tester.widget<EditableText>(find.byType(EditableText)).obscureText;
    Future<void> toggle(String label) async {
      tester.semantics.performAction(
        find.semantics.byLabel(label),
        SemanticsAction.tap,
      );
      await tester.pump();
    }

    await show('地址', first, secret: false);
    expect(masked(), isFalse);
    await show('密钥', first);
    expect(masked(), isTrue);
    await toggle('显示“密钥”的输入内容');
    await show('密钥', first);
    expect(masked(), isFalse);
    await toggle('隐藏“密钥”的输入内容');
    await show('密钥', first);
    expect(masked(), isTrue);
    await toggle('显示“密钥”的输入内容');
    await show('密钥', second);
    expect(masked(), isTrue);
    await show('地址', first, secret: false);
    expect(masked(), isFalse);
  });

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
      nodes.where(
        (n) => n.label == '显示“连接口令”的输入内容' && n.flagsCollection.isButton,
      ),
      hasLength(1),
    );
    tester.semantics.performAction(
      find.semantics.byLabel('显示“连接口令”的输入内容'),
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

  testWidgets('窄屏大字下保留完整标题，各字段的名称、标识和显隐动作独立', (tester) async {
    final theme = OxThemeController();
    addTearDown(theme.dispose);
    await tester.binding.setSurfaceSize(const Size(320, 750));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const title = 'READING_CATALOG_FLOOR_LIMIT';
    const scopedName = '$title（catalog）';
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: theme,
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(20),
                child: Column(
                  children: [
                    OxTextField(
                      label: title,
                      semanticLabel: scopedName,
                      obscureText: true,
                      initialValue: '29',
                    ),
                    OxTextField(
                      label: 'API Key',
                      obscureText: true,
                      initialValue: 'local-example',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final heading = tester.renderObject<RenderParagraph>(find.text(title));
    expect(heading.didExceedMaxLines, isFalse);
    final boxes = heading.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: title.length),
    );
    expect(boxes.map((box) => box.top).toSet().length, greaterThan(1));
    expect(tester.takeException(), isNull);

    final nodes = tester.semantics.simulatedAccessibilityTraversal();
    final fields = nodes.where((n) => n.flagsCollection.isTextField);
    expect(fields.map((n) => n.identifier), [scopedName, 'API Key']);
    expect(fields.every((n) => n.flagsCollection.isObscured), isTrue);
    expect(fields.map((n) => n.label), [scopedName, 'API Key']);
    expect(
      nodes.map((n) => n.label).join(' '),
      isNot(contains('local-example')),
    );
    expect(nodes.map((n) => n.identifier).join(' '), isNot(contains('29')));
    final show = find.semantics.byLabel('显示“$scopedName”的输入内容');
    final action = tester.semantics
        .simulatedAccessibilityTraversal()
        .singleWhere((n) => n.label == '显示“$scopedName”的输入内容');
    expect(action.rect.width, greaterThanOrEqualTo(48));
    expect(action.rect.height, greaterThanOrEqualTo(48));
    tester.semantics.performAction(show, SemanticsAction.tap);
    await tester.pump();
    final updated = tester.semantics.simulatedAccessibilityTraversal();
    final floor = updated.singleWhere((n) => n.identifier == scopedName);
    expect(floor.flagsCollection.isObscured, isFalse);
    expect(floor.label, scopedName);
    expect(floor.value, '29');
    expect(
      updated
          .singleWhere((n) => n.identifier == 'API Key')
          .flagsCollection
          .isObscured,
      isTrue,
    );
    expect(
      updated.where((n) => n.label == '隐藏“$scopedName”的输入内容'),
      hasLength(1),
    );
  });

  testWidgets('清除按钮跟随输入和控制器更新，只修改所属字段', (tester) async {
    final theme = OxThemeController();
    final endpoint = TextEditingController();
    final changes = <String>[];
    final queries = <String>[];
    addTearDown(theme.dispose);
    addTearDown(endpoint.dispose);
    Future<void> show(bool enabled) => tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: theme,
          child: Scaffold(
            body: Column(
              children: [
                OxTextField(
                  label: '地址',
                  showClearButton: true,
                  controller: endpoint,
                  enabled: enabled,
                  onChanged: changes.add,
                ),
                OxTextField(
                  hint: '搜索会话',
                  showClearButton: true,
                  onChanged: queries.add,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await show(true);
    const address = '清除“地址”的输入内容';
    const search = '清除输入内容';
    Iterable<SemanticsNode> buttons() => tester.semantics
        .simulatedAccessibilityTraversal()
        .where((n) => n.flagsCollection.isButton);
    expect(buttons(), isEmpty);
    endpoint.text = 'example.test';
    await tester.enterText(find.byType(EditableText).last, 'catalog');
    await tester.pump();
    expect(buttons().map((n) => n.label), containsAll([address, search]));
    await show(false);
    expect(
      buttons().where(
        (n) =>
            n.label == address &&
            n.getSemanticsData().hasAction(SemanticsAction.tap),
      ),
      isEmpty,
    );
    await show(true);
    tester.semantics.performAction(
      find.semantics.byLabel(address),
      SemanticsAction.tap,
    );
    await tester.pump();
    expect(endpoint.text, isEmpty);
    expect(changes, ['']);
    expect(queries, ['catalog']);
    tester.semantics.performAction(
      find.semantics.byLabel(search),
      SemanticsAction.tap,
    );
    await tester.pump();
    expect(queries, ['catalog', '']);
    expect(buttons(), isEmpty);
  });

  testWidgets('整数设置用对话框标题标识输入，保留原数值和确认操作', (tester) async {
    final theme = OxThemeController();
    addTearDown(theme.dispose);
    int? result;
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: theme,
          child: Scaffold(
            body: Builder(
              builder: (context) => OxButton(
                label: '编辑',
                onPressed: () async {
                  result = await OxDialog.promptInt(
                    context,
                    title: '页数',
                    initialValue: 87,
                    min: 1,
                    max: 100,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    final field = tester.semantics
        .simulatedAccessibilityTraversal()
        .singleWhere((n) => n.flagsCollection.isTextField);
    expect(field.label, '页数');
    expect(field.identifier, '页数');
    expect(field.value, '87');
    await tester.enterText(find.byType(EditableText), '43');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(result, 43);
  });

  testWidgets('横屏键盘上方可编辑和确认整数设置', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(844, 390);
    addTearDown(tester.view.reset);
    final theme = OxThemeController();
    addTearDown(theme.dispose);
    int? result;
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: theme,
          child: Scaffold(
            body: Builder(
              builder: (context) => OxButton(
                label: '编辑',
                onPressed: () async {
                  result = await OxDialog.promptInt(
                    context,
                    title: '自定义滚动缓冲区行数',
                    initialValue: 5000,
                    min: 1000,
                    max: 50000,
                    unit: '行',
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    final edit = find.text('编辑');
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final field = find.byType(EditableText);
    await tester.enterText(field, '51000');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(field.hitTestable(), findsOneWidget);
    expect(tester.widget<EditableText>(field).controller.text, '51000');
    expect(tester.takeException(), isNull);

    final scroll = find.ancestor(of: field, matching: find.byType(Scrollable));
    final confirm = find.widgetWithText(OxButton, '确定');
    await tester.drag(scroll, const Offset(0, -164));
    await tester.pumpAndSettle();
    expect(confirm.hitTestable(), findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(result, 50000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('同名配置按子包区分，清除和撤销对应已保存的字段', (tester) async {
    const package = OxOperitToolPackage(
      id: 'catalog',
      name: '目录',
      version: '1',
      tools: [],
      environment: [
        OxOperitEnvironmentField(
          name: 'LIMIT',
          scope: '',
          description: '',
          required: false,
        ),
        OxOperitEnvironmentField(
          name: 'LIMIT',
          scope: 'index',
          description: '',
          required: false,
          defaultValue: 'fallback-example',
        ),
        OxOperitEnvironmentField(
          name: 'MODE',
          scope: 'index',
          description: '',
          required: false,
        ),
      ],
    );
    final saved = OxInstalledOperitPackage(
      key: 'catalog',
      package: package,
      filename: 'catalog.toolpkg',
      sourceDigest: 'catalog',
      sealedEnvironment: {package.environment.first.slot: 'opaque-example'},
    );
    final theme = OxThemeController();
    addTearDown(theme.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: theme,
          child: Scaffold(
            body: Builder(
              builder: (context) => OxButton(
                label: '配置',
                onPressed: () {
                  showOperitEnvironment(context, _FieldStore(saved), saved);
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('配置'));
    await tester.pumpAndSettle();
    final nodes = tester.semantics.simulatedAccessibilityTraversal();
    final fields = nodes.where((n) => n.flagsCollection.isTextField);
    expect(fields.map((n) => n.identifier), [
      'LIMIT（工具包）',
      'LIMIT（index）',
      'MODE',
    ]);
    expect(
      fields.every((n) => n.value.isEmpty && n.flagsCollection.isObscured),
      isTrue,
    );
    expect(fields.first.label, contains('留空保留原值'));
    expect(fields.elementAt(1).label, contains('留空使用工具包默认值'));
    for (final node in nodes) {
      expect(node.label, isNot(contains('opaque-example')));
      expect(node.label, isNot(contains('fallback-example')));
    }
    tester.semantics.performAction(
      find.semantics.byLabel('清除“LIMIT（工具包）”的已保存值'),
      SemanticsAction.tap,
    );
    await tester.pump();
    final changed = tester.semantics.simulatedAccessibilityTraversal();
    expect(
      changed.singleWhere((n) => n.identifier == 'LIMIT（工具包）').label,
      contains('保存后清除'),
    );
    expect(
      changed.singleWhere((n) => n.identifier == 'LIMIT（index）').label,
      contains('使用工具包默认值'),
    );
    tester.semantics.performAction(
      find.semantics.byLabel('撤销清除“LIMIT（工具包）”的已保存值'),
      SemanticsAction.tap,
    );
    await tester.pump();
    expect(
      tester.semantics
          .simulatedAccessibilityTraversal()
          .singleWhere((n) => n.identifier == 'LIMIT（工具包）')
          .label,
      contains('留空保留原值'),
    );
  });
}
