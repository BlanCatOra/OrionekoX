import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:characters/characters.dart';

import '../attachments/ox_attachment_bytes.dart';
import '../ox_avatar_photo.dart';
import 'ox_local_tool_output.dart';
import 'ox_tool_executor.dart';
import 'ox_tool_registry.dart';

typedef OxAgentIdentity = ({String name, String avatar});

/// 模型只收到头像类型和可见内容。原图定位由发起调用的会话提供。
abstract final class OxAgentIdentityTool {
  static const read = 'agent_identity';
  static const update = 'update_agent_identity';

  static const readSpec = OxToolSpec(
    name: read,
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    description: '读取自己的当前显示名和头像。看图片头像时设置 view=true，视觉模型会收到头像画面。',
    inputSchema: {
      'type': 'object',
      'properties': {
        'view': {'type': 'boolean'},
      },
      'additionalProperties': false,
    },
  );

  static const updateSpec = OxToolSpec(
    name: update,
    source: OxToolSource.builtin,
    policy: OxToolPolicy.ask,
    description: '修改自己的显示名或头像，未指定的资料保持不变。头像任选默认、表情、颜色或用户本轮附带的图片。',
    inputSchema: {
      'type': 'object',
      'properties': {
        'name': {'type': 'string', 'minLength': 1, 'maxLength': 80},
        'avatar': {
          'type': 'string',
          'description': 'default、emoji:🐈 或 color:#RRGGBB',
        },
        'image_index': {
          'type': 'integer',
          'minimum': 1,
          'description': '本轮用户图片的序号，从 1 开始。居中裁成方形，与 avatar 互斥。',
        },
      },
      'additionalProperties': false,
    },
  );

  static final _hex = RegExp(r'^#?(?:[a-fA-F0-9]{6}|[a-fA-F0-9]{8})$');
  static final _emoji = RegExp(
    r'[\p{Extended_Pictographic}\p{Regional_Indicator}\u20e3]',
    unicode: true,
  );
  static final _unsafe = RegExp(
    r'[\x00-\x1f\x7f/\\\u2028-\u202e\u2066-\u2069]',
  );
  static bool _isEmoji(String text) =>
      text.length <= 32 &&
      text.characters.length == 1 &&
      _emoji.hasMatch(text) &&
      !_unsafe.hasMatch(text);

  static String describe(OxAgentIdentity self, {bool imageOmitted = false}) {
    final name = self.name.trim();
    final spec = self.avatar.trim();
    final initial = name.isEmpty ? 'O' : name.characters.first.toUpperCase();
    final avatar = spec.startsWith('image:') && spec.length > 6
        ? '自定义图片'
        : spec.startsWith('emoji:') && _isEmoji(spec.substring(6))
        ? spec.substring(6)
        : spec.startsWith('color:') && _hex.hasMatch(spec.substring(6))
        ? '名字首字 $initial，底色 ${spec.substring(6)}'
        : '默认头像，名字首字 $initial';
    return jsonEncode({
      'name': name,
      'avatar': avatar,
      if (imageOmitted) 'note': '当前模型未启用视觉，未附头像画面。',
    });
  }

  static ({String? name, String? avatar, int? imageIndex}) parseUpdate(
    Map<String, dynamic> args,
  ) {
    if (args.isEmpty ||
        args.keys.any(
          (key) => !const {'name', 'avatar', 'image_index'}.contains(key),
        ) ||
        (args.containsKey('avatar') && args.containsKey('image_index'))) {
      throw const FormatException('请指定本人的名称或一种头像。');
    }
    String? name;
    if (args.containsKey('name')) {
      final value = args['name'];
      if (value is! String ||
          value.trim().isEmpty ||
          value.runes.length > 80 ||
          _unsafe.hasMatch(value)) {
        throw const FormatException('请使用 1 至 80 字的单行显示名。');
      }
      name = value.trim();
    }
    String? avatar;
    if (args.containsKey('avatar')) {
      final value = args['avatar'];
      if (value == 'default') {
        avatar = '';
      } else if (value is String &&
          ((value.startsWith('emoji:') && _isEmoji(value.substring(6))) ||
              (value.startsWith('color:') &&
                  _hex.hasMatch(value.substring(6))))) {
        avatar = value;
      } else {
        throw const FormatException('请选择默认头像、一个表情、颜色或本轮用户图片。');
      }
    }
    final index = args['image_index'];
    if (args.containsKey('image_index') && (index is! int || index < 1)) {
      throw const FormatException('用户图片的序号从 1 开始。');
    }
    return (name: name, avatar: avatar, imageIndex: index as int?);
  }

  static String previewUpdate(String input) {
    final data = jsonDecode(input);
    if (data is! Map<String, dynamic>) throw const FormatException();
    final change = parseUpdate(data);
    return [
      if (change.name != null) '名称改为「${change.name}」',
      if (change.avatar case final avatar?)
        if (avatar.isEmpty)
          '恢复默认头像'
        else if (avatar.startsWith('emoji:'))
          '头像改为 ${avatar.substring(6)}'
        else
          '头像底色改为 ${avatar.substring(6)}',
      if (change.imageIndex case final index?) '第 $index 张图居中作头像',
    ].join('\n');
  }

  static Future<Uint8List> _render(
    String path,
    void Function() checkCurrent, {
    int bytes = -1,
    String? expected,
  }) async {
    try {
      final data = BytesBuilder(copy: false);
      final digest = await readAttachmentDigest(
        path: path,
        expectedBytes: bytes,
        checkSize: (size) {
          if (size > 16 * 1024 * 1024) throw const FormatException();
        },
        onChunk: (chunk) {
          checkCurrent();
          data.add(chunk);
        },
      );
      if (expected != null && expected != digest) throw const FormatException();
      final image = await OxAvatarPhoto.decode(data.takeBytes());
      try {
        final size = ui.Size(image.width.toDouble(), image.height.toDouble());
        return await OxAvatarPhoto.render(
          image,
          OxAvatarPhoto.cropRect(size, size.center(ui.Offset.zero), 1),
        );
      } finally {
        image.dispose();
      }
    } catch (_) {
      checkCurrent();
      throw const OxToolExecutionError('图片不可读取或已变化，请重新选择图片。');
    }
  }

  static void bind(
    OxToolExecutor executor, {
    required OxToolRegistry registry,
    required String? statePath,
    required OxAgentIdentity? Function(String) current,
    required Future<bool> Function(
      String,
      OxAgentIdentity,
      OxAgentIdentity,
      void Function(),
    )
    save,
  }) {
    for (final tool in [read, update]) {
      executor.registerCancellableLocalHandler(tool, (
        args,
        owner,
        _,
        checkCurrent,
        call,
      ) async {
        final images = call?.identityImages;
        if (owner == null || call == null || call.workflow || images == null) {
          throw const OxToolExecutionError('请在本人的对话里使用资料工具。');
        }
        final self = current(owner.agentId);
        if (self == null) throw const OxToolExecutionError('本人的资料已不可用。');
        if (tool == read) {
          if (args.keys.any((key) => key != 'view')) {
            throw const OxToolExecutionError('只能读取本人的资料。');
          }
          if (args.containsKey('view') && args['view'] is! bool) {
            throw const OxToolExecutionError('view 应为布尔值。');
          }
          OxToolImage? photo;
          final avatar = self.avatar.trim();
          final viewImage = args['view'] == true &&
              avatar.startsWith('image:') && avatar.length > 6;
          if (viewImage && call.supportsToolImages) {
            final png = await _render(
              avatar.substring(6).trim(),
              checkCurrent,
            );
            checkCurrent();
            if (current(owner.agentId) != self) {
              throw const OxToolExecutionError('本人资料已变化，请重新查看。');
            }
            final grant = registry.byName(read);
            photo = OxToolImage(
              bytes: png,
              mime: 'image/png',
              stillAuthorized: () async =>
                  current(owner.agentId) == self &&
                  registry.byName(read)?.registration == grant?.registration &&
                  registry.byName(read)?.policy == grant?.policy &&
                  registry.denyReason(read) == null &&
                  executor.agentDenyReason?.call(read, owner) == null,
              traceSummary: '查看了自己的头像',
            );
          }
          return (
            text: describe(self, imageOmitted: viewImage && photo == null),
            memorySources: null,
            image: photo,
          );
        }
        final change = parseUpdate(args);
        final name = change.name ?? self.name;
        var choice = OxAvatarChoice(change.avatar ?? self.avatar);
        if (change.imageIndex case final index?) {
          if (index > images.length) {
            throw const OxToolExecutionError('本轮用户消息中没有这张图片。');
          }
          final file = images[index - 1];
          choice = OxAvatarChoice.photo(
            await _render(
              file.path,
              checkCurrent,
              bytes: file.bytes,
              expected: file.sha256,
            ),
          );
        }
        checkCurrent();
        try {
          final saved = await choice.commit(
            statePath,
            (spec) => save(owner.agentId, self, (
              name: name,
              avatar: spec,
            ), checkCurrent),
          );
          if (!saved) throw const FormatException();
        } catch (_) {
          checkCurrent();
          throw const OxToolExecutionError('本人资料已变化或未能保存，请重新查看。');
        }
        checkCurrent();
        final after = current(owner.agentId);
        if (after == null) throw const OxToolExecutionError('本人的资料已不可用。');
        return (text: describe(after), memorySources: null, image: null);
      });
    }
  }
}
