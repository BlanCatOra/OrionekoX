import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';

class OxSearchHighlight extends StatelessWidget {
  const OxSearchHighlight(
    this.text, {
    super.key,
    required this.query,
    required this.baseStyle,
    this.maxLines = 2,
  });

  final String text;
  final String query;
  final TextStyle baseStyle;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final q = query.trim();
    final overflow = maxLines == null ? TextOverflow.clip : TextOverflow.ellipsis;
    if (q.isEmpty) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: overflow,
        style: baseStyle,
      );
    }
    final spans = <TextSpan>[];
    var start = 0;
    for (final match in OxSearchText.literal(q).allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
      }
      spans.add(
        TextSpan(
          text: text.substring(match.start, match.end),
          style: baseStyle.copyWith(
            color: t.colors.accentInk,
            fontWeight: FontWeight.w700,
            backgroundColor: t.colors.accentSoft,
          ),
        ),
      );
      start = match.end;
    }
    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}
