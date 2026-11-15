import 'package:material_ui/material_ui.dart';
import 'variants/paper_ink/paper_ink_terminal_view.dart';
import 'variants/instrument_terminal/instrument_terminal_view.dart';
import 'variants/liquid_glass/liquid_glass_terminal_view.dart';

enum TerminalVisualVariant {
  paperInk('纸张与墨'),
  instrumentTerminal('仪器与终端'),
  liquidGlass('液态玻璃');

  const TerminalVisualVariant(this.label);
  final String label;
}

class TerminalVariantSwitcher extends StatefulWidget {
  const TerminalVariantSwitcher({
    super.key,
    this.initialVariant = TerminalVisualVariant.instrumentTerminal,
  });

  final TerminalVisualVariant initialVariant;

  @override
  State<TerminalVariantSwitcher> createState() =>
      _TerminalVariantSwitcherState();
}

class _TerminalVariantSwitcherState extends State<TerminalVariantSwitcher> {
  late TerminalVisualVariant _current;

  @override
  void initState() {
    super.initState();
    _current = widget.initialVariant;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: switch (_current) {
            TerminalVisualVariant.paperInk => const PaperInkTerminalView(),
            TerminalVisualVariant.instrumentTerminal =>
              const InstrumentTerminalView(),
            TerminalVisualVariant.liquidGlass =>
              const LiquidGlassTerminalView(),
          },
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 6,
          right: 12,
          child: _CompactVariantPill(
            current: _current,
            onChanged: (v) => setState(() => _current = v),
          ),
        ),
      ],
    );
  }
}

class _CompactVariantPill extends StatelessWidget {
  const _CompactVariantPill({
    required this.current,
    required this.onChanged,
  });

  final TerminalVisualVariant current;
  final ValueChanged<TerminalVisualVariant> onChanged;

  @override
  Widget build(BuildContext context) {
    final isPaper = current == TerminalVisualVariant.paperInk;
    return Material(
      color: isPaper
          ? const Color(0xFFE8E1D3).withValues(alpha: 0.92)
          : const Color(0xFF161B22).withValues(alpha: 0.85),
      shape: StadiumBorder(
        side: BorderSide(
          color: isPaper
              ? const Color(0xFF2B2620).withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: 0.16),
        ),
      ),
      child: PopupMenuButton<TerminalVisualVariant>(
        initialValue: current,
        onSelected: onChanged,
        tooltip: '切换终端视觉方案',
        padding: EdgeInsets.zero,
        itemBuilder: (context) => TerminalVisualVariant.values
            .map(
              (v) => PopupMenuItem<TerminalVisualVariant>(
                value: v,
                child: Text(v.label),
              ),
            )
            .toList(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.palette_outlined,
                size: 14,
                color: isPaper
                    ? const Color(0xFF1F1B18)
                    : const Color(0xFFE6EDF3),
              ),
              const SizedBox(width: 4),
              Text(
                current.label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isPaper
                      ? const Color(0xFF1F1B18)
                      : const Color(0xFFE6EDF3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
