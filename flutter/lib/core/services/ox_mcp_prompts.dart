part of 'ox_mcp_process_service.dart';

typedef OxMcpPromptArgument = ({
  String name,
  String title,
  String description,
  bool required,
});

class OxMcpPrompt {
  const OxMcpPrompt(this.name, this.title, this.description, this.arguments);
  final String name, title, description;
  final List<OxMcpPromptArgument> arguments;

  factory OxMcpPrompt.fromMap(Map<String, dynamic> row) {
    final name = row['name'] as String;
    final raw = row['arguments'] ?? const [];
    if (raw is! List) throw const OxMcpProtocolException('模板参数列表格式无效');
    final names = <String>{};
    final args = <OxMcpPromptArgument>[];
    for (final field in raw) {
      if (field is! Map ||
          field['name'] is! String ||
          (field['name'] as String).trim().isEmpty ||
          !names.add(field['name'] as String) ||
          (field['required'] != null && field['required'] is! bool)) {
        throw const OxMcpProtocolException('模板参数名称或必填声明无效');
      }
      final key = field['name'] as String;
      args.add((
        name: key,
        title: _promptTitle(field, key),
        description: field['description'] is String
            ? field['description'] as String
            : '',
        required: field['required'] == true,
      ));
    }
    return OxMcpPrompt(
      name,
      _promptTitle(row, name),
      row['description'] is String ? row['description'] as String : '',
      args,
    );
  }
}

String _promptTitle(Map row, String fallback) =>
    row['title'] is String && (row['title'] as String).trim().isNotEmpty
    ? row['title'] as String
    : fallback;

class OxMcpPromptMessage {
  const OxMcpPromptMessage(this.role, this.kind, this.display, {this.text});
  final String role, kind, display;
  final String? text;

  factory OxMcpPromptMessage.fromMap(Object? row) {
    if (row is! Map ||
        (row['role'] != 'user' && row['role'] != 'assistant') ||
        row['content'] is! Map) {
      throw const OxMcpProtocolException('模板消息的角色或内容格式无效');
    }
    final role = row['role'] as String, block = row['content'] as Map;
    switch (block) {
      case {'type': 'text', 'text': final String text}:
        return OxMcpPromptMessage(role, '文本', text, text: text);
      case {
        'type': 'resource',
        'resource': {'uri': final String uri, 'text': final String text},
      }:
        return OxMcpPromptMessage(role, '内嵌文本', '$uri\n$text', text: text);
      case {
        'type': 'resource',
        'resource': {'uri': final String uri, 'blob': String()},
      }:
        return OxMcpPromptMessage(role, '内嵌文件', uri);
      case {
        'type': 'resource_link',
        'uri': final String uri,
        'name': final String name,
      }:
        return OxMcpPromptMessage(role, '资源链接', '$name\n$uri');
      case {
            'type': final String type,
            'data': String(),
            'mimeType': final String mime,
          }
          when type == 'image' || type == 'audio':
        return OxMcpPromptMessage(role, type == 'image' ? '图片' : '音频', mime);
      default:
        throw const OxMcpProtocolException('模板消息包含无法识别的内容');
    }
  }
}

class OxMcpPromptPreview {
  const OxMcpPromptPreview(this.description, this.messages);
  final String description;
  final List<OxMcpPromptMessage> messages;

  factory OxMcpPromptPreview.fromMap(Map<String, dynamic> data) {
    final raw = data['messages'];
    if (raw is! List) throw const OxMcpProtocolException('模板没有返回有效的消息列表');
    return OxMcpPromptPreview(
      data['description'] is String ? data['description'] as String : '',
      raw.map(OxMcpPromptMessage.fromMap).toList(),
    );
  }

  String get draftText => messages
      .where((m) => m.role == 'user')
      .map((m) => m.text)
      .whereType<String>()
      .where((text) => text.trim().isNotEmpty)
      .join('\n\n');
}
