import 'package:material_ui/material_ui.dart';
import 'variants/instrument_terminal/home_page.dart';
import 'variants/liquid_glass/home_page.dart';
import 'variants/paper_ink/home_page.dart';
import 'variants/risograph_print/home_page.dart';

enum HomeVariant {
  paperInk('纸张与墨'),
  instrumentTerminal('仪器与终端'),
  liquidGlass('液态玻璃'),
  risographPrint('孔版印务');

  const HomeVariant(this.label);
  final String label;
}

class HomeVariantSwitcher extends StatefulWidget {
  const HomeVariantSwitcher({
    super.key,
    this.initialVariant = HomeVariant.paperInk,
  });

  final HomeVariant initialVariant;

  @override
  State<HomeVariantSwitcher> createState() => _HomeVariantSwitcherState();
}

class _HomeVariantSwitcherState extends State<HomeVariantSwitcher> {
  late HomeVariant _current = widget.initialVariant;

  Widget _buildVariantPage(HomeVariant variant) {
    switch (variant) {
      case HomeVariant.paperInk:
        return const PaperInkHomePage();
      case HomeVariant.instrumentTerminal:
        return const InstrumentTerminalHomePage();
      case HomeVariant.liquidGlass:
        return const LiquidGlassHomePage();
      case HomeVariant.risographPrint:
        return const RisographHomePage();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: _buildVariantPage(_current),
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 54,
          right: 12,
          child: PopupMenuButton<HomeVariant>(
            initialValue: _current,
            onSelected: (HomeVariant value) {
              setState(() {
                _current = value;
              });
            },
            itemBuilder: (BuildContext context) {
              return HomeVariant.values
                  .map(
                    (HomeVariant v) => PopupMenuItem<HomeVariant>(
                      value: v,
                      child: Text(v.label),
                    ),
                  )
                  .toList();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xCC111318),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0x44FFFFFF), width: 1),
              ),
              child: Text(
                '主题: ${_current.label}',
                style: const TextStyle(
                  fontFamily: 'IBM Plex Sans',
                  fontSize: 11,
                  color: Color(0xFFFFFFFF),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
