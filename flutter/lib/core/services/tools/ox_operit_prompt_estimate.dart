import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;

import 'ox_operit_prompt_family.dart';
import 'ox_operit_prompt_grants.dart';
import 'ox_operit_prompt_pipeline.dart';
import 'ox_operit_prompt_runner.dart';

typedef OxOperitEstimateTurn = ({String kind, String content});
typedef OxOperitEstimateResult = ({int tokens, int failed});

/// 从当前会话的正文副本计算一次本机估算。
class OxOperitPromptEstimate {
  OxOperitPromptEstimate({
    required this._pipeline,
    required this._grants,
    required this._agentId,
    required String sessionId,
    required String model,
    required List<OxOperitEstimateTurn> history,
    required this._sourceIsCurrent,
  }) : _tokens = _grants.map((grant) => grant.token).toList(),
       _language = _pipeline.runner.languageTag,
       _sessionId = sessionId {
    _context = _EstimateContext(sessionId, model, history, _language);
    _plan = _readActivePlan();
  }

  static const _stageBudget = Duration(seconds: 10);
  final OxOperitPromptPipeline _pipeline;
  final List<OxOperitPromptGrant> _grants;
  final List<String> _tokens;
  final String _agentId, _language, _sessionId;
  final bool Function() _sourceIsCurrent;
  late final _EstimateContext _context;
  late final OxOperitPlanSession? _plan;
  final _modules = <String, OxOperitPromptModule>{};
  OxOperitPromptCancellation? _activeHook;
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _activeHook?.cancel();
  }

  bool get isCurrent {
    try {
      _checkCurrent();
      return true;
    } on Exception {
      return false;
    }
  }

  OxOperitPlanSession? _readActivePlan() {
    final estimateGrants = _grants.where(
      (grant) => grant.hook == OxOperitPlanSession.estimateHook,
    );
    if (estimateGrants.isEmpty) return null;
    final grants = _pipeline.grants;
    final plan = grants.planSession(_sessionId, grants.forChat(_agentId));
    return plan != null && estimateGrants.any(plan.seedsEstimate) ? plan : null;
  }

  void _checkCurrent() {
    if (_cancelled || !_sourceIsCurrent()) {
      throw const FormatException('会话估算已结束。');
    }
    final runner = _pipeline.runner;
    if (runner.languageTag != _language ||
        _plan?.requestFingerprint != _readActivePlan()?.requestFingerprint ||
        !listEquals(
          _tokens,
          _pipeline.grants
              .forEstimate(_agentId)
              .map((grant) => grant.token)
              .toList(),
        )) {
      throw const FormatException('估算设置已更改，请重新估算。');
    }
    for (final module in _modules.values) {
      runner.ensureCurrent(module);
    }
  }

  Future<OxOperitEstimateResult> calculate() async {
    final runner = _pipeline.runner;
    final unavailable = <String>{};
    for (final grant in _grants) {
      final key = grant.packageKey;
      if (_modules.containsKey(key) || unavailable.contains(key)) continue;
      _checkCurrent();
      try {
        final installed = runner.store.find(key);
        final module =
            installed == null ||
                installed.installation != grant.installation ||
                installed.sourceDigest != grant.sourceDigest
            ? null
            : await runner.open(installed);
        if (module == null) {
          unavailable.add(key);
        } else {
          _modules[key] = module;
        }
      } on Exception {
        unavailable.add(key);
      }
      _checkCurrent();
    }
    final ordered =
        _grants
            .where((grant) => _modules.containsKey(grant.packageKey))
            .toList()
          ..sort((a, b) {
            final byPackage = _modules[a.packageKey]!.installed.package.id
                .compareTo(_modules[b.packageKey]!.installed.package.id);
            return byPackage != 0 ? byPackage : a.hookId.compareTo(b.hookId);
          });
    var failed = _grants.length - ordered.length;
    var completed = 0;

    Future<void> dispatch(
      OxOperitPromptFamily family,
      String stage, {
      bool beforePreparation = false,
    }) async {
      final hooks = ordered.where((grant) => grant.family == family).toList();
      final budget = Stopwatch()..start();
      for (final (index, grant) in hooks.indexed) {
        _checkCurrent();
        final remaining = _stageBudget - budget.elapsed;
        if (remaining <= Duration.zero) {
          failed += hooks.length - index;
          break;
        }
        final module = _modules[grant.packageKey]!;
        final packageId = module.installed.package.id;
        final cancellation = OxOperitPromptCancellation();
        _activeHook = cancellation;
        final timer = Timer(remaining, cancellation.cancel);
        try {
          final value = await runner.run(
            module,
            {
              ...oxOperitPromptEvent(
                stage: stage,
                packageId: packageId,
                hookId: grant.hookId,
                payload: _context.payload,
              ),
              'containerPackageName': packageId,
              'pluginId': grant.hookId,
            },
            family: family,
            checkCurrent: _checkCurrent,
            cancellation: cancellation,
            planPrompt: _plan?.seedsEstimate(grant) == true,
            languageTag: _language,
          );
          _checkCurrent();
          if (cancellation.cancelled || budget.elapsed >= _stageBudget) {
            failed += hooks.length - index;
            break;
          }
          _context.apply(value, family, beforePreparation: beforePreparation);
          completed++;
        } on Exception catch (error) {
          _checkCurrent();
          if (cancellation.cancelled ||
              error is FormatException && error.message == 'Operit 脚本执行超时') {
            failed += hooks.length - index;
            break;
          }
          failed++;
        } finally {
          timer.cancel();
          _activeHook = null;
        }
      }
    }

    const history = OxOperitPromptFamily.estimateHistory;
    const finalize = OxOperitPromptFamily.estimateFinalize;
    await dispatch(history, history.stages.first, beforePreparation: true);
    _context.prepare();
    await dispatch(history, history.stages.last);
    for (final stage in finalize.stages) {
      await dispatch(finalize, stage);
    }
    _checkCurrent();
    if (completed == 0) throw const FormatException('Operit 估算未完成，请重试。');
    return (tokens: (_context.characterCount / 2.2).ceil(), failed: failed);
  }
}

class _EstimateContext {
  _EstimateContext(
    String sessionId,
    String model,
    List<OxOperitEstimateTurn> history,
    String locale,
  ) {
    final appendInput = history.lastOrNull?.kind == 'USER';
    originalInput = appendInput ? history.last.content : '';
    payload = {
      'chatId': sessionId,
      'functionType': 'CHAT',
      'promptFunctionType': 'CHAT',
      'useEnglish': !locale.toLowerCase().startsWith('zh'),
      'rawInput': originalInput,
      'processedInput': originalInput,
      'chatHistory': [
        for (final turn in history.take(history.length - (appendInput ? 1 : 0)))
          {
            'kind': turn.kind,
            'content': turn.content,
            'toolName': null,
            'metadata': const <String, dynamic>{},
          },
      ],
      'preparedHistory': const <Map<String, dynamic>>[],
      'systemPrompt': null,
      'toolPrompt': null,
      'modelParameters': const <Map<String, dynamic>>[],
      'availableTools': const <Map<String, dynamic>>[],
      'metadata': <String, dynamic>{
        if (model.isNotEmpty) 'providerModel': model,
      },
    };
  }

  late final Map<String, dynamic> payload;
  late final String originalInput;

  void prepare() => payload['preparedHistory'] = payload['chatHistory'];

  void apply(
    Object? value,
    OxOperitPromptFamily family, {
    required bool beforePreparation,
  }) {
    final mutation = switch (value) {
      String text when family == OxOperitPromptFamily.estimateFinalize => {
        'processedInput': text,
      },
      List turns => {
        beforePreparation ? 'chatHistory' : 'preparedHistory': turns,
      },
      Map<String, dynamic> object => object,
      _ => const <String, dynamic>{},
    };
    for (final key in [
      'rawInput',
      'processedInput',
      'systemPrompt',
      'toolPrompt',
    ]) {
      if (mutation[key] case final String text when text.trim().isNotEmpty) {
        payload[key] = text;
      }
    }
    for (final key in ['chatHistory', 'preparedHistory']) {
      if (mutation[key] case final List turns) {
        payload[key] = [
          for (final turn in turns.whereType<Map<String, dynamic>>())
            ?oxOperitReadPromptTurn(turn),
        ];
      }
    }
    if (mutation['availableTools'] case final List tools) {
      payload['availableTools'] = tools
          .whereType<Map<String, dynamic>>()
          .toList();
    }
    if (mutation['metadata'] case final Map<String, dynamic> extra) {
      payload['metadata'] = {
        ...payload['metadata'] as Map<String, dynamic>,
        ...extra,
      };
    }
  }

  int get characterCount {
    final history = payload['preparedHistory'] as List<Map<String, dynamic>>;
    final system = payload['systemPrompt'] as String?;
    final input = payload['processedInput'] as String;
    final last = history.lastOrNull;
    final lastUser = last?['kind'] == 'USER'
        ? last!['content'] as String
        : null;
    final inputChars = input.trim().isEmpty || input == lastUser
        ? 0
        : input.length - (lastUser == originalInput ? originalInput.length : 0);
    return history.fold<int>(
          inputChars +
              (system?.length ?? 0) +
              ((payload['toolPrompt'] as String?)?.length ?? 0),
          (total, turn) =>
              total +
              (system != null && turn['kind'] == 'SYSTEM'
                  ? 0
                  : (turn['content'] as String).length),
        ) +
        (payload['availableTools'] as List<Map<String, dynamic>>).fold<int>(
          0,
          (total, tool) => total + jsonEncode(tool).length,
        );
  }
}
