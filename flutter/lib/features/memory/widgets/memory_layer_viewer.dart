import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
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
    final t = OxThemeScope.of(context);
    return Wrap(
      spacing: t.spacing.xs + 2,
      runSpacing: t.spacing.xs + 2,
      children: MemoryLayerKind.values.map((layer) {
        return OxButton(
          label: _label(layer),
          tone: activeLayer == layer
              ? OxButtonTone.primary
              : OxButtonTone.secondary,
          onPressed: () => onSelectLayer(layer),
        );
      }).toList(),
    );
  }
}
