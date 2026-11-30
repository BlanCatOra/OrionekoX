part of 'harness_service.dart';

typedef _SavedGuiBackup = ({String endpoint, String sealed});

class _GuiBackup {
  const _GuiBackup({
    required this.endpoint,
    required this.token,
    required this.primaryId,
    required this.alternateId,
    required this.hostKey,
  });

  final String endpoint, token, primaryId, alternateId, hostKey;

  OxHarnessConnectionConfig connection(OxHarnessConnectionConfig source) =>
      source.copyWith(endpoint: endpoint, token: token);
}

class _GuiBackupRouter extends ChangeNotifier {
  _GuiBackupRouter(this._transport, this._vault, this._directory);

  final OxHarnessTransport _transport;
  final OxVaultClient _vault;
  final Directory? _directory;
  final _memory = <String, _SavedGuiBackup>{};
  final _pendingMemory = <String, _SavedGuiBackup>{};
  final _active = <String, String>{};
  final _opened = <String, ({_SavedGuiBackup row, _GuiBackup backup})>{};
  final _hostKeys = <String, String>{};
  final _revisions = <String, Object>{};
  final _editing = <String>{};
  static const _slot = 'gui-backup-connection';

  static String? _scope(OxHarnessConnectionConfig source) {
    final token = source.pairedDeviceToken;
    final address = oxHarnessPairedRouteEndpoint(source.normalizedEndpoint);
    return token == null || address == null
        ? null
        : OxHarnessDigest.sha256Hex(jsonEncode([address, token]));
  }

  Future<String?> savedEndpoint(OxHarnessConnectionConfig source) async {
    final scope = _scope(source);
    return scope == null
        ? null
        : (await _reconcilePending(source, scope, OxHarnessCall()))?.endpoint;
  }

  String? activeEndpoint(OxHarnessConnectionConfig source) =>
      _active[_scope(source)];

  File? _file(String scope, {bool pending = false}) => _directory == null
      ? null
      : File(
          '${_directory.path}${Platform.pathSeparator}$scope${pending ? '.pending' : ''}.json',
        );

  Future<_SavedGuiBackup?> _saved(String scope, {bool pending = false}) async {
    final file = _file(scope, pending: pending);
    if (file == null) return (pending ? _pendingMemory : _memory)[scope];
    try {
      if (!await file.exists()) return null;
      if (await file.length() <= 16 * 1024) {
        final data = jsonDecode(await file.readAsString());
        if (data
            case {
              'endpoint': final String endpoint,
              'sealed': final String sealed,
            }
            when endpoint == oxHarnessPairedRouteEndpoint(endpoint) &&
                isOxVaultWrapped(sealed) &&
                sealed.length > oxVaultPrefix.length) {
          return (endpoint: endpoint, sealed: sealed);
        }
      }
    } on FormatException {
      // A partially restored record requires a new pairing.
    } on FileSystemException {
      if (!await file.exists()) return null;
    }
    throw const OxHarnessException('无法读取本机备用连接，请重新配对。');
  }

  Future<_GuiBackup> _openSaved(String scope, _SavedGuiBackup saved) async {
    const invalid = OxHarnessException('备用连接凭据已失效，请重新配对。');
    try {
      final item = (await _vault.unwrapBatch({_slot: saved.sealed}))[_slot];
      if (item?.status != OxUnwrapStatus.ok) throw invalid;
      if (jsonDecode(item!.value)
          case {
            'scope': final String owner,
            'endpoint': final String address,
            'token': final String token,
            'primary': final String primary,
            'alternate': final String alternate,
            'hostKey': final String key,
          }
          when scope == owner &&
              address == saved.endpoint &&
              OxHarnessConnectionConfig(
                    harness: '',
                    endpoint: address,
                    token: token,
                  ).pairedDeviceToken !=
                  null &&
              OxGuiHandoffTransport.validGuiLinkIdentity(
                alternate,
                primary,
                alternate,
                key,
              )) {
        return _GuiBackup(
          endpoint: address,
          token: token,
          primaryId: primary,
          alternateId: alternate,
          hostKey: key,
        );
      }
    } on FormatException {
      throw invalid;
    } on OxVaultException {
      throw const OxHarnessException('无法读取备用连接凭据，请检查设备的凭据存储。');
    }
    throw invalid;
  }

  Future<_SavedGuiBackup> _seal(String scope, _GuiBackup backup) async {
    try {
      final sealed = (await _vault.wrapBatch({
        _slot: jsonEncode({
          'scope': scope,
          'endpoint': backup.endpoint,
          'token': backup.token,
          'primary': backup.primaryId,
          'alternate': backup.alternateId,
          'hostKey': backup.hostKey,
        }),
      }))[_slot];
      if (isOxVaultWrapped(sealed) && sealed!.length > oxVaultPrefix.length) {
        return (endpoint: backup.endpoint, sealed: sealed);
      }
    } on OxVaultException {
      // The linked credential is stored only if sealing succeeds.
    }
    throw const OxHarnessException('无法安全保存备用连接凭据，请检查设备的凭据存储。');
  }

  Future<void> _stage(
    String scope,
    _SavedGuiBackup row,
    void Function() current,
  ) async {
    final file = _file(scope, pending: true);
    if (file == null) {
      current();
      _pendingMemory[scope] = row;
      return;
    }
    await _directory!.create(recursive: true);
    final staging = await _directory.createTemp('.pending-');
    try {
      final record = File('${staging.path}${Platform.pathSeparator}route.json');
      await record.writeAsString(
        jsonEncode({'endpoint': row.endpoint, 'sealed': row.sealed}),
        flush: true,
      );
      current();
      await record.rename(file.path);
    } finally {
      await staging
          .delete(recursive: true)
          .onError<FileSystemException>((_, _) => staging);
    }
  }

  Future<void> _promote(String scope, _SavedGuiBackup row) async {
    final file = _file(scope);
    if (file == null) {
      _memory[scope] = row;
      _pendingMemory.remove(scope);
    } else {
      await _file(scope, pending: true)!.rename(file.path);
    }
    _configurationChanged(scope);
  }

  Future<_SavedGuiBackup?> _reconcilePending(
    OxHarnessConnectionConfig source,
    String scope,
    OxHarnessCall call,
  ) async {
    if (!_editing.add(scope)) return _saved(scope);
    try {
      final pending = await _saved(scope, pending: true);
      if (pending != null) {
        final candidate = await _openSaved(scope, pending);
        await _verifyLink(candidate.connection(source), candidate, call);
        call.throwIfCancelled();
        await _promote(scope, pending);
        return pending;
      }
    } on OxHarnessCancelledException {
      rethrow;
    } on OxHarnessException {
      // A staged credential only becomes active after the Host confirms it.
    } on FileSystemException {
      throw const OxHarnessException('无法保存备用连接，请检查本机存储。');
    } finally {
      _editing.remove(scope);
    }
    return _saved(scope);
  }

  Object _revision(String scope) => _revisions.putIfAbsent(scope, Object.new);

  void _select(String scope, _GuiBackup? backup) {
    if (_active[scope] == backup?.endpoint) return;
    if (backup == null) {
      _active.remove(scope);
    } else {
      _active[scope] = backup.endpoint;
    }
    _revisions[scope] = Object();
    notifyListeners();
  }

  void _configurationChanged(String scope) {
    _opened.remove(scope);
    _revisions[scope] = Object();
    if (_active.remove(scope) != null) notifyListeners();
  }

  Future<_GuiBackup?> _configured(String scope, {_SavedGuiBackup? row}) async {
    final saved = row ?? await _saved(scope);
    if (saved == null) return null;
    final opened = _opened[scope];
    if (opened?.row == saved) return opened!.backup;
    final backup = await _openSaved(scope, saved);
    _opened[scope] = (row: saved, backup: backup);
    _hostKeys[scope] = backup.hostKey;
    return backup;
  }

  Future<_GuiBackup?> _configuredOrPrimary(String scope) async {
    try {
      return await _configured(scope);
    } on OxHarnessException {
      return null;
    }
  }

  void _checkRequest(String scope, Object revision, OxHarnessCall call) {
    call.throwIfCancelled();
    if (!identical(_revision(scope), revision)) {
      throw const OxGuiConnectionInterrupted('电脑连接已切换，正在核对原对话。');
    }
  }

  Future<void> _verifyHost(
    OxHarnessConnectionConfig config,
    String key,
    OxHarnessCall call,
  ) async {
    try {
      await _transport.verifyTerminalHost(
        config,
        key,
        call: call,
        guiRoute: true,
      );
    } on HandshakeException {
      call.throwIfCancelled();
      throw const OxHarnessException('无法核验备用连接的 HTTPS 证书。');
    } on IOException {
      call.throwIfCancelled();
      throw const OxGuiConnectionInterrupted('暂时无法核验电脑连接，请检查网络。');
    } on TimeoutException {
      call.throwIfCancelled();
      throw const OxGuiConnectionInterrupted('核验电脑连接超时，请检查网络。');
    } on FormatException {
      throw const OxHarnessException('电脑返回的身份核验信息无效。');
    }
  }

  Future<void> _verifyLink(
    OxHarnessConnectionConfig route,
    _GuiBackup backup,
    OxHarnessCall call,
  ) async {
    final identity = await _transport.readGuiLink(route, call: call);
    if (identity.deviceId != backup.alternateId ||
        identity.primaryId != backup.primaryId ||
        identity.alternateId != backup.alternateId ||
        identity.hostKey != backup.hostKey) {
      throw const OxHarnessException('备用地址未确认原手机的配对关联，请重新配对。');
    }
    await _verifyHost(route, backup.hostKey, call);
  }

  Future<OxGuiLinkIdentity> _verifyPrimary(
    OxHarnessConnectionConfig source,
    _GuiBackup backup,
    OxHarnessCall call,
  ) async {
    final identity = await _transport.readGuiLink(source, call: call);
    if (identity.deviceId != backup.primaryId ||
        identity.primaryId != backup.primaryId ||
        identity.hostKey != backup.hostKey) {
      throw const OxHarnessException('原电脑的配对身份已变更。');
    }
    await _verifyHost(source, backup.hostKey, call);
    return identity;
  }

  Future<void> pair(
    OxHarnessConnectionConfig source, {
    required String endpoint,
    required String code,
    required String name,
    required bool Function() stillCurrent,
    required OxHarnessCall call,
  }) async {
    final scope = _scope(source);
    final address = oxHarnessPairedRouteEndpoint(endpoint);
    if (scope == null ||
        address == null ||
        address == oxHarnessPairedRouteEndpoint(source.normalizedEndpoint)) {
      throw const OxHarnessException('请填写电脑上的另一条局域网 IP 或 HTTPS 共享地址。');
    }
    await _edit(scope, stillCurrent, call, (current) async {
      final identity = await _transport.readGuiLink(source, call: call);
      if (identity.deviceId != identity.primaryId) {
        throw const OxHarnessException('请从主连接设置备用地址。');
      }
      await _verifyHost(source, identity.hostKey, call);
      current();
      final paired = await _transport.redeemPairing(
        address,
        code: code,
        name: name,
        call: call,
      );
      final backup = _GuiBackup(
        endpoint: address,
        token: paired.token,
        primaryId: identity.primaryId,
        alternateId: paired.id,
        hostKey: identity.hostKey,
      );
      final route = backup.connection(source);
      await _verifyHost(route, backup.hostKey, call);
      current();
      final record = await _seal(scope, backup);
      final ticket = await _transport.issueGuiLink(
        source,
        paired.id,
        call: call,
      );
      current();
      // Keep the candidate sealed before accept can retire an existing route.
      await _stage(scope, record, current);
      current();
      try {
        await _transport.acceptGuiLink(route, ticket, call: call);
      } on OxGuiConnectionInterrupted {
        await _verifyLink(route, backup, call);
      }
      // Commit for the original pairing even if the sheet has since closed.
      await _promote(scope, record);
    });
  }

  Future<void> remove(
    OxHarnessConnectionConfig source, {
    required bool Function() stillCurrent,
    required OxHarnessCall call,
  }) async {
    final scope = _scope(source);
    if (scope == null) throw const OxHarnessException('请核对原电脑的配对连接。');
    await _reconcilePending(source, scope, call);
    await _edit(scope, stillCurrent, call, (current) async {
      final record = await _saved(scope);
      if (record == null) return;
      final backup = await _openSaved(scope, record);
      current();
      try {
        final identity = await _verifyPrimary(source, backup, call);
        current();
        if (identity.alternateId == backup.alternateId) {
          await _transport.deleteGuiLink(
            source,
            backup.alternateId,
            call: call,
          );
        }
      } on OxGuiLinkUnavailable {
        // The Host already removed this exact alternate link.
      } on OxGuiConnectionInterrupted {
        final route = backup.connection(source);
        await _verifyLink(route, backup, call);
        current();
        await _transport.deleteGuiLink(route, backup.alternateId, call: call);
      }
      final file = _file(scope);
      if (file == null) {
        _memory.remove(scope);
      } else if (await file.exists()) {
        await file.delete();
      }
      _configurationChanged(scope);
    });
  }

  Future<void> _edit(
    String scope,
    bool Function() stillCurrent,
    OxHarnessCall call,
    Future<void> Function(void Function()) operation,
  ) async {
    void current() {
      call.throwIfCancelled();
      if (!stillCurrent()) throw const OxHarnessException('配对连接已变更，请重新打开连接设置。');
    }

    current();
    if (!_editing.add(scope)) throw const OxHarnessException('正在更新这条备用连接。');
    try {
      await operation(current);
    } on FileSystemException {
      throw const OxHarnessException('无法保存备用连接，请检查本机存储。');
    } finally {
      _editing.remove(scope);
    }
  }

  Future<T> read<T>(
    OxHarnessConnectionConfig source,
    OxHarnessCall call,
    Future<T> Function(
      OxHarnessConnectionConfig,
      bool switched,
      VoidCallback ready,
    )
    operation, {
    bool Function()? canSwitch,
  }) async {
    final scope = _scope(source);
    if (scope == null) return operation(source, false, () {});
    var revision = _revision(scope);
    final configured = await _configuredOrPrimary(scope);
    _checkRequest(scope, revision, call);
    final usingBackup =
        configured != null && _active[scope] == configured.endpoint;

    Future<T> attempt(_GuiBackup? backup, bool switched) async {
      final route = backup?.connection(source) ?? source;
      final key = backup?.hostKey ?? _hostKeys[scope];
      if (key != null) await _verifyHost(route, key, call);
      _checkRequest(scope, revision, call);
      var accepted = false;
      void ready() {
        if (accepted) return;
        _checkRequest(scope, revision, call);
        accepted = true;
        _select(scope, backup);
      }

      final value = await operation(route, switched, ready);
      ready();
      return value;
    }

    try {
      return await attempt(usingBackup ? configured : null, false);
    } on OxGuiReplayNeedsHistory {
      rethrow;
    } on OxGuiDeviceAccessDenied {
      if (!usingBackup || canSwitch?.call() == false) rethrow;
      _checkRequest(scope, revision, call);
      return attempt(null, true);
    } on OxGuiConnectionInterrupted {
      if (canSwitch?.call() == false || _editing.contains(scope)) rethrow;
      _checkRequest(scope, revision, call);
      if (usingBackup) return attempt(null, true);
      final row = await _reconcilePending(source, scope, call);
      if (row == null) rethrow;
      revision = _revision(scope);
      final alternate = await _configured(scope, row: row);
      if (alternate == null) rethrow;
      try {
        return await attempt(alternate, true);
      } on OxGuiDeviceAccessDenied {
        throw const OxHarnessException('备用连接的授权已变更，请重新配对。');
      }
    }
  }

  Future<T> write<T>(
    OxHarnessConnectionConfig source,
    OxHarnessCall call,
    Future<T> Function(OxHarnessConnectionConfig) operation,
  ) async {
    final scope = _scope(source);
    if (scope == null) return operation(source);
    final revision = _revision(scope);
    final configured = await _configuredOrPrimary(scope);
    _checkRequest(scope, revision, call);
    final backup = configured != null && _active[scope] == configured.endpoint
        ? configured
        : null;
    final route = backup?.connection(source) ?? source;
    try {
      final key = backup?.hostKey ?? _hostKeys[scope];
      if (key != null) await _verifyHost(route, key, call);
      _checkRequest(scope, revision, call);
      return await operation(route);
    } on OxGuiDeviceAccessDenied {
      if (backup == null) rethrow;
      throw const OxGuiConnectionInterrupted('备用连接的授权已变更，正在核对原对话。');
    }
  }
}
