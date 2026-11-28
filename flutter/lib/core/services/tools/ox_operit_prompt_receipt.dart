import 'ox_operit_prompt_preview.dart';

typedef OxOperitPromptHook = ({
  String packageId,
  String packageName,
  String version,
  String hookId,
});

/// 首次请求实际使用的预处理回调和最终消息差异。
class OxOperitPromptReceipt {
  OxOperitPromptReceipt(Iterable<OxOperitPromptHook> hooks, this.changes)
    : hooks = List.unmodifiable(hooks);

  final List<OxOperitPromptHook> hooks;
  final OxOperitPromptChanges changes;

  Map<String, Object> toJson() => {
    'hooks': [
      for (final hook in hooks)
        {
          'package': hook.packageId,
          'name': hook.packageName,
          'version': hook.version,
          'hook': hook.hookId,
        },
    ],
    'kept': changes.kept,
    'rewritten': changes.rewritten,
    'removed': changes.removed,
    'added': changes.added,
    'reordered': changes.reordered,
  };

  static OxOperitPromptReceipt? read(Object? value) {
    if (value
        case {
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
          hooks.add((
            packageId: id,
            packageName: name,
            version: version,
            hookId: hook,
          ));
        } else {
          return null;
        }
      }
      return OxOperitPromptReceipt(hooks, (
        kept: kept,
        rewritten: rewritten,
        removed: removed,
        added: added,
        reordered: reordered,
      ));
    }
    return null;
  }
}
