import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

typedef OxHostPairingReceipt = ({String id, String name, String token});

class HarnessPairingSheet extends StatelessWidget {
  const HarnessPairingSheet({
    super.key,
    required this.endpoint,
    required this.redeem,
    this.initialCode = '',
    this.submitLabel = '配对',
  });

  final String endpoint;
  final String initialCode;
  final String submitLabel;
  final Future<OxHostPairingReceipt> Function(
    String code,
    String name,
    OxHarnessCall call,
  )
  redeem;

  @override
  Widget build(BuildContext context) =>
      HarnessPairingForm<OxHostPairingReceipt>(
        endpoint: endpoint,
        redeem: redeem,
        initialCode: initialCode,
        submitLabel: submitLabel,
        onPaired: (receipt) => Navigator.of(context).pop(receipt),
      );
}

class HarnessPairingForm<T> extends StatefulWidget {
  const HarnessPairingForm({
    super.key,
    required this.endpoint,
    required this.redeem,
    required this.onPaired,
    this.initialCode = '',
    this.submitLabel = '配对',
  });

  final String endpoint;
  final String initialCode;
  final String submitLabel;
  final Future<T> Function(String code, String name, OxHarnessCall call) redeem;
  final ValueChanged<T> onPaired;

  @override
  State<HarnessPairingForm<T>> createState() => _HarnessPairingFormState<T>();
}

class _HarnessPairingFormState<T> extends State<HarnessPairingForm<T>> {
  final _name = TextEditingController(
    text: switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => '我的手机',
      _ => '我的电脑',
    },
  );
  late String _code = widget.initialCode;
  String? _error;
  int _shakeEpoch = 0;
  bool _showCommand = false;
  OxHarnessCall? _request;

  @override
  void dispose() {
    _request?.cancel();
    _name.dispose();
    super.dispose();
  }

  bool get _ready =>
      _request == null && _code.length == 6 && _name.text.trim().isNotEmpty;

  Future<void> _pair() async {
    if (!_ready) return;
    final call = OxHarnessCall();
    setState(() {
      _request = call;
      _error = null;
    });
    FocusScope.of(context).unfocus();
    try {
      final receipt = await widget.redeem(_code, _name.text.trim(), call);
      if (mounted &&
          !call.isCancelled &&
          ModalRoute.of(context)?.isCurrent == true) {
        widget.onPaired(receipt);
      }
    } on OxHarnessException catch (e) {
      if (mounted && !call.isCancelled) {
        setState(() {
          _error = e.message;
          _shakeEpoch++;
        });
      }
    } finally {
      if (mounted && identical(_request, call)) setState(() => _request = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return PopScope<Object?>(
      onPopInvokedWithResult: (popped, receipt) {
        if (popped && receipt == null) _request?.cancel();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.endpoint, style: t.typography.mono, softWrap: true),
          SizedBox(height: t.spacing.md),
          OxTextField(
            label: '设备名称',
            controller: _name,
            enabled: _request == null,
            maxLength: 64,
            onChanged: (_) => setState(() => _error = null),
          ),
          SizedBox(height: t.spacing.md),
          Row(
            children: [
              Expanded(child: Text('电脑上显示的六位配对码', style: t.typography.label)),
              IconButton(
                tooltip: '在电脑上获取配对码',
                icon: const Icon(Icons.help_outline_rounded, size: 18),
                onPressed: () => setState(() => _showCommand = !_showCommand),
              ),
            ],
          ),
          if (_showCommand) ...[
            Text(
              '在 Ox Host 目录运行。若启动时指定了状态目录和令牌文件，请沿用相同参数。',
              style: t.typography.bodyMuted,
            ),
            SelectableText(
              'python3 tools/ox-harness-bridge.py --pair-device',
              style: t.typography.mono,
            ),
            SizedBox(height: t.spacing.sm),
          ],
          SizedBox(height: t.spacing.xs),
          OxOtpCapsuleInput(
            initialCode: widget.initialCode,
            enabled: _request == null,
            hasError: _error != null,
            shakeEpoch: _shakeEpoch,
            onChanged: (value) => setState(() {
              _code = value;
              _error = null;
            }),
            onSubmitted: (_) => _pair(),
          ),
          if (_error != null) ...[
            SizedBox(height: t.spacing.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: t.typography.body.copyWith(color: t.colors.danger),
              ),
            ),
          ],
          SizedBox(height: t.spacing.md),
          Align(
            alignment: Alignment.centerRight,
            child: OxButton(
              label: widget.submitLabel,
              busy: _request != null,
              onPressed: _ready ? _pair : null,
            ),
          ),
        ],
      ),
    );
  }
}
