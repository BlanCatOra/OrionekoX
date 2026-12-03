import 'ox_provider_models.dart';
import '../core/services/tools/ox_tool_registry.dart';

/// 保存在当前设备。等级跟随会话，自动批准只属于授权时的 Agent。
class OxSessionToolAccess {
  const OxSessionToolAccess(this.mode, this.profile, this.agentId, this.grants);

  final OxToolPermissionMode mode;
  final OxCustomPermissionProfile? profile;
  final String agentId;
  final Map<String, String>? grants;

  Map<String, Object?> toJson({required bool activeOwner}) => {
    'mode': mode.name,
    if (profile != null) 'profile': profile!.toJson(),
    if (activeOwner && grants != null) ...{
      'agentId': agentId,
      'grants': Map<String, String>.of(grants!),
    },
  };

  factory OxSessionToolAccess.fromJson(Map data) {
    final mode =
        OxToolPermissionMode.values
            .where((m) => m.name == data['mode'])
            .firstOrNull ??
        OxToolPermissionMode.readOnly;
    final profile = data['profile'];
    final grants = data['grants'];
    return OxSessionToolAccess(
      mode,
      mode == OxToolPermissionMode.custom && profile is Map<String, dynamic>
          ? OxCustomPermissionProfile.fromJson(profile)
          : null,
      data['agentId'] is String ? data['agentId'] as String : '',
      mode == OxToolPermissionMode.full && grants is Map
          ? {
              for (final row in grants.entries)
                if (row.key is String && row.value is String)
                  row.key as String: row.value as String,
            }
          : null,
    );
  }

  /// 对只读采用已知工具清单。可写或能力不明的扩展不进入只读会话。
  static bool allows(
    OxToolSpec tool,
    OxToolPermissionMode mode,
    OxCustomPermissionProfile? profile,
  ) {
    if (mode == OxToolPermissionMode.full ||
        mode == OxToolPermissionMode.workspaceFull) {
      return true;
    }
    final custom = mode == OxToolPermissionMode.custom;
    final selected = custom ? profile?.allowedPermissions : null;
    if (selected?.contains(tool.name) == true) return true;
    if (tool.source != OxToolSource.builtin) return false;
    bool has(String key) => selected?.contains(key) == true;
    return switch (tool.name) {
      'agent_identity' ||
      'ask_user_question' ||
      'skill_read' ||
      'agent_diary_read_shared' ||
      'desk_list' ||
      'memory_search' => true,
      'workspace_list' ||
      'workspace_search' ||
      'workspace_read' => !custom || has('fs_read'),
      'web_search' || 'web_fetch' || 'provider_web' => has('net_access'),
      'workspace_write' ||
      'workspace_publish' => has('fs_write_workspace') || has('fs_write_all'),
      'memory_add' => has('memory_write'),
      'desk_note_add' ||
      'desk_todo_add' ||
      'desk_pet_set_svg' => has('apps_control'),
      'shell_exec' => has('exec_cmd'),
      _ => false,
    };
  }
}
