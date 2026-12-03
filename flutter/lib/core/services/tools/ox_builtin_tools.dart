import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:orionekox/core/services/assessments/ox_assessment_chat.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_document_index.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';
import 'package:orionekox/core/services/home_apps/ox_companion_art.dart';
import 'package:orionekox/core/services/memory/ox_core_memory_receipt.dart';
import 'package:orionekox/core/services/memory/ox_local_lsa.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/tools/ox_agent_identity_tool.dart';
import 'package:orionekox/core/services/tools/ox_ask_user_question.dart';
import 'package:orionekox/core/services/tools/ox_chat_effect_tool.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connect_tool.dart';
import 'package:orionekox/core/services/tools/ox_credential_request_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_accounts_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_activity_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_diary_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_reading_tool.dart';
import 'package:orionekox/core/services/tools/ox_device_usage_tool.dart';
import 'package:orionekox/core/services/tools/ox_agent_contact_tool.dart';
import 'package:orionekox/core/services/tools/ox_schedule_reminder_tool.dart';
import 'package:orionekox/core/services/tools/ox_schedule_follow_up_tool.dart';
import 'package:orionekox/core/services/tools/ox_skill_read_tool.dart';
import 'package:orionekox/core/services/tools/ox_local_tool_output.dart';
import 'package:orionekox/core/services/tools/ox_memory_tool_reader.dart';
import 'package:orionekox/core/services/tools/ox_memory_tool_sources.dart';
import 'package:orionekox/core/services/tools/ox_music_lyrics_tool.dart';
import 'package:orionekox/core/services/tools/ox_phone_system_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_guides.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/tools/ox_workspace_document_tools.dart';
import 'package:orionekox/core/services/tools/ox_workspace_publish.dart';

/// OrionekoX 内置本机工具集合与 `OX.md` 能力清单生成器。
///
/// 工具由本机存储、执行器和当前聊天的答题入口提供结果。
abstract final class OxBuiltinTools {
  static const _workspaceScopeSchema = <String, dynamic>{
    'type': 'string',
    'enum': <String>['agent', 'shared'],
    'description': 'agent 指发起调用的 Agent 工作区，shared 指共享工作区。',
  };

  static const List<OxToolSpec> specs = <OxToolSpec>[
    OxAskUserQuestion.spec,
    OxChatEffectTool.spec,
    OxMcpConnectTool.spec,
    OxCredentialRequestTool.spec,
    OxAssessmentChat.catalogTool,
    OxWorkspacePublish.spec,
    OxAgentActivityTool.spec,
    OxAgentActivityTool.shareSpec,
    OxAgentDiaryTool.spec,
    OxAgentDiaryTool.readSpec,
    OxAgentDiaryTool.visibilitySpec,
    OxAgentReadingTool.spec,
    OxAgentAccountsTool.spec,
    OxAgentIdentityTool.readSpec,
    OxAgentIdentityTool.updateSpec,
    OxDeviceUsageTool.spec,
    OxAgentContactTool.spec,
    OxScheduleReminderTool.spec,
    OxScheduleFollowUpTool.spec,
    OxSkillReadTool.spec,
    OxMusicLyricsTool.spec,
    OxMusicPlaybackTool.spec,
    OxPhoneSystemTool.spec,
    OxToolSpec(
      name: 'memory_search',
      description: '搜索当前 Agent 的记忆。用结果的 id 和 layer 分页核对原文。',
      source: OxToolSource.builtin,
      policy: OxToolPolicy.auto,
      inputSchema: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'query': <String, dynamic>{
            'type': 'string',
            'description': '检索关键词；留空则返回最近记录',
          },
          'limit': <String, dynamic>{
            'type': 'integer',
            'description': '最多返回条数，默认 10',
          },
          'record_id': <String, dynamic>{
            'type': 'string',
            'description': '读取原文时传入搜索结果的 id，并同时传入 layer',
          },
          'layer': <String, dynamic>{
            'type': 'string',
            'enum': <String>['L0', 'L1', 'L2', 'L3'],
            'description': '该记录在搜索结果中的层级',
          },
          'cursor': <String, dynamic>{
            'type': 'string',
            'description': '继续读取同一记录时原样传回上一页的 next_cursor',
          },
        },
      },
    ),
    OxToolSpec(
      name: 'memory_add',
      description: '保存 L2 结构化笔记。需要常驻的内容可保存为 L3。',
      source: OxToolSource.builtin,
      policy: OxToolPolicy.auto,
      inputSchema: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'content': <String, dynamic>{
            'type': 'string',
            'description': '需要记住的事实或偏好内容',
          },
          'layer': <String, dynamic>{
            'type': 'string',
            'enum': <String>['L2', 'L3'],
            'description': '记忆层级，默认 L2',
          },
          'section': <String, dynamic>{
            'type': 'string',
            'enum': <String>['GENERAL', 'ABOUT_USER', 'ABOUT_AGENT', 'CURRENT'],
            'description': '记忆分类，默认通用事实',
          },
        },
        'required': <String>['content'],
      },
    ),
    OxToolSpec(
      name: 'desk_list',
      description: '读取应用桌面上的全部组件卡片（便签、待办、日历、倒数日、陪伴等）。',
      source: OxToolSource.builtin,
      policy: OxToolPolicy.auto,
      inputSchema: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{},
      },
    ),
    OxToolSpec(
      name: 'desk_note_add',
      description: '在应用桌面创建一张便签卡片。',
      source: OxToolSource.builtin,
      policy: OxToolPolicy.auto,
      inputSchema: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'title': <String, dynamic>{
            'type': 'string',
            'description': '便签标题',
          },
          'content': <String, dynamic>{
            'type': 'string',
            'description': '便签正文内容',
          },
        },
        'required': <String>['title', 'content'],
      },
    ),
    OxToolSpec(
      name: 'desk_todo_add',
      description: '在应用桌面创建一张待办清单卡片或追加待办条目。',
      source: OxToolSource.builtin,
      policy: OxToolPolicy.auto,
      inputSchema: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'title': <String, dynamic>{
            'type': 'string',
            'description': '待办标题',
          },
          'item': <String, dynamic>{
            'type': 'string',
            'description': '待办具体事项',
          },
        },
        'required': <String>['item'],
      },
    ),
    OxToolSpec(
      name: 'desk_pet_set_svg',
      description: '更新陪伴形象、心情和触碰区域。多个形象时指定 id。互动会话自动使用当前形象。',
      source: OxToolSource.builtin,
      policy: OxToolPolicy.auto,
      inputSchema: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'id': <String, dynamic>{'type': 'string', 'description': '目标陪伴组件 id'},
          'svg': <String, dynamic>{
            'type': 'string',
            'description': '完整的 <svg ...>...</svg> 矢量图形代码',
          },
          'name': <String, dynamic>{
            'type': 'string',
            'description': '形象名称（可选）',
          },
          'mood': <String, dynamic>{
            'type': 'string',
            'description': '当前心情或状态（可选）',
          },
          'regions': {
            'type': 'array', 'maxItems': 24,
            'description': '画面内的触碰区域。归一化坐标，重叠时排在前面的区域优先。',
            'items': {
              'type': 'object',
              'properties': {
                'name': {'type': 'string', 'maxLength': 48},
                'x': {'type': 'number', 'minimum': 0, 'maximum': 1},
                'y': {'type': 'number', 'minimum': 0, 'maximum': 1},
                'width': {'type': 'number', 'minimum': 0, 'maximum': 1},
                'height': {'type': 'number', 'minimum': 0, 'maximum': 1},
              },
              'required': ['name', 'x', 'y', 'width', 'height'],
            },
          },
        },
      },
    ),
    OxToolSpec(
      name: 'workspace_list',
      description: '列出发起调用的 Agent 工作区与共享工作区中的文件。结果中的 scope 标识文件所在工作区。',
      source: OxToolSource.builtin,
      policy: OxToolPolicy.auto,
      inputSchema: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{'scope': _workspaceScopeSchema},
      },
    ),
    OxToolSpec(
      name: OxWorkspaceDocumentTools.searchName,
      description: '检索工作区文件名、当前文本及已导入原件的可读正文。通过命中的相对路径、范围和段号读取原件。',
      source: OxToolSource.builtin,
      policy: OxToolPolicy.auto,
      inputSchema: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          ...OxWorkspaceDocumentTools.searchProperties,
          'scope': _workspaceScopeSchema,
        },
        'required': <String>['query'],
      },
    ),
    OxToolSpec(
      name: 'workspace_read',
      description: '按相对路径读取工作区文本或已导入原件的正文。原件可指定段、页、压缩包成员或位置。省略 scope 时优先读取调用者 Agent 的文件，再查找共享文件。',
      source: OxToolSource.builtin,
      policy: OxToolPolicy.auto,
      inputSchema: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'path': <String, dynamic>{
            'type': 'string',
            'description': '工作区文件相对路径',
          },
          'scope': _workspaceScopeSchema,
          ...OxWorkspaceDocumentTools.readProperties,
        },
        'required': <String>['path'],
      },
    ),
    OxToolSpec(
      name: 'workspace_write',
      description:
          '新建或更新工作区文本。省略 scope 时先查找调用者 Agent 的同路径文件，再查找共享文件。'
          '新建文件默认保存在共享工作区。将 scope 设为 agent 可在发起方的工作区新建文件。',
      source: OxToolSource.builtin,
      policy: OxToolPolicy.ask,
      inputSchema: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'path': <String, dynamic>{
            'type': 'string',
            'description': '目标文件路径',
          },
          'content': <String, dynamic>{
            'type': 'string',
            'description': '写入的完整文本内容',
          },
          'scope': _workspaceScopeSchema,
        },
        'required': <String>['path', 'content'],
      },
    ),
    OxToolSpec(
      name: 'shell_exec',
      description: '在本机沙箱环境执行单条 Shell 命令并返回退出码与输出（默认需用户审批）。',
      source: OxToolSource.builtin,
      policy: OxToolPolicy.ask,
      inputSchema: <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'command': <String, dynamic>{
            'type': 'string',
            'description': '要执行的 Shell 命令',
          },
        },
        'required': <String>['command'],
      },
    ),
  ];

  /// 补齐未登记的内置工具（不覆盖用户已自定义的策略或停用状态）。
  static void registerMissingSpecs(OxToolRegistry registry) {
    for (final spec in specs) {
      final saved = registry.byName(spec.name);
      if (saved == null) {
        registry.upsert(spec);
      } else if (saved.source == OxToolSource.builtin &&
          const {
            'memory_search',
            'memory_add',
            OxAskUserQuestion.name,
            OxSkillReadTool.name,
            OxPhoneSystemTool.name,
            'workspace_list',
            OxWorkspaceDocumentTools.searchName,
            'workspace_read',
            'workspace_write',
          }.contains(saved.name) &&
          !identical(saved.inputSchema, spec.inputSchema)) {
        registry.upsert(saved.copyWith(
          description: spec.description,
          inputSchema: spec.inputSchema,
        ));
      }
    }
  }

  /// 绑定真实本地执行处理器，让工具调用真实读写各 Store 与本机环境。
  static void bindHandlers({
    required OxToolExecutor executor,
    required OxMemoryStore memoryStore,
    required OxHomeAppsStore homeAppsStore,
    required OxWorkspaceStore workspaceStore,
    required OxWorkspaceDocumentIndex? workspaceDocumentIndex,
    required bool Function(OxWorkspaceFile) isCurrentWorkspaceFile,
    required String Function() activeAgentId,
    String Function()? embeddingModel,
    List<OxMemoryRecord> Function(String agent)? readSessionSummaries,
    OxDreamingChatSource? Function(String agent)? readChatEvidence,
    required void Function() onMutated,
    void Function()? onMemoryMutated,
    OxInteractiveLocalToolHandler? askAssessment,
    Future<OxWorkspaceFile> Function(
      OxWorkspaceFile file, {
      OxWorkspaceFile? expected,
      void Function()? checkCurrent,
    })? saveWorkspace,
  }) {
    OxMusicLyricsTool.bind(executor);
    OxMusicPlaybackTool.bind(executor);
    OxPhoneSystemTool.bind(executor);
    executor.registerCancellableLocalHandler(OxChatEffectTool.name, (
      arguments, owner, _, checkCurrent, invocation,
    ) async {
      final present = invocation?.presentChatEffect;
      var status = OxChatEffectStatus.skipped;
      if (owner != null && present != null && invocation?.workflow == false) {
        try {
          final effect = OxChatEffectTool.parse(arguments);
          checkCurrent();
          status = present(effect);
        } on FormatException catch (error) {
          throw OxToolExecutionError(error.message);
        }
      }
      return (text: jsonEncode({'status': status.name}), memorySources: null, image: null);
    });
    executor.registerInteractiveLocalHandler(OxAskUserQuestion.name, (
      arguments, owner, requestUserAnswers, checkCurrent,
    ) async {
      try {
        if (arguments.containsKey('assessment_id')) {
          OxAskUserQuestion.validateAssessmentArguments(arguments);
          if (askAssessment == null) throw const FormatException('本地问卷入口尚未就绪。');
          return await askAssessment(arguments, owner, requestUserAnswers, checkCurrent);
        }
        final questions = OxAskUserQuestion.parse(arguments);
        final response = await requestUserAnswers(questions);
        return OxAskUserQuestion.encode(questions, response);
      } on FormatException catch (error) {
        throw OxToolExecutionError(error.message);
      }
    });
    executor.registerLocalHandler('memory_search', (args, context) async {
      final query = (args['query']?.toString() ?? '').trim();
      final limit = ((args['limit'] as num?)?.toInt() ?? 10).clamp(1, 50);
      final agentId = context?.agentId ?? activeAgentId();
      if (agentId.isEmpty) throw StateError('缺少记忆库的 Agent 归属');
      Iterable<OxMemoryRecord> summaries() => [
        for (final record in readSessionSummaries?.call(agentId) ?? const <OxMemoryRecord>[])
          if (record.agentId == agentId && record.layer == OxMemoryLayer.l1) record,
      ];
      bool Function(OxMemoryRecord) eligibility(List<OxMemoryRecord> saved) {
        late final verify = OxDreamingEvidence.recallCheck(
          saved,
          chatSource: readChatEvidence?.call(agentId),
        );
        return (record) => record.canRecall && verify(record);
      }

      final saved = memoryStore.readCurrentRecords(agentId);
      final eligible = eligibility(saved);
      if (args['record_id'] != null || args['layer'] != null || args['cursor'] != null) {
        final id = args['record_id'];
        final records = args['layer'] == 'L1' && id is String &&
                id.startsWith('chat:') &&
                !saved.any((r) => r.layer == OxMemoryLayer.l1 && r.id == id)
            ? saved.followedBy(summaries())
            : saved;
        return OxMemoryToolReader.page(records, args, canRead: eligible);
      }
      if (query.isEmpty) {
        return OxMemoryToolReader.recent(saved, limit, canRead: eligible);
      }

      Map<(String, String), OxMemoryRecord> byKey(
        Iterable<OxMemoryRecord> projected,
        List<OxMemoryRecord> saved,
      ) => {
        for (final record in projected.followedBy(saved))
          (record.id, record.layer.key): record,
      };

      final projected = summaries().toList();
      final candidates = byKey(projected, saved);
      final response = await memoryStore.recall(
        agentId,
        query,
        limit: limit,
        model: embeddingModel?.call() ?? OxLocalLsa.model,
        literalFallback: true,
        purpose: OxMemoryRecallPurpose.modelTool,
        sessionSummaries: projected,
        verifiedVersions: {
          for (final entry in candidates.entries)
            if (entry.value.requiresSourceReview && eligible(entry.value))
              entry.key: entry.value.currentVersion,
        },
      );
      var hits = response.hits;
      if (hits.isNotEmpty) {
        final currentSaved = memoryStore.readCurrentRecords(agentId);
        final current = byKey(
          hits.any((hit) => hit.layer == 'L1') ? summaries() : const [],
          currentSaved,
        );
        final stillEligible = eligibility(currentSaved);
        hits = hits.where((hit) {
          final key = (hit.id, hit.layer);
          final record = current[key];
          final candidate = candidates[key];
          if (record == null ||
              candidate == null ||
              record.currentVersion != candidate.currentVersion ||
              !stillEligible(record)) {
            return false;
          }
          return response.hitSources[key]?.versionWithSourceIn(record) ==
              record.currentVersion;
        }).toList();
      }
      if (hits.isEmpty) {
        return (text: '未检索到匹配「$query」的记忆。', memorySources: null, image: null);
      }
      return (
        image: null,
        memorySources: OxMemoryToolSources.versioned(agentId, [
          for (final hit in hits) response.hitSources[(hit.id, hit.layer)]!,
        ]),
        text: jsonEncode([
          for (final hit in hits) {
            'id': hit.id,
            'layer': hit.layer,
            'match': hit.matchKind,
            if (hit.similarity != null) 'cosine_similarity': hit.similarity,
            if (hit.isLiteral) 'content': hit.snippet else 'snippet': hit.snippet,
          },
        ]),
      );
    });

    executor.registerCancellableLocalHandler('memory_add', (
      args,
      context,
      _,
      checkCurrent,
      invocation,
    ) async {
      final content = (args['content']?.toString() ?? '').trim();
      if (content.isEmpty) {
        throw ArgumentError('记忆内容不能为空。');
      }
      final layerKey = (args['layer']?.toString() ?? 'L2').trim().toUpperCase();
      final layer = switch (layerKey) {
        'L1' || 'L2' => OxMemoryLayer.l2,
        'L3' => OxMemoryLayer.l3,
        _ => throw ArgumentError.value(layerKey, 'layer', '请选择 L2 或 L3'),
      };
      final section = OxMemorySection.read(args['section']);
      final agentId = context?.agentId ?? activeAgentId();
      if (agentId.isEmpty) throw StateError('缺少记忆库的 Agent 归属');

      final sessionId = context?.sessionId ?? '';
      final turnId = invocation?.turnId ?? '';
      final replayId = invocation?.replayId;
      final now = DateTime.now();
      final replayable =
          sessionId.isNotEmpty && turnId.isNotEmpty && replayId != null;
      final identity = jsonEncode([agentId, sessionId, turnId, replayId]);
      final id = replayable
          ? 'mem_tool_${OxCoreMemorySource.fingerprint(identity)}'
          : 'mem_${now.microsecondsSinceEpoch}';

      OxLocalToolOutput receipt(
        OxCoreMemorySource source, {
        bool replay = false,
        bool removed = false,
      }) => (
        text:
            '${replay ? '此调用已保存记忆' : '已写入记忆'} $id'
            '（${source.layer.key} · 第 ${source.version} 版）'
            '${removed ? '。这条记忆已删除。' : ''}',
        memorySources: OxMemoryToolSources.versioned(agentId, [source]),
        image: null,
      );

      if (replayable) {
        final matching = memoryStore
            .readCurrentRecords(agentId)
            .where((record) => record.id == id)
            .toList();
        final prior = invocation!.previousWrites
            .where((sources) => sources.agent == agentId)
            .map((sources) =>
                sources.versionOf((id: id, layer: 'L2')) ??
                sources.versionOf((id: id, layer: 'L3')))
            .nonNulls
            .firstOrNull;
        if (prior != null) {
          checkCurrent();
          return receipt(prior, replay: true, removed: matching.isEmpty);
        }
        if (matching.isNotEmpty) {
          final previous = matching.singleOrNull;
          if (previous == null || !previous.isLongTerm) {
            throw const OxToolExecutionError('无法核对同一调用的既有记忆。');
          }
          checkCurrent();
          return receipt(
            OxCoreMemorySource.captureVersion(
              id,
              previous.layerChanges.firstOrNull?.from ?? previous.layer,
              previous.history.firstOrNull ?? previous.currentVersion,
            ),
            replay: true,
          );
        }
      }

      final stamp =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
      final sourceDigest = invocation?.sourceMessageDigest ?? '';
      final hasSource = sourceDigest.isNotEmpty;
      final record = OxMemoryRecord(
        id: id,
        layer: layer,
        content: content,
        agentId: agentId,
        sourceSession: hasSource || invocation == null ? sessionId : '',
        sourceTurnId: hasSource ? turnId : '',
        sourceMessageDigest: sourceDigest,
        updatedAt: stamp,
        section: section,
      );
      if (hasSource &&
          !OxDreamingEvidence.recallCheck(
            const [],
            chatSource: readChatEvidence?.call(agentId),
          )(record)) {
        throw const OxToolExecutionError('关联消息无法核对，请重新发送后保存记忆。');
      }
      checkCurrent();
      final result = memoryStore.saveNote(record, createOnly: true);
      (onMemoryMutated ?? onMutated)();
      return receipt(OxCoreMemorySource.capture(result.saved));
    });

    executor.registerHandler('desk_list', (_) async {
      final apps = homeAppsStore.apps;
      if (apps.isEmpty) return '当前应用桌面为空。';
      return jsonEncode(
        apps
            .map(
              (a) => <String, dynamic>{
                'id': a.id,
                'type': a.type.name,
                'title': a.title,
                if (a.content.isNotEmpty)
                  'content': a.content.length > 240
                      ? '${a.content.substring(0, 240)}…'
                      : a.content,
                if (a.mood.isNotEmpty) 'mood': a.mood,
              },
            )
            .toList(),
      );
    });

    executor.registerHandler('desk_note_add', (args) async {
      final title = (args['title']?.toString() ?? '便签').trim();
      final content = (args['content']?.toString() ?? '').trim();
      if (content.isEmpty) return '错误：便签正文不能为空。';
      final app = OxHomeApp.create(
        type: OxHomeAppType.note,
        title: title.isEmpty ? '便签' : title,
        content: content,
        span: 1,
      );
      homeAppsStore.add(app);
      onMutated();
      return '已在应用桌面添加便签「${app.title}」（id=${app.id}）。';
    });

    executor.registerHandler('desk_todo_add', (args) async {
      final title = (args['title']?.toString() ?? '待办清单').trim();
      final item = (args['item']?.toString() ?? '').trim();
      if (item.isEmpty) return '错误：待办事项不能为空。';
      final existingIdx = homeAppsStore.apps.indexWhere(
        (a) => a.type == OxHomeAppType.todo,
      );
      if (existingIdx >= 0) {
        final existing = homeAppsStore.apps[existingIdx];
        final nextContent = existing.content.trim().isEmpty
            ? '[ ] $item'
            : '${existing.content.trimRight()}\n[ ] $item';
        homeAppsStore.updateApp(existing.copyWith(content: nextContent));
        onMutated();
        return '已向待办「${existing.title}」追加：$item';
      }
      final app = OxHomeApp.create(
        type: OxHomeAppType.todo,
        title: title.isEmpty ? '待办清单' : title,
        content: '[ ] $item',
        span: 1,
      );
      homeAppsStore.add(app);
      onMutated();
      return '已创建待办清单「${app.title}」并加入：$item';
    });

    executor.registerHandler('desk_pet_set_svg', (args) async {
      final svg = (args['svg']?.toString() ?? '').trim();
      final name = (args['name']?.toString() ?? '').trim();
      final mood = (args['mood']?.toString() ?? '').trim();
      List<OxCompanionRegion>? regions;
      try {
        if (svg.isNotEmpty) OxCompanionArt.validate(svg);
        if (args.containsKey('regions')) regions = OxCompanionRegion.parse(args['regions']);
        if (name.length > 64 || mood.length > 160) throw const FormatException('名称最多 64 个字符，心情最多 160 个字符。');
        if (svg.isEmpty && name.isEmpty && mood.isEmpty && regions == null) throw const FormatException('请提供形象、互动区域、名称或心情。');
      } on FormatException catch (e) {
        throw OxToolExecutionError(e.message.toString());
      }
      final id = args['id']?.toString().trim() ?? '';
      final pets = homeAppsStore.apps.where((a) => a.type == OxHomeAppType.desktopPet);
      if (id.isEmpty && pets.length > 1) {
        throw const OxToolExecutionError('请指定要修改的陪伴形象 id。');
      }
      final existing = id.isEmpty ? pets.firstOrNull : pets.where((a) => a.id == id).firstOrNull;
      if (id.isNotEmpty && existing == null) {
        throw const OxToolExecutionError('这个陪伴形象已移除。');
      }
      if (existing != null) {
        homeAppsStore.updateApp(
          existing.copyWith(
            title: name.isNotEmpty ? name : existing.title,
            content: svg.isEmpty ? existing.content : svg,
            regions: regions ?? (svg.isNotEmpty && svg != existing.content ? const [] : existing.regions),
            mood: mood.isNotEmpty ? mood : existing.mood,
          ),
        );
        onMutated();
        return '已更新陪伴「${existing.displayTitle}」。';
      }
      if (svg.isEmpty) throw const OxToolExecutionError('新建陪伴形象时请提供 SVG。');
      final app = OxHomeApp.create(
        type: OxHomeAppType.desktopPet,
        title: name.isNotEmpty ? name : '陪伴',
        content: svg,
        mood: mood,
        span: 2,
      );
      homeAppsStore.add(app.copyWith(regions: regions));
      onMutated();
      return '已添加陪伴「${app.title}」。';
    });

    executor.registerCancellableLocalHandler('workspace_list', (
      args,
      context,
      _,
      checkCurrent,
      _,
    ) async {
      checkCurrent();
      final owners = _workspaceOwners(args, context);
      final visible = [
        for (final owner in owners)
          for (final file in workspaceStore.filesForOwner(owner))
            if (isCurrentWorkspaceFile(file) && OxWorkspaceDocumentTools.isRelativePath(file.path)) file,
      ];
      final files = [
        for (final file in visible)
          {
            'path': file.path,
            'scope': file.ownerId.isEmpty ? 'shared' : 'agent',
            'kind': file.kind.name,
            'status': file.status.name,
            if (file.original case final original?) ...{
              'original_only': true,
              'bytes': original.byteCount,
            } else
              'chars': file.content.length,
          },
      ];
      return _workspaceOutput(files.isEmpty ? '当前工作区暂无文件。' : jsonEncode(files));
    });

    executor.registerCancellableLocalHandler(OxWorkspaceDocumentTools.searchName, (
      args,
      context,
      _,
      checkCurrent,
      invocation,
    ) async {
      checkCurrent();
      final result = await OxWorkspaceDocumentTools.search(
        arguments: args,
        files: [
          for (final owner in _workspaceOwners(args, context))
            ...workspaceStore.filesForOwner(owner),
        ],
        index: workspaceDocumentIndex,
        checkCurrent: checkCurrent,
        isCurrent: isCurrentWorkspaceFile,
      );
      checkCurrent();
      invocation?.onWorkspaceRead?.call(result.sources);
      return _workspaceOutput(result.text);
    });

    executor.registerCancellableLocalHandler('workspace_read', (
      args,
      context,
      _,
      checkCurrent,
      invocation,
    ) async {
      checkCurrent();
      final owners = _workspaceOwners(args, context);
      final requested = args['path']?.toString() ?? '';
      final match = _findWorkspaceFile(workspaceStore, requested, owners);
      final path = match?.path ?? requested.trim();
      if (path.isEmpty) return _workspaceOutput('错误：path 不能为空。');
      if (match?.original == null && const {
        'section', 'page', 'member', 'location', 'cursor',
      }.any((field) => args[field] != null)) {
        throw OxToolExecutionError(args['cursor'] == null
            ? OxWorkspaceDocumentTools.unavailable
            : OxWorkspaceDocumentTools.cursorUnavailable);
      }
      if (match == null) {
        return _workspaceOutput(OxWorkspaceDocumentTools.isRelativePath(path)
            ? '未找到文件：$path'
            : '未找到文件，请使用工作区清单中的相对路径。');
      }
      final ({String text, OxWorkspaceToolSource source}) read = match.original == null
          ? (text: match.content, source: (file: match, transcriptRevision: null))
          : await OxWorkspaceDocumentTools.readOriginal(
              arguments: args,
              file: match,
              index: workspaceDocumentIndex,
              checkCurrent: checkCurrent,
              isCurrent: isCurrentWorkspaceFile,
            );
      checkCurrent();
      if (!isCurrentWorkspaceFile(match)) {
        throw const OxToolExecutionError('工作区文件已移除或更改，请重新列出文件。');
      }
      invocation?.onWorkspaceRead?.call([read.source]);
      return _workspaceOutput(read.text);
    });

    executor.registerCancellableLocalHandler('workspace_write', (
      args,
      context,
      _,
      checkCurrent,
      _,
    ) async {
      checkCurrent();
      final owners = _workspaceOwners(args, context);
      final requested = args['path']?.toString() ?? '';
      final existing = _findWorkspaceFile(workspaceStore, requested, owners);
      final path = existing?.path ?? requested.trim();
      final content = args['content']?.toString() ?? '';
      if (path.isEmpty) return _workspaceOutput('错误：path 不能为空。');
      if (existing?.original != null) {
        throw const OxToolExecutionError('该条目仅有只读原件。可使用其他路径新建文本文件。');
      }
      // 新文件使用查询范围的末项。省略 scope 时末项为共享工作区。
      final ownerId = existing?.ownerId ?? owners.last;
      final isArtifact = existing?.isArtifact == true;
      if (ownerId.isNotEmpty || (isArtifact && saveWorkspace != null)) {
        if (saveWorkspace == null) {
          throw const OxToolExecutionError('Agent 工作区保存服务未就绪。');
        }
        if (args['content'] is! String) {
          throw const OxToolExecutionError('请提供要保存的完整正文。');
        }
        try {
          final OxWorkspaceFile next;
          if (existing == null) {
            for (final segment in path.split('/')) {
              OxWorkspaceDocuments.filename(segment);
            }
            next = OxWorkspaceFile(
              path: path,
              ownerId: ownerId,
              kind: OxWorkspaceFileKind.fromPath(path),
              origin: OxWorkspaceOrigin.agentModified,
              content: content,
            );
          } else {
            next = existing.copyWith(
              content: content,
              previousVersion: existing.content,
              previousUtf8Bom: existing.utf8Bom,
              hasPreviousVersion: true,
              origin: OxWorkspaceOrigin.agentModified,
              selectedExcerpt: '',
            );
          }
          OxWorkspaceDocuments.validateVersion(
            next.name,
            content,
            bom: next.utf8Bom,
          );
          await saveWorkspace(next, expected: existing, checkCurrent: checkCurrent);
        } on OxWorkspaceConflict {
          throw OxToolExecutionError(
            isArtifact ? '作品已有更新，请重新读取当前版本。' : '文件已有更新，请重新读取当前版本。',
          );
        } on FormatException catch (error) {
          throw OxToolExecutionError(error.message);
        } on FileSystemException {
          throw OxToolExecutionError(
            isArtifact ? '作品未保存，请检查文件权限与存储空间。' : '文件未保存，请检查文件权限与存储空间。',
          );
        }
        if (isArtifact) return _workspaceOutput('已保存作品的当前版本。');
        return _workspaceOutput('已写入 Agent 工作区文件 $path（${content.length} 字符）。');
      }
      if (existing != null) {
        workspaceStore.updateContent(path, content);
      } else {
        workspaceStore.upsert(
          OxWorkspaceFile(
            path: path,
            origin: OxWorkspaceOrigin.agentModified,
            content: content,
          ),
        );
      }
      onMutated();
      return _workspaceOutput('已写入工作区文件 $path（${content.length} 字符）。');
    });

    executor.registerHandler('shell_exec', (args) async {
      final cmd = (args['command']?.toString() ?? '').trim();
      if (cmd.isEmpty) throw const OxToolExecutionError('command 不能为空。');
      final shell = File('/system/bin/sh').existsSync()
          ? '/system/bin/sh'
          : '/bin/sh';
      try {
        final proc = await Process.run(
          shell,
          <String>['-c', cmd],
        ).timeout(const Duration(seconds: 10));
        final out = proc.stdout.toString().trim();
        final err = proc.stderr.toString().trim();
        final result = jsonEncode(<String, dynamic>{
          'exitCode': proc.exitCode,
          if (out.isNotEmpty) 'stdout': out,
          if (err.isNotEmpty) 'stderr': err,
        });
        if (proc.exitCode != 0) throw OxToolExecutionError(result);
        return result;
      } on TimeoutException {
        throw const OxToolExecutionError('命令执行超时（10 秒）。');
      } on ProcessException catch (e) {
        throw OxToolExecutionError('命令执行失败：${e.message}');
      }
    });
  }

  static List<String> _workspaceOwners(
    Map<String, dynamic> args,
    OxToolContext? context,
  ) {
    final agentId = context?.agentId ?? '';
    if (!args.containsKey('scope')) {
      return [if (agentId.isNotEmpty) agentId, ''];
    }
    return switch (args['scope']) {
      'agent' when agentId.isNotEmpty => [agentId],
      'agent' => throw const OxToolExecutionError('当前调用缺少所属 Agent。'),
      'shared' => [''],
      _ => throw const OxToolExecutionError('scope 必须为 agent 或 shared。'),
    };
  }

  static OxWorkspaceFile? _findWorkspaceFile(
    OxWorkspaceStore store,
    String requested,
    List<String> owners,
  ) {
    for (final path in {requested, requested.trim()}) {
      for (final owner in owners) {
        final file = store.byPath(path, ownerId: owner);
        if (file != null) return file;
      }
    }
    return null;
  }

  static OxLocalToolOutput _workspaceOutput(String text) =>
      (text: text, memorySources: null, image: null);

  /// 生成 `OX.md` 工具说明。资料预览可以附上当前工作区统计。
  ///
  /// 清晰告知模型当前运行在 OrionekoX 本地客户端内，以及当下已启用的真实工具清单。
  static String buildOxMdContext({
    required OxToolRegistry registry,
    Set<String> disabledTools = const <String>{},
    int? memoryCount,
    int? deskAppCount,
    Iterable<OxToolSpec>? offeredTools,
  }) {
    final enabled = (offeredTools ?? registry.availableTo(disabledTools)).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    if (enabled.isEmpty) return '';
    final counts = [
      if (memoryCount != null && enabled.any((tool) => tool.name == 'memory_search'))
        '记忆库 $memoryCount 条',
      if (deskAppCount != null && enabled.any((tool) => tool.name == 'desk_list'))
        '应用桌面 $deskAppCount 张卡片',
    ];
    final buf = StringBuffer()
      ..writeln('# OX.md')
      ..writeln('你在 OrionekoX 本地客户端中运行。工具及其参数随当前请求提供，'
          '实际结果以工具回执为准。');
    if (counts.isNotEmpty) buf.writeln('当前状态：${counts.join('，')}。');
    if (enabled.any(
      (tool) =>
          tool.name == OxSkillReadTool.name &&
          tool.source == OxToolSource.builtin,
    )) {
      buf
        ..writeln()
        ..writeln('## 按需操作说明');
      for (final module in OxToolGuides.catalog.entries) {
        buf.writeln('- `${module.key}` · ${module.value.description}');
      }
      buf.writeln(
        '用 `skill_read` 的 `list` 查看目录。用 `read` 传入模块的 `name` 和 `source: "module"`。如有 `next_offset`，将其作为 `offset` 继续。',
      );
    }
    return buf.toString().trim();
  }
}
