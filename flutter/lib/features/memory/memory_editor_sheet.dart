import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

typedef OxMemoryMessageSource = ({
  String sessionId,
  String messageId,
  String title,
  String content,
});

/// 从记忆库或一条聊天消息打开编辑器。确认保存后更新原文与索引。
Future<bool> showMemoryEditor(
  BuildContext context, {
  required OxAppProviders? providers,
  required String agentId,
  OxMemoryRecord? existing,
  OxMemoryMessageSource? source,
  String? Function()? validate,
}) async {
  String? newId;
  if (source != null && providers != null) {
    final key =
        'msg:${Uri.encodeComponent(source.sessionId)}:${Uri.encodeComponent(source.messageId)}';
    final records = providers.memoryStore.recordsOf(agentId);
    existing = records
        .where(
          (r) =>
              (r.id == key || r.id.startsWith('$key:')) &&
              r.sourceSession == source.sessionId &&
              r.sourceTurnId == source.messageId,
        )
        .firstOrNull;
    if (existing == null) {
      newId = key;
      for (var suffix = 1; records.any((r) => r.id == newId); suffix++) {
        newId = '$key:$suffix';
      }
    }
  }
  final savedRecord = existing;
  final ownerName = providers?.activeAgentById(agentId)?.name ?? agentId;
  var layer = savedRecord?.layer ?? OxMemoryLayer.l2;
  var missingContent = false;
  String? writeError;
  return await OxSheet.show<bool>(
        context,
        title: savedRecord != null
            ? '编辑记忆'
            : (source == null ? '新增记忆' : '存为记忆'),
        child: OxModalControllers(
          create: () => <TextEditingController>[
            TextEditingController(
              text: savedRecord?.content ?? source?.content ?? '',
            ),
            TextEditingController(text: savedRecord?.sourceSession ?? '手动录入'),
          ],
          builder: (_, ctrls) {
            final contentCtrl = ctrls[0];
            final sourceCtrl = ctrls[1];
            return StatefulBuilder(
              builder: (ctx, setSheetState) {
                final t = OxThemeScope.of(ctx);
                final sp = t.spacing;
                void submit(VoidCallback write, {bool saved = false}) {
                  if (!context.mounted) return;
                  final issue = validate?.call();
                  if (issue != null) {
                    setSheetState(() => writeError = issue);
                    return;
                  }
                  try {
                    write();
                  } on OxMemoryStorageException catch (error) {
                    setSheetState(() => writeError = error.message);
                    return;
                  }
                  providers?.notifyMemoryChanged();
                  Navigator.of(ctx).pop(saved);
                }

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      source == null || savedRecord?.layer == OxMemoryLayer.l0
                          ? '记忆层级（L0–L3）'
                          : '记忆层级（L1–L3）',
                      style: t.typography.label,
                    ),
                    SizedBox(height: sp.xs),
                    OxSegmentedControl<OxMemoryLayer>(
                      items: <OxSegmentItem<OxMemoryLayer>>[
                        if (source == null ||
                            savedRecord?.layer == OxMemoryLayer.l0)
                          const OxSegmentItem(
                            value: OxMemoryLayer.l0,
                            label: 'L0',
                          ),
                        const OxSegmentItem(
                          value: OxMemoryLayer.l1,
                          label: 'L1',
                        ),
                        const OxSegmentItem(
                          value: OxMemoryLayer.l2,
                          label: 'L2',
                        ),
                        const OxSegmentItem(
                          value: OxMemoryLayer.l3,
                          label: 'L3',
                        ),
                      ],
                      selectedValue: layer,
                      onChanged: (next) => setSheetState(() {
                        layer = next;
                        writeError = null;
                      }),
                    ),
                    if (layer == OxMemoryLayer.l3) ...[
                      SizedBox(height: sp.sm),
                      Text(
                        '可随此 Agent 的 API 对话发送。',
                        style: t.typography.bodyMuted,
                      ),
                    ],
                    SizedBox(height: sp.md),
                    OxTextField(
                      label: '记忆内容',
                      hint: '输入要长期保存的事实、偏好或要点',
                      controller: contentCtrl,
                      maxLines: 4,
                      errorText: missingContent ? '请输入记忆内容。' : null,
                      onChanged: (text) {
                        if (missingContent && text.trim().isNotEmpty) {
                          setSheetState(() => missingContent = false);
                        }
                      },
                    ),
                    SizedBox(height: sp.sm),
                    if (source == null)
                      OxTextField(label: '来源标注', controller: sourceCtrl)
                    else
                      Text(
                        '来源会话 · ${source.title}',
                        style: t.typography.bodyMuted,
                      ),
                    if (writeError != null) ...[
                      SizedBox(height: sp.sm),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          writeError!,
                          style: t.typography.body.copyWith(
                            color: t.colors.statusError,
                          ),
                        ),
                      ),
                    ],
                    SizedBox(height: sp.md),
                    Row(
                      children: [
                        if (savedRecord != null && source == null)
                          OxButton(
                            label: '删除',
                            tone: OxButtonTone.danger,
                            size: OxButtonSize.compact,
                            onPressed: () => submit(() {
                              providers?.memoryStore.remove(
                                savedRecord.agentId,
                                savedRecord.id,
                                savedRecord.layer,
                                opened: savedRecord,
                              );
                            }),
                          ),
                        Expanded(
                          child: providers == null
                              ? const SizedBox()
                              : ListenableBuilder(
                                  listenable: providers,
                                  builder: (_, _) =>
                                      providers.currentAgentId == agentId
                                      ? const SizedBox()
                                      : Text(
                                          '保存到「$ownerName」',
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: t.typography.bodyMuted,
                                        ),
                                ),
                        ),
                        OxButton(
                          label: '保存',
                          tone: OxButtonTone.primary,
                          size: OxButtonSize.compact,
                          onPressed: () {
                            final content = contentCtrl.text.trim();
                            if (content.isEmpty) {
                              setSheetState(() => missingContent = true);
                              return;
                            }
                            final label = sourceCtrl.text.trim();
                            final sourceSession =
                                source?.sessionId ??
                                (label.isEmpty &&
                                        savedRecord?.javaSource == null
                                    ? '手动录入'
                                    : label);
                            final turn =
                                source?.messageId ??
                                (savedRecord?.sourceSession == sourceSession
                                    ? savedRecord!.sourceTurnId
                                    : '');
                            final unchanged =
                                savedRecord != null &&
                                savedRecord.layer == layer &&
                                savedRecord.content == content &&
                                savedRecord.sourceSession == sourceSession &&
                                savedRecord.sourceTurnId == turn;
                            submit(() {
                              providers?.memoryStore.upsert(
                                OxMemoryRecord(
                                  id:
                                      savedRecord?.id ??
                                      newId ??
                                      'mem_${DateTime.now().microsecondsSinceEpoch}',
                                  agentId: agentId,
                                  layer: layer,
                                  content: content,
                                  sourceSession: sourceSession,
                                  sourceTurnId: turn,
                                  updatedAt: unchanged
                                      ? savedRecord.updatedAt
                                      : DateTime.now()
                                            .toIso8601String()
                                            .substring(0, 16)
                                            .replaceFirst('T', ' '),
                                ),
                                replacing: savedRecord,
                                createOnly:
                                    source != null && savedRecord == null,
                              );
                            }, saved: true);
                          },
                        ),
                      ],
                    ),
                  ],
                );
              },
            );
          },
        ),
      ) ??
      false;
}
