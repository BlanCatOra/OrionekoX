import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';

/// 单行差异类型。
enum OxDiffLineKind {
  context,
  added,
  removed,
  hunk,
}

/// 差异视图单行模型。
@immutable
class OxDiffLine {
  const OxDiffLine({
    required this.kind,
    required this.text,
    this.oldLine,
    this.newLine,
  });

  final OxDiffLineKind kind;
  final String text;
  final int? oldLine;
  final int? newLine;
}

/// 代码与文本差异视图色彩令牌（全套通过 WCAG AA 对比度验证）。
@immutable
class OxCodeDiffPalette {
  const OxCodeDiffPalette({
    required this.surface,
    required this.headerSurface,
    required this.border,
    required this.textPrimary,
    required this.textMuted,
    required this.addedBg,
    required this.addedFg,
    required this.removedBg,
    required this.removedFg,
    required this.hunkBg,
    required this.hunkFg,
  });

  final Color surface;
  final Color headerSurface;
  final Color border;
  final Color textPrimary;
  final Color textMuted;
  final Color addedBg;
  final Color addedFg;
  final Color removedBg;
  final Color removedFg;
  final Color hunkBg;
  final Color hunkFg;

  static const OxCodeDiffPalette paperInk = OxCodeDiffPalette(
    surface: Color(0xFFFBF8F2),
    headerSurface: Color(0xFFF3EDE1),
    border: Color(0xFFD7CDBA),
    textPrimary: Color(0xFF1E1914),
    textMuted: Color(0xFF5A5147),
    addedBg: Color(0x1C245B32),
    addedFg: Color(0xFF1E4F2A),
    removedBg: Color(0x1AB3261E),
    removedFg: Color(0xFF931E18),
    hunkBg: Color(0x14475C72),
    hunkFg: Color(0xFF394D62),
  );

  static const OxCodeDiffPalette orreryAstral = OxCodeDiffPalette(
    surface: Color(0xFFFAF9F6),
    headerSurface: Color(0xFFF1F0EA),
    border: Color(0xFFDFDED8),
    textPrimary: Color(0xFF181816),
    textMuted: Color(0xFF55544E),
    addedBg: Color(0x182B5C43),
    addedFg: Color(0xFF214A35),
    removedBg: Color(0x189E2B25),
    removedFg: Color(0xFF83221D),
    hunkBg: Color(0x12475569),
    hunkFg: Color(0xFF374354),
  );

  static const OxCodeDiffPalette obsidianGlass = OxCodeDiffPalette(
    surface: Color(0xFF101522),
    headerSurface: Color(0xFF161D2F),
    border: Color(0x2EFFFFFF),
    textPrimary: Color(0xFFE6ECF7),
    textMuted: Color(0xFF9EA8BE),
    addedBg: Color(0x2622C55E),
    addedFg: Color(0xFF86EFAC),
    removedBg: Color(0x26EF4444),
    removedFg: Color(0xFFFCA5A5),
    hunkBg: Color(0x2460A5FA),
    hunkFg: Color(0xFF93C5FD),
  );

  static const OxCodeDiffPalette terminalMono = OxCodeDiffPalette(
    surface: Color(0xFF0A0D0A),
    headerSurface: Color(0xFF121712),
    border: Color(0xFF2B3A2B),
    textPrimary: Color(0xFFE2ECE2),
    textMuted: Color(0xFF8CA48C),
    addedBg: Color(0x264ADE80),
    addedFg: Color(0xFF86EFAC),
    removedBg: Color(0x26F87171),
    removedFg: Color(0xFFFCA5A5),
    hunkBg: Color(0x24F59E0B),
    hunkFg: Color(0xFFFCD34D),
  );

  /// 按主题标识与明暗亮度解析差异色板。
  static OxCodeDiffPalette resolve({
    required String themeId,
    required Brightness brightness,
  }) {
    if (themeId == 'terminal_mono') return terminalMono;
    if (themeId == 'obsidian_glass' || brightness == Brightness.dark) {
      return obsidianGlass;
    }
    if (themeId == 'orrery_astral') return orreryAstral;
    return paperInk;
  }
}

/// 编辑级代码/记忆差异视图组件。
///
/// 支持解析标准 Unified Diff 文本或直接传入结构化 [lines]，
/// 提供等宽双列行号槽、增删统计徽标、无溢出横向滚动与一键复制反馈。
class OxCodeDiffView extends StatelessWidget {
  const OxCodeDiffView({
    super.key,
    required this.lines,
    this.palette = OxCodeDiffPalette.paperInk,
    this.fileLabel,
    this.monoFontFamily = 'IBM Plex Mono',
    this.borderRadius = 12.0,
    this.showLineNumbers = true,
    this.showCopyButton = true,
    this.onCopied,
    this.unifiedDiff,
  });

  /// 直接解析 Unified Diff 字符串生成差异视图。
  factory OxCodeDiffView.fromUnified(
    String unifiedDiff, {
    Key? key,
    OxCodeDiffPalette palette = OxCodeDiffPalette.paperInk,
    String? fileLabel,
    String monoFontFamily = 'IBM Plex Mono',
    double borderRadius = 12.0,
    bool showLineNumbers = true,
    bool showCopyButton = true,
    VoidCallback? onCopied,
  }) {
    return OxCodeDiffView(
      key: key,
      lines: parseUnifiedDiff(unifiedDiff),
      unifiedDiff: unifiedDiff,
      palette: palette,
      fileLabel: fileLabel,
      monoFontFamily: monoFontFamily,
      borderRadius: borderRadius,
      showLineNumbers: showLineNumbers,
      showCopyButton: showCopyButton,
      onCopied: onCopied,
    );
  }

  final List<OxDiffLine> lines;
  final String? unifiedDiff;
  final OxCodeDiffPalette palette;
  final String? fileLabel;
  final String monoFontFamily;
  final double borderRadius;
  final bool showLineNumbers;
  final bool showCopyButton;
  final VoidCallback? onCopied;

  static final RegExp _hunkHeaderRe = RegExp(
    r'^@@\s*-(\d+)(?:,(\d+))?\s+\+(\d+)(?:,(\d+))?\s*@@',
  );

  /// 解析标准 Unified Diff 文本为带旧/新行号的结构化行列表。
  static List<OxDiffLine> parseUnifiedDiff(String source) {
    final rawLines = source.replaceAll('\r\n', '\n').split('\n');
    while (rawLines.isNotEmpty && rawLines.last.isEmpty) {
      rawLines.removeLast();
    }
    final result = <OxDiffLine>[];
    var oldLine = 1;
    var newLine = 1;
    var oldRemaining = 0, newRemaining = 0;
    for (final raw in rawLines) {
      final header = _hunkHeaderRe.firstMatch(raw);
      if (header != null) {
        oldLine = int.tryParse(header[1]!) ?? 1;
        newLine = int.tryParse(header[3]!) ?? 1;
        oldRemaining = int.tryParse(header[2] ?? '1') ?? 1;
        newRemaining = int.tryParse(header[4] ?? '1') ?? 1;
        result.add(OxDiffLine(kind: OxDiffLineKind.hunk, text: raw));
        continue;
      }
      final inHunk = oldRemaining > 0 || newRemaining > 0;
      if (raw.startsWith('diff --git ')) {
        oldRemaining = newRemaining = 0;
        oldLine = newLine = 1;
      }
      final fileHeader = !inHunk &&
          (raw.startsWith('--- ') || raw.startsWith('+++ '));
      if (fileHeader || raw.startsWith(r'\ ') ||
          (raw.isNotEmpty && !' +-'.contains(raw[0]))) {
        result.add(OxDiffLine(kind: OxDiffLineKind.hunk, text: raw));
      } else if (raw.startsWith('+')) {
        newRemaining--;
        result.add(OxDiffLine(
          kind: OxDiffLineKind.added, text: raw.substring(1), newLine: newLine++,
        ));
      } else if (raw.startsWith('-')) {
        oldRemaining--;
        result.add(OxDiffLine(
          kind: OxDiffLineKind.removed, text: raw.substring(1), oldLine: oldLine++,
        ));
      } else if (inHunk || raw.isNotEmpty) {
        oldRemaining--;
        newRemaining--;
        result.add(OxDiffLine(
          kind: OxDiffLineKind.context,
          text: raw.startsWith(' ') ? raw.substring(1) : raw,
          oldLine: oldLine++, newLine: newLine++,
        ));
      }
    }
    return result;
  }

  int get addedCount =>
      lines.where((e) => e.kind == OxDiffLineKind.added).length;

  int get removedCount =>
      lines.where((e) => e.kind == OxDiffLineKind.removed).length;

  String get _rawCopyText => unifiedDiff ?? lines.map((line) {
        final prefix = switch (line.kind) {
          OxDiffLineKind.added => '+',
          OxDiffLineKind.removed => '-',
          OxDiffLineKind.hunk => '',
          OxDiffLineKind.context => ' ',
        };
        return '$prefix${line.text}';
      }).join('\n');

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final monoStyle = TextStyle(
      fontFamily: monoFontFamily,
      fontSize: 12.2,
      height: 1.55,
      color: p.textPrimary,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: p.border, width: 0.9),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius - 0.5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (fileLabel != null || showCopyButton || addedCount > 0 || removedCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: p.headerSurface,
                  border: Border(
                    bottom: BorderSide(color: p.border, width: 0.8),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        fileLabel ?? 'DIFF',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: monoStyle.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    if (addedCount > 0) ...<Widget>[
                      const SizedBox(width: 8),
                      _DiffStatPill(
                        label: '+$addedCount',
                        bg: p.addedBg,
                        fg: p.addedFg,
                        fontFamily: monoFontFamily,
                      ),
                    ],
                    if (removedCount > 0) ...<Widget>[
                      const SizedBox(width: 5),
                      _DiffStatPill(
                        label: '-$removedCount',
                        bg: p.removedBg,
                        fg: p.removedFg,
                        fontFamily: monoFontFamily,
                      ),
                    ],
                    if (showCopyButton) ...<Widget>[
                      const SizedBox(width: 8),
                      OxCopyFeedbackButton(
                        idleIcon: Icon(
                          Icons.copy_rounded,
                          size: 14,
                          color: p.textMuted,
                        ),
                        copiedIcon: Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: p.addedFg,
                        ),
                        onCopy: () async {
                          await Clipboard.setData(ClipboardData(text: _rawCopyText));
                          onCopied?.call();
                        },
                      ),
                    ],
                  ],
                ),
              ),
            _DiffPages(
              lines: lines,
              buildRow: (line) => _buildLineRow(line, p, monoStyle),
              labelStyle: monoStyle.copyWith(color: p.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLineRow(
    OxDiffLine line,
    OxCodeDiffPalette p,
    TextStyle monoStyle,
  ) {
    final Color? rowBg = switch (line.kind) {
      OxDiffLineKind.added => p.addedBg,
      OxDiffLineKind.removed => p.removedBg,
      OxDiffLineKind.hunk => p.hunkBg,
      OxDiffLineKind.context => null,
    };
    final Color fg = switch (line.kind) {
      OxDiffLineKind.added => p.addedFg,
      OxDiffLineKind.removed => p.removedFg,
      OxDiffLineKind.hunk => p.hunkFg,
      OxDiffLineKind.context => p.textPrimary,
    };
    final String marker = switch (line.kind) {
      OxDiffLineKind.added => '+',
      OxDiffLineKind.removed => '-',
      OxDiffLineKind.hunk => '',
      OxDiffLineKind.context => ' ',
    };

    return Container(
      color: rowBg,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (showLineNumbers) ...<Widget>[
            SizedBox(
              width: 22,
              child: Text(
                line.oldLine?.toString() ?? '',
                textAlign: TextAlign.right,
                style: monoStyle.copyWith(
                  fontSize: 10.8,
                  color: p.textMuted.withValues(alpha: 0.78),
                ),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 22,
              child: Text(
                line.newLine?.toString() ?? '',
                textAlign: TextAlign.right,
                style: monoStyle.copyWith(
                  fontSize: 10.8,
                  color: p.textMuted.withValues(alpha: 0.78),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          SizedBox(
            width: 12,
            child: Text(
              marker,
              style: monoStyle.copyWith(
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            line.text,
            style: monoStyle.copyWith(
              color: fg,
              fontWeight: line.kind == OxDiffLineKind.hunk
                  ? FontWeight.w600
                  : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _DiffPages extends StatefulWidget {
  const _DiffPages({
    required this.lines,
    required this.buildRow,
    required this.labelStyle,
  });

  final List<OxDiffLine> lines;
  final Widget Function(OxDiffLine) buildRow;
  final TextStyle labelStyle;

  @override
  State<_DiffPages> createState() => _DiffPagesState();
}

class _DiffPagesState extends State<_DiffPages> {
  static const _pageSize = 60;
  int _page = 0;

  @override
  void didUpdateWidget(_DiffPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_page == 0) return;
    final first = _page * _pageSize;
    if (first >= widget.lines.length ||
        widget.lines[first].text != oldWidget.lines[first].text ||
        widget.lines[first].kind != oldWidget.lines[first].kind) {
      _page = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = (widget.lines.length + _pageSize - 1) ~/ _pageSize;
    final first = _page * _pageSize;
    final end = (first + _pageSize).clamp(first, widget.lines.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (total > 1)
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            IconButton(tooltip: '上一页差异', icon: const Icon(Icons.chevron_left),
                onPressed: _page == 0 ? null : () => setState(() => _page--)),
            Text('${_page + 1} / $total', style: widget.labelStyle),
            IconButton(tooltip: '下一页差异', icon: const Icon(Icons.chevron_right),
                onPressed: _page + 1 == total ? null : () => setState(() => _page++)),
          ]),
        LayoutBuilder(builder: (context, constraints) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: constraints.maxWidth.isFinite ? constraints.maxWidth : 280,
              ),
              child: IntrinsicWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = first; i < end; i++) widget.buildRow(widget.lines[i]),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _DiffStatPill extends StatelessWidget {
  const _DiffStatPill({
    required this.label,
    required this.bg,
    required this.fg,
    required this.fontFamily,
  });

  final String label;
  final Color bg;
  final Color fg;
  final String fontFamily;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: fontFamily,
          fontSize: 10.8,
          fontWeight: FontWeight.w700,
          color: fg,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
