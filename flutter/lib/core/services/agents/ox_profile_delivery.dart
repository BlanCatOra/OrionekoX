import 'dart:math' as math;

import '../memory/ox_core_memory.dart';
import '../memory/ox_core_memory_receipt.dart';
import '../memory/ox_memory_record.dart';
import '../memory/ox_recall_placement.dart';
import 'ox_prompt_block.dart';
import 'ox_prompt_profile_receipt.dart';
import 'ox_prompt_profiles.dart';

typedef OxPromptFrame = ({
  String key,
  String role,
  String position,
  String text,
});

class OxProfileDelivery {
  const OxProfileDelivery(
    this.messages,
    this.hostText,
    this.notes,
    this.frames, {
    this.supportsToolCalls = true,
    this.characterBookSources = const [],
    this.corePlacement,
    this.recallPlacement,
    this.profileReceipt = const OxPromptProfileReceipt.unmatched(),
  });
  final List<Map<String, dynamic>> messages;
  final String hostText;
  final List<String> notes;
  final List<OxPromptFrame> frames;
  final bool supportsToolCalls;
  final OxCoreMemoryPlacement? corePlacement;
  final OxRecallPlacement? recallPlacement;
  final List<String> characterBookSources;
  final OxPromptProfileReceipt profileReceipt;

  static String _messageText(Object? content) {
    if (content is String) return content;
    if (content is List) {
      return content
          .whereType<Map>()
          .map((part) => part['text'])
          .whereType<String>()
          .join('\n');
    }
    return '';
  }

  OxPromptPreview get preview => (text: hostText, notes: notes);

  static OxProfileDelivery compose({
    required OxProfileMatch? match,
    required String protocol,
    required String base,
    String core = '',
    OxCoreMemory? coreSelection,
    required String toolText,
    required bool toolsAvailable,
    bool endpointSupportsTools = true,
    String Function()? memoryTop,
    List<OxMemoryRecord> Function()? recallRecords,
    required Map<String, String> values,
    required bool keepDate,
    required List<Map<String, dynamic>> history,
    required List<String> notes,
    List<String> characterBookSources = const [],
    String turnLore = '',
  }) {
    final coreText = coreSelection?.prompt ?? core;
    final hostContext = protocol == 'harness';
    final lastUser = history.lastIndexWhere((m) => m['role'] == 'user');
    final insertion = lastUser < 0 ? history.length : lastUser;
    final loreFrame = turnLore.isEmpty
        ? null
        : (
            key: 'character_book',
            role: 'user',
            position: 'before_user',
            text: turnLore,
          );
    OxCoreMemoryPlacement? placement(Map<String, dynamic>? message) {
      if (message == null ||
          coreSelection == null ||
          coreSelection.records.isEmpty) {
        return null;
      }
      return OxCoreMemoryPlacement(coreSelection, message);
    }

    if (match == null) {
      final text = [
        base,
        coreText,
        toolText,
      ].where((s) => s.isNotEmpty).join('\n\n');
      final system = text.isEmpty
          ? null
          : <String, dynamic>{'role': 'system', 'content': text};
      return OxProfileDelivery(
        loreFrame == null
            ? [?system, ...history]
            : [
                ?system,
                ...history.take(insertion),
                {'role': loreFrame.role, 'content': loreFrame.text},
                ...history.skip(insertion),
              ],
        [
          text,
          if (loreFrame != null) loreFrame.text,
        ].where((s) => s.isNotEmpty).join('\n\n'),
        notes,
        [if (loreFrame != null) loreFrame],
        characterBookSources: characterBookSources,
        corePlacement: placement(system),
        profileReceipt: OxPromptProfileReceipt.unmatched(
          hostContext: hostContext,
        ),
      );
    }
    final profile = match.profile;
    final supportsToolCalls =
        endpointSupportsTools && profile.endpointMode != 'user_only';
    final includeTools = toolsAvailable && supportsToolCalls;
    final localNotes = List<String>.of(notes)
      ..add(
        '已使用「${profile.name}」v${profile.version}（${oxProfileMatchLabels[match.level] ?? 'Agent 后备'}）。',
      );
    final byKey = {for (final b in profile.blocks) b.key: b};
    final ordinary = [
      base,
      if (!byKey.containsKey('memory_core')) coreText,
      if (includeTools && !byKey.containsKey('tools')) toolText,
    ].where((s) => s.isNotEmpty).join('\n\n');
    final frames = <OxPromptFrame>[];
    final recallByBlock = <String, List<OxRecallSpan>>{};
    final userText = lastUser < 0
        ? ''
        : _messageText(history[lastUser]['content']);
    String? recalled;
    final recallSpans = <OxRecallSpan>[];
    String formatRecall(List<OxMemoryRecord> rows) {
      final buffer = StringBuffer();
      final seen = <(OxMemoryLayer, String)>{};
      for (final row in rows) {
        final content = row.content.trim();
        if ((row.layer != OxMemoryLayer.l1 && row.layer != OxMemoryLayer.l2) ||
            content.isEmpty ||
            !seen.add((row.layer, row.id))) {
          continue;
        }
        if (buffer.isNotEmpty) buffer.write('\n');
        buffer.write('- ');
        final start = buffer.length;
        buffer.write(content);
        recallSpans.add((
          record: row,
          start: start,
          end: buffer.length,
          excerpt: false,
        ));
        if (recallSpans.length == 3) break;
      }
      return buffer.toString();
    }

    String recall() {
      if (recalled != null) return recalled!;
      final raw = recallRecords == null
          ? memoryTop?.call() ?? ''
          : formatRecall(recallRecords());
      final budget = byKey['memory_top']?.budget ?? 0;
      if (budget == 0 || OxPromptBlock.estimateTokens(raw) <= budget) {
        return recalled = raw;
      }
      localNotes.add('「召回摘要」按块预算 $budget token 保留摘要。');
      return recalled = OxPromptBlock.limitText(raw, budget);
    }

    OxRecallSpan? clipRecall(OxRecallSpan span, int offset, int end) {
      final start = offset + span.start;
      final fullEnd = offset + span.end;
      if (start >= end) return null;
      return (
        record: span.record,
        start: start,
        end: math.min(fullEnd, end),
        excerpt: span.excerpt || end < fullEnd,
      );
    }

    for (final block in profile.blocks) {
      if (!block.enabled || block.key == 'user') continue;
      final name = oxProfileBlockNames[block.key]!;
      final source = switch (block.key) {
        'memory_core' => coreText,
        'memory_top' => recall(),
        'tools' =>
          includeTools
              ? [
                  block.content,
                  toolText,
                ].where((s) => s.trim().isNotEmpty).join('\n\n')
              : '',
        _ => block.content,
      };
      if (source.trim().isEmpty) {
        if (['memory_core', 'memory_top', 'tools'].contains(block.key)) {
          localNotes.add('「$name」本轮没有可用的已授权内容。');
        }
        continue;
      }
      final isMemory = block.key == 'memory_core' || block.key == 'memory_top';
      final protected = block.key == 'system' || block.key == 'memory_core';
      final budget = protected ? 0 : block.budget;
      const recallVariable = '{{memory_top}}';
      final inlineRecall =
          !isMemory &&
              byKey['memory_top']?.enabled == true &&
              source.contains(recallVariable)
          ? recall()
          : '';
      final inserted = <OxRecallSpan>[];
      void trackRecall(int start, int end) {
        inserted.addAll([
          for (final span in recallSpans) ?clipRecall(span, start, end),
        ]);
      }

      final expanded = isMemory
          ? OxPromptBlock(source, const [])
          : OxPromptBlock.expand(
              title: name,
              source: source,
              values: {
                ...values,
                if (inlineRecall.isNotEmpty) recallVariable: inlineRecall,
              },
              keepDate: keepDate,
              tokenBudget: budget,
              onSubstitution: inlineRecall.isEmpty || recallSpans.isEmpty
                  ? null
                  : (key, start, end) {
                      if (key == recallVariable) trackRecall(start, end);
                    },
            );
      if (block.key == 'memory_top') trackRecall(0, expanded.text.length);
      if (inserted.isNotEmpty) recallByBlock[block.key] = inserted;
      if (protected &&
          block.budget > 0 &&
          OxPromptBlock.estimateTokens(expanded.text) > block.budget) {
        localNotes.add(
          '「$name」受保护，完整保留约 ${OxPromptBlock.estimateTokens(expanded.text)} token。',
        );
      }
      localNotes.addAll(expanded.notes);
      if (expanded.text.isEmpty) continue;
      final turnRecall =
          block.key == 'memory_top' &&
          block.position.isEmpty &&
          block.role == 'auto' &&
          profile.position == 'after_system' &&
          profile.memoryBinding == 'query' &&
          !hostContext;
      final pos = turnRecall
          ? 'before_user'
          : block.position.isEmpty
          ? profile.position
          : block.position;
      final requested = block.role == 'auto' ? 'system' : block.role;
      final role = turnRecall
          ? 'user'
          : switch ((requested, protocol, profile.endpointMode, pos)) {
              (_, 'harness', _, _) => 'system',
              (_, _, 'user_only', _) => 'user',
              (
                'system' || 'developer',
                'anthropic' || 'gemini' || 'openai-responses',
                _,
                'before_user',
              ) =>
                'user',
              (
                'developer',
                'anthropic' || 'gemini' || 'openai-responses',
                _,
                _,
              ) =>
                'system',
              ('developer', _, 'system_only', _) => 'system',
              _ => requested,
            };
      if (role != requested) {
        localNotes.add('「$name」在此端点以 $role 发送，原配置为 $requested。');
      }
      if (protocol == 'harness' && pos == 'before_user') {
        localNotes.add('「$name」随宿主系统上下文发送。');
      }
      frames.add((
        key: block.key,
        role: role,
        position: pos,
        text: expanded.text,
      ));
    }
    if (profile.contextBudget > 0) {
      int cost(String t) => OxPromptBlock.estimateTokens(t);
      final inputCost = cost(userText);
      final allHistory = history.fold<int>(
        0,
        (n, m) => n + cost(_messageText(m['content'])),
      );
      var total =
          cost(ordinary) +
          cost(turnLore) +
          frames.fold<int>(0, (n, f) => n + cost(f.text)) +
          allHistory;
      for (final key in ['examples', 'post_world']) {
        final excess = total - profile.contextBudget;
        if (excess <= 0) break;
        final i = frames.indexWhere((f) => f.key == key);
        if (i < 0) continue;
        final f = frames[i];
        final before = cost(f.text);
        final target = before - excess;
        final cut = target <= 0 ? '' : OxPromptBlock.limitText(f.text, target);
        if (cut == f.text) continue;
        final after = cost(cut);
        total -= before - after;
        localNotes.add(
          '「${oxProfileBlockNames[key]}」为配置总预算由约 $before token 减到 $after。',
        );
        if (cut.isEmpty) {
          frames.removeAt(i);
        } else {
          frames[i] = (key: key, role: f.role, position: f.position, text: cut);
        }
      }
      if (total > profile.contextBudget) {
        final costs = {
          '基础人设与模块': cost(ordinary),
          '历史': allHistory - inputCost,
          '本轮输入': inputCost,
          if (turnLore.isNotEmpty) '本轮角色书': cost(turnLore),
          for (final f in frames) oxProfileBlockNames[f.key]!: cost(f.text),
        };
        final largest = costs.entries.reduce(
          (a, b) => a.value >= b.value ? a : b,
        );
        localNotes.add(
          '保留本轮输入、历史和其余指令后约 $total token，超出配置预算 ${profile.contextBudget}。其中「${largest.key}」约 ${largest.value} token。',
        );
      }
    }
    if (ordinary.isNotEmpty) {
      frames.insert(0, (
        key: 'base',
        role: profile.endpointMode == 'user_only' && protocol != 'harness'
            ? 'user'
            : 'system',
        position: 'base',
        text: ordinary,
      ));
    }
    List<OxPromptFrame> at(String position) => [
      for (final f in frames)
        if (f.position == position) f,
    ];
    final topLevelSystem =
        const {'anthropic', 'gemini', 'openai-responses'}.contains(protocol) &&
        profile.endpointMode != 'user_only';
    final before = at('before_system');
    final delayed = <OxPromptFrame>[];
    final first = <OxPromptFrame>[];
    final lastEarlySystem = before.lastIndexWhere((f) => f.role == 'system');
    for (final (index, f) in before.indexed) {
      if (topLevelSystem &&
          f.role != 'system' &&
          (ordinary.isNotEmpty || index < lastEarlySystem)) {
        delayed.add((
          key: f.key,
          role: f.role,
          position: 'after_system',
          text: f.text,
        ));
        localNotes.add(
          '「${oxProfileBlockNames[f.key]}」保留 ${f.role} 角色，随此端点的系统指令之后发送。',
        );
      } else {
        first.add(f);
      }
    }
    first.addAll(at('base'));
    var sawConversation = first.any((f) => f.role != 'system');
    for (final f in [...delayed, ...at('after_system')]) {
      if (topLevelSystem && sawConversation && f.role == 'system') {
        first.add((
          key: f.key,
          role: 'user',
          position: f.position,
          text: f.text,
        ));
        localNotes.add(
          '「${oxProfileBlockNames[f.key]}」按 user 发送，以保留前一条对话与本块的顺序。',
        );
      } else {
        first.add(f);
        sawConversation = sawConversation || f.role != 'system';
      }
    }
    final last = [...at('before_user'), if (loreFrame != null) loreFrame];
    Map<String, dynamic>? coreMessage;
    final recallMessages =
        Map<Map<String, dynamic>, List<OxRecallSpan>>.identity();
    final coreKey = byKey.containsKey('memory_core') ? 'memory_core' : 'base';
    Map<String, dynamic> wire(OxPromptFrame f) {
      final message = <String, dynamic>{'role': f.role, 'content': f.text};
      if (f.key == coreKey && coreText.isNotEmpty) coreMessage = message;
      final inserted = recallByBlock[f.key];
      if (inserted != null) {
        final sent = [
          for (final span in inserted) ?clipRecall(span, 0, f.text.length),
        ];
        if (sent.isNotEmpty) recallMessages[message] = sent;
      }
      return message;
    }

    final trace = [
      ...first,
      ...last,
      if (userText.isNotEmpty)
        (key: 'user', role: 'user', position: 'current_user', text: userText),
    ];
    final messages = [
      ...first.map(wire),
      ...history.take(insertion),
      ...last.map(wire),
      ...history.skip(insertion),
    ];
    final text = [...first, ...last].map((f) => f.text).join('\n\n');
    for (final f in trace) {
      if (f.key != 'base') {
        localNotes.add(
          '${f.key == 'character_book' ? '本轮角色书' : oxProfileBlockNames[f.key]} · ${f.role} · ${switch (f.position) {
            'before_system' => '系统指令前',
            'before_user' => '本轮输入前',
            'current_user' => '本轮输入',
            _ => '系统指令后',
          }} · 约 ${OxPromptBlock.estimateTokens(f.text)} token',
        );
      }
    }
    return OxProfileDelivery(
      messages,
      text,
      localNotes,
      trace,
      supportsToolCalls: supportsToolCalls,
      corePlacement: placement(coreMessage),
      recallPlacement: recallMessages.isEmpty
          ? null
          : OxRecallPlacement(recallMessages),
      characterBookSources: characterBookSources,
      profileReceipt: OxPromptProfileReceipt.capture(match, [
        for (final f in trace)
          if (byKey[f.key]?.enabled == true &&
              (!hostContext || f.key != 'user'))
            (
              key: f.key,
              role: protocol == 'gemini' && f.role == 'assistant'
                  ? 'model'
                  : f.role,
              position: f.position,
            ),
      ], hostContext: hostContext),
    );
  }
}
