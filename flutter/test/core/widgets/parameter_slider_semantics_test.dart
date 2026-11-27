import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_parameter_slider.dart';

void main() {
  testWidgets('滑块朗读参数名和数值单位，调节与重置只操作目标参数', (tester) async {
    double terminal = 0.5, blur = 6;
    var ended = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, rebuild) => Column(
              children: [
                OxParameterSlider(
                  label: '终端页强度',
                  value: terminal,
                  min: 0,
                  max: 1,
                  divisions: 4,
                  defaultValue: 1,
                  formatValue: (v) => '${(v * 100).round()}%',
                  onChanged: (v) => rebuild(() => terminal = v),
                  onChangeEnd: (_) => ended++,
                ),
                OxParameterSlider(
                  label: '壁纸模糊',
                  description: '背景图像的模糊半径',
                  value: blur,
                  min: 0,
                  max: 12,
                  divisions: 4,
                  formatValue: (v) => '${v.round()}px',
                  onChanged: (v) => rebuild(() => blur = v),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final first = find.bySemanticsLabel('终端页强度');
    final second = find.bySemanticsLabel('壁纸模糊');
    final a = tester.getSemantics(first);
    final b = tester.getSemantics(second);
    expect(a.getSemanticsData().value, '50%');
    expect(a.getSemanticsData().decreasedValue, '25%');
    expect(b.getSemanticsData().value, '6px');
    expect(b.getSemanticsData().increasedValue, '9px');
    expect(b.getSemanticsData().hint, '背景图像的模糊半径');
    tester.semantics.decrease(find.semantics.byLabel('终端页强度'));
    await tester.pumpAndSettle();
    expect(terminal, 0.25);
    expect(blur, 6);
    tester.semantics.tap(find.semantics.byLabel('重置终端页强度为默认值'));
    await tester.pumpAndSettle();
    expect(terminal, 1);
    expect(blur, 6);
    expect(ended, 2);
  });
}
