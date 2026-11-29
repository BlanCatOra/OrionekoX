import 'dart:convert';

import '../attachments/ox_workspace_documents.dart';
import '../attachments/ox_workspace_store.dart';
import '../harness/harness_digest.dart';
import 'ox_tool_registry.dart';

abstract final class OxWorkspacePublish {
  static const name = 'workspace_publish';

  static const spec = OxToolSpec(
    name: name,
    description:
        '将完整的 UTF-8 文档发布为工作区作品。成品会在当前回复和作品库显示。'
        '提交文件名和完整正文。可使用 Markdown、HTML、CSV 或其他文本格式。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.ask,
    inputSchema: {
      'type': 'object',
      'properties': {
        'name': {'type': 'string', 'description': '包含扩展名的文件名'},
        'content': {'type': 'string', 'description': '作品的完整 UTF-8 正文'},
      },
      'required': ['name', 'content'],
      'additionalProperties': false,
    },
  );

  static OxWorkspaceFile prepare(
    Map<String, dynamic> arguments, {
    required String agentId,
    required String sessionId,
    required String messageId,
    required String turnId,
    required String sourceMessageDigest,
    required String callId,
  }) {
    if ([
      agentId,
      sessionId,
      messageId,
      turnId,
      callId,
    ].any((id) => id.isEmpty)) {
      throw const FormatException('请在所属的对话中发布作品。');
    }
    final name = arguments['name'];
    final content = arguments['content'];
    if (arguments.length != 2 ||
        name is! String ||
        content is! String ||
        content.isEmpty) {
      throw const FormatException('请提供作品文件名和完整正文。');
    }
    OxWorkspaceDocuments.validateVersion(name, content, bom: false);
    final version = OxHarnessDigest.sha256Hex(content);
    return OxWorkspaceFile(
      path: name,
      sourceName: name,
      kind: OxWorkspaceFileKind.fromPath(name),
      origin: OxWorkspaceOrigin.agentModified,
      content: content,
      isArtifact: true,
      artifactSource: (
        agentId: agentId,
        sessionId: sessionId,
        messageId: messageId,
        digest: version,
      ),
      publication: OxWorkspacePublication(
        id: OxHarnessDigest.sha256Hex(
          jsonEncode([agentId, sessionId, turnId, sourceMessageDigest, callId]),
        ),
        // 时间由工作区在落盘时统一赋值。
        publishedAtMs: 0,
        versionDigest: version,
      ),
    );
  }
}
