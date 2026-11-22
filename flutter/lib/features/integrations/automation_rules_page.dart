import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class _CustomRule {
  _CustomRule({
    required this.id,
    required this.name,
    required this.trigger,
    required this.action,
  });

  final String id;
  final String name;
  final String trigger;
  final String action;
  bool enabled = true;
}

class AutomationRulesPage extends StatefulWidget {
  const AutomationRulesPage({super.key, this.providers});

  final OxAppProviders? providers;

  @override
  State<AutomationRulesPage> createState() => _AutomationRulesPageState();
}

class _AutomationRulesPageState extends State<AutomationRulesPage> {
  final List<_CustomRule> _rules = <_CustomRule>[];

  Future<void> _openCreateRuleSheet() async {
    var trigger = '每日 09:00';
    await OxSheet.show<void>(
      context,
      title: '新建自动化规则',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(),
          TextEditingController(),
        ],
        builder: (_, ctrls) {
          final nameCtrl = ctrls[0];
          final actionCtrl = ctrls[1];
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final t = OxThemeScope.of(ctx);
              final sp = t.spacing;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OxTextField(
                    label: '规则名称',
                    hint: '输入规则名称',
                    controller: nameCtrl,
                  ),
                  SizedBox(height: sp.md),
                  Text('触发时机', style: t.typography.label),
                  SizedBox(height: sp.xs),
                  OxChoiceChipGroup<String>(
                    scrollable: false,
                    compact: true,
                    items: const <OxSegmentItem<String>>[
                      OxSegmentItem(value: '每日 09:00', label: '每日 09:00'),
                      OxSegmentItem(value: '每日 21:00', label: '每日 21:00'),
                      OxSegmentItem(value: '启动应用时', label: '启动应用时'),
                      OxSegmentItem(value: '手动触发', label: '手动触发'),
                    ],
                    selectedValue: trigger,
                    onChanged: (v) => setSheetState(() => trigger = v),
                  ),
                  SizedBox(height: sp.md),
                  OxTextField(
                    label: '执行指令',
                    hint: '输入交由智能体执行的任务提示词',
                    controller: actionCtrl,
                    maxLines: 3,
                  ),
                  SizedBox(height: sp.md),
                  OxButton(
                    label: '保存规则',
                    expanded: true,
                    onPressed: () {
                      final name = nameCtrl.text.trim();
                      final action = actionCtrl.text.trim();
                      if (name.isEmpty && action.isEmpty) {
                        Navigator.of(ctx).pop();
                        return;
                      }
                      setState(() {
                        _rules.add(
                          _CustomRule(
                            id: 'rule_${DateTime.now().microsecondsSinceEpoch}',
                            name: name.isEmpty ? '自定义规则' : name,
                            trigger: trigger,
                            action: action,
                          ),
                        );
                      });
                      Navigator.of(ctx).pop();
                    },
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return OxPageScaffold(
      title: '自动化规则',
      trailing: OxButton(
        label: '新建',
        icon: Icons.add_rounded,
        tone: OxButtonTone.primary,
        size: OxButtonSize.compact,
        onPressed: _openCreateRuleSheet,
      ),
      children: [
        if (_rules.isEmpty)
          OxEmptyState(
            title: '暂无自动化规则',
            actionHint: '按需创建自定义的定时或事件触发规则',
            icon: Icons.bolt_outlined,
            actionLabel: '新建规则',
            onAction: _openCreateRuleSheet,
          )
        else
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < _rules.length; i++)
                  OxListTile(
                    title: _rules[i].name,
                    subtitle: '${_rules[i].trigger} · ${_rules[i].action}',
                    showDivider: i < _rules.length - 1,
                    trailing: OxSwitch(
                      value: _rules[i].enabled,
                      semanticLabel: _rules[i].name,
                      onChanged: (v) => setState(() => _rules[i].enabled = v),
                    ),
                    onLongPress: () async {
                      final ok = await OxDialog.confirm(
                        context,
                        title: '删除规则',
                        message: '确认删除「${_rules[i].name}」？',
                        confirmLabel: '删除',
                        destructive: true,
                      );
                      if (ok && mounted) {
                        setState(() => _rules.removeAt(i));
                      }
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
