part of 'harness_transport.dart';

typedef OxGuiRecentMessage = ({String role, String text});
typedef OxGuiShareStatus = ({
  String title,
  int expiresIn,
  int recentMessageCount,
});

const oxGuiRecentMessageLimit = 12;
const oxGuiRecentMessageBytes = 24 * 1024;

List<Map<String, String>> _guiRecentJson(Iterable<OxGuiRecentMessage> rows) => [
  for (final row in rows) {'role': row.role, 'text': row.text},
];

int oxGuiRecentWireBytes(Iterable<OxGuiRecentMessage> rows) =>
    utf8.encode(jsonEncode(_guiRecentJson(rows))).length;

List<OxGuiRecentMessage> _readGuiRecent(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List ||
      raw.length > oxGuiRecentMessageLimit ||
      raw.length.isOdd) {
    throw const OxHarnessException('主机返回的最近消息无效。');
  }
  final rows = <OxGuiRecentMessage>[];
  for (final (index, row) in raw.indexed) {
    if (row case {'role': String role, 'text': String text}
        when row.length == 2 &&
            role == (index.isEven ? 'user' : 'assistant') &&
            text.trim().isNotEmpty) {
      rows.add((role: role, text: text));
    } else {
      throw const OxHarnessException('主机返回的最近消息无效。');
    }
  }
  if (oxGuiRecentWireBytes(rows) > oxGuiRecentMessageBytes) {
    throw const OxHarnessException('主机返回的最近消息超出长度上限。');
  }
  return List.unmodifiable(rows);
}

int _guiRecentCount(Object? raw) {
  if (raw == null) return 0;
  if (raw is int && raw >= 0 && raw <= oxGuiRecentMessageLimit && raw.isEven) {
    return raw;
  }
  throw const OxHarnessException('主机返回的最近消息条数无效。');
}

class OxGuiShareAccessDenied extends OxHarnessException {
  const OxGuiShareAccessDenied(super.message);
}

/// 可以通过原共享记录核对的连接中断或回放缺失。
class OxGuiConnectionInterrupted extends OxHarnessException {
  const OxGuiConnectionInterrupted(super.message);
}

class OxGuiReplayNeedsHistory extends OxGuiConnectionInterrupted {
  const OxGuiReplayNeedsHistory(super.message);
}

class OxGuiDeviceAccessDenied extends OxGuiShareAccessDenied {
  const OxGuiDeviceAccessDenied(super.message);
}

class OxGuiLinkUnavailable extends OxHarnessException {
  const OxGuiLinkUnavailable(super.message);
}

typedef OxGuiLinkIdentity = ({
  String deviceId,
  String primaryId,
  String? alternateId,
  String hostKey,
});

class OxGuiPermissionUnavailable extends OxHarnessException {
  const OxGuiPermissionUnavailable(super.message);
}

class OxGuiAttachmentCopy {
  OxGuiAttachmentCopy._(this._file, this.attachment);

  final File _file;
  final OxHarnessContinuationAttachment attachment;
  bool _released = false;

  String get path => _file.path;

  Future<void> release() async {
    if (_released) return;
    try {
      await _file.parent.delete(recursive: true);
    } on PathNotFoundException {
      // 临时文件已清理。
    }
    _released = true;
  }
}

/// 已配对项目中临时开放的桌面对话。回执仅在当前连接的内存中使用。
class OxGuiShare {
  const OxGuiShare({
    required this.id,
    required this.title,
    required this.harness,
    required this.model,
    required this.receipt,
    required this.after,
    required this.expiresIn,
    this.recentMessageCount = 0,
    this.supportsAttachment = false,
    this.supportsTurnReplay = false,
    this.supportsAttachmentRead = false,
    this.supportsApprovals = false,
  });

  final String id, title, harness, model, receipt;
  final int after, expiresIn, recentMessageCount;
  final bool supportsAttachment, supportsTurnReplay, supportsAttachmentRead;
  final bool supportsApprovals;

  static final _alias = RegExp(r'^oxg_[a-f0-9]{32}$');
  static final _receipt = RegExp(r'^[A-Za-z0-9_-]{43}$');

  static OxGuiShare decode(Object? raw) {
    if (raw
        case {
          'session_id': final String id,
          'title': final String title,
          'harness': final String harness,
          'model': final String model,
          'receipt': final String receipt,
          'after': final int after,
          'expires_in': final int expiresIn,
        }
        when _alias.hasMatch(id) &&
            _receipt.hasMatch(receipt) &&
            title.length <= 240 &&
            oxHarnessSupports(harness) &&
            model.length <= 512 &&
            _validGuiCursor(after) &&
            expiresIn >= 0 &&
            expiresIn <= 900) {
      return OxGuiShare(
        id: id,
        title: title,
        harness: harness,
        model: model,
        receipt: receipt,
        after: after,
        expiresIn: expiresIn,
        recentMessageCount: _guiRecentCount(raw['recent_message_count']),
        supportsAttachment: raw['supports_attachments'] == true,
        supportsTurnReplay: raw['supports_turn_replay'] == true,
        supportsAttachmentRead: raw['supports_attachment_read'] == true,
        supportsApprovals: raw['supports_approvals'] == true,
      );
    }
    throw const OxHarnessException('主机返回的共享对话无效。');
  }
}

class OxGuiHistoryPage {
  const OxGuiHistoryPage({
    required this.after,
    required this.nextAfter,
    required this.retainedAfter,
    required this.hasMore,
    required this.turns,
    this.recentMessages = const [],
  });

  final int after, nextAfter, retainedAfter;
  final bool hasMore;
  final List<OxHarnessContinuation> turns;
  final List<OxGuiRecentMessage> recentMessages;
}

bool _validGuiCursor(int value) => value >= 0 && value < 1000000000000;

extension OxGuiHandoffTransport on OxHarnessTransport {
  static final _turnId = RegExp(r'^[0-9a-f]{32}$');
  static bool _validTurnId(String id) =>
      id.length == 32 && _turnId.hasMatch(id);
  static final _unsafeApprovalText = RegExp(
    r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]',
  );
  static final _ownerSession = RegExp(r'^oxs_[a-f0-9]{16}$');
  static final _nativeSession = RegExp(r'^[A-Za-z0-9_.:@/-]{1,256}$');
  static final _toolName = RegExp(
    r'^[\p{L}\p{N}_][\p{L}\p{N}_.:-]{0,95}$',
    unicode: true,
  );

  Future<Map<String, dynamic>> _guiRequest(
    OxHarnessConnectionConfig config,
    String path,
    String method, {
    Map<String, dynamic>? body,
    Map<String, String> headers = const {},
    int maxBytes = OxHarnessTransport._maxBodyBytes,
    OxHarnessCall? call,
    void Function(String)? onConnection,
  }) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client,
        config,
        path,
        method,
        requestReadTimeout,
        body: body,
        headers: headers,
        call: call,
        followRedirects: false,
        onConnection: onConnection,
      );
      final raw = await _readAll(
        response,
        requestReadTimeout,
        call: call,
        strict: true,
        maxBytes: maxBytes,
      );
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw _guiError(response.statusCode, raw);
      }
      final data = jsonDecode(raw);
      if (data is Map<String, dynamic> && data['ok'] == true) return data;
      throw const OxHarnessException('主机未确认接续请求。');
    } on FormatException {
      throw const OxHarnessException('主机返回的接续数据无效。');
    } on IOException {
      throw const OxGuiConnectionInterrupted('无法连接主机，请检查项目共享。');
    } on TimeoutException {
      throw const OxGuiConnectionInterrupted('主机响应超时，请重试。');
    } finally {
      client.close(force: true);
    }
  }

  static OxHarnessException _guiError(int status, String raw) {
    String? code;
    try {
      final value = jsonDecode(raw);
      if (value case {'code': final String error}) code = error;
    } on FormatException {
      // 网关可能返回普通文本。
    }
    if (code == 'gui_share_unavailable') {
      return const OxGuiShareAccessDenied('这条共享对话已结束，请回到列表。');
    }
    if (code == 'gui_link_primary_required') {
      return const OxHarnessException('请从主连接设置备用地址。');
    }
    if (code == 'gui_link_unavailable') {
      return const OxGuiLinkUnavailable('这项连接关联已失效，请重新配对。');
    }
    if (status == 401 || status == 403) {
      return const OxGuiDeviceAccessDenied('请核对已配对的项目和设备凭据。');
    }
    if (status == 409 && code == 'gui_permission_unavailable') {
      return const OxGuiPermissionUnavailable('审批已过期或已在别处处理。');
    }
    if (status == 502 || status == 503 || status == 504) {
      return const OxGuiConnectionInterrupted('暂时无法联系到电脑。');
    }
    if (code == 'gui_turn_unavailable' ||
        (status == 410 && code == 'turn_already_received')) {
      return const OxGuiReplayNeedsHistory('正在核对电脑保存的原回复。');
    }
    return OxHarnessException(switch (code) {
      'gui_link_conflict' => '这台设备已有连接关联。请使用新的配对码。',
      'device_not_found' => '备用地址的配对未找到，请重新配对。',
      'gui_link_busy' => '电脑正在处理其他配对，请稍后再试。',
      'gui_sharing_inactive' => '请在「设备 → 从手机连接」开启此项目的共享。',
      'gui_session_not_ready' => '请在桌面的这条对话完成一轮消息后再试。',
      'gui_share_limit' => '当前项目共享的对话已达上限。',
      'continuation_changed' => '主机已有更新，请刷新对话后再发送。',
      'session_busy' => '主机正在处理上一轮，请稍候。',
      'gui_attachment_busy' => '主机正在处理附件，请稍候重试。',
      'gui_attachment_invalid' => '附件校验失败，请重新选择。',
      'gui_attachment_unavailable' => '电脑上的附件已不可用。',
      'gui_attachment_changed' => '电脑上的文件已更改，原附件无法打开。',
      'gui_attachment_preview_storage' => '电脑无法暂存预览，请检查存储空间。',
      'gui_attachment_storage' => '电脑无法保存附件。请检查项目目录和剩余空间后重试。',
      'gui_attachment_timeout' => '附件传输超时，可以重试同一轮。',
      'gui_attachment_too_large' => '每次可以附上一个不超过 16 MiB 的文件。',
      _ => switch (status) {
        404 => '主机尚无可用的聊天接续入口。',
        409 => '当前会话已有更新或正在处理，请刷新后重试。',
        410 => '主机已接收此轮，请刷新查看保存的回复。',
        413 => '这条消息超出主机的长度上限。',
        _ => '主机未确认接续（HTTP $status）。',
      },
    });
  }

  static final _linkedDevice = RegExp(r'^oxd_[0-9a-f]{16}$');
  static final _linkTicket = RegExp(r'^oxgl_[A-Za-z0-9_-]{43}$');
  static final _linkHostKey = RegExp(r'^[89a-f][0-9a-f]{511}$');

  Future<OxGuiLinkIdentity> readGuiLink(
    OxHarnessConnectionConfig config, {
    required OxHarnessCall call,
  }) async {
    final data = await _guiRequest(config, '/v1/gui-link', 'GET',
        maxBytes: 2048, call: call);
    if (data case {
      'device_id': final String device,
      'primary_id': final String primary,
      'alternate_id': final String? alternate,
      'continuity_public_key': final String hostKey,
    } when validGuiLinkIdentity(device, primary, alternate, hostKey)) {
      return (deviceId: device, primaryId: primary,
          alternateId: alternate, hostKey: hostKey);
    }
    throw const OxHarnessException('主机返回的配对身份无效。');
  }

  static bool validGuiLinkIdentity(
    String device, String primary, String? alternate, String hostKey,
  ) => _linkedDevice.hasMatch(device) && _linkedDevice.hasMatch(primary) &&
      _linkHostKey.hasMatch(hostKey) &&
      (alternate == null ? device == primary :
        _linkedDevice.hasMatch(alternate) && alternate != primary &&
        (device == primary || device == alternate));

  Future<String> issueGuiLink(
    OxHarnessConnectionConfig config, String alternate, {
    required OxHarnessCall call,
  }) async {
    final data = await _guiRequest(config, '/v1/gui-link', 'POST',
        body: {'alternate_id': alternate}, maxBytes: 2048, call: call);
    final ticket = data['link_ticket'];
    if (ticket is String && _linkTicket.hasMatch(ticket)) return ticket;
    throw const OxHarnessException('主机返回的配对关联无效。');
  }

  Future<void> acceptGuiLink(
    OxHarnessConnectionConfig config, String ticket, {
    required OxHarnessCall call,
  }) async {
    await _guiRequest(config, '/v1/gui-link/accept', 'POST',
        body: {'link_ticket': ticket}, maxBytes: 2048, call: call);
  }

  Future<void> deleteGuiLink(
    OxHarnessConnectionConfig config, String alternate, {
    required OxHarnessCall call,
  }) async {
    await _guiRequest(config, '/v1/gui-link', 'DELETE',
        body: {'alternate_id': alternate}, maxBytes: 2048, call: call);
  }

  Future<String?> _readGuiOwnerConnection(
    OxHarnessConnectionConfig config, {
    required String bridge,
    required String nativeSession,
    required OxHarnessCall call,
  }) async {
    String? connection;
    final info = await readSession(
      config,
      bridge,
      verifyContinuation: true,
      call: call,
      onConnection: (binding) => connection = binding,
    );
    return info != null &&
            nativeSession.isNotEmpty &&
            info.nativeSession == nativeSession
        ? connection
        : null;
  }

  Future<OxGuiShare?> publishGuiShare(
    OxHarnessConnectionConfig config, {
    required String bridge,
    required String nativeSession,
    required String? title,
    required OxHarnessCall call,
    List<OxGuiRecentMessage> recentMessages = const [],
  }) async {
    if (!config.usesDesktop || !_ownerSession.hasMatch(bridge)) {
      throw const OxHarnessException('请选择已建立会话的本机项目。');
    }
    final connection = await _readGuiOwnerConnection(
      config,
      bridge: bridge,
      nativeSession: nativeSession,
      call: call,
    );
    if (connection == null) {
      throw const OxHarnessException('原主机会话已变更，请回到聊天核对。');
    }
    final data = await _guiRequest(
      config,
      '/v1/sessions/$bridge/gui-share',
      title == null ? 'DELETE' : 'POST',
      body: title == null
          ? null
          : {
              'title': title,
              if (recentMessages.isNotEmpty)
                'recent_messages': _guiRecentJson(recentMessages),
            },
      call: call,
      onConnection: (binding) {
        if (connection != binding) {
          throw const OxHarnessException('本机 Host 已变更。');
        }
      },
    );
    return title == null ? null : OxGuiShare.decode(data['session']);
  }

  Future<OxGuiShareStatus?> readGuiShareStatus(
    OxHarnessConnectionConfig config, {
    required String bridge,
    required String nativeSession,
    required OxHarnessCall call,
  }) async {
    if (!config.usesDesktop ||
        !_ownerSession.hasMatch(bridge) ||
        !_nativeSession.hasMatch(nativeSession)) {
      return null;
    }
    final connection = await _readGuiOwnerConnection(
      config,
      bridge: bridge,
      nativeSession: nativeSession,
      call: call,
    );
    if (connection == null) return null;
    final data = await _guiRequest(
      config,
      '/v1/sessions/$bridge/gui-share',
      'GET',
      headers: {'X-Ox-Expected-Native-Session': nativeSession},
      call: call,
      onConnection: (current) {
        if (current != connection) {
          throw const OxHarnessException('本机 Host 已变更。');
        }
      },
    );
    return switch (data) {
      {'share': null} => null,
      {'share': {'title': final String title, 'expires_in': final int expires}}
          when title.isNotEmpty &&
              title.length <= 240 &&
              expires > 0 &&
              expires <= 900 =>
        (
          title: title,
          expiresIn: expires,
          recentMessageCount: _guiRecentCount(
            (data['share'] as Map)['recent_message_count'],
          ),
        ),
      _ => throw const OxHarnessException('主机返回的共享状态无效。'),
    };
  }

  void _checkGuiReceiver(
    OxHarnessConnectionConfig config, [
    OxGuiShare? share,
  ]) {
    _checkWatchConfig(config);
    if (share != null &&
        (!OxGuiShare._alias.hasMatch(share.id) ||
            !OxGuiShare._receipt.hasMatch(share.receipt))) {
      throw const OxHarnessException('请重新选择一条共享对话。');
    }
  }

  Future<List<OxGuiShare>> listGuiShares(
    OxHarnessConnectionConfig config, {
    required OxHarnessCall call,
  }) async {
    _checkGuiReceiver(config);
    final data = await _guiRequest(config, '/v1/gui-shares', 'GET', call: call);
    final rows = data['sessions'];
    if (rows is! List || rows.length > 8) {
      throw const OxHarnessException('主机返回的共享对话列表无效。');
    }
    final shares = rows.map(OxGuiShare.decode).toList(growable: false);
    if (shares.map((share) => share.id).toSet().length != shares.length) {
      throw const OxHarnessException('主机返回了重复的共享对话。');
    }
    return shares;
  }

  Future<OxGuiHistoryPage> readGuiHistory(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required int after,
    required OxHarnessCall call,
  }) async {
    _checkGuiReceiver(config, share);
    if (!_validGuiCursor(after)) throw const OxHarnessException('请刷新共享对话。');
    final data = await _guiRequest(
      config,
      '/v1/sessions/${share.id}/gui-history',
      'POST',
      body: {'receipt': share.receipt, 'after': after},
      maxBytes: after == 0
          ? OxHarnessTransport._maxBodyBytes + oxGuiRecentMessageBytes + 256
          : OxHarnessTransport._maxBodyBytes,
      call: call,
    );
    final head = data.remove('after');
    final page = OxHarnessContinuationPage.fromJson(
      data,
      owner: share.id,
      binding: config.memoryBinding,
      bridge: share.id,
      nativeSession: '',
      harness: share.harness,
      after: after,
      allowSequenceGaps: true,
    );
    if (head is! int ||
        !_validGuiCursor(head) ||
        head < page.nextAfter ||
        page.turns.any((turn) => turn.seq > head)) {
      throw const OxHarnessException('主机返回的接续进度无效。');
    }
    return OxGuiHistoryPage(
      after: head,
      nextAfter: page.nextAfter,
      retainedAfter: page.retainedAfter,
      hasMore: page.hasMore,
      turns: page.turns,
      recentMessages: after == 0
          ? _readGuiRecent(data['recent_messages'])
          : const [],
    );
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
    Directory? staging,
  }) async {
    _checkGuiReceiver(config, share);
    if (!_validGuiCursor(after) ||
        !_validTurnId(turnId) ||
        text.trim().isEmpty ||
        utf8.encode(jsonEncode(text)).length > 512 * 1024) {
      throw const OxHarnessException('请核对消息和共享对话后重试。');
    }
    if (attachment != null) {
      if (!share.supportsAttachment) {
        throw const OxHarnessException('更新电脑端后即可在这里发送附件。');
      }
      if (staging == null) {
        throw const OxHarnessException('附件暂存目录未就绪。');
      }
      if (attachment.bytes > OxHarnessAttachment.imageLimit) {
        throw const OxHarnessException('每次可以附上一个不超过 16 MiB 的文件。');
      }
      attachment.verifyOwnership(owner: share.id, rowId: turnId);
    }
    final progress = attachment == null
        ? null
        : _attachmentObserver(
            attachment,
            index: 1,
            count: 1,
            callback: call.onAttachmentProgress,
            verifyActive: call.throwIfCancelled,
          );
    File? staged;
    try {
      if (attachment != null) {
        progress?.call(OxHarnessAttachmentStage.checking, 0);
        staged = await attachment.stage(
          staging!,
          checkCancelled: call.throwIfCancelled,
        );
      }
      return await _streamGuiReply(
        config,
        share,
        action: 'gui-continuations',
        turnId: turnId,
        fields: {
          'after': after,
          'text': text,
          if (share.supportsApprovals) 'interactive_permissions': true,
          if (attachment != null) 'attachment': attachment.toManifest(),
        },
        upload: staged == null
            ? null
            : (file: staged, bytes: attachment!.bytes, progress: progress),
        call: call,
        onText: onText,
        onEvent: onEvent,
      );
    } on FileSystemException {
      throw const OxHarnessException('无法暂存附件，请检查文件和本机存储。');
    } finally {
      if (staged != null && await staged.exists()) await staged.delete();
    }
  }

  Future<String> replayGuiShare(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required String turnId,
    required OxHarnessCall call,
    required void Function(String) onText,
    void Function(OxHarnessEvent)? onEvent,
    void Function()? onReady,
  }) async {
    _checkGuiReceiver(config, share);
    if (!share.supportsTurnReplay || !_validTurnId(turnId)) {
      throw const OxHarnessException('目前无法接收这轮回复，请刷新历史。');
    }
    return _streamGuiReply(
      config,
      share,
      action: 'gui-replay',
      turnId: turnId,
      call: call,
      onText: onText,
      onEvent: onEvent,
      onReady: onReady,
    );
  }

  Future<void> decideGuiPermission(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required String turnId,
    required String approvalId,
    required bool allow,
    required OxHarnessCall call,
  }) async {
    _checkGuiReceiver(config, share);
    if (!share.supportsApprovals ||
        !_validTurnId(turnId) ||
        !_validTurnId(approvalId)) {
      throw const OxHarnessException('无法核对此轮审批，请刷新历史。');
    }
    await _guiRequest(
      config,
      '/v1/sessions/${share.id}/gui-permission',
      'POST',
      body: {
        'receipt': share.receipt,
        'turn_id': turnId,
        'approval_id': approvalId,
        'decision': allow ? 'allow_once' : 'reject',
      },
      maxBytes: 8192,
      call: call,
    );
  }

  Future<OxGuiAttachmentCopy> openGuiAttachment(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required OxHarnessContinuation turn,
    required OxHarnessCall call,
    required Directory staging,
    void Function()? onReady,
  }) async {
    _checkGuiReceiver(config, share);
    final attachment = turn.attachment;
    if (!share.supportsAttachmentRead ||
        turn.status != 'completed' ||
        attachment == null) {
      throw const OxHarnessException('这轮没有可打开的附件。');
    }
    final client = HttpClient()
      ..connectionTimeout = connectTimeout
      ..autoUncompress = false;
    OxGuiAttachmentCopy? copy;
    Object? cancelToken;
    var complete = false;
    try {
      final response = await _open(
        client,
        config,
        '/v1/sessions/${share.id}/gui-attachment',
        'POST',
        requestReadTimeout,
        body: {
          'receipt': share.receipt,
          'turn_id': turn.turnId,
          'attachment_id': attachment.id,
        },
        headers: {HttpHeaders.acceptHeader: 'application/octet-stream'},
        call: call,
        followRedirects: false,
      );
      cancelToken = call.attachCancelHook(() => client.close(force: true));
      call.throwIfCancelled();
      if (response.statusCode != 200) {
        throw _guiError(
          response.statusCode,
          await _readAll(
            response,
            requestReadTimeout,
            call: call,
            maxBytes: 8192,
          ),
        );
      }
      final encoding = response.headers.value(
        HttpHeaders.contentEncodingHeader,
      );
      if (response.contentLength != attachment.bytes ||
          response.headers.contentType?.mimeType !=
              'application/octet-stream' ||
          (encoding != null && encoding != 'identity') ||
          response.headers.value('x-ox-sha256') != attachment.sha256) {
        throw const OxHarnessException('电脑返回的附件回执不匹配。');
      }
      final directory = await (await staging.create(recursive: true))
          .createTemp('ox-gui-view-');
      final file = File('${directory.path}${Platform.pathSeparator}content');
      copy = OxGuiAttachmentCopy._(file, attachment);
      final output = await file.open(mode: FileMode.write);
      final cursor = StreamIterator<List<int>>(response);
      final digest = OxHarnessDigest.createIncremental();
      var received = 0;
      try {
        while (await cursor.moveNext().timeout(requestReadTimeout)) {
          call.throwIfCancelled();
          final part = cursor.current;
          received += part.length;
          if (received > attachment.bytes) {
            throw const OxHarnessException('附件大小与回执不符。');
          }
          digest.add(part);
          await output.writeFrom(part);
        }
      } finally {
        await output.close();
        await cursor.cancel();
      }
      call.throwIfCancelled();
      if (received != attachment.bytes || digest.hex != attachment.sha256) {
        throw const OxHarnessException('收到的附件与原文件校验不一致。');
      }
      onReady?.call();
      complete = true;
      return copy;
    } on FileSystemException {
      call.throwIfCancelled();
      throw const OxHarnessException('附件接收未完成，请检查连接与存储后重试。');
    } on IOException {
      call.throwIfCancelled();
      throw const OxGuiConnectionInterrupted('附件接收未完成，请检查连接后重试。');
    } on TimeoutException {
      call.throwIfCancelled();
      throw const OxGuiConnectionInterrupted('等待附件超时，请重试。');
    } finally {
      if (cancelToken != null) call.detachCancelHook(cancelToken);
      client.close(force: true);
      if (!complete) {
        try {
          await copy?.release();
        } on FileSystemException {
          // 启动清理会回收遗留副本。
        }
      }
    }
  }

  Future<String> _streamGuiReply(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required String action,
    required String turnId,
    Map<String, dynamic> fields = const {},
    _AttachmentUpload? upload,
    required OxHarnessCall call,
    required void Function(String) onText,
    void Function(OxHarnessEvent)? onEvent,
    void Function()? onReady,
  }) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client,
        config,
        '/v1/sessions/${share.id}/$action',
        'POST',
        upload == null ? requestReadTimeout : uploadReadTimeout,
        body: {'receipt': share.receipt, 'turn_id': turnId, ...fields},
        upload: upload,
        call: call,
        followRedirects: false,
      );
      if (response.statusCode != 200) {
        final raw = await _readAll(
          response,
          requestReadTimeout,
          call: call,
          maxBytes: 8192,
        );
        throw _guiError(response.statusCode, raw);
      }
      if (response.headers.value('x-ox-turn-id') != turnId) {
        throw const OxHarnessException('主机返回了另一轮回复，请重新读取对话。');
      }
      call.throwIfCancelled();
      onReady?.call();
      // 主机校验二进制附件并接收对应轮次后才返回该轮的 200 响应。
      if (upload != null) {
        upload.progress?.call(OxHarnessAttachmentStage.ready, upload.bytes);
      }
      final partial = StringBuffer();
      var answer = '';
      var bytes = 0;
      final stream = OxHarnessEventStream(
        sessionId: share.id,
        sequenced: true,
        callbacks: OxHarnessTurnCallbacks(
          onText: (piece) {
            partial.write(piece);
            onText(piece);
          },
          onEvent: onEvent == null
              ? null
              : (event) {
                  final progress = _safeGuiProgress(
                    event,
                    supportsApprovals: share.supportsApprovals,
                  );
                  if (progress != null) onEvent(progress);
                },
          onDone: (text, _) =>
              answer = text.isEmpty ? partial.toString() : text,
          onError: (_) {},
        ),
      );
      await _readStream(
        response,
        turnReadTimeout,
        call: call,
        onChunk: (chunk) {
          bytes += chunk.length;
          if (bytes > 4 * OxHarnessTransport._maxBodyBytes) {
            throw const OxHarnessException('本轮事件已超出读取上限，请刷新历史。');
          }
          stream.addBytes(chunk);
          return !stream.isFinished;
        },
      );
      stream.close();
      if (stream.outcome != OxHarnessStreamOutcome.done) {
        throw const OxGuiConnectionInterrupted('本轮回复未确认，正在核对原对话。');
      }
      return answer;
    } on IOException {
      throw const OxGuiConnectionInterrupted('连接中断，可以重试同一轮。');
    } on TimeoutException {
      throw const OxGuiConnectionInterrupted('等待主机回复超时，可以重试同一轮。');
    } finally {
      client.close(force: true);
    }
  }

  static OxHarnessEvent? _safeGuiProgress(
    OxHarnessEvent event, {
    required bool supportsApprovals,
  }) {
    final sequence = event.raw['event_seq'];
    if (sequence is! int || sequence <= 0) return null;
    final raw = <String, dynamic>{
      'type': event.type,
      'session_id': event.sessionId,
      'event_seq': sequence,
    };
    switch (event.type) {
      case 'thinking':
        if (event.raw['text'] case final String text
            when _fitsGuiProgressText(text, OxHarnessTransport._maxBodyBytes)) {
          raw['text'] = text;
        }
      case 'tool_call':
      case 'tool_result':
        if (_toolName.hasMatch(event.name)) raw['name'] = event.name;
        if (event.type == 'tool_result') raw['is_error'] = event.isError;
      case 'permission':
        if (OxGuiApprovalOrigin.decode(event.raw['approval_origin']) case final origin?) {
          raw['approval_origin'] = origin.name;
        }
      case 'permission_resolved':
        break;
      case 'permission_request':
        if (!supportsApprovals) {
          raw['type'] = 'permission';
          break;
        }
        if (event.raw
            case {
              'approval_id': final String id,
              'title': final String title,
              'detail': final String detail,
            }
            when _validTurnId(id) &&
                _fitsApprovalText(title, 963) &&
                title.runes.length <= 241 &&
                _fitsApprovalText(detail, 12000)) {
          raw['approval_id'] = id;
          raw['title'] = title;
          raw['detail'] = detail;
        } else {
          return null;
        }
      case 'permission_answered':
        if (event.raw
            case {'approval_id': final String id, 'allowed': final bool allowed}
            when supportsApprovals && _validTurnId(id)) {
          raw['approval_id'] = id;
          raw['allowed'] = allowed;
        } else {
          return null;
        }
      case 'permission_expired':
        if (event.raw['approval_id'] case final String id
            when supportsApprovals && _validTurnId(id)) {
          raw['approval_id'] = id;
        } else {
          return null;
        }
      default:
        return null;
    }
    return OxHarnessEvent(Map.unmodifiable(raw));
  }

  static bool _fitsGuiProgressText(String text, int limit) =>
      text.length <= limit && utf8.encode(text).length <= limit;

  static bool _fitsApprovalText(String text, int limit) =>
      _fitsGuiProgressText(text, limit) &&
      text.trim().isNotEmpty &&
      !_unsafeApprovalText.hasMatch(text);
}
