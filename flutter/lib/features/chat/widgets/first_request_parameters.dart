import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/core/services/providers/ox_request_parameters.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class FirstRequestParameters extends StatefulWidget {
  const FirstRequestParameters(this.parameters, {super.key});
  final OxRequestParameters parameters;

  @override
  State<FirstRequestParameters> createState() => _FirstRequestParametersState();
}

class _FirstRequestParametersState extends State<FirstRequestParameters> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final parameters = widget.parameters;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: _expanded,
          child: OxListTile(
            title: '首次请求参数',
            horizontalPadding: 0,
            showDivider: false,
            trailing: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            onTap: () => setState(() => _expanded = !_expanded),
          ),
        ),
        if (_expanded) ...[
          Text(
            OxProviderRegistry.displayNameOf(parameters.protocol),
            style: t.typography.label,
          ),
          for (final entry in parameters.fields.entries)
            Padding(
              padding: EdgeInsets.only(top: t.spacing.xs),
              child: SelectableText(
                '${entry.key}  ${entry.value}',
                style: t.typography.mono,
              ),
            ),
        ],
      ],
    );
  }
}
