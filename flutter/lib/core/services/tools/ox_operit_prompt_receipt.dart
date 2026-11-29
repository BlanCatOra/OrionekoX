import 'ox_operit_prompt_family.dart';
import 'ox_operit_prompt_preview.dart';
import 'ox_operit_tool_prompt.dart';

typedef OxOperitPromptHook = ({
  String packageId,
  String packageName,
  String version,
  String hookId,
  OxOperitPromptFamily family,
});

typedef OxOperitPromptToolCatalog = ({List<String> sent, List<String> removed});

/// 首次请求实际使用的预处理回调、消息变更和工具清单。
class OxOperitPromptReceipt {
  OxOperitPromptReceipt(
    Iterable<OxOperitPromptHook> hooks,
    this.changes, {
    this.tools,
    OxOperitPromptToolCatalog? toolCatalog,
    this.planModeFingerprint,
  }) : hooks = List.unmodifiable(hooks),
       toolCatalog = toolCatalog == null
           ? null
           : (
               sent: List.unmodifiable(toolCatalog.sent),
               removed: List.unmodifiable(toolCatalog.removed),
             );

  final List<OxOperitPromptHook> hooks;
  final OxOperitPromptChanges changes;
  final OxOperitToolPromptChanges? tools;
  final OxOperitPromptToolCatalog? toolCatalog;
  final String? planModeFingerprint;
  static final _fingerprint = RegExp(r'^[a-f0-9]{64}$');

  Map<String, Object> toJson() => {
    'hooks': [
      for (final hook in hooks)
        {
          'package': hook.packageId,
          'name': hook.packageName,
          'version': hook.version,
          'hook': hook.hookId,
          'family': hook.family.name,
        },
    ],
    'kept': changes.kept,
    'rewritten': changes.rewritten,
    'removed': changes.removed,
    'added': changes.added,
    'reordered': changes.reordered,
    'planMode': ?planModeFingerprint,
    if (toolCatalog case final catalog?)
      'toolCatalog': {'sent': catalog.sent, 'removed': catalog.removed},
    if (tools case final tools?)
      'tools': {
        'kept': tools.kept,
        'rewritten': tools.rewritten,
        'removed': tools.removed,
        'reordered': tools.reordered,
        'failed': tools.failed,
      },
  };

  static OxOperitPromptReceipt? read(Object? value) {
    if (value
        case final Map raw &&
            {
              'hooks': List rows,
              'kept': int kept,
              'rewritten': int rewritten,
              'removed': int removed,
              'added': int added,
              'reordered': bool reordered,
            }
        when rows.isNotEmpty &&
            kept >= 0 &&
            rewritten >= 0 &&
            removed >= 0 &&
            added >= 0) {
      final hooks = <OxOperitPromptHook>[];
      for (final row in rows) {
        if (row
            case {
              'package': String id,
              'name': String name,
              'version': String version,
              'hook': String hook,
            }
            when id.isNotEmpty && name.isNotEmpty && hook.isNotEmpty) {
          final family = switch (row['family']) {
            null || 'finalize' => OxOperitPromptFamily.finalize,
            'input' => OxOperitPromptFamily.input,
            'compose' => OxOperitPromptFamily.compose,
            'history' => OxOperitPromptFamily.history,
            'toolCompose' => OxOperitPromptFamily.toolCompose,
            _ => null,
          };
          if (family == null) return null;
          hooks.add((
            packageId: id,
            packageName: name,
            version: version,
            hookId: hook,
            family: family,
          ));
        } else {
          return null;
        }
      }
      return OxOperitPromptReceipt(
        hooks,
        (
          kept: kept,
          rewritten: rewritten,
          removed: removed,
          added: added,
          reordered: reordered,
        ),
        toolCatalog: _readToolCatalog(raw['toolCatalog']),
        planModeFingerprint: switch (raw['planMode']) {
          final String fingerprint when _fingerprint.hasMatch(fingerprint) =>
            fingerprint,
          _ => null,
        },
        tools: switch (raw['tools']) {
          {
            'kept': final int kept,
            'rewritten': final int rewritten,
            'removed': final int removed,
            'reordered': final bool reordered,
            'failed': final int failed,
          }
              when kept >= 0 && rewritten >= 0 && removed >= 0 && failed >= 0 =>
            (
              kept: kept,
              rewritten: rewritten,
              removed: removed,
              reordered: reordered,
              failed: failed,
            ),
          _ => null,
        },
      );
    }
    return null;
  }

  static OxOperitPromptReceipt? readHostContext(Object? value) {
    final receipt = read(value);
    if (receipt == null ||
        receipt.tools != null ||
        receipt.toolCatalog != null ||
        receipt.planModeFingerprint != null ||
        receipt.hooks.any((hook) => hook.family != OxOperitPromptFamily.compose)) {
      return null;
    }
    return receipt;
  }

  static OxOperitPromptToolCatalog? _readToolCatalog(Object? value) {
    if (value case {'sent': List sent, 'removed': List removed}
        when sent
            .followedBy(removed)
            .every((name) => name is String && name.isNotEmpty)) {
      return (sent: sent.cast<String>(), removed: removed.cast<String>());
    }
    return null;
  }
}
