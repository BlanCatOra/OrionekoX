import 'dart:math' as math;
import 'dart:typed_data';

enum OxMcpElicitationMode { form, url }

enum OxMcpElicitationFieldKind {
  text,
  integer,
  number,
  boolean,
  singleChoice,
  multiChoice,
}

enum OxMcpElicitationAction { accept, decline, cancel }

typedef OxMcpElicitationHandler = Future<OxMcpElicitationResponse> Function(
  OxMcpElicitation request,
  void Function() checkCurrent,
);

class OxMcpElicitation {
  const OxMcpElicitation._({
    required this.mode,
    required this.message,
    this.fields = const [],
    this.url,
    this.urlText,
    this.elicitationId,
  });

  final OxMcpElicitationMode mode;
  final String message;
  final List<OxMcpElicitationField> fields;
  final Uri? url;
  final String? urlText;
  final String? elicitationId;

  factory OxMcpElicitation.fromParams(
    Object? raw, {
    bool requireElicitationId = false,
  }) {
    final params = _object(raw);
    final mode = params.containsKey('mode') ? params['mode'] : 'form';
    final message = _displayText(params['message'], maxUnits: 4096);
    if (params.containsKey('_meta')) _object(params['_meta']);
    switch (mode) {
      case 'form':
        _checkKeys(params, const {
          'mode',
          'message',
          'requestedSchema',
          '_meta',
        });
        if (_requestsSecret(message)) throw _secretForm;
        final schema = _object(params['requestedSchema']);
        _checkKeys(schema, const {
          'type',
          'properties',
          'required',
          'additionalProperties',
          r'$schema',
        });
        if (schema['type'] != 'object' ||
            (schema.containsKey('additionalProperties') &&
                schema['additionalProperties'] is! bool) ||
            (schema.containsKey(r'$schema') &&
                schema[r'$schema'] !=
                    'https://json-schema.org/draft/2020-12/schema')) {
          throw _invalidSchema;
        }
        final properties = _object(schema['properties']);
        if (properties.length > 32) throw _invalidSchema;
        final requiredFields = <String>{};
        if (schema.containsKey('required')) {
          final required = schema['required'];
          if (required is! List || required.length > properties.length) {
            throw _invalidSchema;
          }
          for (final id in required) {
            if (id is! String ||
                !properties.containsKey(id) ||
                !requiredFields.add(id)) {
              throw _invalidSchema;
            }
          }
        }
        return OxMcpElicitation._(
          mode: OxMcpElicitationMode.form,
          message: message,
          fields: List.unmodifiable([
            for (final entry in properties.entries)
              _parseField(
                entry.key,
                entry.value,
                requiredFields.contains(entry.key),
              ),
          ]),
        );
      case 'url':
        _checkKeys(params, const {
          'mode',
          'message',
          'url',
          'elicitationId',
          '_meta',
        });
        final urlText = _displayText(
          params['url'],
          maxUnits: 8192,
          singleLine: true,
        );
        final url = _httpsUrl(urlText);
        final hasId = params.containsKey('elicitationId');
        if (requireElicitationId && !hasId) throw _invalidSchema;
        return OxMcpElicitation._(
          mode: OxMcpElicitationMode.url,
          message: message,
          url: url,
          urlText: urlText,
          elicitationId: hasId
              ? _displayText(
                  params['elicitationId'],
                  maxUnits: 256,
                  singleLine: true,
                )
              : null,
        );
      default:
        throw _invalidSchema;
    }
  }
}

class OxMcpElicitationChoice {
  const OxMcpElicitationChoice({required this.value, required this.label});

  final String value;
  final String label;
}

class OxMcpElicitationField {
  const OxMcpElicitationField._(
    this._pattern, {
    required this.id,
    required this.label,
    required this.description,
    required this.kind,
    required this.isRequired,
    this.format,
    this.defaultValue,
    this.choices = const [],
    this.minLength,
    this.maxLength,
    this.minItems,
    this.maxItems,
    this.minimum,
    this.maximum,
  });

  final String id;
  final String label;
  final String description;
  final OxMcpElicitationFieldKind kind;
  final bool isRequired;
  final String? format;
  final Object? defaultValue;
  final List<OxMcpElicitationChoice> choices;
  final int? minLength;
  final int? maxLength;
  final int? minItems;
  final int? maxItems;
  final num? minimum;
  final num? maximum;
  final _SafePattern? _pattern;

  String? valueError(Object? value) {
    if (value == null) return isRequired ? '请填写此项。' : null;
    switch (kind) {
      case OxMcpElicitationFieldKind.text:
        if (value is! String || value.length > _maxInputLength * 2) {
          return '请输入长度合适的文本。';
        }
        final length = value.runes.length;
        if (length > _maxInputLength ||
            (minLength != null && length < minLength!) ||
            (maxLength != null && length > maxLength!)) {
          return '请输入符合长度要求的文本。';
        }
        if (!_validFormat(format, value) ||
            !(_pattern?.hasMatch(value) ?? true)) {
          return '请输入符合格式要求的文本。';
        }
        return null;
      case OxMcpElicitationFieldKind.integer:
        final integer = _integer(value);
        if (integer == null) return '请输入整数。';
        return _numberError(integer);
      case OxMcpElicitationFieldKind.number:
        if (value is! num || !value.isFinite) return '请输入有效数字。';
        return _numberError(value);
      case OxMcpElicitationFieldKind.boolean:
        return value is bool ? null : '请选择是或否。';
      case OxMcpElicitationFieldKind.singleChoice:
        return value is String && _hasChoice(value) ? null : '请选择一项可用的选项。';
      case OxMcpElicitationFieldKind.multiChoice:
        if (value is! List ||
            value.length > choices.length ||
            (minItems != null && value.length < minItems!) ||
            (maxItems != null && value.length > maxItems!)) {
          return '请选择符合数量要求的选项。';
        }
        final seen = <String>{};
        for (final item in value) {
          if (item is! String || !_hasChoice(item) || !seen.add(item)) {
            return '请选择互不重复的可用选项。';
          }
        }
        return null;
    }
  }

  bool _hasChoice(String value) =>
      choices.any((choice) => choice.value == value);

  String? _numberError(num value) =>
      (minimum != null && value < minimum!) ||
          (maximum != null && value > maximum!)
      ? '请输入范围内的数值。'
      : null;
}

class OxMcpElicitationResponse {
  const OxMcpElicitationResponse.accept([this.content])
    : action = OxMcpElicitationAction.accept;

  const OxMcpElicitationResponse.decline()
    : action = OxMcpElicitationAction.decline,
      content = null;

  const OxMcpElicitationResponse.cancel()
    : action = OxMcpElicitationAction.cancel,
      content = null;

  final OxMcpElicitationAction action;
  final Map<String, Object?>? content;

  Map<String, Object?> toWire(OxMcpElicitation request) {
    final wire = <String, Object?>{'action': action.name};
    if (action != OxMcpElicitationAction.accept) return wire;
    if (request.mode == OxMcpElicitationMode.url) {
      if (content != null) throw _invalidAnswer;
      return wire;
    }
    final supplied = content ?? const <String, Object?>{};
    final known = {for (final field in request.fields) field.id};
    if (supplied.length > known.length ||
        supplied.keys.any((key) => !known.contains(key))) {
      throw _invalidAnswer;
    }
    final checked = <String, Object?>{};
    for (final field in request.fields) {
      final value = supplied[field.id];
      if (field.valueError(value) != null) throw _invalidAnswer;
      if (value != null) {
        checked[field.id] = _normalizedInput(field.kind, value);
      }
    }
    wire['content'] = Map<String, Object?>.unmodifiable(checked);
    return wire;
  }
}

const _invalidSchema = FormatException('MCP 请求的输入结构无效。');
const _invalidAnswer = FormatException('提交内容与 MCP 输入要求不符。');
const _secretForm = FormatException('此表单要求提供敏感凭据。');
const _maxInputLength = 4096;
const _schemaCommon = {'type', 'title', 'description', 'default'};
const _stringFormats = {'email', 'uri', 'date', 'date-time'};

Map<String, Object?> _object(Object? value) {
  if (value is! Map || value.keys.any((key) => key is! String)) {
    throw _invalidSchema;
  }
  return value.cast<String, Object?>();
}

void _checkKeys(Map<String, Object?> values, Set<String> allowed) {
  if (values.keys.any((key) => !allowed.contains(key))) throw _invalidSchema;
}

final _displayControl = RegExp(
  r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]',
);
final _lineBreak = RegExp(r'[\r\n\t\u2028\u2029]');

String _displayText(
  Object? value, {
  required int maxUnits,
  bool singleLine = false,
  bool allowEmpty = false,
}) {
  if (value is! String ||
      value.length > maxUnits ||
      (!allowEmpty && value.trim().isEmpty) ||
      _displayControl.hasMatch(value) ||
      (singleLine && _lineBreak.hasMatch(value))) {
    throw _invalidSchema;
  }
  return value;
}

OxMcpElicitationField _parseField(String id, Object? raw, bool isRequired) {
  _displayText(id, maxUnits: 128, singleLine: true);
  final schema = _object(raw);
  final label = schema.containsKey('title')
      ? _displayText(
          schema['title'],
          maxUnits: 200,
          singleLine: true,
          allowEmpty: true,
        )
      : id;
  final description = schema.containsKey('description')
      ? _displayText(schema['description'], maxUnits: 2048, allowEmpty: true)
      : '';
  if (_hasSecretTerms(id) ||
      _hasSecretTerms(label) ||
      _requestsSecret(description)) {
    throw _secretForm;
  }

  final OxMcpElicitationFieldKind kind;
  List<OxMcpElicitationChoice> choices = const [];
  String? format;
  int? minLength, maxLength, minItems, maxItems;
  num? minimum, maximum;
  _SafePattern? pattern;
  switch (schema['type']) {
    case 'string':
      if (schema.containsKey('enum') || schema.containsKey('oneOf')) {
        _checkKeys(schema, {..._schemaCommon, 'enum', 'enumNames', 'oneOf'});
        kind = OxMcpElicitationFieldKind.singleChoice;
        choices = _choices(schema, 'oneOf');
      } else {
        _checkKeys(schema, {
          ..._schemaCommon,
          'format',
          'minLength',
          'maxLength',
          'pattern',
        });
        kind = OxMcpElicitationFieldKind.text;
        if (schema.containsKey('format')) {
          final rawFormat = schema['format'];
          if (rawFormat is! String || !_stringFormats.contains(rawFormat)) {
            throw _invalidSchema;
          }
          format = rawFormat;
        }
        minLength = _count(schema, 'minLength');
        maxLength = _count(schema, 'maxLength');
        if ((minLength ?? 0) > _maxInputLength ||
            (maxLength != null && (minLength ?? 0) > maxLength)) {
          throw _invalidSchema;
        }
        if (schema.containsKey('pattern')) {
          final rawPattern = schema['pattern'];
          if (rawPattern is! String) throw _invalidSchema;
          pattern = _SafePattern.compile(rawPattern);
        }
      }
    case 'integer':
    case 'number':
      _checkKeys(schema, {..._schemaCommon, 'minimum', 'maximum'});
      kind = schema['type'] == 'integer'
          ? OxMcpElicitationFieldKind.integer
          : OxMcpElicitationFieldKind.number;
      minimum = _bound(schema, 'minimum');
      maximum = _bound(schema, 'maximum');
      if (minimum != null && maximum != null && minimum > maximum) {
        throw _invalidSchema;
      }
    case 'boolean':
      _checkKeys(schema, _schemaCommon);
      kind = OxMcpElicitationFieldKind.boolean;
    case 'array':
      _checkKeys(schema, {
        ..._schemaCommon,
        'items',
        'minItems',
        'maxItems',
        'uniqueItems',
      });
      final items = _object(schema['items']);
      _checkKeys(items, const {'type', 'enum', 'enumNames', 'anyOf'});
      if ((items.containsKey('type') && items['type'] != 'string') ||
          (items.containsKey('enum') && items['type'] != 'string') ||
          (schema.containsKey('uniqueItems') &&
              schema['uniqueItems'] is! bool)) {
        throw _invalidSchema;
      }
      kind = OxMcpElicitationFieldKind.multiChoice;
      choices = _choices(items, 'anyOf');
      minItems = _count(schema, 'minItems');
      maxItems = _count(schema, 'maxItems');
      if ((minItems ?? 0) > choices.length ||
          (maxItems != null && (minItems ?? 0) > maxItems)) {
        throw _invalidSchema;
      }
    default:
      throw _invalidSchema;
  }
  final hasDefault = schema.containsKey('default');
  final rawDefault = schema['default'];
  if (hasDefault && rawDefault == null) throw _invalidSchema;
  final checkedDefault = rawDefault == null
      ? null
      : _normalizedInput(kind, rawDefault);
  final field = OxMcpElicitationField._(
    pattern,
    id: id,
    label: label.trim().isEmpty ? id : label,
    description: description,
    kind: kind,
    isRequired: isRequired,
    format: format,
    defaultValue: checkedDefault,
    choices: choices,
    minimum: minimum,
    maximum: maximum,
    minLength: minLength,
    maxLength: maxLength,
    minItems: minItems,
    maxItems: maxItems,
  );
  if (hasDefault && field.valueError(checkedDefault) != null) {
    throw _invalidSchema;
  }
  return field;
}

Object _normalizedInput(OxMcpElicitationFieldKind kind, Object value) {
  switch (kind) {
    case OxMcpElicitationFieldKind.multiChoice:
      if (value is! List ||
          value.length > 100 ||
          value.any((item) => item is! String)) {
        throw _invalidSchema;
      }
      return List<String>.unmodifiable(value.cast<String>());
    case OxMcpElicitationFieldKind.integer:
      return _integer(value) ?? (throw _invalidSchema);
    default:
      return value;
  }
}

int? _integer(Object? value) {
  if (value is int) return value;
  if (value is double &&
      value >= -9223372036854775808.0 &&
      value < 9223372036854775808.0 &&
      value == value.truncateToDouble()) {
    return value.toInt();
  }
  return null;
}

int? _count(Map<String, Object?> schema, String key) {
  if (!schema.containsKey(key)) return null;
  final value = _integer(schema[key]);
  if (value == null || value < 0) throw _invalidSchema;
  return value;
}

num? _bound(Map<String, Object?> schema, String key) {
  if (!schema.containsKey(key)) return null;
  final value = schema[key];
  if (value is! num || !value.isFinite) throw _invalidSchema;
  return value;
}

List<OxMcpElicitationChoice> _choices(
  Map<String, Object?> schema,
  String titled,
) {
  final hasEnum = schema.containsKey('enum');
  if (hasEnum == schema.containsKey(titled)) throw _invalidSchema;
  final raw = schema[hasEnum ? 'enum' : titled];
  if (raw is! List || raw.isEmpty || raw.length > 100) throw _invalidSchema;
  final names = schema['enumNames'];
  if (schema.containsKey('enumNames') &&
      (!hasEnum || names is! List || names.length != raw.length)) {
    throw _invalidSchema;
  }
  final choices = <OxMcpElicitationChoice>[];
  final seen = <String>{};
  for (final (index, entry) in raw.indexed) {
    final String value, label;
    if (hasEnum) {
      value = _choiceValue(entry);
      label = names is List
          ? _displayText(names[index], maxUnits: 200, singleLine: true)
          : value;
    } else {
      final choice = _object(entry);
      _checkKeys(choice, const {'const', 'title'});
      value = _choiceValue(choice['const']);
      label = _displayText(choice['title'], maxUnits: 200, singleLine: true);
    }
    if (!seen.add(value)) throw _invalidSchema;
    choices.add(OxMcpElicitationChoice(value: value, label: label));
  }
  return List.unmodifiable(choices);
}

String _choiceValue(Object? value) =>
    _displayText(value, maxUnits: 256, singleLine: true, allowEmpty: true);

final _urlCharacters = RegExp(r'[^\x21-\x7E]|[\\<>"\x60]');
final _badPercent = RegExp(r'%(?![0-9a-fA-F]{2})');
final _httpsAuthority = RegExp(
  r'https://(?:[a-z0-9.-]+|\[[0-9a-f:.]+\])(?::[0-9]{1,5})?(?=[/?#]|$)',
  caseSensitive: false,
);
final _dnsLabel = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
final _numericAddress = RegExp(r'^(?:[0-9]+|0x[0-9a-f]*)$');

Uri _httpsUrl(String value) {
  if (_urlCharacters.hasMatch(value) ||
      _badPercent.hasMatch(value) ||
      _httpsAuthority.matchAsPrefix(value) == null) {
    throw _invalidSchema;
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.port <= 0 ||
      uri.port > 65535 ||
      !_validUrlHost(uri.host)) {
    throw _invalidSchema;
  }
  return uri;
}

bool _validUrlHost(String host) {
  if (host.contains(':')) return true;
  final domain = host.endsWith('.') ? host.substring(0, host.length - 1) : host;
  final labels = domain.split('.');
  if (domain.length > 253 ||
      labels.any((label) => !_dnsLabel.hasMatch(label))) {
    return false;
  }
  if (!_numericAddress.hasMatch(labels.last)) return true;
  return labels.length == 4 &&
      labels.every((label) {
        final octet = int.tryParse(label, radix: 10);
        return octet != null && octet <= 255 && label == octet.toString();
      });
}

final _email = RegExp(
  r"[A-Za-z0-9!#$%&'*+/=?^_\x60{|}~-]+(?:\.[A-Za-z0-9!#$%&'*+/=?^_\x60{|}~-]+)*"
  r'@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?'
  r'(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*',
);
final _date = RegExp(r'([0-9]{4})-([0-9]{2})-([0-9]{2})');
final _dateTime = RegExp(
  r'([0-9]{4})-([0-9]{2})-([0-9]{2})[Tt]([0-9]{2}):([0-9]{2}):([0-9]{2})'
  r'(?:\.[0-9]+)?(?:[Zz]|[+-]([0-9]{2}):([0-9]{2}))',
);

bool _validFormat(String? format, String value) => switch (format) {
  null => true,
  'email' =>
    value.length <= 254 &&
        value.indexOf('@') <= 64 &&
        _email.matchAsPrefix(value)?.end == value.length,
  'uri' =>
    !_urlCharacters.hasMatch(value) &&
        !_badPercent.hasMatch(value) &&
        (Uri.tryParse(value)?.hasScheme ?? false),
  'date' => _validDate(_date.matchAsPrefix(value), value.length),
  'date-time' => _validDateTime(value),
  _ => false,
};

bool _validDate(Match? match, int length) {
  if (match == null || match.end != length) return false;
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  if (month < 1 || month > 12 || day < 1) return false;
  final isLeap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
  const days = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  return day <= days[month - 1] + (month == 2 && isLeap ? 1 : 0);
}

bool _validDateTime(String value) {
  final match = _dateTime.matchAsPrefix(value);
  if (match == null || !_validDate(match, value.length)) return false;
  final hour = int.parse(match[4]!);
  final minute = int.parse(match[5]!);
  final second = int.parse(match[6]!);
  final offsetHours = int.parse(match[7] ?? '0');
  final offsetMinutes = int.parse(match[8] ?? '0');
  return hour <= 23 &&
      minute <= 59 &&
      (second <= 59 || (second == 60 && minute == 59)) &&
      offsetHours <= 23 &&
      offsetMinutes <= 59;
}

const _secretWord =
    r'(?:passwords?|passphrases?|passwd|pwd|secrets?|tokens?|api ?keys?|'
    r'(?:access|private|secret|recovery|ssh|encryption) keys?|'
    r'(?:verification|authorization|oauth|security|recovery|backup|device|'
    r'one time|2fa|mfa|totp) codes?|otps?|totp|pin)\b';
const _secretChinese = r'(?:密码|口令|令牌|私钥|密钥|验证码|授权码|恢复码|备用码)';
final _camelBoundary = RegExp(r'([a-z0-9])([A-Z])');
final _wordSeparators = RegExp(r'[_-]+');
final _invisibleWordCharacters = RegExp(r'[\u00AD\u200B-\u200D\u2060\uFEFF]');
final _secretTerms = RegExp('\\b$_secretWord|$_secretChinese');
final _explicitSecret = RegExp(
  r'(?:^\s*|\b(?:enter|paste|provide|send|submit|type|input|supply|share|insert)\s+)'
  r'(?:(?:your|my|the|a|an|new|current|existing|valid|actual|'
  r'access|refresh|client|bearer|account|login|app)\s+){0,5}'
  '$_secretWord'
  r'|(?:^|输入|填[写入]|粘贴|提供|发送|提交)\s*'
  r'(?:(?:您?的|你的|当前|新|登录|访问|刷新|认证|有效|实际|api)\s*){0,5}'
  '$_secretChinese',
);

String _readableWords(String value) => value
    .replaceAll(_invisibleWordCharacters, '')
    .replaceAllMapped(_camelBoundary, (m) => '${m[1]} ${m[2]}')
    .replaceAll(_wordSeparators, ' ')
    .toLowerCase();

bool _hasSecretTerms(String value) =>
    _secretTerms.hasMatch(_readableWords(value));

bool _requestsSecret(String value) =>
    _explicitSecret.hasMatch(_readableWords(value));

typedef _PatternAtom = ({RegExp character, int minimum, int? maximum});

/// 单字符匹配与重复使用动态规划，执行时间受原子数和输入长度约束。
/// 分组、分支和引用等表达式在解析时拒绝。
class _SafePattern {
  const _SafePattern(this._atoms, this._start, this._end);

  final List<_PatternAtom> _atoms;
  final bool _start;
  final bool _end;

  static final _atomSyntax = RegExp(
    r'\[(?:\\[^\r\n]|[^\\\]\r\n])*\]'
    r'|\\(?:[dDsSwWfnrtv\\.^$|?*+()[\]{}\/-]|u[0-9a-fA-F]{4}|x[0-9a-fA-F]{2})'
    r'|[^\\^$?*+()[\]{}|\r\n]',
    unicode: true,
  );
  static final _repeat = RegExp(r'\{([0-9]{1,6})(?:,([0-9]{0,6}))?\}');

  factory _SafePattern.compile(String source) {
    if (source.length > 256) throw _invalidSchema;
    final atoms = <_PatternAtom>[];
    final start = source.startsWith('^');
    var end = false;
    var offset = start ? 1 : 0;
    while (offset < source.length) {
      if (offset == source.length - 1 && source[offset] == r'$') {
        end = true;
        break;
      }
      final atom = _atomSyntax.matchAsPrefix(source, offset);
      if (atom == null || atoms.length == 64) throw _invalidSchema;
      final RegExp character;
      try {
        character = RegExp(atom[0]!, unicode: true);
      } on FormatException {
        throw _invalidSchema;
      }
      offset = atom.end;
      int minimum = 1;
      int? maximum = 1;
      if (offset < source.length) {
        final quantifier = source[offset];
        switch (quantifier) {
          case '?':
            minimum = 0;
            offset++;
          case '*':
            minimum = 0;
            maximum = null;
            offset++;
          case '+':
            maximum = null;
            offset++;
          case '{':
            final repeat = _repeat.matchAsPrefix(source, offset);
            if (repeat == null) throw _invalidSchema;
            minimum = int.parse(repeat[1]!);
            maximum = switch (repeat[2]) {
              null => minimum,
              '' => null,
              final upper => int.parse(upper),
            };
            if (maximum != null && minimum > maximum) throw _invalidSchema;
            offset = repeat.end;
        }
        if ('?*+{'.contains(quantifier) &&
            offset < source.length &&
            source[offset] == '?') {
          offset++;
        }
      }
      atoms.add((character: character, minimum: minimum, maximum: maximum));
    }
    return _SafePattern(atoms, start, end);
  }

  bool hasMatch(String input) {
    final chars = input.runes.map(String.fromCharCode).toList(growable: false);
    var reachable = Uint8List(chars.length + 1);
    var next = Uint8List(chars.length + 1);
    final prefix = Uint32List(chars.length + 2);
    if (_start) {
      reachable[0] = 1;
    } else {
      reachable.fillRange(0, reachable.length, 1);
    }
    for (final (:character, :minimum, :maximum) in _atoms) {
      var matchLength = 0;
      var any = false;
      for (var i = 0; i <= chars.length; i++) {
        prefix[i + 1] = prefix[i] + reachable[i];
        if (i > 0) {
          final char = chars[i - 1];
          matchLength = character.matchAsPrefix(char)?.end == char.length
              ? matchLength + 1
              : 0;
        }
        final first = i - math.min<int>(matchLength, maximum ?? matchLength);
        final last = i - minimum;
        final hit = last >= first && prefix[last + 1] > prefix[first];
        next[i] = hit ? 1 : 0;
        any |= hit;
      }
      if (!any) return false;
      (reachable, next) = (next, reachable);
    }
    return _end ? reachable.last == 1 : reachable.contains(1);
  }
}
