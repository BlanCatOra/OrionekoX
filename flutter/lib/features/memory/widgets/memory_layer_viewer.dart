import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

enum MemoryLayerKind { l0Raw, l1Summary, l2Structured, l3LongTerm }

class MemoryLayerViewer extends StatelessWidget {
  const MemoryLayerViewer({
    super.key,
    required this.activeLayer,
    required this.onSelectLayer,
  });

  final MemoryLayerKind activeLayer;
  final void Function(MemoryLayerKind next) onSelectLayer;

  String _label(MemoryLayerKind k) {
    switch (k) {
      case MemoryLayerKind.l0Raw:
        return 'L0 原文';
      case MemoryLayerKind.l1Summary:
        return 'L1 摘要';
      case MemoryLayerKind.l2Structured:
        return 'L2 结构化';
      case MemoryLayerKind.l3LongTerm:
        return 'L3 长期';
    }
  }

  @override
  Widget build(BuildContext context) {
    return OxSegmentedControl<MemoryLayerKind>(
      items: MemoryLayerKind.values
          .map(
            (layer) => OxSegmentItem<MemoryLayerKind>(
              value: layer,
              label: _label(layer),
            ),
          )
          .toList(),
      selectedValue: activeLayer,
      onChanged: onSelectLayer,
    );
  }
}
