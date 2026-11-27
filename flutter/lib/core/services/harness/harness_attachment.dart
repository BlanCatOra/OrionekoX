import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'harness_digest.dart';
import 'harness_types.dart';

/// 在宿主需要这一行时，按消息中的原顺序提供附件。
typedef OxHarnessAttachmentsForRow = FutureOr<List<OxHarnessAttachment>> Function();

/// 一条附件的稳定输入清单。
///
/// 网络层只允许消费这里校验过的私有暂存副本：先核对归属、大小与摘要，
/// 再上传，避免工作区数据在上传途中被改动。
class OxHarnessAttachment {
  OxHarnessAttachment._({
    required this.messageId,
    required this.name,
    required this.mime,
    required this.kind,
    required this.sha256,
    required this.source,
    required this.id,
    required this.bytes,
    required this.file,
  });

  /// 图片上限，与原生实现一致。
  static const int imageLimit = 16 * 1024 * 1024;

  /// 普通文件上限，与原生实现一致。
  static const int fileLimit = 64 * 1024 * 1024;

  static const int countLimit = 8;
  static const int totalLimit = 128 * 1024 * 1024;
  static const int historyLimit = 1024;

  static void checkCount(int count) {
    if (count > countLimit) {
      throw OxHarnessException('每条消息最多可发送 $countLimit 个附件，请移除多余附件。');
    }
  }

  static void checkTurn(Iterable<({String kind, int bytes})> entries) {
    checkCount(entries.length);
    var total = 0;
    for (final file in entries) {
      final image = file.kind == 'image';
      final limit = image ? imageLimit : fileLimit;
      if (file.bytes <= 0) throw OxHarnessException('所选附件为空，请重新选择。');
      if (file.bytes > limit) {
        throw OxHarnessException(image ? '每张图片最大为 16 MiB。' : '每个文件最大为 64 MiB。');
      }
      total += file.bytes;
    }
    if (total > totalLimit) {
      throw OxHarnessException('本条消息的附件合计超过 128 MiB，请分次发送。');
    }
  }

  /// 附件所属消息标识。
  final String messageId;

  /// 显示名（已做安全化处理）。
  final String name;

  final String mime;

  /// `image` 或 `file`。
  final String kind;

  /// 内容摘要，64 位小写十六进制。
  final String sha256;

  /// 归属摘要：`hash(owner + "\0" + messageId)`。
  final String source;

  /// 清单标识：由摘要、格式、类型、名称与归属共同决定。
  final String id;

  final int bytes;

  /// 本地副本。
  final File file;

  /// 本地副本路径。
  String get path => file.path;

  /// 归属摘要计算方式，供调用方核对历史附件。
  static String sourceOf(String owner, String messageId) =>
      OxHarnessDigest.sha256Hex('$owner\u0000$messageId');

  /// 清单标识计算方式。
  static String idOf({
    required String sha256,
    required String mime,
    required String kind,
    required String name,
    required String source,
  }) =>
      OxHarnessDigest.sha256Hex(
        <String>[sha256, mime, kind, name, source].join('\u0000'),
      );

  /// 从一条已归属的本地文件生成清单。
  ///
  /// [knownSha256] 与 [knownBytes] 可由上层从持久记录带入，避免重复读盘；
  /// 缺失时按文件实际内容计算。
  static Future<OxHarnessAttachment> describe({
    required String owner,
    required String messageId,
    required String filePath,
    required String displayName,
    required String kind,
    String mime = '',
    String knownSha256 = '',
    int knownBytes = -1,
  }) async {
    if (owner.isEmpty) {
      throw OxHarnessException('附件缺少稳定的对话归属');
    }
    if (messageId.isEmpty) {
      throw OxHarnessException('附件缺少稳定的消息标识');
    }
    if (kind != 'image' && kind != 'file') {
      throw OxHarnessException('附件类型无效');
    }
    final file = File(filePath);
    if ((knownBytes < 0 || knownSha256.isEmpty) && !await file.exists()) {
      throw OxHarnessException('旧附件的本地副本已不存在');
    }
    final name = safeDisplayName(displayName.isEmpty
        ? file.uri.pathSegments.isEmpty
            ? '附件'
            : file.uri.pathSegments.last
        : displayName);
    if (utf8.encode(name).length > 4096) {
      throw OxHarnessException('附件名称过长，请另存为较短名称后重新选择');
    }
    final resolvedMime = mime.isEmpty ? _guessMime(name, kind) : mime;
    for (final unit in resolvedMime.codeUnits) {
      if (unit < 32 || unit > 126) {
        throw OxHarnessException('附件格式标识无效');
      }
    }
    if (resolvedMime.length > 120) {
      throw OxHarnessException('附件格式标识过长');
    }
    final limit = kind == 'image' ? imageLimit : fileLimit;
    final size = knownBytes >= 0 ? knownBytes : await file.length();
    if (size <= 0 || size > limit) {
      throw OxHarnessException('附件为空、不可读取或超过大小上限');
    }
    var digest = knownSha256;
    if (digest.isEmpty) {
      digest = await sha256OfFile(file, limit);
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
      throw OxHarnessException('附件校验记录无效');
    }
    final source = sourceOf(owner, messageId);
    return OxHarnessAttachment._(
      messageId: messageId,
      name: name,
      mime: resolvedMime,
      kind: kind,
      sha256: digest,
      source: source,
      id: idOf(
        sha256: digest,
        mime: resolvedMime,
        kind: kind,
        name: name,
        source: source,
      ),
      bytes: size,
      file: file,
    );
  }

  /// 校验这条附件确实属于本轮对话与消息。
  void verifyOwnership({required String owner, required String rowId}) {
    if (rowId != messageId) {
      throw OxHarnessException('附件消息的对话归属已改变，未继续发送');
    }
    if (source != sourceOf(owner, rowId)) {
      throw OxHarnessException('附件消息的对话归属已改变，未继续发送');
    }
  }

  /// 请求体里的引用形式。
  Map<String, dynamic> toReference() => <String, dynamic>{'id': id};

  /// 上传回执核对使用的清单。
  Map<String, dynamic> toManifest() => <String, dynamic>{
        'id': id,
        'sha256': sha256,
        'bytes': bytes,
        'source': source,
        'name': name,
        'mime': mime,
        'kind': kind,
      };

  /// 上传请求头里的名称编码。
  String get encodedName =>
      Uri.encodeQueryComponent(name).replaceAll('+', '%20');

  /// 复制到私有暂存目录并复核内容。
  ///
  /// 复制过程中同时计算摘要，任何字节变化都会在返回前被发现。
  Future<File> stage(Directory privateDirectory, {void Function()? checkCancelled}) async {
    if (!await file.exists()) {
      throw OxHarnessException('附件副本已不存在或位置已改变');
    }
    if (!await privateDirectory.exists()) {
      await privateDirectory.create(recursive: true);
    }
    final staged = await File(
      '${privateDirectory.path}${Platform.pathSeparator}'
      'ox-upload-$pid-${DateTime.now().microsecondsSinceEpoch}-$id.part',
    ).create(exclusive: true);
    var verified = false;
    try {
      final target = await staged.open(mode: FileMode.write);
      final digest = OxHarnessDigest.createIncremental();
      var total = 0;
      try {
        await for (final chunk in file.openRead()) {
          checkCancelled?.call();
          total += chunk.length;
          if (total > bytes) {
            throw OxHarnessException('原始附件已被修改，请重新选择发送');
          }
          digest.add(chunk);
          await target.writeFrom(chunk);
        }
      } finally {
        await target.close();
      }
      if (total != bytes || digest.hex != sha256) {
        throw OxHarnessException('原始附件已被修改，请重新选择发送');
      }
      verified = true;
      return staged;
    } finally {
      if (!verified) {
        if (await staged.exists()) await staged.delete();
      }
    }
  }

  /// 核对桥接返回的上传回执。
  ///
  /// 大小必须存在、是整数且与本地清单精确相等：缺失、null、字符串或浮点
  /// 截断都算回执不一致。回执是「这个附件确实按这份内容上传成功」的唯一
  /// 凭据，任何一项对不上都不能继续发送。
  static void verifyReceipt(
    Map<String, dynamic>? receipt,
    OxHarnessAttachment expected,
  ) {
    if (receipt == null) {
      throw OxHarnessException('桥接附件校验回执不一致，未继续发送');
    }
    final rawBytes = receipt['bytes'];
    final bytes = rawBytes is int ? rawBytes : null;
    if (bytes == null || bytes != expected.bytes) {
      throw OxHarnessException('桥接附件校验回执不一致，未继续发送');
    }
    if (receipt['id'] != expected.id ||
        receipt['sha256'] != expected.sha256 ||
        receipt['source'] != expected.source ||
        receipt['name'] != expected.name ||
        receipt['mime'] != expected.mime ||
        receipt['kind'] != expected.kind) {
      throw OxHarnessException('桥接附件校验回执不一致，未继续发送');
    }
  }

  /// 流式计算文件摘要，超过上限即失败。
  static Future<String> sha256OfFile(File file, int limit) async {
    var total = 0;
    final digest = OxHarnessDigest.createIncremental();
    await for (final chunk in file.openRead()) {
      total += chunk.length;
      if (total > limit) {
        throw OxHarnessException('附件超过验证大小上限');
      }
      digest.add(chunk);
    }
    if (total == 0) throw OxHarnessException('附件为空');
    return digest.hex;
  }

  /// 去掉控制字符与路径分隔符，保留可读名称。
  static String safeDisplayName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[\x00-\x1f/\\:*?"<>|]'), '_')
        .trim();
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') return '附件';
    return cleaned;
  }

  static String _guessMime(String name, String kind) {
    final lower = name.toLowerCase();
    if (kind == 'image') {
      if (lower.endsWith('.png')) return 'image/png';
      if (lower.endsWith('.webp')) return 'image/webp';
      if (lower.endsWith('.gif')) return 'image/gif';
      return 'image/jpeg';
    }
    return 'application/octet-stream';
  }
}
