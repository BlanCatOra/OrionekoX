import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ox_motion/ox_motion.dart';

const _placeholder = ValueKey('pending-image');
const _image = ValueKey('decoded-image');

Widget _preview({int? frame, bool cached = false, bool reduced = false}) =>
    MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Center(
        child: SizedBox(
          width: 160,
          height: 120,
          child: OxImageReveal(
            frame: frame,
            wasSynchronouslyLoaded: cached,
            placeholder: const ColoredBox(
              key: _placeholder,
              color: Color(0xFFEDE6DC),
            ),
            child: const ColoredBox(key: _image, color: Color(0xFF254A48)),
          ),
        ),
      ),
    );

void main() {
  testWidgets('只在异步首帧到达后揭幕，后续帧沿用已呈现状态', (tester) async {
    final mask = find.byType(ShaderMask);
    await tester.pumpWidget(_preview());
    final bounds = tester.getRect(find.byKey(_placeholder));
    expect(find.byKey(_image), findsNothing);

    await tester.pumpWidget(_preview(frame: 0));
    expect(mask, findsOneWidget);
    expect(tester.getRect(find.byKey(_image)), bounds);
    expect(tester.getRect(find.byKey(_placeholder)), bounds);
    await tester.pumpAndSettle();
    expect(mask, findsNothing);
    expect(find.byKey(_placeholder), findsNothing);

    await tester.pumpWidget(_preview(frame: 1));
    expect(mask, findsNothing);
    expect(tester.getRect(find.byKey(_image)), bounds);
    await tester.pumpWidget(_preview());
    await tester.pumpWidget(_preview(frame: 0, cached: true));
    expect(mask, findsNothing);
    expect(find.byKey(_placeholder), findsNothing);
  });

  testWidgets('系统减少动态时结束进行中的揭幕，恢复设置时保持已呈现', (tester) async {
    await tester.pumpWidget(_preview(frame: 0));
    expect(find.byType(ShaderMask), findsOneWidget);
    await tester.pumpWidget(_preview(frame: 0, reduced: true));
    expect(find.byType(ShaderMask), findsNothing);
    expect(find.byKey(_image), findsOneWidget);
    expect(find.byKey(_placeholder), findsNothing);
    await tester.pumpWidget(_preview(frame: 0));
    expect(find.byType(ShaderMask), findsNothing);
  });
}
