import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class SessionSettingsPage extends StatefulWidget {
  const SessionSettingsPage({super.key});

  @override
  State<SessionSettingsPage> createState() => _SessionSettingsPageState();
}

class _SessionSettingsPageState extends State<SessionSettingsPage> {
  String _model = '跟随 Agent 默认';
  double _temp = 0.3;
  String _memoryScope = '全局 + 本会话';
  bool _allowShell = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '会话设置',
      subtitle: '仅覆盖当前会话参数',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('模型覆盖', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.sm,
                children: <String>[
                  '跟随 Agent 默认',
                  'gemini-2.5-pro',
                  'claude-3-7-sonnet',
                ].map((m) {
                  return OxButton(
                    label: m,
                    tone: _model == m
                        ? OxButtonTone.primary
                        : OxButtonTone.secondary,
                    onPressed: () => setState(() => _model = m),
                  );
                }).toList(),
              ),
              SizedBox(height: sp.md),
              Row(
                children: [
                  Expanded(child: Text('温度参数', style: t.typography.label)),
                  Text(_temp.toStringAsFixed(2), style: t.typography.mono),
                ],
              ),
              Slider(
                value: _temp,
                min: 0.0,
                max: 1.0,
                divisions: 20,
                activeColor: t.colors.accent,
                onChanged: (v) => setState(() => _temp = v),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '记忆检索范围',
                subtitle: _memoryScope,
                trailing: OxButton(
                  label: '切换',
                  tone: OxButtonTone.ghost,
                  onPressed: () => setState(() {
                    _memoryScope = _memoryScope == '全局 + 本会话'
                        ? '仅本会话'
                        : '全局 + 本会话';
                  }),
                ),
              ),
              OxListTile(
                title: '工具白名单：shell_runner',
                subtitle: _allowShell ? '允许本会话执行终端命令' : '已禁止',
                trailing: Switch(
                  value: _allowShell,
                  activeThumbColor: t.colors.accent,
                  onChanged: (v) => setState(() => _allowShell = v),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
