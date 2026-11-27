part of 'ox_mcp_process_service.dart';

const _resourceTooLarge = '资源超过 64 KiB 预览上限';
const _resourcePreviewBytes = 64 * 1024;

class OxMcpResource {
  const OxMcpResource({
    required this.uri,
    required this.title,
    this.description = '',
    this.mimeType,
    this.size,
  });

  final String uri, title, description;
  final String? mimeType;
  final int? size;
  bool get exceedsPreviewLimit => (size ?? 0) > _resourcePreviewBytes;

  factory OxMcpResource.fromMap(Map<String, dynamic> row) {
    final size = row['size'];
    if (size != null && (size is! int || size < 0)) {
      throw const OxMcpProtocolException('资源大小无效');
    }
    return OxMcpResource(
      uri: row['uri'] as String,
      title:
          row['title'] is String && (row['title'] as String).trim().isNotEmpty
          ? row['title'] as String
          : row['name'] as String,
      description: row['description'] is String
          ? row['description'] as String
          : '',
      mimeType: row['mimeType'] is String ? row['mimeType'] as String : null,
      size: size as int?,
    );
  }
}

class OxMcpResourceContent {
  const OxMcpResourceContent(this.uri, this.mimeType, this.bytes, {this.text});
  final String uri;
  final String? mimeType, text;
  final int bytes;

  static final _base64 = RegExp(r'^[A-Za-z0-9+/]*={0,2}$');

  static List<OxMcpResourceContent> parse(Map<String, dynamic> data) {
    final raw = data['contents'];
    if (raw is! List) throw const OxMcpProtocolException('资源内容列表无效');
    final contents = <OxMcpResourceContent>[];
    var remaining = _resourcePreviewBytes;
    for (final part in raw) {
      if (part is! Map ||
          part['uri'] is! String ||
          (part['uri'] as String).trim().isEmpty ||
          (part['mimeType'] != null && part['mimeType'] is! String)) {
        throw const OxMcpProtocolException('资源内容格式无效');
      }
      final uri = part['uri'] as String, mime = part['mimeType'] as String?;
      final text = part['text'], blob = part['blob'];
      final int size;
      if (text is String && !part.containsKey('blob')) {
        if (text.length > remaining) {
          throw const OxMcpProtocolException(_resourceTooLarge);
        }
        size = utf8.encode(text).length;
      } else if (blob is String && !part.containsKey('text')) {
        if (blob.length > ((remaining + 2) ~/ 3) * 4) {
          throw const OxMcpProtocolException(_resourceTooLarge);
        }
        if (blob.length % 4 != 0 || !_base64.hasMatch(blob)) {
          throw const OxMcpProtocolException('二进制资源编码无效');
        }
        size =
            blob.length ~/ 4 * 3 -
            (blob.endsWith('==')
                ? 2
                : blob.endsWith('=')
                ? 1
                : 0);
      } else {
        throw const OxMcpProtocolException('资源内容缺少有效的文本或二进制数据');
      }
      if (size > remaining) {
        throw const OxMcpProtocolException(_resourceTooLarge);
      }
      remaining -= size;
      contents.add(
        OxMcpResourceContent(uri, mime, size, text: text as String?),
      );
    }
    return contents;
  }
}
