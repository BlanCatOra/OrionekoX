import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class AccessibilityPage extends StatefulWidget {
  const AccessibilityPage({super.key});

  @override
  State<AccessibilityPage> createState() => _AccessibilityPageState();
}

class _AccessibilityPageState extends State<AccessibilityPage> {
  bool _highContrast = false;
  bool _screenReaderHints = true;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxPageScaffold(
      title: '无障碍设置',
      subtitle: '对比度与读屏优化',
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '增强边框对比度',
                subtitle: '提高卡片与按钮边界辨识度',
                trailing: Switch(
                  value: _highContrast,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => setState(() => _highContrast = v),
                ),
              ),
              OxListTile(
                title: '语义标签增强',
                subtitle: '为图标按钮补充屏幕阅读器描述',
                trailing: Switch(
                  value: _screenReaderHints,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => setState(() => _screenReaderHints = v),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
