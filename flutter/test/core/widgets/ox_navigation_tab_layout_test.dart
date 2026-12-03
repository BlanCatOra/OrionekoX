import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_navigation_tabs.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';

class _ObservedScaler extends TextScaler {
  _ObservedScaler(this.factor);
  final double factor;
  static final _counts = Expando<int>();
  int get calls => _counts[this] ?? 0;
  set calls(int value) => _counts[this] = value;

  @override
  double scale(double size) {
    calls++;
    return size * factor;
  }

  @override
  double get textScaleFactor => factor;
}

Widget _navigation({
  required _ObservedScaler scale,
  double width = 540,
  List<String> labels = const ['Workspace', 'Files', 'Chat', 'History'],
  int selected = 0,
}) => MaterialApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: scale),
      child: Center(
        child: SizedBox(
          width: width,
          child: OxNavigationTabs<int>(
            items: [
              for (var i = 0; i < labels.length; i++)
                OxSegmentItem(value: i, label: labels[i]),
            ],
            selectedValue: selected,
            onChanged: (_) {},
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('调整视口宽度时复用未变标签的文字测量', (tester) async {
    final scale = _ObservedScaler(1);
    await tester.pumpWidget(_navigation(scale: scale));
    await tester.pumpAndSettle();
    final widths = [
      for (final tab in ['Workspace', 'Files', 'Chat', 'History'])
        tester.getSize(find.widgetWithText(InkWell, tab)).width,
    ];
    scale.calls = 0;
    for (var i = 0; i < 12; i++) {
      await tester.pumpWidget(_navigation(scale: scale, width: 530.0 + i));
    }
    final layoutCalls = scale.calls;
    expect([
      for (final tab in ['Workspace', 'Files', 'Chat', 'History'])
        tester.getSize(find.widgetWithText(InkWell, tab)).width,
    ], widths);
    // 每次更新只要计算一次行高，已有标签不需要再测字宽。
    expect(layoutCalls, lessThanOrEqualTo(12), reason: '12 次视口更新');
  });

  testWidgets('语言标签、系统字体和字号改变后重新计算宽度', (tester) async {
    final normal = _ObservedScaler(1);
    await tester.pumpWidget(_navigation(scale: normal));
    await tester.pumpAndSettle();
    final original = tester
        .getSize(find.widgetWithText(InkWell, 'Files'))
        .width;
    const renamed = ['Workspace', 'Documents', 'Chat', 'History'];
    await tester.pumpWidget(
      _navigation(scale: normal, labels: renamed, selected: 1),
    );
    await tester.pumpAndSettle();
    expect(find.text('Files'), findsNothing);
    final renamedWidth = tester
        .getSize(find.widgetWithText(InkWell, 'Documents'))
        .width;
    expect(renamedWidth, greaterThan(original));
    final large = _ObservedScaler(1.5);
    await tester.pumpWidget(
      _navigation(scale: large, labels: renamed, selected: 1),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.widgetWithText(InkWell, 'Documents')).width,
      greaterThan(renamedWidth),
    );
    large.calls = 0;
    await tester.binding.handleSystemMessage({'type': 'fontsChange'});
    await tester.pumpAndSettle();
    expect(large.calls, greaterThan(1));
    await tester.pumpWidget(const SizedBox());
    await tester.binding.handleSystemMessage({'type': 'fontsChange'});
    expect(tester.takeException(), isNull);
  });
}
