import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_character_card.dart';
import 'package:orionekox/core/services/backup/ox_backup_avatars.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';
import 'package:orionekox/core/widgets/ox_avatar.dart';

class OxCharacterCardFile {
  const OxCharacterCardFile(this.card, {this.avatar, this.cover});

  final OxCharacterCard card;
  final Uint8List? avatar, cover;
  static const maxBytes = 8 * 1024 * 1024;
  static const _signature = [137, 80, 78, 71, 13, 10, 26, 10];
  static const _coverName = 'card-cover.png';

  static Future<OxCharacterCardFile> read(Uint8List input) async {
    if (input.length > maxBytes) throw const FormatException('角色卡不能超过 8 MB');
    if (input.length < 8 || !listEquals(input.sublist(0, 8), _signature)) {
      return OxCharacterCardFile(OxCharacterCard.read(input));
    }
    final result = _scan(input);
    final payload = result.card;
    if (payload == null) throw const FormatException('这张 PNG 没有角色卡资料');
    final card = OxCharacterCard.read(payload);
    final image = await _image(result.pixels);
    try {
      final full = await _encode(image);
      if (image.width == image.height) {
        return OxCharacterCardFile(card, avatar: full);
      }
      final rect = OxAvatarPhoto.cropRect(
        ui.Size(image.width.toDouble(), image.height.toDouble()),
        ui.Offset(image.width / 2, image.height / 2),
        1,
      );
      return OxCharacterCardFile(
        card,
        avatar: await OxAvatarPhoto.render(image, rect),
        cover: full,
      );
    } finally {
      image.dispose();
    }
  }

  static ({Uint8List pixels, Uint8List? card}) _scan(Uint8List bytes) {
    const invalid = FormatException('角色卡 PNG 结构有误');
    if (bytes.length < 45 || !listEquals(bytes.sublist(0, 8), _signature)) {
      throw invalid;
    }
    final data = ByteData.sublistView(bytes);
    final plain = BytesBuilder(copy: false)..add(_signature);
    final cards = <String, String>{};
    var hasPixels = false;
    for (var at = 8; at + 12 <= bytes.length;) {
      final n = data.getUint32(at);
      final end = at + 8 + n;
      if (end + 4 > bytes.length ||
          getCrc32(Uint8List.sublistView(bytes, at + 4, end)) !=
              data.getUint32(end)) {
        throw invalid;
      }
      final type = ascii.decode(Uint8List.sublistView(bytes, at + 4, at + 8));
      if (at == 8) {
        if (type != 'IHDR' || n != 13) throw invalid;
        final w = data.getUint32(at + 8), h = data.getUint32(at + 12);
        if (w == 0 || h == 0 || w > 4096 || h > 4096 || w * h > 16000000) {
          throw const FormatException('角色卡图片超过可读取尺寸');
        }
      } else if (type == 'IHDR') {
        throw invalid;
      }
      if (type == 'IDAT') hasPixels = true;
      if (type == 'tEXt' || type == 'iTXt') {
        final bytesOfChunk = Uint8List.sublistView(bytes, at + 8, end);
        final zero = bytesOfChunk.indexOf(0);
        if (zero > 0 && zero <= 79) {
          final name = latin1
              .decode(bytesOfChunk.sublist(0, zero))
              .toLowerCase();
          if (name == 'chara' || name == 'ccv3') {
            var from = zero + 1;
            if (type == 'iTXt') {
              if (from + 2 > n ||
                  bytesOfChunk[from] != 0 ||
                  bytesOfChunk[from + 1] != 0) {
                throw const FormatException('角色卡 iTXt 需要使用未压缩文本');
              }
              from += 2;
              for (var i = 0; i < 2; i++) {
                final next = bytesOfChunk.indexOf(0, from);
                if (next < 0) throw invalid;
                from = next + 1;
              }
            }
            if (cards.containsKey(name)) {
              throw const FormatException('PNG 中存在重复的角色卡资料');
            }
            cards[name] = utf8.decode(
              Uint8List.sublistView(bytesOfChunk, from),
            );
          }
        }
      }
      if (const {
        'IHDR',
        'PLTE',
        'IDAT',
        'IEND',
        'tRNS',
        'sRGB',
        'gAMA',
        'cHRM',
      }.contains(type)) {
        plain.add(Uint8List.sublistView(bytes, at, end + 4));
      }
      at = end + 4;
      if (type == 'IEND') {
        if (n != 0 || at != bytes.length || !hasPixels) throw invalid;
        final value = cards['ccv3'] ?? cards['chara'];
        Uint8List? json;
        if (value != null) {
          final text = value.trim();
          json = text.startsWith('{') ? utf8.encode(text) : base64.decode(text);
        }
        return (pixels: plain.takeBytes(), card: json);
      }
    }
    throw invalid;
  }

  static Future<ui.Image> _image(Uint8List png) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(png);
    try {
      final desc = await ui.ImageDescriptor.encoded(buffer);
      try {
        final ratio = math.min(
          1.0,
          OxAvatarPhoto.maxOutputSide / math.max(desc.width, desc.height),
        );
        final codec = await desc.instantiateCodec(
          targetWidth: math.max(1, (ratio * desc.width).round()),
          targetHeight: math.max(1, (ratio * desc.height).round()),
        );
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } finally {
        desc.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  static Future<Uint8List> _encode(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw const FormatException('无法读取角色卡图像');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  static Future<Uint8List> _placeholder(OxAgentSummary agent) async {
    const side = 256;
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    final color = agent.avatar.startsWith('color:')
        ? OxAvatar.parseHexColor(agent.avatar.substring(6))
        : null;
    canvas.drawColor(color ?? const ui.Color(0xff535d6b), ui.BlendMode.src);
    final text = agent.avatar.startsWith('emoji:')
        ? agent.avatar.substring(6)
        : OxAvatar.extractInitial(agent.name);
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(textAlign: ui.TextAlign.center, fontSize: 92),
          )
          ..pushStyle(ui.TextStyle(color: const ui.Color(0xfffaf8f0)))
          ..addText(text);
    final word = builder.build()
      ..layout(const ui.ParagraphConstraints(width: 256));
    canvas.drawParagraph(word, ui.Offset(0, (side - word.height) / 2));
    word.dispose();
    final picture = rec.endRecording();
    try {
      final img = await picture.toImage(side, side);
      try {
        return await _encode(img);
      } finally {
        img.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  static Future<Uint8List> exportPng(
    OxCharacterCard card,
    OxAgentSummary agent,
    String? statePath,
  ) async {
    Uint8List? pixels = OxBackupAvatars(statePath)
        .readManagedAvatar(agent.avatar);
    if (pixels == null && agent.avatar.startsWith('image:')) {
      throw const FormatException('当前头像不可读取，请重新选择头像或导出 JSON');
    }
    if (pixels != null) {
      final full = File(
        '${File(agent.avatar.substring(6)).parent.path}/$_coverName',
      );
      if (await FileSystemEntity.type(full.path, followLinks: false) ==
              FileSystemEntityType.file &&
          await full.length() <= maxBytes) {
        final checked = _scan(await full.readAsBytes());
        pixels = checked.pixels;
      }
    }
    pixels ??= await _placeholder(agent);
    final frame = BytesBuilder(copy: false)
      ..add(Uint8List.sublistView(pixels, 0, 33));
    void addCard(String tag, Uint8List json) {
      final payload = latin1.encode('$tag\x00${base64.encode(json)}');
      final data =
          (BytesBuilder(copy: false)
                ..add(ascii.encode('tEXt'))
                ..add(payload))
              .takeBytes();
      frame
        ..add((ByteData(4)..setUint32(0, payload.length)).buffer.asUint8List())
        ..add(data)
        ..add((ByteData(4)..setUint32(0, getCrc32(data))).buffer.asUint8List());
    }

    addCard('chara', card.jsonBytes(asV2: true));
    if (card.v3) addCard('ccv3', card.jsonBytes());
    frame.add(Uint8List.sublistView(pixels, 33));
    final bytes = frame.takeBytes();
    if (bytes.length > maxBytes) throw const FormatException('导出的角色卡超过 8 MB');
    return bytes;
  }

  Future<bool> install(
    OxAppProviders providers,
    OxCharacterCard edited, {
    bool useCharacterBook = false,
    Set<int> pausedEntries = const {},
  }) async {
    if (providers.hasStoredAgent(card.sourceId)) return false;
    final book = useCharacterBook || pausedEntries.isNotEmpty
        ? edited.book
        : null;
    final choice = avatar != null
        ? OxAvatarChoice.photo(avatar!)
        : const OxAvatarChoice('');
    return choice.commit(providers.persistence?.filePath, (spec) async {
      if (cover case final full?) {
        await File('${File(spec.substring(6)).parent.path}/$_coverName')
            .writeAsBytes(full, flush: true);
      }
      return providers.addCharacterCardAgent(
        OxAgentSummary(
          id: card.sourceId,
          name: edited.field('name'),
          avatar: spec,
          systemPrompt: edited.localPrompt,
          characterCardJson: edited.sourceJson,
          characterBookEnabled: useCharacterBook && book?.canUse == true,
          pausedCharacterBookEntries: Set.unmodifiable({
            if (pausedEntries.isNotEmpty && book != null)
              for (final entry in book.entries)
                if (entry.inactiveReason == null &&
                    pausedEntries.contains(entry.index))
                  entry.index,
          }),
        ),
      );
    });
  }
}
