import 'package:material_ui/material_ui.dart';
import 'settings_page.dart';

class SettingsVariantSwitcher extends StatelessWidget {
  const SettingsVariantSwitcher({
    super.key,
    required this.current,
    required this.onChanged,
  });

  final SettingsVisualVariant current;
  final ValueChanged<SettingsVisualVariant> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(24),
      color: scheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _chip(context, SettingsVisualVariant.paperInk, '纸墨'),
            _chip(context, SettingsVisualVariant.instrumentTerminal, '仪器'),
            _chip(context, SettingsVisualVariant.liquidGlass, '玻璃'),
          ],
        ),
      ),
    );
  }

  Widget _chip(
    BuildContext context,
    SettingsVisualVariant value,
    String label,
  ) {
    final selected = current == value;
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => onChanged(value),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? scheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? scheme.onPrimary : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
