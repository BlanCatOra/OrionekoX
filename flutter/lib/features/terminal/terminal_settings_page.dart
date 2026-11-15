import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class TerminalSettingsPage extends StatefulWidget {
  const TerminalSettingsPage({super.key});

  @override
  State<TerminalSettingsPage> createState() => _TerminalSettingsPageState();
}

class _TerminalSettingsPageState extends State<TerminalSettingsPage> {
  double _fontSize = 13.0;
  String _cursor = 'Block';
  int _scrollback = 5000;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);

    return OxPageScaffold(
      title: '终端设置',
      subtitle: 'JetBrains Mono · ${_fontSize.round()}sp',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('字号：${_fontSize.round()}sp', style: t.typography.label),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: t.colors.accent,
                  thumbColor: t.colors.accent,
                  inactiveTrackColor: t.colors.border,
                ),
                child: Slider(
                  value: _fontSize,
                  min: 10,
                  max: 18,
                  onChanged: (v) => setState(() => _fontSize = v),
                ),
              ),
              Wrap(
                spacing: t.spacing.sm,
                children: <String>['Block', 'Underline', 'Bar'].map((c) {
                  return OxButton(
                    label: '光标: $c',
                    tone: _cursor == c
                        ? OxButtonTone.primary
                        : OxButtonTone.secondary,
                    onPressed: () => setState(() => _cursor = c),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        SizedBox(height: t.spacing.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: OxListTile(
            title: '滚动缓冲区',
            subtitle: '$_scrollback 行',
            trailing: OxButton(
              label: _scrollback == 5000 ? '扩至 10000' : '恢复 5000',
              tone: OxButtonTone.ghost,
              onPressed: () => setState(
                () => _scrollback = _scrollback == 5000 ? 10000 : 5000,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
