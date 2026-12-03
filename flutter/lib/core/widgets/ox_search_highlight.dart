import 'package:characters/characters.dart';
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
    this.keepFirstMatchVisible = false,
  });

  final String text;
  final String query;
  final TextStyle baseStyle;
  final int? maxLines;
  final bool keepFirstMatchVisible;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final q = query.trim();
    final overflow = maxLines == null
        ? TextOverflow.clip
        : TextOverflow.ellipsis;
    if (q.isEmpty) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: overflow,
        style: baseStyle,
      );
    }
    final pattern = OxSearchText.literal(q);
    final highlight = baseStyle.copyWith(
      color: t.colors.accentInk,
      fontWeight: FontWeight.w700,
      backgroundColor: t.colors.accentSoft,
    );
    Widget render(String value) {
      final spans = <TextSpan>[];
      var start = 0;
      for (final match in pattern.allMatches(value)) {
        if (match.start > start) {
          spans.add(TextSpan(text: value.substring(start, match.start)));
        }
        spans.add(
          TextSpan(
            text: value.substring(match.start, match.end),
            style: highlight,
          ),
        );
        start = match.end;
      }
      if (start < value.length)
        spans.add(TextSpan(text: value.substring(start)));
      return Text.rich(
        TextSpan(style: baseStyle, children: spans),
        maxLines: maxLines,
        overflow: overflow,
      );
    }

    final first = keepFirstMatchVisible && maxLines != null
        ? pattern.firstMatch(text)
        : null;
    if (first == null || first.start == 0) return render(text);
    return LayoutBuilder(
      builder: (context, constraints) {
        final ahead = TextPainter(
          text: TextSpan(
            style: DefaultTextStyle.of(context).style.merge(baseStyle),
            children: [
              TextSpan(text: text.substring(0, first.start)),
              TextSpan(
                text: text.substring(first.start, first.end),
                style: highlight,
              ),
              if (first.end < text.length) const TextSpan(text: '…'),
            ],
          ),
          maxLines: maxLines,
          ellipsis: '…',
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final clipped = ahead.didExceedMaxLines;
        ahead.dispose();
        if (!clipped) return render(text);
        final start = CharacterRange.at(text, first.start).stringBeforeLength;
        return render('…${text.substring(start)}');
      },
    );
  }
}
