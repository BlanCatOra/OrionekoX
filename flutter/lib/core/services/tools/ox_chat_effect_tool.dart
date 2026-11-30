import 'package:material_ui/material_ui.dart' show StringCharacters;

import 'ox_tool_registry.dart';

enum OxChatEffectMode { fall, burst }

enum OxChatEffectTone { accent, secondary }

enum OxChatEffectStatus { shown, skipped, throttled }

typedef OxChatEffectPresenter = OxChatEffectStatus Function(OxChatEffect);

final class OxChatEffect {
  const OxChatEffect({
    required this.glyph,
    required this.mode,
    required this.tone,
    required this.duration,
  });

  final String glyph;
  final OxChatEffectMode mode;
  final OxChatEffectTone tone;
  final Duration duration;
}

abstract final class OxChatEffectTool {
  static const name = 'chat_effect';
  static const maxDurationMs = 2200;
  static const _minimumMs = 600;
  static const _defaultMs = 1300;
  static const _maxGlyphLength = 8;
  static const _maxGlyphUnits = 64;
  static final _control = RegExp(
    r'[\x00-\x1F\x7F-\x9F\u2028-\u202E\u2066-\u2069]',
  );

  static const spec = OxToolSpec(
    name: name,
    description: '在当前可见的聊天播放一次短特效。按语境选择字样、主题色和动效，继续正常回复。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    inputSchema: {
      'type': 'object',
      'properties': {
        'glyph': {
          'type': 'string',
          'description': '1–8 个文字、符号或表情，保持单行。',
          'maxLength': _maxGlyphUnits,
        },
        'mode': {
          'type': 'string',
          'enum': ['fall', 'burst'],
          'description': 'fall 为飘落，burst 为散开。默认 fall。',
        },
        'tone': {
          'type': 'string',
          'enum': ['accent', 'secondary'],
          'description': 'accent 使用主题强调色，secondary 使用主题次要文字色。默认 accent。',
        },
        'duration_ms': {
          'type': 'integer',
          'minimum': _minimumMs,
          'maximum': maxDurationMs,
          'description': '动效时长，默认 1300 毫秒。',
        },
      },
      'required': ['glyph'],
      'additionalProperties': false,
    },
  );

  static OxChatEffect parse(Map<String, dynamic> arguments) {
    if (arguments.keys.any(
      (key) => !const {'glyph', 'mode', 'tone', 'duration_ms'}.contains(key),
    )) {
      throw const FormatException('聊天特效包含未定义的参数。');
    }
    final value = arguments['glyph'];
    if (value is! String ||
        value.length > _maxGlyphUnits ||
        _control.hasMatch(value)) {
      throw const FormatException('聊天特效请输入 1–8 个单行文字、符号或表情。');
    }
    final glyph = value.trim();
    if (glyph.isEmpty || glyph.characters.length > _maxGlyphLength) {
      throw const FormatException('聊天特效请输入 1–8 个单行文字、符号或表情。');
    }
    final mode = switch (arguments['mode']) {
      null || 'fall' => OxChatEffectMode.fall,
      'burst' => OxChatEffectMode.burst,
      _ => throw const FormatException('请选择 fall 或 burst 动效。'),
    };
    final tone = switch (arguments['tone']) {
      null || 'accent' => OxChatEffectTone.accent,
      'secondary' => OxChatEffectTone.secondary,
      _ => throw const FormatException('请选择 accent 或 secondary 主题色。'),
    };
    final duration = arguments['duration_ms'] ?? _defaultMs;
    if (duration is! int || duration < _minimumMs || duration > maxDurationMs) {
      throw const FormatException('聊天特效时长需为 600–2200 毫秒的整数。');
    }
    return OxChatEffect(
      glyph: glyph,
      mode: mode,
      tone: tone,
      duration: Duration(milliseconds: duration),
    );
  }
}
