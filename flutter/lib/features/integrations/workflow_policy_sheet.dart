import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

Future<void> showWorkflowPolicy(
  BuildContext context,
  OxWorkflowRuntime runtime,
) {
  final current = runtime.automation.policy;
  var enabled = current.enabled, allowChat = current.allowChat;
  final fields = [
    ('免打扰开始（小时）', current.quietStart, 0, 23),
    ('免打扰结束（小时）', current.quietEnd, 0, 23),
    ('每天最多自动运行次数', current.dailyCap, 1, 20),
    ('最短间隔（小时，0 为不限）', current.intervalHours, 0, 24),
    ('连续未回复上限（0 为不限）', current.unansweredLimit, 0, 20),
  ];
  String? error;
  return OxSheet.show<void>(
    context,
    title: '自动运行设置',
    child: OxModalControllers(
      create: () => [
        for (final field in fields)
          TextEditingController(text: field.$2.toString()),
      ],
      builder: (_, controllers) => StatefulBuilder(
        builder: (ctx, update) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            OxListTile(
              title: '启用自动运行',
              subtitle: !current.enabled && runtime.store.scopedContacts > 0
                  ? '已单独开启 ${runtime.store.scopedContacts} 项主动联系。启用后其他已绑定规则也可运行。'
                  : '允许已启用的提醒、主动联系和其他自动化规则运行。',
              subtitleMaxLines: null,
              trailing: OxSwitch(
                value: enabled,
                semanticLabel: '启用自动运行',
                onChanged: (v) => update(() => enabled = v),
              ),
            ),
            OxListTile(
              title: '允许自动写入会话',
              subtitle: '关闭后，单独开启的主动联系也会停止。',
              subtitleMaxLines: null,
              trailing: OxSwitch(
                value: allowChat,
                semanticLabel: '允许自动写入会话',
                onChanged: (v) => update(() => allowChat = v),
              ),
            ),
            for (var i = 0; i < fields.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OxTextField(
                  label: fields[i].$1,
                  controller: controllers[i],
                  keyboardType: TextInputType.number,
                ),
              ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('开始和结束小时相同表示全天可运行。频次按 Agent 计算。'),
            ),
            if (error != null) Text(error!),
            OxButton(
              label: '保存设置',
              expanded: true,
              onPressed: () async {
                final values = <int>[];
                for (var i = 0; i < fields.length; i++) {
                  final n = int.tryParse(controllers[i].text.trim());
                  if (n == null || n < fields[i].$3 || n > fields[i].$4) {
                    update(
                      () => error =
                          '${fields[i].$1}可填 ${fields[i].$3} 至 ${fields[i].$4}。',
                    );
                    return;
                  }
                  values.add(n);
                }
                try {
                  await runtime.automation.updatePolicy(
                    OxWorkflowPolicy(
                      enabled: enabled,
                      allowChat: allowChat,
                      quietStart: values[0],
                      quietEnd: values[1],
                      dailyCap: values[2],
                      intervalHours: values[3],
                      unansweredLimit: values[4],
                    ),
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } catch (e) {
                  if (ctx.mounted) update(() => error = '无法保存自动运行设置：$e');
                }
              },
            ),
          ],
        ),
      ),
    ),
  );
}
