import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ChangeNotifier, Listenable, VoidCallback;
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';

import 'harness_attachment.dart';
import 'harness_connection_code.dart';
import 'harness_continuations.dart';
import 'harness_digest.dart';
import 'harness_sessions.dart';
import 'harness_native_sessions.dart';
import 'harness_terminal.dart';
import 'harness_transport.dart';
import 'harness_types.dart';

part 'harness_gui_routes.dart';

/// 备用地址、移除状态及面板操作绑定的本机记录指纹。
typedef OxGuiBackupStatus = ({
  String endpoint,
  bool removalPending,
  String fingerprint,
});

/// Harness 服务的对外门面。
///
/// 聊天侧只需要一个入口：给连接配置、对话归属与本轮输入，拿回可取消的
/// 轮次句柄。会话游标、附件归属、事件解析与失败上报都在内部完成。
class OxHarnessService {
  OxHarnessService({
    OxHarnessConversationStore? store,
    OxHarnessTransport? transport,
    OxVaultClient? routeVault,
    Directory? guiBackupDirectory,
    this.stagingDirectory,
  })  : _store = store ?? OxHarnessMemoryConversationStore(),
        _transport = transport ?? OxHarnessTransport() {
    _sessions = OxHarnessSessions(_store, routeVault: routeVault);
    _guiRoutes = _GuiBackupRouter(
      _transport, routeVault ?? OxPlatformVaultClient(), guiBackupDirectory,
    );
  }

  /// 用应用私有目录建立服务，会话记录落在 `<root>/oxharness/`。
  factory OxHarnessService.withRoot(
    Directory root, {
    Directory? staging,
    OxHarnessTransport? transport,
    OxVaultClient? routeVault,
  }) {
    final harnessRoot =
        Directory('${root.path}${Platform.pathSeparator}oxharness');
    return OxHarnessService(
      store: OxHarnessFileConversationStore(harnessRoot),
      transport: transport,
      routeVault: routeVault,
      guiBackupDirectory: Directory('${harnessRoot.path}${Platform.pathSeparator}gui-backup'),
      stagingDirectory: staging ??
          Directory(
            '${root.path}${Platform.pathSeparator}ox-harness-upload-staging',
          ),
    );
  }

  /// 从持久化状态文件路径推出应用私有根，再建立服务。
  ///
  /// 状态文件位于 `<root>/orionekox_state.json`，因此取其父目录作为根：
  /// Android 上是原生 filesDir，桌面端是标准用户数据目录，测试可注入
  /// 隔离目录。路径解析失败时退回系统临时目录，服务仍可用但记录不跨重启。
  factory OxHarnessService.fromStatePath(
    String stateFilePath, {
    OxHarnessTransport? transport,
  }) {
    final trimmed = stateFilePath.trim();
    if (trimmed.isEmpty) {
      return OxHarnessService.withRoot(
        Directory.systemTemp,
        transport: transport,
      );
    }
    final file = File(trimmed);
    final root = file.parent;
    return OxHarnessService.withRoot(root, transport: transport);
  }

  final OxHarnessConversationStore _store;
  final OxHarnessTransport _transport;

  /// 向远端 Host 兑换独立设备凭据，保存由连接设置页处理。
  Future<({String id, String name, String token})> redeemPairing(
    String endpoint, {
    required String code,
    required String name,
    required OxHarnessCall call,
  }) => _transport.redeemPairing(endpoint, code: code, name: name, call: call);

  Future<OxNativeSessionPage> listNativeSessions(
    OxHarnessConnectionConfig config, {String cursor = '', String? cwd, required OxHarnessCall call}
  ) async {
    try {
      if (cursor.isEmpty) {
        final cap = await nativeSessionCapabilities(config, cwd: cwd, call: call);
        if (!cap.canBrowse) {
          throw OxHarnessException(oxNativeSessionNotice(cap.state, config));
        }
      } else if (!oxNativeHandle(cursor)) {
        throw const FormatException();
      }
      final raw = await _transport.nativeSessionRequest(config, 'list',
          {'cwd': ?cwd, if (cursor.isNotEmpty) 'cursor': cursor}, call: call);
      return oxParseNativePage(raw, config.harness);
    } on FormatException {
      throw OxHarnessException('主机返回的会话列表无效。');
    }
  }

  Future<({bool canBrowse, String? state})> nativeSessionCapabilities(
    OxHarnessConnectionConfig config, {
    String? cwd,
    required OxHarnessCall call,
  }) async {
    final cap = await _transport.nativeSessionRequest(
      config,
      'capabilities',
      {'cwd': ?cwd},
      call: call,
    );
    final state = cap['state'];
    return (
      canBrowse: cap['backend'] == config.harness &&
          state == 'available' && cap['list'] == true && cap['load'] == true,
      state: state is String ? state : null,
    );
  }

  Future<OxNativeSessionPreview> previewNativeSession(OxHarnessConnectionConfig config,
      OxNativeSessionEntry entry, {required String cwd, required String agentId, required OxHarnessCall call}) async {
    final data = await _transport.nativeSessionRequest(config, 'preview', {'cwd': cwd, 'selection': entry.selection}, call: call);
    try {
      return oxParseNativePreview(data, config: config, cwd: cwd, agentId: agentId, entry: entry);
    } on FormatException {
      throw OxHarnessException('主机返回的预览与所选会话不符。');
    }
  }

  Future<({OxNativeSessionPreview preview, OxHarnessConversation record})> readBoundNativeHistory(
    OxHarnessConnectionConfig config, {
    required String owner,
    required String agentId,
    required String bridge,
    required String native,
    required String cwd,
    required OxHarnessCall call,
  }) async {
    final record = await _sessions.read(owner, config);
    if (!record.nativeAdopted || !record.hasTerminalSettings(config, agentId) ||
        record.bridge != bridge || record.nativeSession != native) {
      throw OxHarnessException('本机保存的原会话绑定已改变。');
    }
    final settings = await _transport.readBoundSettings(config, record, call: call);
    if (settings.receipt != record.terminalReceipt || settings.info.cwd != cwd) {
      throw OxHarnessException('原 CLI 会话的绑定已改变。');
    }
    final entry = await _findNativeSession(config, cwd: cwd, native: native, call: call);
    final preview = await previewNativeSession(config, entry, cwd: cwd, agentId: agentId, call: call);
    if (preview.browseOnly) {
      throw OxHarnessException('历史超过 512 条，无法同步。可继续聊天或浏览 CLI 会话。');
    }
    return (preview: preview, record: record);
  }

  Future<OxNativeSessionEntry> _findNativeSession(
    OxHarnessConnectionConfig config, {
    required String cwd,
    required String native,
    required OxHarnessCall call,
  }) async {
    var cursor = '';
    final seenCursors = <String>{};
    final deadline = Stopwatch()..start();
    do {
      call.throwIfCancelled();
      if (!seenCursors.add(cursor) || deadline.elapsed > const Duration(minutes: 2)) {
        throw OxHarnessException('未能在 CLI 会话列表中定位这条对话，请稍后重试。');
      }
      final page = await listNativeSessions(config, cwd: cwd, cursor: cursor, call: call);
      if (page.cwd != cwd) throw OxHarnessException('主机返回了另一个工作目录的会话列表。');
      final entry = page.entries.where((row) => row.id == native).firstOrNull;
      if (entry != null) return entry;
      cursor = page.nextCursor;
    } while (cursor.isNotEmpty);
    throw OxHarnessException('这个工作目录中已找不到原先接入的 CLI 会话。');
  }

  Future<OxHarnessTerminalSettings> adoptNativeSession(OxHarnessConnectionConfig config,
      OxNativeSessionPreview preview, {required String agentId, required OxHarnessCall call}) async {
    if (preview.browseOnly) throw OxHarnessException('历史超过 512 条，仅供阅读。');
    if (!preview.canAdopt || oxReadOnlyNativeClis.contains(config.harness)) throw OxHarnessException('这条 CLI 会话可阅读或导入聊天副本。');
    if (!preview.belongsTo(agentId, config)) throw OxHarnessException('连接已改变，请重新预览。');
    final data = await _transport.nativeSessionRequest(config, 'adopt',
        {'cwd': preview.cwd, 'selection': preview.entry.selection, 'receipt': preview.receipt}, call: call);
    final row = data['session'];
    if (row is! Map<String, dynamic> || row['native_session'] != preview.entry.id ||
        row['cwd'] != preview.cwd || row['model'] is! String ||
        row['session_id'] is! String || !RegExp(r'^oxs_[a-f0-9]{16}$').hasMatch(row['session_id'])) {
      throw OxHarnessException('主机返回了其他 CLI 会话，请重新预览。');
    }
    if (config.harness == 'opencode' && row['model'] != preview.model) {
      throw OxHarnessException('OpenCode 原会话的模型已更改，请重新预览。');
    }
    return OxHarnessTerminalSettings.fromNative(config, OxHarnessSessionInfo.fromJson(row));
  }

  Future<OxWatchCode> issueWatch(OxHarnessConnectionConfig config, OxHarnessReplay replay) =>
      _transport.issueWatch(config, replay);

  Future<void> revokeWatch(OxHarnessConnectionConfig config, OxHarnessReplay replay) =>
      _transport.revokeWatch(config, replay);

  Future<void> readWatch(
    OxHarnessConnectionConfig config, {
    required String code,
    required int after,
    required OxHarnessCall call,
    required void Function() onConnected,
    required void Function(OxWatchEvent) onEvent,
  }) => _transport.readWatch(
    config, code: code, after: after, call: call,
    onConnected: onConnected, onEvent: onEvent,
  );

  Future<OxGuiShare?> shareGuiConversation(
    OxHarnessConnectionConfig config,
    String owner, {
    required String expectedNative,
    required String? title,
    required OxHarnessCall call,
    List<OxGuiRecentMessage> recentMessages = const [],
  }) async {
    final record = await _sessions.read(owner, config);
    call.throwIfCancelled();
    if (record.nativeSession != expectedNative || expectedNative.isEmpty) {
      throw const OxHarnessException('原主机会话已变更，请回到聊天核对。');
    }
    return _transport.publishGuiShare(
      config, bridge: record.bridge, nativeSession: expectedNative, title: title, call: call,
      recentMessages: recentMessages,
    );
  }

  Future<OxGuiShareStatus?> readGuiShareStatus(
    OxHarnessConnectionConfig config,
    String owner, {
    required String expectedNative,
    required OxHarnessCall call,
  }) async {
    if (!config.usesDesktop || expectedNative.isEmpty) return null;
    final record = await _sessions.read(owner, config);
    call.throwIfCancelled();
    if (record.nativeSession != expectedNative) return null;
    final bridge = record.bridge;
    final status = await _transport.readGuiShareStatus(
      config,
      bridge: bridge,
      nativeSession: expectedNative,
      call: call,
    );
    if (status == null) return null;
    final current = await _sessions.read(owner, config);
    call.throwIfCancelled();
    return current.bridge == bridge && current.nativeSession == expectedNative
        ? status
        : null;
  }

  Future<List<OxGuiShare>> listGuiShares(
    OxHarnessConnectionConfig config, {required OxHarnessCall call}
  ) => _guiRoutes.read(config, call,
      (route, _, _) => _transport.listGuiShares(route, call: call));

  Listenable get guiBackupRouteChanges => _guiRoutes;

  Future<OxGuiBackupStatus?> guiBackupStatus(OxHarnessConnectionConfig source) =>
      _guiRoutes.status(source);

  Future<String?> guiBackupEndpoint(OxHarnessConnectionConfig source) async {
    final status = await guiBackupStatus(source);
    return status == null || status.removalPending ? null : status.endpoint;
  }

  String? activeGuiBackupEndpoint(OxHarnessConnectionConfig source) =>
      _guiRoutes.activeEndpoint(source);

  Future<void> pairGuiBackup(OxHarnessConnectionConfig source, {
    required String endpoint,
    required String code,
    required String name,
    required bool Function() stillCurrent,
    required OxHarnessCall call,
  }) => _guiRoutes.pair(source, endpoint: endpoint, code: code, name: name,
      stillCurrent: stillCurrent, call: call);

  Future<void> removeGuiBackup(
    OxHarnessConnectionConfig source, {
    String? expectedFingerprint,
    required bool Function() stillCurrent,
    required OxHarnessCall call,
  }) => _guiRoutes.remove(
    source,
    expectedFingerprint: expectedFingerprint,
    stillCurrent: stillCurrent,
    call: call,
  );

  Future<OxGuiHistoryPage> readGuiHistory(
    OxHarnessConnectionConfig config, OxGuiShare share, {
    required int after, required OxHarnessCall call,
  }) => _guiRoutes.read(config, call, (route, _, _) =>
      _transport.readGuiHistory(route, share, after: after, call: call));

  Future<OxGuiActivitySnapshot> readGuiActivity(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    String? known,
    Duration wait = Duration.zero,
    OxHarnessCall? call,
  }) {
    final request = call ?? OxHarnessCall();
    return _guiRoutes.read(config, request, (route, switched, _) =>
        _transport.readGuiActivity(route, share,
          known: switched ? null : known,
          wait: switched ? Duration.zero : wait,
          call: request));
  }

  Future<String> continueGuiShare(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required int after,
    required String turnId,
    required String text,
    required OxHarnessCall call,
    required void Function(String) onText,
    void Function(OxHarnessEvent)? onEvent,
    OxHarnessAttachment? attachment,
  }) => _guiRoutes.write(config, call, (route) => _transport.continueGuiShare(
    route,
    share,
    after: after,
    turnId: turnId,
    text: text,
    call: call,
    onText: onText,
    onEvent: onEvent,
    attachment: attachment,
    staging: stagingDirectory,
  ));

  Future<String> replayGuiShare(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required String turnId,
    required OxHarnessCall call,
    required void Function(String) onText,
    void Function(OxHarnessEvent)? onEvent,
    void Function()? onReady,
  }) {
    var opened = false;
    return _guiRoutes.read(config, call,
      (route, _, ready) => _transport.replayGuiShare(route, share,
        turnId: turnId, call: call, onText: onText, onEvent: onEvent,
        onReady: () {
          opened = true;
          ready();
          onReady?.call();
        }),
      canSwitch: () => !opened,
    );
  }

  Future<OxGuiAttachmentCopy> openGuiAttachment(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required OxHarnessContinuation turn,
    required OxHarnessCall call,
  }) async {
    final staging = stagingDirectory;
    if (staging == null) {
      throw const OxHarnessException('本机附件暂存目录未就绪。');
    }
    return _guiRoutes.read(
      config,
      call,
      (route, _, ready) => _transport.openGuiAttachment(
        route,
        share,
        turn: turn,
        call: call,
        staging: staging,
        onReady: ready,
      ),
    );
  }

  Future<void> decideGuiPermission(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required String turnId,
    required String approvalId,
    required bool allow,
    required OxHarnessCall call,
  }) => _guiRoutes.write(config, call, (route) => _transport.decideGuiPermission(
    route,
    share,
    turnId: turnId,
    approvalId: approvalId,
    allow: allow,
    call: call,
  ));

  Future<void> decidePermission(
    OxHarnessConnectionConfig config, {
    required String sessionId,
    required String approvalId,
    required bool allow,
  }) => _transport.decidePermission(
    config,
    sessionId: sessionId,
    approvalId: approvalId,
    allow: allow,
  );

  /// 附件暂存目录；为空时附件上传会明确失败，不会静默跳过。
  final Directory? stagingDirectory;

  late final OxHarnessSessions _sessions;
  late final _GuiBackupRouter _guiRoutes;

  /// 会话游标门面。
  OxHarnessSessions get sessions => _sessions;

  /// 会话记录存储，供诊断与测试直接读写游标。
  OxHarnessConversationStore get store => _store;

  /// 最近一次探测结果，按连接指纹存放。
  final Map<String, OxHarnessCapability> _capabilities =
      <String, OxHarnessCapability>{};

  final _pendingHealth = <String, Future<OxHarnessHealthResult>>{};

  Future<Map<String, String>?> modelCatalog(
    OxHarnessConnectionConfig config, {
    required OxHarnessCall call,
  }) => _transport.modelCatalog(config, call: call);

  Future<List<String>?> workspaces(
    OxHarnessConnectionConfig config, {
    required OxHarnessCall call,
  }) => _transport.workspaces(config, call: call);

  Future<List<String>?> installedBackends(
    OxHarnessConnectionConfig config, {
    OxHarnessCall? call,
  }) => _transport.installedBackends(config, call: call);

  Future<OxHarnessBackendDiscovery?> discoverBackends(
    OxHarnessConnectionConfig config, {
    OxHarnessCall? call,
  }) => _transport.discoverBackends(config, call: call);

  /// 返回当前连接正在进行的健康检查，供连接页随草稿切换。
  Future<OxHarnessHealthResult>? pendingHealth(OxHarnessConnectionConfig config) =>
      _pendingHealth[config.memoryBinding];

  /// 读取某次连接已探测到的能力；没探测过返回未探测状态。
  OxHarnessCapability capabilityOf(OxHarnessConnectionConfig config) {
    if (!config.isConfigured) {
      return OxHarnessCapability.unconfigured(config.harness);
    }
    return _capabilities[config.memoryBinding] ??
        OxHarnessCapability.unprobed(config.harness);
  }

  /// 探测连接能力。
  ///
  /// 结果按连接指纹存放：配置改变后指纹随之改变，旧探测结果自然不再被
  /// 读到。同一指纹上的并发探测只有最后发起的那次能写入，先发后到的
  /// 慢探测不会覆盖新结果。
  Future<OxHarnessHealthResult> health(OxHarnessConnectionConfig config) async {
    final key = config.memoryBinding;
    final request = _transport.health(config);
    _pendingHealth[key] = request;
    try {
      final result = await request;
      if (identical(_pendingHealth[key], request)) {
        _capabilities[key] = result.capability;
      }
      return result;
    } catch (error) {
      if (identical(_pendingHealth[key], request)) {
        _capabilities[key] = OxHarnessCapability.failed(config.harness, '$error');
      }
      rethrow;
    } finally {
      if (identical(_pendingHealth[key], request)) _pendingHealth.remove(key);
    }
  }

  /// 丢弃某次连接的探测结果，用于配置被清空或显式重置。
  void forgetCapability(OxHarnessConnectionConfig config) {
    _capabilities.remove(config.memoryBinding);
    _pendingHealth.remove(config.memoryBinding);
  }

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

  Future<OxHarnessContinuationPage> readContinuations(
    OxHarnessConnectionConfig config,
    String owner, {
    required String expectedNative,
    OxHarnessCall? call,
  }) => _readContinuations(config, owner, expectedNative: expectedNative, call: call);

  Future<OxHarnessContinuationPage> readContinuationHistory(
    OxHarnessConnectionConfig config,
    String owner, {
    required String expectedNative,
    required int after,
    OxHarnessCall? call,
  }) => _readContinuations(
    config, owner, expectedNative: expectedNative, call: call, historyAfter: after,
  );

  Future<OxHarnessContinuationPage> _readContinuations(
    OxHarnessConnectionConfig config,
    String owner, {
    required String expectedNative,
    OxHarnessCall? call,
    int? historyAfter,
  }) async {
    try {
      call?.throwIfCancelled();
      final record = await _sessions.read(owner, config);
      final bridge = record.bridge, initialCursor = record.continuationAfter;
      final after = historyAfter ?? initialCursor;
      if (historyAfter != null && (config.pairedDeviceToken == null || after < 0)) {
        throw OxHarnessException('请从已配对的原对话读取保留记录。');
      }
      if (owner.isEmpty ||
          !config.isConfigured ||
          expectedNative.trim().isEmpty ||
          expectedNative != record.nativeSession ||
          bridge.length != 20 ||
          !RegExp(r'^oxs_[a-f0-9]{16}$').hasMatch(bridge)) {
        throw OxHarnessException('当前对话没有匹配的电脑会话。');
      }
      OxHarnessTerminalSettings? terminal;
      if (OxHarnessTerminalPreview.isTerminalOwner(owner)) {
        if (!record.hasTerminalSettings(config, record.terminalAgent)) throw OxHarnessException('电脑会话绑定已改变。');
        terminal = await _transport.readBoundSettings(config, record, call: call);
        if (record.terminalReceipt != terminal.receipt) throw OxHarnessException('电脑会话设置已改变。');
      }
      final page = await _transport.readContinuationPage(
        config,
        owner,
        bridge: bridge,
        nativeSession: expectedNative,
        after: after,
        call: call,
        terminal: terminal,
      );
      final current = await _sessions.read(owner, config);
      call?.throwIfCancelled();
      if (current.bridge != bridge ||
          current.nativeSession != expectedNative ||
          (historyAfter == null && current.continuationAfter != initialCursor)) {
        throw OxHarnessException('电脑接续记录已更新，请重新读取。');
      }
      return page;
    } on FormatException {
      throw OxHarnessException('主机返回的电脑接续记录格式无效。');
    } on TypeError {
      throw OxHarnessException('主机返回的电脑会话字段无效。');
    } on TimeoutException {
      throw OxHarnessException('读取电脑接续记录超时，请重试。');
    } on IOException {
      throw OxHarnessException('无法读取电脑会话，请检查主机连接。');
    }
  }

  Future<void> acknowledgeContinuations(
    OxHarnessConnectionConfig config,
    String owner, {
    required OxHarnessContinuationPage page,
    required Map<String, String> rows,
  }) =>
      _sessions.acknowledgeContinuations(config, owner, page: page, rows: rows);

  Future<void> readLocalHandoffReply(
    OxHarnessConnectionConfig config,
    String owner,
    OxHarnessContinuationPage page, {
    required int after,
    required OxHarnessCall call,
    required void Function() onConnected,
    required void Function(OxWatchEvent) onEvent,
  }) async {
    final turn = page.turns.lastOrNull;
    if (!config.usesDesktop || !page.belongsTo(owner, config.memoryBinding) ||
        turn == null || turn.isTerminal) {
      throw const OxWatchException('当前对话没有可观看的手机轮次。');
    }
    final record = await _sessions.read(owner, config);
    call.throwIfCancelled();
    if (record.bridge != page.bridge || record.nativeSession != page.nativeSession) {
      throw const OxWatchException('原主机会话已变更。');
    }
    await _transport.readLocalHandoffReply(
      config, bridge: page.bridge, native: page.nativeSession, turn: turn.turnId,
      after: after, call: call, onConnected: onConnected, onEvent: onEvent,
    );
  }

  Future<OxHarnessTerminalPreview> previewTerminalSession(
    OxHarnessConnectionConfig config,
    String bridge, {
    required String agentId,
    OxHarnessCall? call,
  }) async {
    bridge = bridge.trim();
    final owner = OxHarnessTerminalPreview.ownerFor(config, bridge);
    if (agentId.trim().isEmpty) throw OxHarnessException('请选择已配置远端 Host 的 Agent。');
    try {
      final settings = await _transport.readTerminalSettings(config, bridge, call: call);
      final page = await _transport.readContinuationPage(config, owner, bridge: bridge,
        nativeSession: settings.info.nativeSession, after: 0, call: call, terminal: settings);
      call?.throwIfCancelled();
      if (!page.supportsSync) throw OxHarnessException('主机不支持接收终端记录，请更新 Host。');
      if (page.turns.isEmpty) {
        throw OxHarnessException(page.hasGap ? '电脑已交回的轮次均已过期。' : '电脑尚无可接收的 --sync 轮次。');
      }
      return OxHarnessTerminalPreview(settings, page, agentId, config);
    } on FormatException {
      throw OxHarnessException('主机返回的电脑会话格式无效。');
    } on TypeError {
      throw OxHarnessException('主机返回的电脑会话字段无效。');
    } on TimeoutException {
      throw OxHarnessException('读取电脑会话超时，请重试。');
    } on IOException {
      throw OxHarnessException('无法读取电脑会话，请检查主机连接。');
    }
  }

  Future<OxHarnessContinuationPage> bindTerminalSession(
    OxHarnessConnectionConfig config, {
    required String owner,
    required String agentId,
    required OxHarnessTerminalPreview preview,
    required bool Function() isTargetEmptyAndCurrent,
    OxHarnessCall? call,
  }) async {
    bool current() => !(call?.isCancelled ?? false) && isTargetEmptyAndCurrent();
    call?.throwIfCancelled();
    if (!preview.belongsTo(agentId, config) || preview.suggestedOwner != owner || !current()) {
      throw OxHarnessException('目标对话或所选 Agent 已改变，请重新预览。');
    }
    final fresh = await previewTerminalSession(config, preview.bridge, agentId: agentId, call: call);
    if (fresh.settings.receipt != preview.settings.receipt ||
        fresh.settings.info.continuityKey != preview.settings.info.continuityKey ||
        fresh.nativeSession != preview.nativeSession) {
      throw OxHarnessException('原生会话或电脑设置已改变，请重新预览。');
    }
    final before = preview.page, now = fresh.page;
    if (before.retainedAfter != now.retainedAfter || now.turns.length < before.turns.length ||
        before.turns.asMap().entries.any((entry) {
          final old = entry.value, next = now.turns[entry.key];
          return old.seq != next.seq || old.turnId != next.turnId || old.createdAtMs != next.createdAtMs ||
              old.userText != next.userText || (old.isTerminal && (old.status != next.status ||
              old.assistantText != next.assistantText || old.finishedAtMs != next.finishedAtMs));
        })) {
      throw OxHarnessException('预览中的电脑记录已变更或过期，请重新预览。');
    }
    await _sessions.bindTerminal(config, fresh, stillEmpty: current);
    call?.throwIfCancelled();
    return fresh.page;
  }

  Future<void> rememberTerminalHost(
    OxHarnessConnectionConfig config, {
    required String owner,
    required String agentId,
    required OxHarnessCall call,
  }) async {
    final record = await _sessions.read(owner, config);
    if (!record.hasTerminalSettings(config, agentId)) {
      throw OxHarnessException('请先恢复接入时的主机连接。');
    }
    if (record.terminalHostKey.isNotEmpty && record.terminalCredentials.isNotEmpty) return;
    final settings = await _transport.readBoundSettings(config, record, call: call);
    call.throwIfCancelled();
    await _sessions.rememberTerminalHost(owner, config, agentId: agentId, settings: settings);
  }

  Future<void> verifyTerminalEndpoint(
    OxHarnessConnectionConfig source,
    OxHarnessConnectionConfig candidate, {
    required String owner,
    required String agentId,
    required OxHarnessCall call,
  }) async {
    final record = await _sessions.read(owner, source);
    if (candidate.harness != source.harness || !record.hasTerminalSettings(source, agentId)) {
      throw OxHarnessException('请沿用原电脑会话的 CLI 和 Agent。');
    }
    await _transport.verifyTerminalHost(candidate, record.requireReconnectionHost(candidate), call: call);
  }

  Future<String?> terminalReplayRouteEndpoint(
    OxHarnessConnectionConfig source, {required String owner, required String agentId}
  ) async {
    final record = await _sessions.read(owner, source);
    if (source.usesManagedHost || !record.hasTerminalSettings(source, agentId)) {
      throw const OxHarnessException('原电脑会话绑定已改变。请核对主连接后重新设置备用连接。');
    }
    return record.terminalReplayRoute?.endpoint;
  }

  Future<({String id, String name, String token})> pairTerminalReplayRoute(
    OxHarnessConnectionConfig source, {
    required String owner,
    required String agentId,
    required String cwd,
    required String model,
    required String endpoint,
    required String code,
    required String name,
    required bool Function() stillCurrent,
    required OxHarnessCall call,
  }) async {
    final address = oxHarnessPairedRouteEndpoint(endpoint);
    if (address == null) {
      throw const OxHarnessException('请输入备用连接的局域网 IP 或 HTTPS 地址。');
    }
    if (address == oxHarnessPairedRouteEndpoint(source.endpoint)) {
      throw const OxHarnessException('此地址已经用作主连接。请输入电脑上的另一条共享地址。');
    }
    if (source.usesManagedHost || !stillCurrent()) {
      throw const OxHarnessException('原电脑会话已改变。请重新打开连接设置。');
    }
    try {
      await rememberTerminalHost(source, owner: owner, agentId: agentId, call: call);
      call.throwIfCancelled();
      if (!stillCurrent()) throw const OxHarnessException('原电脑会话已改变。请重新打开连接设置。');
      final receipt = await redeemPairing(address, code: code, name: name, call: call);
      final candidate = source.copyWith(
        endpoint: address, token: receipt.token, authType: 'bearer', headerName: '',
        keyPool: const [], customHeaders: const {},
      );
      await _sessions.saveTerminalReplayRoute(owner, source,
        agentId: agentId, endpoint: address, token: receipt.token, cwd: cwd, model: model,
        current: () => !call.isCancelled && stillCurrent(),
        verify: (record) => _transport.verifyTerminalReplayRoute(
          candidate, record, cwd: cwd, model: model, call: call,
        ),
      );
      return receipt;
    } on FileSystemException {
      throw const OxHarnessException('无法保存备用连接。请检查本机存储后重试。');
    } on TlsException {
      throw const OxHarnessException('无法核验备用连接的 HTTPS 证书。请核对共享地址。');
    } on IOException {
      throw const OxHarnessException('无法核验电脑连接。请检查共享地址和网络后重试。');
    } on TimeoutException {
      throw const OxHarnessException('核验备用连接超时。请检查网络后重试。');
    } on FormatException {
      throw const OxHarnessException('备用连接返回的核验信息无效。请核对电脑的共享地址。');
    }
  }

  Future<void> removeTerminalReplayRoute(
    OxHarnessConnectionConfig source, {
    required String owner,
    required String agentId,
    required bool Function() stillCurrent,
  }) => _sessions.removeTerminalReplayRoute(owner, source, agentId: agentId, current: stillCurrent);

  Future<void> reconnectTerminalSession(
    OxHarnessConnectionConfig config, {
    required String owner,
    required String agentId,
    required String oldConnection,
    required String bridge,
    required String native,
    required String cwd,
    required String model,
    required bool nativeAdopted,
    required List<OxHarnessHistoryRow> historyRows,
    required OxHarnessReplay? replay,
    required bool Function() stillCurrent,
    required void Function(OxHarnessReplay? rebound) commit,
    required OxHarnessCall call,
  }) async {
    try {
      await _sessions.reconnectTerminal(config,
        owner: owner,
        agentId: agentId,
        oldConnection: oldConnection,
        bridge: bridge,
        native: native,
        nativeAdopted: nativeAdopted,
        historyRows: historyRows,
        replay: replay,
        stillCurrent: () => !call.isCancelled && stillCurrent(),
        commit: commit,
        verify: (previous, resuming) async {
          await _transport.verifyTerminalHost(config, previous.requireReconnectionHost(config), call: call);
          call.throwIfCancelled();
          if (!stillCurrent()) throw OxHarnessException('所选连接已改变，请重新核验。');
          final settings = await _transport.readBoundSettings(
            config, previous, call: call, endpointVerified: true,
          );
          final info = settings.info;
          if (settings.receipt != previous.terminalReceipt ||
              info.sessionId != bridge ||
              info.nativeSession != native ||
              info.cwd != cwd ||
              info.model != model ||
              info.nativeAdopted != nativeAdopted) {
            throw OxHarnessException('新地址未确认原项目和原生会话。');
          }
          if (!resuming && info.terminalSettings?['busy'] == true) {
            throw OxHarnessException('电脑仍在处理原会话，请在本轮结束后接续。');
          }
          if (nativeAdopted) {
            if (config.cwd.trim().isNotEmpty && config.cwd.trim() != cwd) {
              throw OxHarnessException('所选 Agent 的工作目录与原会话不同。');
            }
            if (!resuming) {
              await _findNativeSession(config, cwd: cwd, native: native, call: call);
            }
          }
        },
      );
    } on FormatException {
      throw OxHarnessException('主机返回的身份或会话记录无效。');
    } on TypeError {
      throw OxHarnessException('主机返回的身份或会话字段无效。');
    } on HandshakeException {
      throw OxHarnessException('无法建立 HTTPS 连接，请核对主机地址和证书。');
    } on TimeoutException {
      throw OxHarnessException('核验电脑会话超时，请重试。');
    } on IOException {
      throw OxHarnessException('无法核验电脑会话，请检查主机连接。');
    }
  }

  /// 发起一轮请求。
  OxHarnessTurnHandle turn({
    required OxHarnessConnectionConfig config,
    required String owner,
    required String userId,
    required List<OxHarnessHistoryRow> rows,
    required OxHarnessTurnCallbacks callbacks,
    String system = '',
    String? systemTemplate,
    Map<String, OxHarnessAttachmentsForRow> attachments =
        const <String, OxHarnessAttachmentsForRow>{},
  }) {
    final handle = _transport.turn(
      config: config,
      sessions: _sessions,
      owner: owner,
      userId: userId,
      rows: rows,
      callbacks: callbacks,
      system: system,
      systemTemplate: systemTemplate,
      attachments: attachments,
      staging: stagingDirectory,
    );
    _sessions.trackTerminal(owner, handle);
    return handle;
  }

  OxHarnessTurnHandle resume({
    required OxHarnessConnectionConfig config,
    required OxHarnessReplay replay,
    required OxHarnessTurnCallbacks callbacks,
    required bool Function() stillOwned,
  }) {
    final handle = _transport.resume(
    config: config,
    sessions: _sessions,
    replay: replay,
    callbacks: callbacks,
    stillOwned: stillOwned,
    );
    _sessions.trackTerminal(replay.owner, handle);
    return handle;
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
    if (OxHarnessTerminalPreview.isTerminalOwner(owner)) {
      final record = await _sessions.read(owner, config);
      final settings = await _transport.readBoundSettings(config, record);
      if (!record.hasTerminalSettings(config, record.terminalAgent) ||
          settings.receipt != record.terminalReceipt) {
        throw OxHarnessException('电脑会话绑定已改变，无法压缩。');
      }
      return _transport.compact(config, record.bridge, terminalReceipt: settings.wireReceipt, sourceBound: true);
    }
    final bridge = await bridgeOf(owner, config);
    return _transport.compact(config, bridge);
  }

  /// 该对话的后端是否建议压缩上下文。
  bool shouldCompact(OxHarnessConnectionConfig config, String owner) =>
      _transport.shouldCompact(config, owner: owner);

  /// 清理上次运行遗留的附件暂存副本。
  ///
  /// 处理本服务暂存目录下的上传文件与过期预览：
  /// - 不碰目录外的任何路径；
  /// - 不碰符号链接；
  /// - 不碰正在使用的暂存文件（调用方传入 active 集合）。
  ///
  /// 返回实际删除的文件数。目录不存在时返回 0。
  Future<int> cleanStagingDirectory({
    Set<String> active = const <String>{},
  }) async {
    final directory = stagingDirectory;
    if (directory == null) return 0;
    if (await FileSystemEntity.type(directory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return 0;
    }
    var removed = 0;
    final expirePreviews = DateTime.now().subtract(const Duration(minutes: 30));
    final previewName = RegExp(r'^ox-gui-view-[a-zA-Z0-9_-]+$');
    await for (final entity in directory.list(followLinks: false)) {
      if (active.contains(entity.path)) continue;
      final name = File(entity.path).uri.pathSegments.last;
      try {
        if (entity is File && RegExp(r'^ox-upload-[0-9]+\.part$').hasMatch(name)) {
          if (await Link(entity.path).exists()) continue;
          await entity.delete();
          removed++;
        } else if (entity is Directory && previewName.hasMatch(name)) {
          final files = await entity.list(followLinks: false).toList();
          if (files.length > 1) continue;
          final content = files.singleOrNull;
          if (content != null &&
              (content is! File || content.uri.pathSegments.last != 'content')) {
            continue;
          }
          if (!(await (content ?? entity).stat()).modified.isBefore(expirePreviews)) {
            continue;
          }
          if (content != null && active.contains(content.path)) continue;
          await content?.delete();
          await entity.delete();
          removed++;
        }
      } on FileSystemException {
        // 单个文件删不掉不影响其他清理，也不阻断启动。
      }
    }
    return removed;
  }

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
