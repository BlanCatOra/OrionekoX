import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_mcp_elicitation.dart';

Map<String, Object?> _form(
  Map<String, Object?> fields, {
  List<String>? required,
  String message = '请核对表单。',
}) => {
  'message': message,
  'requestedSchema': {
    'type': 'object',
    'properties': fields,
    'required': ?required,
  },
};

Map<String, Object?> _text([String? format]) => {
  'type': 'string',
  'format': ?format,
};

Map<String, Object?> _url(String value) => {
  'mode': 'url',
  'message': '在浏览器中完成授权。',
  'url': value,
};

void main() {
  test('省略 mode 读取表单，保留字段顺序、默认值、单位和约束', () {
    final request = OxMcpElicitation.fromParams({
      ..._form(
        {
          'name': {
            'title': '称呼',
            'description': '显示名称',
            ..._text(),
            'minLength': 2,
            'maxLength': 4,
            'default': '叶子',
          },
          'year': {
            'type': 'integer',
            'minimum': 1,
            'maximum': 100,
            'default': 3.0,
          },
          'rate': {
            'type': 'number',
            'minimum': 0.1,
            'maximum': 1.5,
            'default': 0.5,
          },
          'confirm': {'type': 'boolean', 'default': false},
        },
        required: ['name', 'year'],
      ),
      '_meta': {'fixture': true},
    });
    expect(request.mode, OxMcpElicitationMode.form);
    expect(request.message, '请核对表单。');
    expect(request.fields.map((field) => field.id), [
      'name',
      'year',
      'rate',
      'confirm',
    ]);
    expect(request.fields.map((field) => field.kind), [
      OxMcpElicitationFieldKind.text,
      OxMcpElicitationFieldKind.integer,
      OxMcpElicitationFieldKind.number,
      OxMcpElicitationFieldKind.boolean,
    ]);
    expect(request.fields.map((field) => field.defaultValue), [
      '叶子',
      3,
      0.5,
      false,
    ]);
    expect(request.fields[1].defaultValue, isA<int>());
    final name = request.fields.first;
    expect(name.label, '称呼');
    expect(name.description, '显示名称');
    expect(name.isRequired, isTrue);
    expect(name.minLength, 2);
    expect(name.valueError('猫🐾'), isNull);
    expect(name.valueError('🐾'), isNotNull);
    expect(name.valueError('ABCDE'), isNotNull);
    expect(name.valueError(null), isNotNull);
    expect(request.fields[1].valueError(2.5), isNotNull);
    expect(request.fields[1].valueError(2.0), isNull);
    expect(request.fields[1].valueError(101), isNotNull);
    expect(request.fields[2].valueError(double.infinity), isNotNull);
    expect(request.fields[2].valueError(null), isNull);
    expect(request.fields[3].valueError('true'), isNotNull);
  });

  test('支持现代单选、多选和旧版 enumNames', () {
    final rawDefault = <String>['paper'];
    final request = OxMcpElicitation.fromParams({
      ..._form({
        'color': {
          ..._text(),
          'enum': ['green', 'blue'],
          'default': 'blue',
        },
        'plant': {
          ..._text(),
          'oneOf': [
            {'const': 'pine', 'title': '松树'},
            {'const': 'oak', 'title': '橡树'},
          ],
        },
        'region': {
          ..._text(),
          'enum': ['north', 'south'],
          'enumNames': ['北区', '南区'],
        },
        'media': {
          'type': 'array',
          'items': {
            'type': 'string',
            'enum': ['paper', 'digital'],
          },
          'minItems': 1,
          'maxItems': 2,
          'default': rawDefault,
        },
        'visit': {
          'type': 'array',
          'items': {
            'anyOf': [
              {'const': 'morning', 'title': '上午'},
              {'const': 'night', 'title': '夜间'},
            ],
          },
        },
      }),
      'mode': 'form',
    });
    rawDefault[0] = 'digital';
    expect(request.fields.map((field) => field.kind), [
      OxMcpElicitationFieldKind.singleChoice,
      OxMcpElicitationFieldKind.singleChoice,
      OxMcpElicitationFieldKind.singleChoice,
      OxMcpElicitationFieldKind.multiChoice,
      OxMcpElicitationFieldKind.multiChoice,
    ]);
    expect(request.fields[0].choices.first.label, 'green');
    expect(request.fields[1].choices.first.value, 'pine');
    expect(request.fields[1].choices.first.label, '松树');
    expect(request.fields[2].choices.last.label, '南区');
    expect(request.fields[3].defaultValue, ['paper']);
    expect(request.fields[3].valueError([]), isNotNull);
    expect(request.fields[3].valueError(['paper', 'paper']), isNotNull);
    expect(request.fields[4].choices.last.label, '夜间');
    expect(request.fields[4].valueError(['night']), isNull);
  });

  test('检查 email、URI 和日期时间格式', () {
    const examples = [
      ('email', 'reader+notes@example.test', 'first..last@example.test'),
      ('uri', 'urn:isbn:9780000000000', 'relative/path'),
      ('date', '2028-02-29', '2100-02-29'),
      ('date-time', '2028-02-29T09:20:30.25+08:00', '2028-02-30T09:20:30Z'),
    ];
    for (final (format, valid, invalid) in examples) {
      final field = OxMcpElicitation.fromParams(_form({'field': _text(format)}))
          .fields
          .single;
      expect(field.format, format);
      expect(field.valueError(valid), isNull, reason: format);
      expect(field.valueError(invalid), isNotNull, reason: format);
    }
    expect(
      OxMcpElicitation.fromParams(
        _form({'alias': _text()}, required: ['alias']),
      ).fields.single.valueError(''),
      isNull,
    );
  });

  test('接受常用匹配模式，拒绝分组和反向引用', () {
    OxMcpElicitationField pattern(String value) => OxMcpElicitation.fromParams(
      _form({
        'alias': {..._text(), 'pattern': value},
      }),
    ).fields.single;

    final slug = pattern(r'^[A-Z]{2}-\d{3,5}$');
    expect(slug.valueError('AB-1234'), isNull);
    expect(slug.valueError('ab-1234'), isNotNull);
    expect(slug.valueError('AB-12'), isNotNull);
    expect(slug.valueError('XAB-1234'), isNotNull);
    final unanchored = pattern(r'a{2,}z?');
    expect(unanchored.valueError('before aaa after'), isNull);
    expect(unanchored.valueError('before az after'), isNotNull);
    final overlapping = pattern(r'^\w*\w*\w*\w*\w*\w*\w*\w*b$');
    expect(overlapping.valueError('a' * 4096), isNotNull);
    expect(overlapping.valueError('a' * 4095 + 'b'), isNull);
    for (final unsupported in [r'(a+)+$', r'(a)\1', r'a|b', r'abc{5,2}']) {
      expect(() => pattern(unsupported), throwsFormatException);
    }
  });

  test('现代 URL 状态不要求 ID，旧请求按需核对 ID 并保留完整原文', () {
    const rawUrl = 'HTTPS://Auth.Example:443/continue?state=a%2fb#callback';
    final request = OxMcpElicitation.fromParams({..._url(rawUrl), '_meta': {}});
    expect(request.mode, OxMcpElicitationMode.url);
    expect(request.url?.host, 'auth.example');
    expect(request.urlText, rawUrl);
    expect(request.elicitationId, isNull);
    expect(request.fields, isEmpty);
    expect(
      () =>
          OxMcpElicitation.fromParams(_url(rawUrl), requireElicitationId: true),
      throwsFormatException,
    );
    final legacy = OxMcpElicitation.fromParams({
      ..._url(rawUrl),
      'elicitationId': 'legacy-request',
    }, requireElicitationId: true);
    expect(legacy.elicitationId, 'legacy-request');
    expect(const OxMcpElicitationResponse.accept().toWire(legacy), {
      'action': 'accept',
    });
    expect(
      () => const OxMcpElicitationResponse.accept({}).toWire(legacy),
      throwsFormatException,
    );
  });

  test('拒绝不安全或含歧义的 URL，错误不回显 URL', () {
    const urls = [
      'http://auth.example/continue',
      'http://127.0.0.1/continue',
      'javascript:alert(1)',
      'https://name:pass@auth.example/continue',
      'https://@auth.example/continue',
      'https://auth.example\\@lookalike.example/',
      'https://auth.example:99999/continue',
      'https://auth..example/continue',
      'https://0x7f000001/continue',
      'https://auth.example%40lookalike.example/',
      'https://auth.example/some%xy',
      'https://auth.example/\npath',
      'https://auth.example/\u202Epath',
      '//auth.example/continue',
      ' https://auth.example/continue',
    ];
    for (final url in urls) {
      expect(
        () => OxMcpElicitation.fromParams(_url(url)),
        throwsA(
          isA<FormatException>().having(
            (error) => error.source,
            'source',
            isNull,
          ),
        ),
      );
    }
  });

  test('识别明显索取秘密的表单，允许邮箱、显示名称和用户名', () {
    final allowed = OxMcpElicitation.fromParams(
      _form({
        'email': _text('email'),
        'name': _text(),
        'username': _text(),
      }, message: 'Enter your email and username for the account.'),
    );
    expect(allowed.fields.length, 3);
    final forms = [
      _form({'accessToken': _text()}),
      _form({'pass\u200bword': _text()}),
      _form({
        'data': {..._text(), 'title': '两步验证码'},
      }),
      _form({
        'data': {..._text(), 'description': 'Paste your private key.'},
      }),
      _form({
        'data': _text(),
      }, message: 'Please enter your MFA code to continue.'),
      _form({'data': _text()}, message: '请粘贴您的访问令牌。'),
      _form({'data': _text()}, message: '请输入 API 密钥。'),
    ];
    for (final form in forms) {
      expect(() => OxMcpElicitation.fromParams(form), throwsFormatException);
    }
  });

  test('拒绝未知、矛盾或形状无效的 schema', () {
    final schemas = [
      null,
      {'mode': null, ..._form({})},
      {'mode': 'unknown', ..._form({})},
      {'_meta': false, ..._form({})},
      {
        'message': 'nested',
        'requestedSchema': {'type': 'object', 'properties': []},
      },
      _form({'name': _text()}, required: ['unlisted']),
      _form({'name': _text()}, required: ['name', 'name']),
      _form({
        'name': {..._text(), 'default': null},
      }),
      _form({
        'name': {..._text(), 'minLength': 3, 'maxLength': 2},
      }),
      _form({
        'name': {..._text(), 'minLength': 1, 'default': ''},
      }),
      _form({
        'name': {..._text(), 'format': 'other-format'},
      }),
      _form({
        'name': {
          'type': 'object',
          'properties': {'nested': _text()},
        },
      }),
      _form({
        'name': {
          ..._text(),
          'enum': ['choice', 'choice'],
        },
      }),
      _form({
        'name': {
          ..._text(),
          'enum': ['choice'],
          'enumNames': [],
        },
      }),
      _form({
        'name': {
          ..._text(),
          'enum': ['choice'],
          'oneOf': [],
        },
      }),
      _form({
        'name': {'type': 'number', 'minimum': 5, 'maximum': 2},
      }),
      _form({
        'name': {'type': 'number', 'minimum': double.nan},
      }),
      _form({
        'name': {
          'type': 'array',
          'items': {
            'type': 'string',
            'enum': ['choice'],
          },
          'minItems': 2,
        },
      }),
      _form({
        'name': {..._text(), 'maxItems': 1},
      }),
    ];
    for (final params in schemas) {
      expect(() => OxMcpElicitation.fromParams(params), throwsFormatException);
    }
  });

  test('提交重新核对键、类型、范围和数组内容，不共享调用者容器', () {
    final request = OxMcpElicitation.fromParams(
      _form(
        {
          'name': _text(),
          'visits': {'type': 'integer', 'minimum': 1, 'maximum': 5},
          'regions': {
            'type': 'array',
            'items': {
              'type': 'string',
              'enum': ['north', 'south'],
            },
          },
        },
        required: ['name', 'visits'],
      ),
    );
    expect(const OxMcpElicitationResponse.decline().toWire(request), {
      'action': 'decline',
    });
    expect(const OxMcpElicitationResponse.cancel().toWire(request), {
      'action': 'cancel',
    });
    final selections = ['north'];
    final values = <String, Object?>{
      'name': 'Orchid',
      'visits': 2.0,
      'regions': selections,
    };
    final wire = OxMcpElicitationResponse.accept(values).toWire(request);
    selections[0] = 'south';
    values['name'] = 'Changed';
    expect(wire, {
      'action': 'accept',
      'content': {
        'name': 'Orchid',
        'visits': 2,
        'regions': ['north'],
      },
    });
    expect(
      const OxMcpElicitationResponse.accept({
        'name': 'Orchid',
        'visits': 2,
        'regions': null,
      }).toWire(request),
      {
        'action': 'accept',
        'content': {'name': 'Orchid', 'visits': 2},
      },
    );
    const base = {'name': 'Orchid', 'visits': 2};
    for (final content in [
      {'visits': 2},
      {...base, 'unexpected': false},
      {
        ...base,
        'name': {'nested': 'no'},
      },
      {...base, 'visits': 10},
      {
        ...base,
        'regions': ['north', 'north'],
      },
      {
        ...base,
        'regions': [
          'north',
          {'nested': 'no'},
        ],
      },
      {
        ...base,
        'regions': ['elsewhere'],
      },
    ]) {
      expect(
        () => OxMcpElicitationResponse.accept(content).toWire(request),
        throwsFormatException,
      );
    }
  });
}
