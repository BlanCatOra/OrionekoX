import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_mcp_elicitation.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/widgets/ox_question_choice.dart';
import 'package:url_launcher/url_launcher.dart';

Future<OxMcpElicitationResponse> showOxMcpElicitationSheet(
  BuildContext context, {
  required OxMcpElicitation request,
  required String serverLabel,
  required String toolLabel,
  required String agentName,
  required bool Function() stillCurrent,
  Listenable? requestChanges,
  Future<bool> Function(Uri)? openUrl,
}) async {
  bool ownsRequest() => context.mounted && stillCurrent();
  if (!ownsRequest()) return const OxMcpElicitationResponse.cancel();
  final result = await OxSheet.show<OxMcpElicitationResponse>(
    context,
    title: 'MCP 补问',
    child: _ElicitationForm(
      request: request,
      serverLabel: serverLabel,
      toolLabel: toolLabel,
      agentName: agentName,
      stillCurrent: ownsRequest,
      requestChanges: requestChanges,
      openUrl: openUrl ?? _openExternal,
    ),
  );
  return ownsRequest()
      ? result ?? const OxMcpElicitationResponse.cancel()
      : const OxMcpElicitationResponse.cancel();
}

Future<bool> _openExternal(Uri address) =>
    launchUrl(address, mode: LaunchMode.externalApplication);

class _ElicitationForm extends StatefulWidget {
  const _ElicitationForm({
    required this.request,
    required this.serverLabel,
    required this.toolLabel,
    required this.agentName,
    required this.stillCurrent,
    required this.requestChanges,
    required this.openUrl,
  });

  final OxMcpElicitation request;
  final String serverLabel, toolLabel, agentName;
  final bool Function() stillCurrent;
  final Listenable? requestChanges;
  final Future<bool> Function(Uri) openUrl;

  @override
  State<_ElicitationForm> createState() => _ElicitationFormState();
}

class _ElicitationFormState extends State<_ElicitationForm> {
  final _draft = <String, Object?>{};
  final _inputs = <String, TextEditingController>{};
  final _anchors = <String, GlobalKey>{};
  Map<String, String> _errors = {};
  ModalRoute<dynamic>? _route;
  bool _resolved = false;
  bool _opening = false;
  bool _opened = false;
  String? _linkError;

  bool get _isLink => widget.request.mode == OxMcpElicitationMode.url;

  @override
  void initState() {
    super.initState();
    for (final field in widget.request.fields) {
      final initial = field.defaultValue;
      if (initial != null) _draft[field.id] = initial;
      _anchors[field.id] = GlobalKey();
      if (_usesTextInput(field.kind)) {
        _inputs[field.id] = TextEditingController(text: initial?.toString());
      }
    }
    widget.requestChanges?.addListener(_checkScope);
    _checkScope();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    widget.requestChanges?.removeListener(_checkScope);
    for (final controller in _inputs.values) {
      controller.dispose();
    }
    super.dispose();
  }

  bool _usesTextInput(OxMcpElicitationFieldKind kind) => switch (kind) {
    OxMcpElicitationFieldKind.text ||
    OxMcpElicitationFieldKind.integer ||
    OxMcpElicitationFieldKind.number => true,
    _ => false,
  };

  void _discard() {
    _resolved = true;
    for (final controller in _inputs.values) {
      controller.clear();
    }
    _draft.clear();
    _errors.clear();
  }

  void _checkScope() {
    if (!mounted || _resolved) return;
    if (widget.stillCurrent() || _resolved) return;
    _resolved = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      if (!mounted) return;
      _discard();
      final route = _route;
      final navigator = route?.navigator;
      if (route == null || navigator == null || !route.isActive) return;
      const cancelled = OxMcpElicitationResponse.cancel();
      if (route.isCurrent) {
        navigator.pop(cancelled);
      } else {
        navigator.removeRoute(route, cancelled);
      }
    });
    binding.ensureVisualUpdate();
  }

  bool _canAct() {
    _checkScope();
    return mounted && !_resolved && _route?.isCurrent == true;
  }

  void _complete(OxMcpElicitationResponse response) {
    if (!_canAct()) return;
    FocusScope.of(context).unfocus();
    _discard();
    Navigator.of(context).pop(response);
  }

  void _setValue(OxMcpElicitationField field, Object? value) {
    if (!_canAct()) return;
    setState(() {
      if (value == null) {
        _draft.remove(field.id);
      } else {
        _draft[field.id] = value;
      }
      _errors.remove(field.id);
    });
  }

  Object? _readValue(OxMcpElicitationField field) {
    final value = _draft[field.id];
    if (value is! String || field.kind == OxMcpElicitationFieldKind.text) {
      return value;
    }
    final raw = value.trim();
    return switch (field.kind) {
      OxMcpElicitationFieldKind.integer || OxMcpElicitationFieldKind.number =>
        raw.isEmpty
            ? null
            : int.tryParse(raw, radix: 10) ?? double.tryParse(raw) ?? value,
      _ => value,
    };
  }

  void _submitForm() {
    if (!_canAct()) return;
    FocusScope.of(context).unfocus();
    final content = <String, Object?>{};
    final errors = <String, String>{};
    for (final field in widget.request.fields) {
      final value = _readValue(field);
      final error = field.valueError(value);
      if (error != null) {
        errors[field.id] = error;
      } else if (value != null) {
        content[field.id] = value;
      }
    }
    if (errors.isEmpty) {
      _complete(OxMcpElicitationResponse.accept(content));
      return;
    }
    setState(() => _errors = errors);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_canAct()) return;
      if (_anchors[errors.keys.first]?.currentContext case final target?) {
        Scrollable.ensureVisible(target, alignment: 0.15);
      }
    });
  }

  Future<void> _openLink() async {
    final address = widget.request.url;
    if (address == null || _opening || _opened || !_canAct()) return;
    setState(() {
      _opening = true;
      _linkError = null;
    });
    var opened = false;
    try {
      opened = await widget.openUrl(address);
    } catch (_) {
      // 系统浏览器启动失败时继续显示链接与重试入口。
    }
    _checkScope();
    if (!mounted || _resolved) return;
    setState(() {
      _opening = false;
      _opened = opened;
      _linkError = opened ? null : '无法打开系统浏览器，请重试。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final request = widget.request;
    return PopScope<OxMcpElicitationResponse>(
      onPopInvokedWithResult: (popped, _) {
        if (popped && !_resolved) _discard();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: t.spacing.md,
        children: [
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: t.spacing.xs,
              children: [
                Text(
                  '服务 · ${widget.serverLabel}',
                  style: t.typography.cardTitle,
                ),
                Text(
                  'Agent · ${widget.agentName}',
                  style: t.typography.bodyMuted,
                ),
                Text('工具 · ${widget.toolLabel}', style: t.typography.bodyMuted),
              ],
            ),
          ),
          Text(request.message, style: t.typography.resolvedBodyReading),
          if (_isLink)
            ..._linkFields(context)
          else
            for (final field in request.fields) _field(context, field),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: t.spacing.sm,
            runSpacing: t.spacing.xs,
            children: [
              OxButton(
                label: '取消',
                tone: OxButtonTone.ghost,
                onPressed: () =>
                    _complete(const OxMcpElicitationResponse.cancel()),
              ),
              OxButton(
                label: '拒绝',
                tone: OxButtonTone.secondary,
                onPressed: () =>
                    _complete(const OxMcpElicitationResponse.decline()),
              ),
              if (!_isLink)
                OxButton(label: '提交答复', onPressed: _submitForm)
              else if (_opened)
                OxButton(
                  label: '继续',
                  onPressed: () =>
                      _complete(const OxMcpElicitationResponse.accept()),
                )
              else
                OxButton(
                  label: '打开链接',
                  icon: Icons.open_in_new_rounded,
                  busy: _opening,
                  onPressed: request.url == null ? null : _openLink,
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _linkFields(BuildContext context) {
    final t = OxThemeScope.of(context);
    final request = widget.request;
    final url = request.url;
    final address = request.urlText;
    if (url == null || address == null) {
      return const [OxStatusBanner(title: '链接不可用', tone: OxStatusTone.error)];
    }
    return [
      OxCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: t.spacing.xs,
          children: [
            Text('域名 · ${url.host}', style: t.typography.label),
            SelectableText(address, style: t.typography.mono, maxLines: 8),
          ],
        ),
      ),
      if (_linkError case final error?)
        OxStatusBanner(title: error, tone: OxStatusTone.error),
      if (_opened) Text('在浏览器完成后，回到这里继续。', style: t.typography.bodyMuted),
    ];
  }

  Widget _field(BuildContext context, OxMcpElicitationField field) {
    final t = OxThemeScope.of(context);
    final value = _draft[field.id];
    final error = _errors[field.id];
    final label = field.isRequired ? '${field.label}（必填）' : field.label;
    if (_inputs[field.id] case final input?) {
      final plainText =
          field.kind == OxMcpElicitationFieldKind.text &&
          (field.format == null || field.format == '');
      return OxTextField(
        key: _anchors[field.id],
        label: label,
        controller: input,
        keyboardType: _keyboard(field),
        minLines: 1,
        maxLines: plainText ? 3 : 1,
        textInputAction: plainText
            ? TextInputAction.newline
            : TextInputAction.done,
        helperText: field.description.isEmpty ? null : field.description,
        errorText: error,
        onChanged: (text) =>
            _setValue(field, text.isEmpty && !field.isRequired ? null : text),
      );
    }
    return Column(
      key: _anchors[field.id],
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: t.spacing.xs,
      children: [
        Semantics(header: true, child: Text(label, style: t.typography.label)),
        if (field.description.isNotEmpty)
          Text(field.description, style: t.typography.bodyMuted),
        if (field.kind == OxMcpElicitationFieldKind.boolean)
          OxChoiceChipGroup<bool?>(
            items: [
              const OxSegmentItem(value: true, label: '是'),
              const OxSegmentItem(value: false, label: '否'),
              if (!field.isRequired)
                const OxSegmentItem(value: null, label: '不填写'),
            ],
            selectedValue: value as bool?,
            onChanged: (value) => _setValue(field, value),
          )
        else
          ..._choices(field, value),
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: t.typography.bodyMuted.copyWith(
                color: t.colors.statusError,
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _choices(OxMcpElicitationField field, Object? value) {
    final multiple = field.kind == OxMcpElicitationFieldKind.multiChoice;
    final values = multiple
        ? (value as List<String>? ?? const [])
        : const <String>[];
    return [
      for (final choice in field.choices)
        OxQuestionChoice(
          label: choice.label.isEmpty ? '空字符串' : choice.label,
          multiSelect: multiple,
          selected: multiple
              ? values.contains(choice.value)
              : value == choice.value,
          onSelected: () => _setValue(
            field,
            multiple
                ? (values.contains(choice.value)
                      ? values.where((item) => item != choice.value).toList()
                      : [...values, choice.value])
                : choice.value,
          ),
        ),
      if (!field.isRequired && value != null)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OxButton(
            label: '不填写',
            tone: OxButtonTone.ghost,
            size: OxButtonSize.compact,
            onPressed: () => _setValue(field, null),
          ),
        ),
    ];
  }

  TextInputType _keyboard(OxMcpElicitationField field) => switch (field.kind) {
    OxMcpElicitationFieldKind.integer => const TextInputType.numberWithOptions(
      signed: true,
    ),
    OxMcpElicitationFieldKind.number => const TextInputType.numberWithOptions(
      signed: true,
      decimal: true,
    ),
    _ => switch (field.format) {
      'email' => TextInputType.emailAddress,
      'uri' => TextInputType.url,
      'date' || 'date-time' => TextInputType.datetime,
      _ => TextInputType.multiline,
    },
  };
}
