import 'ox_prompt_profiles.dart';

typedef OxPromptProfileIdentity = ({
  String id,
  String name,
  int version,
  String source,
});

typedef OxPromptBlockPlacement = ({String key, String role, String position});

/// 首次 API 请求的配置来源和区块位置。只保存用于核对的元数据。
class OxPromptProfileReceipt {
  const OxPromptProfileReceipt._(
    this.profile,
    this.enabledBlocks,
    this.placements,
  );
  const OxPromptProfileReceipt.unmatched() : this._(null, const [], const []);

  factory OxPromptProfileReceipt.capture(
    OxProfileMatch match,
    Iterable<OxPromptBlockPlacement> placements,
  ) => OxPromptProfileReceipt._(
    (
      id: match.profile.id,
      name: match.profile.name,
      version: match.profile.version,
      source: match.level,
    ),
    List.unmodifiable([
      for (final block in match.profile.blocks)
        if (block.enabled) block.key,
    ]),
    List.unmodifiable(placements),
  );

  final OxPromptProfileIdentity? profile;
  final List<String> enabledBlocks;

  /// 预处理改动消息后无法核对原组装位置时为空值。
  final List<OxPromptBlockPlacement>? placements;

  OxPromptProfileReceipt withoutVerifiedPlacements() => profile == null
      ? this
      : OxPromptProfileReceipt._(profile, enabledBlocks, null);

  Map<String, Object> toJson() {
    final match = profile;
    if (match == null) return const {'source': 'unmatched'};
    return {
      'id': match.id,
      'name': match.name,
      'version': match.version,
      'source': match.source,
      'enabled': enabledBlocks,
      if (placements case final placed?)
        'placements': [
          for (final row in placed)
            {'key': row.key, 'role': row.role, 'position': row.position},
        ],
    };
  }

  static OxPromptProfileReceipt? read(Object? raw) {
    if (raw case {'source': 'unmatched'}) {
      return const OxPromptProfileReceipt.unmatched();
    }
    if (raw
        case {
          'id': String id,
          'name': String name,
          'version': int version,
          'source': String source,
          'enabled': List enabled,
        }
        when id.isNotEmpty &&
            name.isNotEmpty &&
            version > 0 &&
            oxProfileMatchLabels.containsKey(source) &&
            enabled.length <= oxProfileBlockNames.length) {
      final keys = <String>{};
      for (final key in enabled) {
        if (key is! String ||
            !oxProfileBlockNames.containsKey(key) ||
            !keys.add(key)) {
          return null;
        }
      }
      List<OxPromptBlockPlacement>? placements;
      if (raw.containsKey('placements')) {
        final rows = raw['placements'];
        if (rows is! List || rows.length > keys.length) return null;
        final seen = <String>{};
        placements = [];
        for (final row in rows) {
          if (row
              case {
                'key': String key,
                'role': String role,
                'position': String position,
              }
              when keys.contains(key) &&
                  seen.add(key) &&
                  const {
                    'system',
                    'developer',
                    'user',
                    'assistant',
                    'model',
                  }.contains(role) &&
                  (key == 'user'
                      ? position == 'current_user' && role == 'user'
                      : oxProfilePositions.contains(position))) {
            placements.add((key: key, role: role, position: position));
          } else {
            return null;
          }
        }
      }
      return OxPromptProfileReceipt._(
        (id: id, name: name, version: version, source: source),
        List.unmodifiable(keys),
        placements == null ? null : List.unmodifiable(placements),
      );
    }
    return null;
  }
}
