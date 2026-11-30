import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class OxBackupEndpointField extends StatefulWidget {
  const OxBackupEndpointField({
    super.key,
    required this.primary,
    required this.onContinue,
    this.initialAddress = '',
  });

  final String primary;
  final ValueChanged<OxHarnessPairingInvite> onContinue;
  final String initialAddress;

  @override
  State<OxBackupEndpointField> createState() => _OxBackupEndpointFieldState();
}

class _OxBackupEndpointFieldState extends State<OxBackupEndpointField> {
  late final _address = TextEditingController(text: widget.initialAddress);
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _continue() {
    final input = _address.text.trim();
    final OxHarnessPairingInvite? invite;
    try {
      if (input.startsWith(oxHarnessPairingInvitePrefix)) {
        invite = parseOxHarnessPairingInvite(input);
      } else {
        final endpoint = oxHarnessPairedRouteEndpoint(input);
        invite = endpoint == null ? null : (endpoint: endpoint, code: '');
      }
    } on FormatException {
      setState(() => _error = '配对邀请无效。请从电脑重新复制。');
      return;
    }
    final endpoint = invite == null
        ? null
        : oxHarnessPairedRouteEndpoint(invite.endpoint);
    if (endpoint == null ||
        endpoint == oxHarnessPairedRouteEndpoint(widget.primary)) {
      setState(() => _error = '请填写电脑的另一条局域网 IP 或 HTTPS 地址。');
      return;
    }
    widget.onContinue((endpoint: endpoint, code: invite!.code));
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('在电脑上为备用地址生成一次性配对码或配对邀请。', style: t.typography.body),
        SizedBox(height: t.spacing.md),
        OxTextField(
          label: '备用地址或配对邀请',
          controller: _address,
          maxLength: 4096,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        if (_error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(error, style: t.typography.body),
          ),
        SizedBox(height: t.spacing.md),
        OxButton(label: '继续配对', onPressed: _continue),
      ],
    );
  }
}
