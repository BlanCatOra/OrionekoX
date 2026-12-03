import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 文件名过长时缩短中段，保留末尾的版本号及扩展名。
class OxAttachmentName extends StatefulWidget {
  const OxAttachmentName(this.name, {super.key, required this.style});

  final String name;
  final TextStyle style;

  @override
  State<OxAttachmentName> createState() => _OxAttachmentNameState();
}

class _OxAttachmentNameState extends State<OxAttachmentName> {
  (String, TextStyle, TextDirection, TextScaler, Locale?)? _metrics;
  double _width = 0;

  @override
  Widget build(BuildContext context) {
    final name = widget.name;
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    final metrics = (name, style, direction, scaler, locale);
    if (_metrics != metrics) {
      _metrics = metrics;
      _width = TextPainter.computeWidth(
        text: TextSpan(text: name, style: style),
        textDirection: direction,
        textScaler: scaler,
        locale: locale,
        maxLines: 1,
      );
    }
    Widget line(String value) => Text(
      value,
      style: widget.style,
      softWrap: false,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return LayoutBuilder(
      builder: (_, bounds) {
        if (_width <= bounds.maxWidth) return line(name);
        final dot = name.lastIndexOf('.');
        final hasExtension =
            dot > 0 && name.substring(dot).characters.length <= 8;
        final stem = hasExtension ? name.substring(0, dot) : name;
        final rawEnd = stem.characters
            .takeLast(math.min(4, stem.characters.length))
            .toString();
        final lastPart = rawEnd.replaceFirst(RegExp(r'^[ _.-]+'), '');
        final end = lastPart.isEmpty ? rawEnd : lastPart;
        if (stem == end) return line(name);
        final tail = end + (hasExtension ? name.substring(dot) : '');
        final prefix = name.substring(0, name.length - tail.length);
        return Semantics(
          label: name,
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: line(prefix)),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.max(
                    0.0,
                    bounds.maxWidth - math.min(24.0, bounds.maxWidth / 5),
                  ),
                ),
                child: line(tail),
              ),
            ],
          ),
        );
      },
    );
  }
}
