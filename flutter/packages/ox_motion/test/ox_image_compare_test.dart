import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';

const _before = ValueKey<String>('before');
const _after = ValueKey<String>('after');
const _label = '主题对比';
const _width = 300.0;
const _height = 160.0;
const _size = Size(_width, _height);

Future<void> _show(WidgetTester tester, {bool reduceMotion = false}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: const Center(
          child: SizedBox(
            width: _width,
            height: _height,
            child: OxImageCompare(
              semanticLabel: _label,
              beforeLabel: '已保存',
              afterLabel: '草稿',
              before: ColoredBox(key: _before, color: Colors.white),
              after: ColoredBox(key: _after, color: Colors.black),
            ),
          ),
        ),
      ),
    ),
  );
}

Path _clip(WidgetTester tester, Key key) => tester
    .widget<ClipPath>(
      find.ancestor(of: find.byKey(key), matching: find.byType(ClipPath)),
    )
    .clipper!
    .getClip(_size);

void main() {
  testWidgets('两侧同尺寸，键盘和无障碍动作更新裁切边界', (tester) async {
    await _show(tester);

    final compare = find.byType(OxImageCompare);
    final slider = find.bySemanticsLabel(_label);
    final rect = tester.getRect(compare);
    expect(tester.getRect(find.byKey(_before)), rect);
    expect(tester.getRect(find.byKey(_after)), rect);
    expect(_clip(tester, _before).getBounds().right, 150);
    expect(_clip(tester, _after).getBounds().left, 150);
    expect(tester.getSemantics(slider).value, '已保存 50%，草稿 50%');

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(tester.getSemantics(slider).value, '已保存 60%，草稿 40%');
    expect(_clip(tester, _before).getBounds().right, 180);
    expect(_clip(tester, _after).getBounds().left, 180);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(tester.getSemantics(slider).value, '已保存 50%，草稿 50%');

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    expect(_clip(tester, _after).getBounds(), Offset.zero & _size);
    tester.semantics.performAction(
      find.semantics.byLabel(_label),
      SemanticsAction.increase,
    );
    await tester.pump();
    expect(tester.getSemantics(slider).value, '已保存 10%，草稿 90%');

    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(_clip(tester, _before).getBounds(), Offset.zero & _size);
    expect(tester.getSemantics(slider).value, '已保存 100%，草稿 0%');
    expect(tester.takeException(), isNull);
  });

  testWidgets('分隔线随拖动弯曲，松手恢复，快速甩动落到端点', (tester) async {
    await _show(tester);
    final center = tester.getCenter(find.byType(OxImageCompare));
    final gesture = await tester.startGesture(center);
    await gesture.moveBy(const Offset(24, 0));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();

    final bent = _clip(tester, _before);
    final x = _width / 2 + 24 + 40 - 4;
    expect(bent.contains(Offset(x, _size.height / 2)), isTrue);
    expect(bent.contains(Offset(x, 4)), isFalse);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_clip(tester, _before).contains(Offset(x, 4)), isTrue);

    await tester.flingFrom(center, const Offset(56, 0), 1500);
    await tester.pumpAndSettle();
    expect(_clip(tester, _before).getBounds(), Offset.zero & _size);
  });

  testWidgets('系统减少动效时保持直线拖动与当前位置', (tester) async {
    await _show(tester, reduceMotion: true);
    final center = tester.getCenter(find.byType(OxImageCompare));
    await tester.flingFrom(center, const Offset(56, 0), 1500);
    await tester.pump();
    final straight = _clip(tester, _before);
    final right = straight.getBounds().right;
    expect(right, greaterThan(150));
    expect(right, lessThan(_size.width));
    expect(straight.contains(Offset(right - 2, 4)), isTrue);
    await tester.pumpAndSettle();
    expect(_clip(tester, _before).getBounds(), straight.getBounds());
  });
}
