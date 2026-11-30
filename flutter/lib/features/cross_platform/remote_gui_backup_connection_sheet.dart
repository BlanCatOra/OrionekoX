import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/settings/harness_pairing_sheet.dart';

import 'harness_backup_endpoint_field.dart';

class OxGuiBackupConnectionSheet extends StatefulWidget {
  const OxGuiBackupConnectionSheet({
    super.key,
    required this.source,
    required this.service,
    required this.stillCurrent,
    required this.onPaired,
  });

  final OxHarnessConnectionConfig source;
  final OxHarnessService service;
  final bool Function() stillCurrent;
  final VoidCallback onPaired;

  @override
  State<OxGuiBackupConnectionSheet> createState() =>
      _OxGuiBackupConnectionSheetState();
}

class _OxGuiBackupConnectionSheetState
    extends State<OxGuiBackupConnectionSheet> {
  late Future<OxGuiBackupStatus?> _saved = widget.service.guiBackupStatus(
    widget.source,
  );
  OxHarnessPairingInvite? _invite;
  String? _editingAddress;
  String? _notice;
  OxHarnessCall? _call;

  @override
  void dispose() {
    _cancelOperation();
    super.dispose();
  }

  void _cancelOperation() {
    final call = _call;
    _call = null;
    call?.cancel();
  }

  bool Function() _operationGuard(OxHarnessCall call) {
    final route = ModalRoute.of(context);
    return () =>
        mounted &&
        identical(_call, call) &&
        !call.isCancelled &&
        route?.isCurrent == true &&
        widget.stillCurrent();
  }

  void _reload({String? notice}) {
    if (!widget.stillCurrent()) return;
    setState(() {
      _saved = widget.service.guiBackupStatus(widget.source);
      _invite = null;
      _editingAddress = null;
      _notice = notice;
    });
  }

  Future<void> _pair(
    OxHarnessPairingInvite invite,
    String code,
    String name,
    OxHarnessCall call,
  ) async {
    _call = call;
    final current = _operationGuard(call);
    try {
      if (!current()) {
        throw const OxHarnessException('电脑连接已更改，请重新打开备用连接。');
      }
      await widget.service.pairGuiBackup(
        widget.source,
        endpoint: invite.endpoint,
        code: code,
        name: name,
        stillCurrent: current,
        call: call,
      );
    } on OxHarnessException {
      rethrow;
    } on Exception {
      throw const OxHarnessException('无法核验备用连接。请检查电脑地址和网络后重试。');
    } finally {
      if (identical(_call, call)) _call = null;
    }
  }

  Future<void> _remove(String fingerprint) async {
    if (_call != null || !widget.stillCurrent()) return;
    final call = OxHarnessCall();
    final current = _operationGuard(call);
    setState(() {
      _call = call;
      _notice = null;
    });
    try {
      if (!current()) return;
      await widget.service.removeGuiBackup(
        widget.source,
        expectedFingerprint: fingerprint,
        stillCurrent: current,
        call: call,
      );
      if (current()) _reload(notice: '已移除备用连接。');
    } on Exception catch (error) {
      if (current()) {
        _reload(
          notice: error is OxHarnessException
              ? error.message
              : '无法确认备用连接的移除结果，请重试。',
        );
      }
    } finally {
      if (mounted && identical(_call, call)) setState(() => _call = null);
    }
  }

  void _changeAddress(OxHarnessPairingInvite invite) {
    _cancelOperation();
    setState(() {
      _editingAddress = invite.endpoint;
      _invite = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    Widget notice(String message) => Semantics(
      liveRegion: true,
      child: Text(message, style: t.typography.bodyMuted),
    );
    if (_invite case final invite?) {
      void back() => _changeAddress(invite);
      return OxSheetBackStep(
        onBack: back,
        onClosed: _cancelOperation,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OxButton(
              label: '更改地址',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: back,
            ),
            HarnessPairingForm<void>(
              endpoint: invite.endpoint,
              initialCode: invite.code,
              submitLabel: '配对并保存',
              redeem: (code, name, call) => _pair(invite, code, name, call),
              onPaired: (_) {
                if (!widget.stillCurrent()) return;
                widget.onPaired();
                _reload();
              },
            ),
          ],
        ),
      );
    }
    return PopScope<void>(
      onPopInvokedWithResult: (popped, _) {
        if (popped) _cancelOperation();
      },
      child: FutureBuilder<OxGuiBackupStatus?>(
        future: _saved,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return notice('正在读取备用连接…');
          }
          final error = snapshot.error;
          final saved = snapshot.data;
          final busy = _call != null;
          if (saved == null || _editingAddress != null) {
            final field = OxBackupEndpointField(
              primary: widget.source.endpoint,
              initialAddress: _editingAddress ?? '',
              onContinue: (invite) {
                if (!widget.stillCurrent()) return;
                FocusScope.of(context).unfocus();
                setState(() {
                  _invite = invite;
                  _notice = null;
                });
              },
            );
            if (saved == null && _notice == null && error == null) return field;
            void back() => setState(() => _editingAddress = null);
            final editor = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (saved != null)
                  OxButton(
                    label: '返回备用地址',
                    tone: OxButtonTone.ghost,
                    size: OxButtonSize.compact,
                    onPressed: back,
                  ),
                if (error != null)
                  notice(
                    error is OxHarnessException
                        ? error.message
                        : '无法读取备用连接，请重新配对。',
                  )
                else if (_notice case final message?)
                  notice(message),
                field,
              ],
            );
            return saved == null
                ? editor
                : OxSheetBackStep(onBack: back, child: editor);
          }
          final removalPending = saved.removalPending;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('备用地址', style: t.typography.label),
              Semantics(
                liveRegion: true,
                child: SelectableText(saved.endpoint, style: t.typography.mono),
              ),
              SizedBox(height: t.spacing.sm),
              if (removalPending) notice('备用连接移除待确认。请恢复主连接后重试。'),
              Wrap(
                spacing: t.spacing.xs,
                children: [
                  if (!removalPending)
                    OxButton(
                      label: '重新配对',
                      tone: OxButtonTone.secondary,
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              _editingAddress = saved.endpoint;
                              _notice = null;
                            }),
                    ),
                  OxButton(
                    label: removalPending ? '重试移除' : '移除备用连接',
                    tone: OxButtonTone.ghost,
                    busy: busy,
                    onPressed: busy ? null : () => _remove(saved.fingerprint),
                  ),
                ],
              ),
              if (_notice case final message?) notice(message),
            ],
          );
        },
      ),
    );
  }
}
