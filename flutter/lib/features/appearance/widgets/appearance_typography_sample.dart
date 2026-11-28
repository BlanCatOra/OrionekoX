import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

class AppearanceTypographySample extends StatelessWidget {
  const AppearanceTypographySample({
    super.key,
    required this.body,
    required this.code,
    this.bodyKey,
    this.codeKey,
    this.maxLines,
  });

  final String body;
  final String code;
  final Key? bodyKey;
  final Key? codeKey;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final overflow = maxLines == null ? null : TextOverflow.ellipsis;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          body,
          key: bodyKey,
          style: t.typography.body,
          maxLines: maxLines,
          overflow: overflow,
        ),
        SizedBox(height: t.spacing.xs),
        Text(
          code,
          key: codeKey,
          style: t.typography.mono,
          maxLines: maxLines,
          overflow: overflow,
        ),
      ],
    );
  }
}
