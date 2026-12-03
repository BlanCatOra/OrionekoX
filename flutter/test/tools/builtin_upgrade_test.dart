import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/tools/ox_agent_contact_tool.dart';
import 'package:orionekox/core/services/tools/ox_builtin_tools.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

void main() {
  test('升级内置工具说明与参数，保留审批策略和开关', () {
    final registry = OxToolRegistry();
    const spec = OxAgentContactTool.spec;
    registry.upsert(spec.copyWith(
      description: '安排联系',
      inputSchema: const {
        'properties': {
          'action': {'enum': ['view', 'plan', 'skip', 'cancel']},
        },
      },
      policy: OxToolPolicy.ask,
      enabled: false,
    ));
    final restored = OxToolRegistry(initial: registry.toJson());
    OxBuiltinTools.registerMissingSpecs(restored);
    final updated = restored.byName(spec.name)!;
    expect(updated.inputSchema['properties']['action']['enum'], contains('feel'));
    expect(updated.description, spec.description);
    expect(updated.enabled, isFalse);
    expect(updated.policy, OxToolPolicy.ask);
    OxBuiltinTools.registerMissingSpecs(restored);
    expect(restored.byName(spec.name), same(updated));
  });
}
