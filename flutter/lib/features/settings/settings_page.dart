import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'settings_variant_switcher.dart';
import 'variants/paper_ink/settings_page.dart';
import 'variants/instrument_terminal/settings_page.dart';
import 'variants/liquid_glass/settings_page.dart';

enum SettingsVisualVariant { paperInk, instrumentTerminal, liquidGlass }

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.providers});

  /// 全局状态容器；传入后各变体页可使用真实数据。
  final OxAppProviders? providers;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  SettingsVisualVariant _variant = SettingsVisualVariant.paperInk;

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (_variant) {
      SettingsVisualVariant.paperInk =>
        PaperInkSettingsPage(providers: widget.providers),
      SettingsVisualVariant.instrumentTerminal =>
        const InstrumentTerminalSettingsPage(),
      SettingsVisualVariant.liquidGlass => const LiquidGlassSettingsPage(),
    };

    return Stack(
      children: [
        body,
        Positioned(
          right: 16,
          bottom: 16,
          child: SafeArea(
            child: SettingsVariantSwitcher(
              current: _variant,
              onChanged: (v) => setState(() => _variant = v),
            ),
          ),
        ),
      ],
    );
  }
}
