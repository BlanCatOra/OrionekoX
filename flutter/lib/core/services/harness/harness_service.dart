import 'dart:io';

import 'harness_attachment.dart';
import 'harness_sessions.dart';
import 'harness_transport.dart';
import 'harness_types.dart';

/// Harness 服务的对外门面。
///
/// 聊天侧只需要一个入口：给连接配置、对话归属与本轮输入，拿回可取消的
/// 轮次句柄。会话游标、附件归属、事件解析与失败上报都在内部完成。
class OxHarnessService {
  OxHarnessService({
    OxHarnessConversationStore? store,
    OxHarnessTransport? transport,
    this.stagingDirectory,
  })  : _store = store ?? OxHarnessMemoryConversationStore(),
        _transport = transport ?? OxHarnessTransport();

  /// 用应用私有目录建立服务，会话记录落在 `<root>/oxharness/`。
  factory OxHarnessService.withRoot(Directory root, {Directory? staging}) {
    final harnessRoot =
        Directory('${root.path}${Platform.pathSeparator}oxharness');
    return OxHarnessService(
      store: OxHarnessFileConversationStore(harnessRoot),
      stagingDirectory: staging ??
          Directory(
            '${root.path}${Platform.pathSeparator}ox-harness-upload-staging',
          ),
    );
  }

  final OxHarnessConversationStore _store;
  final OxHarnessTransport _transport;

  /// 附件暂存目录；为空时附件上传会明确失败，不会静默跳过。
  final Directory? stagingDirectory;

  late final OxHarnessSessions _sessions = OxHarnessSessions(_store);

  /// 会话游标门面。
  OxHarnessSessions get sessions => _sessions;

  /// 探测连接能力。
  Future<OxHarnessHealthResult> health(OxHarnessConnectionConfig config) =>
      _transport.health(config);

  /// 读取当前对话的桥接会话标识。
  Future<String> bridgeOf(
    String owner,
    OxHarnessConnectionConfig config,
  ) async {
    final conversation = await _sessions.read(owner, config);
    return conversation.bridge;
  }

  /// 读取当前对话的原生会话标识。
  Future<String> nativeSessionOf(
    String owner,
    OxHarnessConnectionConfig config,
  ) async {
    final conversation = await _sessions.read(owner, config);
    return conversation.nativeSession;
  }

  /// 发起一轮请求。
  OxHarnessTurnHandle turn({
    required OxHarnessConnectionConfig config,
    required String owner,
    required String userId,
    required List<OxHarnessHistoryRow> rows,
    required OxHarnessTurnCallbacks callbacks,
    String system = '',
    Map<String, OxHarnessAttachment> attachments =
        const <String, OxHarnessAttachment>{},
  }) {
    return _transport.turn(
      config: config,
      sessions: _sessions,
      owner: owner,
      userId: userId,
      rows: rows,
      callbacks: callbacks,
      system: system,
      attachments: attachments,
      staging: stagingDirectory,
    );
  }

  /// 查询上下文。
  ///
  /// 上下文缓存按对话归属区分：同一连接下的两个对话不会互相覆盖。
  Future<OxHarnessContextResult> context(
    OxHarnessConnectionConfig config,
    String owner,
  ) async {
    final bridge = await bridgeOf(owner, config);
    return _transport.context(config, bridge, owner: owner);
  }

  /// 运行后端原生 compact。
  Future<String> compact(
    OxHarnessConnectionConfig config,
    String owner,
  ) async {
    final bridge = await bridgeOf(owner, config);
    return _transport.compact(config, bridge);
  }

  /// 该对话的后端是否建议压缩上下文。
  bool shouldCompact(OxHarnessConnectionConfig config, String owner) =>
      _transport.shouldCompact(config, owner: owner);

  /// 生成一条附件清单，供发送前核对归属。
  Future<OxHarnessAttachment> describeAttachment({
    required String owner,
    required String messageId,
    required String filePath,
    required String displayName,
    required String kind,
    String mime = '',
    String knownSha256 = '',
    int knownBytes = -1,
  }) =>
      OxHarnessAttachment.describe(
        owner: owner,
        messageId: messageId,
        filePath: filePath,
        displayName: displayName,
        kind: kind,
        mime: mime,
        knownSha256: knownSha256,
        knownBytes: knownBytes,
      );
}
