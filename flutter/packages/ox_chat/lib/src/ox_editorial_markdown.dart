import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;
import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';
import 'package:val_latex_flutter/val_latex_flutter.dart' as latex;

import '../ox_markdown_syntax.dart';
import 'ox_code_diff_view.dart';
import 'ox_plan_questionnaire.dart';
import 'ox_streaming_caret.dart';
import 'ox_syntax_highlighter.dart';

part 'ox_editorial_code_fence.dart';
part 'ox_editorial_html.dart';
part 'ox_editorial_math.dart';

/// 纸墨编排式 Markdown 渲染主题配置。
@immutable
class OxEditorialMarkdownTheme {
  const OxEditorialMarkdownTheme({
    required this.bodyStyle,
    required this.monoStyle,
    required this.codeBg,
    required this.codeFg,
    required this.borderColor,
    required this.mutedColor,
    required this.accentColor,
    required this.copyBadgeBg,
    required this.copyBadgeFg,
    required this.successColor,
    required this.syntaxPalette,
    this.codeHeaderBg,
    this.quoteBg,
    this.showLineNumbersThreshold = 3,
  });

  final TextStyle bodyStyle;
  final TextStyle monoStyle;
  final Color codeBg;
  final Color? codeHeaderBg;
  final Color codeFg;
  final Color borderColor;
  final Color mutedColor;
  final Color accentColor;
  final Color? quoteBg;
  final Color copyBadgeBg;
  final Color copyBadgeFg;
  final Color successColor;
  final OxSyntaxPalette syntaxPalette;
  final int showLineNumbersThreshold;
}

/// 编排式 AI 对话 Markdown 渲染器。
///
/// 支持：
/// - 标题（H1–H4）、段落、水平分割线（`---`）
/// - 围栏代码块（含流式未闭合围栏容错、多语言语法高亮、行号槽、一键复制动效与 `diff` 自动差异视图）
/// - 引用块（`> ...`）与 GFM 提示框（`> [!NOTE|TIP|IMPORTANT|WARNING|CAUTION]`）
/// - 无序/有序列表、任务复选框（`- [x]` / `- [ ]`）
/// - 全宽自适应管道表（`| A | B | C |`）与双栏中文摘要表（`指标｜数值`）
/// - 行内代码、粗体、斜体、删除线与可点击链接（[onTapLink]）
/// - LaTeX 行内公式与独占多行公式，闭合后排版
/// - HTML 围栏闭合后展示可选取的静态内容和源码
/// - 流式输出态末尾呼吸光标（[OxStreamingCaret]）
class OxEditorialMarkdown extends StatelessWidget {
  const OxEditorialMarkdown({
    super.key,
    required this.text,
    required this.theme,
    this.streaming = false,
    this.onTapLink,
    this.canOpenLink,
    this.showCopyButton = true,
    this.onOpenCode,
    this.onOpenMarkdown,
    this.wrapPlanBlock,
    this.buildPlanQuestionnaire,
    this.lazyReading = false,
    this.onReadingPageChanged,
  });

  final String text;
  final OxEditorialMarkdownTheme theme;
  final bool streaming;
  final ValueChanged<String>? onTapLink;
  final bool Function(String target)? canOpenLink;

  /// 在普通代码、HTML 源码和差异块中显示复制按钮。
  final bool showCopyButton;

  /// 提供全文入口后，普通长代码块只在消息中排版开头的片段。
  final void Function(String language, String code)? onOpenCode;

  /// 打开 Markdown 文档时传递围栏在消息中的零基序号。
  final ValueChanged<int>? onOpenMarkdown;

  /// 提供计划容器时，交付完整的 Operit 计划正文及其 Markdown 原文。
  final Widget Function(Widget body, String markdown)? wrapPlanBlock;

  /// 闭合且符合 Operit 问答格式的独立块交由调用方展示。
  final Widget Function(OxPlanQuestionnaire questions)? buildPlanQuestionnaire;

  /// 在有界阅读区按需构建正文，特长段落按排版后的文字分段。
  final bool lazyReading;
  final VoidCallback? onReadingPageChanged;

  /// 从整条回复验证问答来源，忽略围栏代码和实施计划中的样例。
  static bool hasSinglePlanQuestionnaire(String source, String questionSource) {
    final lines = _MarkdownLines(source);
    var found = false;
    for (var i = 0; i < lines.length;) {
      final line = lines[i];
      final fence = OxMarkdownFence.open(line);
      if (fence != null) {
        while (++i < lines.length && !lines.closes(fence, i)) {}
        if (i < lines.length) i++;
        continue;
      }
      final math = _readDisplayMath(lines, i).block;
      if (math != null) {
        i = math.nextLine;
        continue;
      }
      final plan = OxMarkdownPlanBlock.at(i, lines.length, (j) => lines[j]);
      if (plan != null) {
        i = plan.nextLine;
        continue;
      }
      final ask = lines.planAskAt(i);
      if (ask == null) {
        i++;
        continue;
      }
      if (found || !ask.closed || lines.blockText(i, ask.nextLine) != questionSource) {
        return false;
      }
      found = true;
      i = ask.nextLine;
    }
    return found;
  }

  /// 从当前正文读取指定 Markdown 围栏。序号包含其他语言的围栏。
  static ({String text, bool closed})? markdownFenceAt(
    String source,
    int ordinal,
  ) {
    final lines = _MarkdownLines(source);
    var current = 0;
    for (var i = 0; i < lines.length;) {
      final block = lines.fenceAt(i, current);
      if (block == null) {
        i = lines.planAskAt(i)?.nextLine ?? i + 1;
        continue;
      }
      if (current == ordinal) {
        return block.isMarkdown
            ? (text: block.code, closed: block.closed)
            : null;
      }
      current++;
      i = block.nextLine;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => _OxMarkdownDocument(markdown: this);

  Widget _buildBlocks(
    BuildContext context,
    List<_MdBlock> blocks, {
    required bool showCaret,
    Widget? Function(int index, _MdBlock block)? finishedParagraph,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (var i = 0; i < blocks.length; i++) ...<Widget>[
          if (i > 0) SizedBox(height: blocks[i].topSpacing),
          (showCaret && i == blocks.length - 1
                  ? null
                  : finishedParagraph?.call(i, blocks[i])) ??
              _buildBlockWidget(
                context,
                blocks[i],
                attachCaret: showCaret && i == blocks.length - 1,
              ),
        ],
      ],
    );
  }

  List<_MdBlock> _parseBlocks(
    _MarkdownLines lines, {
    bool insidePlan = false,
    int firstLine = 0,
    int firstFenceOrdinal = 0,
    ValueChanged<_MdCheckpoint>? onCheckpoint,
  }) {
    final blocks = <_MdBlock>[];
    var i = 0;
    var fenceOrdinal = firstFenceOrdinal;
    var skipPlansBefore = 0;
    var openDisplayMath = false;
    (int, OxMarkdownPlanBlock)? pendingPlan;
    _MdCheckpoint? checkpoint;

    OxMarkdownPlanBlock? planAt(int index, String line) {
      if (wrapPlanBlock == null ||
          insidePlan ||
          index < skipPlansBefore ||
          !line.trimLeft().startsWith('<')) {
        return null;
      }
      if (pendingPlan case (final at, final plan) when at == index) return plan;
      final plan = OxMarkdownPlanBlock.at(index, lines.length, (j) => lines[j]);
      if (plan == null) return null;
      if (!plan.complete) {
        skipPlansBefore = plan.nextLine;
        return null;
      }
      pendingPlan = (index, plan);
      return plan;
    }

    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();

      if (trimmed.isEmpty) {
        i++;
        // 完整空行结束前一块。未闭合的计划可能随下一分片接管前文。
        if (onCheckpoint != null &&
            i < lines.length &&
            i >= skipPlansBefore &&
            !openDisplayMath &&
            blocks.isNotEmpty) {
          checkpoint = (
            offset: lines.startOf(i),
            line: firstLine + i,
            fenceOrdinal: fenceOrdinal,
            blocks: blocks.length,
          );
        }
        continue;
      }

      // 围栏代码块（支持未闭合流式输出）
      final code = lines.fenceAt(i, fenceOrdinal, openingLine: line);
      if (code != null) {
        blocks.add(code);
        fenceOrdinal++;
        i = code.nextLine;
        continue;
      }

      if (_displayMathOpener.hasMatch(line)) {
        final (block: math, :pending) = _readDisplayMath(lines, i);
        if (math != null) {
          blocks.add(math);
          i = math.nextLine;
        } else {
          // 追加分片后可能闭合，检查点须保留公式起始行。
          openDisplayMath = openDisplayMath || pending;
          blocks.add(_MdParagraphBlock([line]));
          i++;
        }
        continue;
      }

      final plan = planAt(i, line);
      if (plan != null) {
        final markdown = lines.planBody(i, plan);
        final body = _parseBlocks(
          _MarkdownLines(markdown),
          insidePlan: true,
          firstFenceOrdinal: fenceOrdinal,
        );
        fenceOrdinal += body.whereType<_MdCodeBlock>().length;
        blocks.add(_MdPlanBlock(firstLine + i, body, markdown));
        i = plan.nextLine;
        continue;
      }

      final ask = lines.planAskAt(i);
      if (ask != null) {
        final raw = lines.blockText(i, ask.nextLine);
        final questions =
            ask.closed && !insidePlan && i >= skipPlansBefore && buildPlanQuestionnaire != null
            ? OxPlanQuestionnaire.parse(raw)
            : null;
        blocks.add(_MdPlanAskBlock(firstLine + i, raw, questions));
        i = ask.nextLine;
        continue;
      }

      // 水平分割线
      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
        blocks.add(const _MdDividerBlock());
        i++;
        continue;
      }

      // 标题 H1–H4
      final headingMatch = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(trimmed);
      if (headingMatch != null) {
        blocks.add(
          _MdHeadingBlock(
            level: headingMatch.group(1)!.length,
            text: headingMatch.group(2)!.trim(),
          ),
        );
        i++;
        continue;
      }

      // 引用块
      if (trimmed.startsWith('>')) {
        final quoteLines = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          final stripped = lines[i].trim().substring(1).trimLeft();
          if (stripped.isNotEmpty) {
            quoteLines.add(stripped);
          }
          i++;
        }
        if (quoteLines.isNotEmpty) {
          blocks.add(_MdQuoteBlock(quoteLines));
        }
        continue;
      }

      // 管道表
      if (trimmed.startsWith('|') && trimmed.endsWith('|')) {
        final rows = <List<String>>[];
        while (i < lines.length && lines[i].trim().startsWith('|')) {
          final row = _pipeRow(lines[i].trim());
          if (row.closed && row.cells.length >= 2) {
            rows.add(row.cells);
          } else if (rows.isNotEmpty && streaming && i == lines.length - 1 &&
              row.cells.length <= rows.first.length) {
            rows.add([
              ...row.cells,
              ...List.filled(rows.first.length - row.cells.length, ''),
            ]);
          } else {
            break;
          }
          i++;
        }
        if (rows.isEmpty) {
          blocks.add(_MdParagraphBlock([lines[i++]]));
        } else {
          final hasHeader = rows.length >= 2 &&
              rows[1].length == rows.first.length &&
              rows[1].every((c) => _tableDivider.hasMatch(c));
          blocks.add(_MdTableBlock(
            headers: hasHeader ? rows.first : const [],
            rows: hasHeader ? rows.sublist(2) : rows,
          ));
        }
        continue;
      }

      // 中文双栏摘要表（键｜值）
      if (RegExp(r'^[^｜|\n]{2,10}\s*｜\s*.+$').hasMatch(trimmed)) {
        final kvLines = <String>[];
        while (i < lines.length &&
            OxMarkdownFence.open(lines[i]) == null &&
            !OxMarkdownPlanAskBlock.starts(lines[i]) &&
            RegExp(r'^[^｜|\n]{2,10}\s*｜\s*.+$').hasMatch(lines[i].trim())) {
          kvLines.add(lines[i].trim());
          i++;
        }
        if (kvLines.length >= 2) {
          final rows = kvLines.map((l) {
            final idx = l.indexOf('｜');
            return <String>[
              l.substring(0, idx).trim(),
              l.substring(idx + 1).trim(),
            ];
          }).toList(growable: false);
          blocks.add(_MdTableBlock(headers: const <String>[], rows: rows));
          continue;
        }
        blocks.add(_MdParagraphBlock(kvLines));
        continue;
      }

      // 无序 / 有序 / 任务列表
      final firstList = _tryParseListItem(
        line,
        preserveIndentation: insidePlan,
      );
      if (firstList != null) {
        final items = <_MdListItem>[firstList];
        i++;
        while (i < lines.length) {
          final nextItem = _tryParseListItem(
            lines[i],
            preserveIndentation: insidePlan,
          );
          if (nextItem == null) break;
          items.add(nextItem);
          i++;
        }
        blocks.add(_MdListBlock(items));
        continue;
      }

      // 普通段落（直到空行或下一个块级语法）
      final paraLines = <String>[];
      while (i < lines.length) {
        final cur = lines[i];
        final t = cur.trim();
        if (t.isEmpty ||
            OxMarkdownFence.open(cur) != null ||
            _displayMathOpener.hasMatch(cur) ||
            t.startsWith('>') ||
            RegExp(r'^(#{1,4})\s+').hasMatch(t) ||
            RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(t) ||
            (t.startsWith('|') && t.endsWith('|')) ||
            planAt(i, cur) != null ||
            OxMarkdownPlanAskBlock.starts(cur) ||
            _tryParseListItem(cur) != null) {
          break;
        }
        paraLines.add(cur);
        i++;
      }
      if (paraLines.isNotEmpty) {
        blocks.add(_MdParagraphBlock(paraLines));
      }
    }

    if (blocks.isEmpty) {
      blocks.add(_MdParagraphBlock(<String>[lines.source]));
    }
    if (checkpoint != null) onCheckpoint!(checkpoint);
    return blocks;
  }

  _MdListItem? _tryParseListItem(
    String rawLine, {
    bool preserveIndentation = false,
  }) {
    final trimmed = rawLine.trimLeft();
    final indentation = preserveIndentation
        ? rawLine
              .substring(0, rawLine.length - trimmed.length)
              .replaceAll('\t', '    ')
              .length
        : 0;
    final checkMatch =
        RegExp(r'^[-*•]\s+\[([ xX])\]\s+(.+)$').firstMatch(trimmed);
    if (checkMatch != null) {
      return _MdListItem(
        text: checkMatch.group(2)!,
        orderedNumber: null,
        checked: checkMatch.group(1)!.toLowerCase() == 'x',
        indentation: indentation,
      );
    }
    final bulletMatch = RegExp(r'^[-*•]\s+(.+)$').firstMatch(trimmed);
    if (bulletMatch != null) {
      return _MdListItem(
        text: bulletMatch.group(1)!,
        orderedNumber: null,
        checked: null,
        indentation: indentation,
      );
    }
    final orderedMatch = RegExp(r'^(\d{1,3})\.\s+(.+)$').firstMatch(trimmed);
    if (orderedMatch != null) {
      return _MdListItem(
        text: orderedMatch.group(2)!,
        orderedNumber: orderedMatch.group(1),
        checked: null,
        indentation: indentation,
      );
    }
    return null;
  }

  static final _tableDivider = RegExp(r'^:?-{2,}:?$');

  ({List<String> cells, bool closed}) _pipeRow(String line) {
    final cells = <String>[];
    final cell = StringBuffer();
    var start = 1;
    var closed = false;
    for (var pipe = line.indexOf('|', start); pipe >= 0; pipe = line.indexOf('|', start)) {
      var slashStart = pipe;
      while (slashStart > start && line.codeUnitAt(slashStart - 1) == 0x5c) {
        slashStart--;
      }
      if ((pipe - slashStart).isOdd) {
        cell.write(line.substring(start, pipe - 1));
        cell.write('|');
      } else {
        cell.write(line.substring(start, pipe));
        cells.add(cell.toString().trim());
        cell.clear();
        closed = pipe == line.length - 1;
      }
      start = pipe + 1;
    }
    if (!closed) {
      cell.write(line.substring(start));
      cells.add(cell.toString().trim());
    }
    return (cells: cells, closed: closed);
  }

  Widget _buildBlockWidget(
    BuildContext context,
    _MdBlock block, {
    required bool attachCaret,
  }) {
    if (block is _MdPlanAskBlock) {
      final questions = block.questions;
      return Column(
        key: ValueKey(('planask', block.startLine)),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (questions == null)
            Text(block.source, style: theme.bodyStyle)
          else
            RepaintBoundary(child: buildPlanQuestionnaire!(questions)),
          if (attachCaret)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: OxStreamingCaret(color: theme.accentColor),
              ),
            ),
        ],
      );
    }
    if (block is _MdPlanBlock) {
      return Column(
        key: ValueKey(('plan', block.startLine)),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RepaintBoundary(
            child: wrapPlanBlock!(
              _buildBlocks(context, block.body, showCaret: false),
              block.markdown,
            ),
          ),
          if (attachCaret)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: OxStreamingCaret(color: theme.accentColor),
              ),
            ),
        ],
      );
    }
    if (block is _MdCodeBlock) {
      return KeyedSubtree(
        key: ValueKey(block.ordinal),
        child: _buildCodeFence(block, attachCaret: attachCaret),
      );
    }
    if (block is _MdDisplayMath) {
      final equation = _equationWidget(
        block.equation,
        theme.bodyStyle,
        display: true,
        block: true,
      );
      if (!attachCaret) return equation;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          equation,
          const SizedBox(height: 6),
          OxStreamingCaret(color: theme.accentColor),
        ],
      );
    }
    if (block is _MdDividerBlock) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Container(
              height: 1.0,
              color: theme.borderColor.withValues(alpha: 0.8),
            ),
          ),
          if (attachCaret)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: OxStreamingCaret(color: theme.accentColor),
            ),
        ],
      );
    }
    if (block is _MdHeadingBlock) {
      final baseSize = theme.bodyStyle.fontSize ?? 15.5;
      final delta = switch (block.level) {
        1 => 3.5,
        2 => 2.2,
        3 => 1.2,
        _ => 0.4,
      };
      final style = theme.bodyStyle.copyWith(
        fontSize: baseSize + delta,
        fontWeight: FontWeight.w700,
        height: 1.35,
        letterSpacing: block.level <= 2 ? -0.2 : 0.0,
      );
      return Semantics(
        header: true,
        headingLevel: block.level,
        child: _richText(block.text, style, attachCaret: attachCaret),
      );
    }
    if (block is _MdQuoteBlock) {
      final callout = _tryParseCallout(block.lines);
      if (callout != null) {
        return _buildCalloutCard(callout, attachCaret: attachCaret);
      }
      final quoteStyle = theme.bodyStyle.copyWith(
        fontSize: (theme.bodyStyle.fontSize ?? 15.5) - 0.5,
        height: 1.6,
        color: theme.mutedColor,
      );
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: theme.quoteBg ?? theme.codeBg.withValues(alpha: 0.48),
          borderRadius: const BorderRadius.only(
            topRight: Radius.circular(9),
            bottomRight: Radius.circular(9),
          ),
          border: Border(
            left: BorderSide(color: theme.accentColor, width: 2.5),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (var i = 0; i < block.lines.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 4),
              _richText(
                block.lines[i],
                quoteStyle,
                attachCaret: attachCaret && i == block.lines.length - 1,
              ),
            ],
          ],
        ),
      );
    }
    if (block is _MdListBlock) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (var i = 0; i < block.items.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 5),
            _buildListItemRow(
              block.items[i],
              attachCaret: attachCaret && i == block.items.length - 1,
            ),
          ],
        ],
      );
    }
    if (block is _MdTableBlock) {
      if (!attachCaret) return _buildTable(block);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _buildTable(block),
          const SizedBox(height: 6),
          OxStreamingCaret(color: theme.accentColor),
        ],
      );
    }
    final para = block as _MdParagraphBlock;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (var i = 0; i < para.lines.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(height: 4),
          _richText(
            para.lines[i],
            theme.bodyStyle,
            attachCaret: attachCaret && i == para.lines.length - 1,
          ),
        ],
      ],
    );
  }

  Widget _buildListItemRow(_MdListItem item, {required bool attachCaret}) {
    final Widget marker;
    if (item.checked != null) {
      marker = Container(
        width: 15,
        height: 15,
        margin: const EdgeInsets.only(top: 5),
        decoration: BoxDecoration(
          color: item.checked! ? theme.accentColor : const Color(0x00000000),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: item.checked! ? theme.accentColor : theme.mutedColor,
            width: 1.2,
          ),
        ),
        child: item.checked!
            ? Icon(Icons.check_rounded, size: 11, color: theme.copyBadgeFg)
            : null,
      );
    } else if (item.orderedNumber != null) {
      marker = Padding(
        padding: const EdgeInsets.only(top: 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 20),
          child: Text(
            '${item.orderedNumber}.',
            style: theme.monoStyle.copyWith(
              fontSize: 13.0,
              fontWeight: FontWeight.w600,
              color: theme.accentColor,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
      );
    } else {
      marker = Padding(
        padding: const EdgeInsets.only(top: 10, left: 4, right: 4),
        child: Container(
          width: 5,
          height: 5,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: theme.accentColor.withValues(alpha: 0.85),
          ),
        ),
      );
    }

    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        marker,
        const SizedBox(width: 8),
        Expanded(
          child: _richText(
            item.text,
            item.checked == true
                ? theme.bodyStyle.copyWith(
                    color: theme.mutedColor,
                    decoration: TextDecoration.lineThrough,
                  )
                : theme.bodyStyle,
            attachCaret: attachCaret,
          ),
        ),
      ],
    );
    return item.indentation == 0
        ? row
        : Padding(
            padding: EdgeInsetsDirectional.only(
              start: (item.indentation * 5.0).clamp(0.0, 48.0),
            ),
            child: row,
          );
  }

  Widget _buildTable(_MdTableBlock table) {
    final baseBody = theme.bodyStyle.fontSize ?? 15.0;
    final cellStyle = theme.bodyStyle.copyWith(
      fontSize: (baseBody * 0.90).clamp(12.0, 19.0),
      height: 1.45,
    );
    final isTwoColumnKv =
        table.headers.isEmpty && table.rows.every((r) => r.length == 2);

    if (isTwoColumnKv) {
      return Container(
        margin: const EdgeInsets.only(top: 2),
        padding: const EdgeInsets.symmetric(vertical: 3),
        decoration: BoxDecoration(
          border: Border.symmetric(
            horizontal: BorderSide(color: theme.borderColor),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (var i = 0; i < table.rows.length; i++) ...<Widget>[
              if (i > 0)
                Container(
                  height: 0.6,
                  color: theme.borderColor.withValues(alpha: 0.55),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6.5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: <Widget>[
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 74,
                        maxWidth: 112,
                      ),
                      child: _richText(
                        table.rows[i][0],
                        cellStyle.copyWith(color: theme.mutedColor),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _richText(table.rows[i][1], cellStyle),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }

    final colCount = table.headers.isNotEmpty
        ? table.headers.length
        : (table.rows.isNotEmpty ? table.rows.first.length : 0);

    Table buildTableWidget(TableColumnWidth colWidth) {
      return Table(
        defaultColumnWidth: colWidth,
        border: TableBorder.symmetric(
          inside: BorderSide(
            color: theme.borderColor.withValues(alpha: 0.6),
            width: 0.7,
          ),
        ),
        children: <TableRow>[
          if (table.headers.isNotEmpty)
            TableRow(
              decoration: BoxDecoration(
                color: theme.codeHeaderBg ?? theme.codeBg,
              ),
              children: <Widget>[
                for (var cIdx = 0; cIdx < colCount; cIdx++)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7.5,
                    ),
                    child: _richText(
                      cIdx < table.headers.length ? table.headers[cIdx] : '',
                      cellStyle.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: ((cellStyle.fontSize ?? 13.5) * 0.94)
                            .clamp(11.5, 18.0),
                      ),
                    ),
                  ),
              ],
            ),
          for (final row in table.rows)
            TableRow(
              children: <Widget>[
                for (var cIdx = 0; cIdx < colCount; cIdx++)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    child: _richText(
                      cIdx < row.length ? row[cIdx] : '',
                      cellStyle,
                    ),
                  ),
              ],
            ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final hasWidth = constraints.maxWidth.isFinite && constraints.maxWidth > 0;
        final fullWidth = hasWidth ? constraints.maxWidth : 280.0;
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.borderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: colCount <= 4 && hasWidth
              ? SizedBox(
                  width: fullWidth,
                  child: buildTableWidget(const IntrinsicColumnWidth(flex: 1.0)),
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: fullWidth),
                    child: buildTableWidget(const IntrinsicColumnWidth()),
                  ),
                ),
        );
      },
    );
  }

  _MdCallout? _tryParseCallout(List<String> lines) {
    if (lines.isEmpty) return null;
    final match = RegExp(
      r'^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*(.*)$',
      caseSensitive: false,
    ).firstMatch(lines.first.trim());
    if (match == null) return null;
    final kind = match.group(1)!.toUpperCase();
    final firstBody = (match.group(2) ?? '').trim();
    final body = <String>[
      if (firstBody.isNotEmpty) firstBody,
      ...lines.skip(1),
    ];
    return _MdCallout(kind: kind, lines: body);
  }

  Widget _buildCalloutCard(_MdCallout callout, {required bool attachCaret}) {
    final isDarkSurface =
        (theme.bodyStyle.color ?? const Color(0xFF14181F)).computeLuminance() >
            0.45;
    final (IconData icon, String label, Color tone) = switch (callout.kind) {
      'TIP' => (
          Icons.lightbulb_outline_rounded,
          '提示',
          theme.successColor,
        ),
      'IMPORTANT' => (
          Icons.priority_high_rounded,
          '重要',
          theme.accentColor,
        ),
      'WARNING' => (
          Icons.warning_amber_rounded,
          '注意',
          isDarkSurface ? const Color(0xFFF59E0B) : const Color(0xFFB45309),
        ),
      'CAUTION' => (
          Icons.error_outline_rounded,
          '警示',
          isDarkSurface ? const Color(0xFFF87171) : const Color(0xFFB91C1C),
        ),
      _ => (
          Icons.info_outline_rounded,
          '说明',
          theme.accentColor,
        ),
    };
    final bodyStyle = theme.bodyStyle.copyWith(
      fontSize: (theme.bodyStyle.fontSize ?? 15.5) - 0.5,
      height: 1.56,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: tone.withValues(alpha: isDarkSurface ? 0.11 : 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: tone.withValues(alpha: isDarkSurface ? 0.30 : 0.24),
            width: 0.8,
          ),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(width: 3.0, color: tone),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(11, 9, 12, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(icon, size: 15, color: tone),
                          const SizedBox(width: 6),
                          Text(
                            label,
                            style: theme.bodyStyle.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: tone,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                      if (callout.lines.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 5),
                        for (var i = 0; i < callout.lines.length; i++) ...<Widget>[
                          if (i > 0) const SizedBox(height: 3),
                          _richText(
                            callout.lines[i],
                            bodyStyle,
                            attachCaret:
                                attachCaret && i == callout.lines.length - 1,
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  OxCodeDiffPalette _resolveDiffPalette() {
    if (identical(theme.syntaxPalette, OxSyntaxPalette.terminalMono)) {
      return OxCodeDiffPalette.terminalMono;
    }
    if (identical(theme.syntaxPalette, OxSyntaxPalette.obsidianGlass)) {
      return OxCodeDiffPalette.obsidianGlass;
    }
    if (identical(theme.syntaxPalette, OxSyntaxPalette.orreryAstral)) {
      return OxCodeDiffPalette.orreryAstral;
    }
    return OxCodeDiffPalette.paperInk;
  }

  Widget _buildCodeFence(
    _MdCodeBlock block, {
    bool attachCaret = false,
  }) {
    final lang = block.language;
    final showCodePreview = lazyReading && block.hasMore && onOpenCode != null;
    final diff = !showCodePreview && lang.trim().toLowerCase() == 'diff'
        ? block.code
        : null;
    if (diff != null && diff.trim().isNotEmpty) {
      final diffView = OxCodeDiffView.fromUnified(
        diff,
        fileLabel: 'DIFF',
        palette: _resolveDiffPalette(),
        showCopyButton: showCopyButton,
      );
      if (!attachCaret) return diffView;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          diffView,
          const SizedBox(height: 6),
          OxStreamingCaret(color: theme.accentColor),
        ],
      );
    }

    if (!showCodePreview &&
        block.isHtml &&
        block.closed &&
        block.end - block.start <= _HtmlFencePreview.maxSourceUnits) {
      return _HtmlFencePreview(
        source: block.code,
        theme: theme,
        builder: (preview, toggle) => _buildCodeFenceCard(
          block,
          attachCaret: attachCaret,
          htmlPreview: preview,
          toggleHtml: toggle,
        ),
      );
    }
    return _buildCodeFenceCard(block, attachCaret: attachCaret);
  }

  Widget _buildCodeFenceCard(
    _MdCodeBlock block, {
    required bool attachCaret,
    Widget? htmlPreview,
    VoidCallback? toggleHtml,
  }) {
    final opensMarkdown = block.isMarkdown && onOpenMarkdown != null;
    final limited =
        htmlPreview == null &&
        (opensMarkdown || onOpenCode != null) &&
        block.hasMore;
    final displayed = htmlPreview == null
        ? (limited ? block.preview : block.code).replaceAll('\r\n', '\n')
        : '';
    final visibleLines = limited
        ? 1 + '\n'.allMatches(displayed).length
        : block.lineCount;
    final showLineNumbers = block.lineCount >= theme.showLineNumbersThreshold;
    final codeStyle = theme.monoStyle.copyWith(
      fontSize: ((theme.monoStyle.fontSize ?? 12.5) * 0.96).clamp(11.0, 18.0),
      height: 1.52,
      color: theme.codeFg,
    );
    final displayLang = block.isMarkdown
        ? 'Markdown'
        : OxSyntaxHighlighter.displayLanguage(block.language);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: theme.codeBg,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: theme.borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
            decoration: BoxDecoration(
              color: theme.codeHeaderBg ?? theme.codeBg,
              border: Border(bottom: BorderSide(color: theme.borderColor)),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: theme.borderColor.withValues(alpha: 0.32),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            htmlPreview != null ? 'HTML 预览' : displayLang,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.monoStyle.copyWith(
                              fontSize: 10.8,
                              fontWeight: FontWeight.w600,
                              color: theme.mutedColor,
                            ),
                          ),
                        ),
                      ),
                      if (showLineNumbers && htmlPreview == null) ...<Widget>[
                        const SizedBox(width: 8),
                        Text(
                          '${block.lineCount} 行',
                          style: theme.monoStyle.copyWith(
                            fontSize: 10.5,
                            color: theme.mutedColor.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (showCopyButton) OxCopyFeedbackButton(
                  onCopy: () =>
                      Clipboard.setData(ClipboardData(text: block.code)),
                  semanticLabel: block.isHtml ? '复制 HTML 源码' : '复制代码片段',
                  copiedLabel: '已复制',
                  badgeBackgroundColor: theme.copyBadgeBg,
                  badgeTextColor: theme.copyBadgeFg,
                  idleIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.content_copy_rounded,
                        size: 13,
                        color: theme.mutedColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '复制',
                        style: theme.bodyStyle.copyWith(
                          fontSize: 11.5,
                          height: 1.2,
                          color: theme.mutedColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  copiedIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: theme.successColor,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '已复制',
                        style: theme.bodyStyle.copyWith(
                          fontSize: 11.5,
                          height: 1.2,
                          color: theme.successColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (htmlPreview != null)
            htmlPreview
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (showLineNumbers) ...<Widget>[
                    Padding(
                      padding: const EdgeInsets.only(right: 11),
                      child: Text(
                        List<String>.generate(
                          visibleLines,
                          (idx) => '${idx + 1}'.padLeft(
                            visibleLines >= 10 ? 2 : 1,
                            ' ',
                          ),
                        ).join('\n'),
                        textAlign: TextAlign.right,
                        style: codeStyle.copyWith(
                          color: theme.mutedColor.withValues(alpha: 0.62),
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      width: 0.8,
                      height: visibleLines * 18.6,
                      margin: const EdgeInsets.only(right: 11),
                      color: theme.borderColor.withValues(alpha: 0.55),
                    ),
                  ],
                  _FenceHighlight(
                    code: displayed,
                    language: block.language,
                    style: codeStyle,
                    palette: theme.syntaxPalette,
                    caretColor: attachCaret ? theme.accentColor : null,
                  ),
                ],
              ),
            ),
          if (toggleHtml != null || opensMarkdown || limited)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Wrap(
                children: [
                  if (toggleHtml != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: theme.accentColor,
                      ),
                      icon: Icon(
                        htmlPreview == null
                            ? Icons.article_outlined
                            : Icons.code,
                        size: 16,
                      ),
                      label: Text(
                        htmlPreview == null ? '预览 HTML' : '查看 HTML 源码',
                      ),
                      onPressed: toggleHtml,
                    ),
                  if (opensMarkdown || limited)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: theme.accentColor,
                      ),
                      icon: const Icon(Icons.article_outlined, size: 16),
                      label: Text(opensMarkdown ? '预览 Markdown' : '查看完整代码'),
                      onPressed: opensMarkdown
                          ? () => onOpenMarkdown!(block.ordinal)
                          : () => onOpenCode!(displayLang, block.code),
                    ),
                ],
              ),
            ),
          if (htmlPreview != null && attachCaret)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: OxStreamingCaret(color: theme.accentColor),
              ),
            ),
        ],
      ),
    );
  }

  Widget _richText(
    String line,
    TextStyle style, {
    bool attachCaret = false,
  }) {
    final children = _parseInline(line, style);
    if (lazyReading && !attachCaret && line.length > _OxPagedInline.pageSize) {
      return _OxPagedInline(
        source: line,
        spans: children,
        style: style,
        styleKey: _OxMarkdownDocumentState._paragraphStyle(theme),
        onPageChanged: onReadingPageChanged,
      );
    }
    if (attachCaret) {
      children.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: OxStreamingCaret(
            color: theme.accentColor,
            height: (style.fontSize ?? 15.5) * 0.95,
          ),
        ),
      );
    }
    return Text.rich(TextSpan(style: style, children: children));
  }

  static final _inlineMarkers = RegExp(
    r'\\.|`+|\*+|~+|\[|\$|https?://',
    caseSensitive: false,
  );
  static final _escapedDollar = RegExp(r'(?<!\\)(?:\\\\)*\\\$');

  static String _literalDollars(String text) => text.replaceAllMapped(
    _escapedDollar,
    (match) => '${text.substring(match.start, match.end - 2)}\$',
  );

  InlineSpan _linkSpan(String label, String url, TextStyle style) {
    if (canOpenLink?.call(url) == false) return TextSpan(text: label);
    final linkStyle = style.copyWith(
      color: theme.accentColor,
      fontWeight: FontWeight.w500,
      decoration: TextDecoration.underline,
      decorationColor: theme.accentColor.withValues(alpha: 0.45),
    );
    final open = onTapLink;
    if (open == null || url.isEmpty) {
      return TextSpan(text: label, style: linkStyle);
    }
    return WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: Semantics(
        link: true,
        child: InkWell(
          onTap: () => open(url),
          child: Text(label, style: linkStyle),
        ),
      ),
    );
  }

  List<InlineSpan> _parseInline(String line, TextStyle style) {
    final spans = <InlineSpan>[];
    final syntax = OxMarkdownInlineSyntax(line);
    final markers = _inlineMarkers.allMatches(line);
    final math = _scanInlineMath(line, markers, syntax);
    var cursor = 0;

    void addText(int start, int end) {
      if (end > start) {
        spans.add(TextSpan(text: _literalDollars(line.substring(start, end))));
      }
    }

    TextSpan emphasized(int start, int end, TextStyle emphasis) {
      final children = <InlineSpan>[];
      var offset = start;
      for (final entry in math.entries) {
        if (entry.key < offset || entry.value.end > end) continue;
        if (entry.key > offset) {
          children.add(
            TextSpan(text: _literalDollars(line.substring(offset, entry.key))),
          );
        }
        children.add(_inlineEquationSpan(entry.value, emphasis));
        offset = entry.value.end;
      }
      if (children.isEmpty) {
        return TextSpan(
          text: _literalDollars(line.substring(start, end)),
          style: emphasis,
        );
      }
      if (offset < end) {
        children.add(
          TextSpan(text: _literalDollars(line.substring(offset, end))),
        );
      }
      return TextSpan(style: emphasis, children: children);
    }

    for (final mark in markers) {
      final start = mark.start;
      if (start < cursor) continue;
      final formula = math[start];
      if (formula != null) {
        addText(cursor, start);
        spans.add(_inlineEquationSpan(formula, style));
        cursor = formula.end;
        continue;
      }
      if (mark[0]!.endsWith('://')) {
        final end = syntax.webUrlEnd(start);
        if (end <= mark.end || streaming && end == line.length) continue;
        addText(cursor, start);
        final url = line.substring(start, end);
        spans.add(_linkSpan(url, url, style));
        cursor = end;
        continue;
      }
      final marker = line[start];
      var labelEnd = -1;
      int end;
      if (marker == '[') {
        final link = _readInlineLink(syntax, start);
        if (link == null) continue;
        labelEnd = link.labelEnd;
        end = link.end;
      } else if (marker == '`') {
        end = syntax.codeEnd(start);
      } else {
        end = syntax.emphasisEnd(start);
      }
      if (end <= start) continue;
      addText(cursor, start);
      final token = line.substring(start, end);
      if (marker == '`') {
        final code = line.substring(mark.end, end - (mark.end - start));
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
              decoration: BoxDecoration(
                color: theme.codeBg,
                borderRadius: BorderRadius.circular(4.5),
                border: Border.all(
                  color: theme.borderColor.withValues(alpha: 0.55),
                  width: 0.6,
                ),
              ),
              child: Text(
                code,
                style: theme.monoStyle.copyWith(
                  fontSize: (style.fontSize ?? 15.5) * 0.8,
                  color: theme.codeFg,
                ),
              ),
            ),
          ),
        );
      } else if (token.startsWith('**') &&
          token.endsWith('**') &&
          token.length >= 4) {
        spans.add(
          emphasized(
            start + 2,
            end - 2,
            style.copyWith(fontWeight: FontWeight.w700),
          ),
        );
      } else if (token.startsWith('~~') &&
          token.endsWith('~~') &&
          token.length >= 4) {
        spans.add(
          emphasized(
            start + 2,
            end - 2,
            style.copyWith(
              color: theme.mutedColor,
              decoration: TextDecoration.lineThrough,
            ),
          ),
        );
      } else if (labelEnd >= 0) {
        final label = line.substring(start + 1, labelEnd - 1);
        final url = syntax.linkTarget(labelEnd, end);
        spans.add(_linkSpan(label, url, style));
      } else if (token.startsWith('*') &&
          token.endsWith('*') &&
          token.length >= 3) {
        spans.add(
          emphasized(
            start + 1,
            end - 1,
            style.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      } else {
        spans.add(TextSpan(text: token));
      }
      cursor = end;
    }

    addText(cursor, line.length);
    if (spans.isEmpty) {
      spans.add(const TextSpan(text: ''));
    }
    return spans;
  }
}

typedef _MdCheckpoint = ({
  int offset,
  int line,
  int fenceOrdinal,
  int blocks,
});

class _OxMarkdownDocument extends StatefulWidget {
  const _OxMarkdownDocument({required this.markdown});

  final OxEditorialMarkdown markdown;

  @override
  State<_OxMarkdownDocument> createState() => _OxMarkdownDocumentState();
}

class _OxMarkdownDocumentState extends State<_OxMarkdownDocument> {
  final _finishedBlocks = <_MdBlock>[];
  final _paragraphs = <_MdParagraphBlock, Widget?>{};
  var _resume = (offset: 0, line: 0, fenceOrdinal: 0);
  _MarkdownLines? _tailLines;
  late List<_MdBlock> _blocks;
  List<({_MdBlock block, double gap})>? _readingRows;

  static Object _paragraphStyle(OxEditorialMarkdownTheme theme) => (
    theme.bodyStyle,
    theme.monoStyle,
    theme.codeBg,
    theme.codeHeaderBg,
    theme.codeFg,
    theme.borderColor,
    theme.mutedColor,
    theme.accentColor,
    theme.quoteBg,
    theme.copyBadgeBg,
    theme.copyBadgeFg,
    theme.successColor,
    theme.syntaxPalette,
    theme.showLineNumbersThreshold,
  );

  @override
  void initState() {
    super.initState();
    _parseDocument();
  }

  @override
  void didUpdateWidget(_OxMarkdownDocument oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.markdown;
    final next = widget.markdown;
    if (_paragraphStyle(old.theme) != _paragraphStyle(next.theme)) {
      _paragraphs.clear();
    }
    final sameSyntax =
        (old.wrapPlanBlock == null) == (next.wrapPlanBlock == null) &&
        (old.buildPlanQuestionnaire == null) ==
            (next.buildPlanQuestionnaire == null);
    if (sameSyntax && old.text == next.text && old.streaming == next.streaming) {
      return;
    }
    if (!sameSyntax || !next.text.startsWith(old.text)) {
      _finishedBlocks.clear();
      _paragraphs.clear();
      _resume = (offset: 0, line: 0, fenceOrdinal: 0);
      _tailLines = null;
    }
    _parseDocument();
  }

  void _parseDocument() {
    _readingRows = null;
    final markdown = widget.markdown;
    final tail = markdown.text.substring(_resume.offset);
    if (_finishedBlocks.isNotEmpty && tail.trim().isEmpty) {
      _blocks = _finishedBlocks;
      _tailLines = null;
      return;
    }

    final lines = _tailLines ?? _MarkdownLines(tail);
    if (_tailLines != null) lines.append(tail);
    _MdCheckpoint? checkpoint;
    final parsed = markdown._parseBlocks(
      lines,
      firstLine: _resume.line,
      firstFenceOrdinal: _resume.fenceOrdinal,
      onCheckpoint: (value) => checkpoint = value,
    );
    _tailLines = checkpoint == null && markdown.streaming ? lines : null;
    if (checkpoint case final end?) {
      // 代码块只保留自己的正文，释放解析时使用的整段输入。
      _finishedBlocks.addAll(
        parsed.take(end.blocks).map(
          (block) => block is _MdCodeBlock ? block.retainBody() : block,
        ),
      );
      _resume = (
        offset: _resume.offset + end.offset,
        line: end.line,
        fenceOrdinal: end.fenceOrdinal,
      );
      parsed.removeRange(0, end.blocks);
    }
    _blocks = _finishedBlocks.isEmpty ? parsed : [..._finishedBlocks, ...parsed];
  }

  @override
  Widget build(BuildContext context) {
    final markdown = widget.markdown;
    if (markdown.lazyReading) {
      final rows = _readingRows ??= _buildReadingRows();
      return ListView.builder(
        primary: false,
        padding: EdgeInsets.zero,
        addAutomaticKeepAlives: false,
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final row = rows[index];
          return Padding(
            padding: EdgeInsets.only(top: row.gap),
            child: markdown._buildBlockWidget(
              context,
              row.block,
              attachCaret: markdown.streaming && index == rows.length - 1,
            ),
          );
        },
      );
    }
    return markdown._buildBlocks(
      context,
      _blocks,
      showCaret: markdown.streaming,
      finishedParagraph: (index, block) {
        if (index >= _finishedBlocks.length || block is! _MdParagraphBlock) {
          return null;
        }
        return _paragraphs.putIfAbsent(block, () {
          // 链接的可用性和交互随当前会话变化。
          if (block.lines.any((line) => line.contains('['))) return null;
          return markdown._buildBlockWidget(context, block, attachCaret: false);
        });
      },
    );
  }

  List<({_MdBlock block, double gap})> _buildReadingRows() {
    final rows = <({_MdBlock block, double gap})>[];
    for (final block in _blocks) {
      var gap = rows.isEmpty ? 0.0 : block.topSpacing;
      void add(_MdBlock part, double nextGap) {
        rows.add((block: part, gap: gap));
        gap = nextGap;
      }

      switch (block) {
        case _MdParagraphBlock(:final lines):
          for (final line in lines) {
            add(_MdParagraphBlock([line]), 4);
          }
        case _MdListBlock(:final items):
          for (final item in items) {
            add(_MdListBlock([item]), 5);
          }
        case _MdTableBlock(:final headers, rows: final cells)
            when cells.length > 12:
          for (var i = 0; i < cells.length; i += 12) {
            add(
              _MdTableBlock(headers: headers, rows: cells.skip(i).take(12).toList()),
              4,
            );
          }
        case _MdQuoteBlock(:final lines) when lines.length > 12:
          for (var i = 0; i < lines.length; i += 12) {
            add(_MdQuoteBlock(lines.skip(i).take(12).toList()), 4);
          }
        default:
          add(block, 0);
      }
    }
    return rows;
  }
}

class _OxPagedInline extends StatefulWidget {
  const _OxPagedInline({
    required this.source,
    required this.spans,
    required this.style,
    this.styleKey,
    this.onPageChanged,
  });

  static const pageSize = 4096;

  final String source;
  final List<InlineSpan> spans;
  final TextStyle style;
  final Object? styleKey;
  final VoidCallback? onPageChanged;

  @override
  State<_OxPagedInline> createState() => _OxPagedInlineState();
}

class _OxPagedInlineState extends State<_OxPagedInline> {
  late var _pages = _splitPages();
  int _page = 0;

  @override
  void didUpdateWidget(covariant _OxPagedInline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.source != oldWidget.source ||
        widget.style != oldWidget.style ||
        widget.styleKey != oldWidget.styleKey) {
      _pages = _splitPages();
      _page = _page.clamp(0, _pages.length - 1);
    }
  }

  List<List<InlineSpan>> _splitPages() {
    final pages = <List<InlineSpan>>[[]];
    var available = _OxPagedInline.pageSize;
    void nextPage() {
      pages.add([]);
      available = _OxPagedInline.pageSize;
    }

    // 先解析完整行，再切分渲染后的文字，强调和内联代码的边界仍来自原解析器。
    void add(InlineSpan span, TextStyle? parentStyle) {
      if (span is! TextSpan) {
        if (available <= 0) nextPage();
        pages.last.add(span);
        available--;
        return;
      }
      final style = parentStyle?.merge(span.style) ?? span.style;
      final text = span.text ?? '';
      if (text.length <= available) {
        if (text.isNotEmpty) pages.last.add(TextSpan(text: text, style: style));
        available -= text.length;
      } else {
        final piece = StringBuffer();
        void flush() {
          if (piece.isEmpty) return;
          pages.last.add(TextSpan(text: piece.toString(), style: style));
          piece.clear();
        }

        for (final grapheme in text.characters) {
          if (grapheme.length > available && available < _OxPagedInline.pageSize) {
            flush();
            nextPage();
          }
          piece.write(grapheme);
          available -= grapheme.length;
        }
        flush();
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        add(child, style);
      }
    }

    for (final span in widget.spans) {
      add(span, null);
    }
    return pages;
  }

  void _changePage(int page) {
    widget.onPageChanged?.call();
    setState(() => _page = page);
  }

  @override
  Widget build(BuildContext context) {
    final text = Text.rich(
      TextSpan(style: widget.style, children: _pages[_page]),
      key: ValueKey(_page),
    );
    if (_pages.length == 1) return text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: '上一段排版',
              icon: const Icon(Icons.chevron_left),
              onPressed: _page > 0 ? () => _changePage(_page - 1) : null,
            ),
            Text('${_page + 1} / ${_pages.length}', style: widget.style),
            IconButton(
              tooltip: '下一段排版',
              icon: const Icon(Icons.chevron_right),
              onPressed: _page + 1 < _pages.length
                  ? () => _changePage(_page + 1)
                  : null,
            ),
          ],
        ),
        text,
      ],
    );
  }
}

sealed class _MdBlock {
  const _MdBlock();
  double get topSpacing => 10.0;
}

class _MdHeadingBlock extends _MdBlock {
  const _MdHeadingBlock({required this.level, required this.text});
  final int level;
  final String text;
  @override
  double get topSpacing => level <= 2 ? 14.0 : 11.0;
}

class _MdParagraphBlock extends _MdBlock {
  const _MdParagraphBlock(this.lines);
  final List<String> lines;
}

class _MdQuoteBlock extends _MdBlock {
  const _MdQuoteBlock(this.lines);
  final List<String> lines;
}

class _MdCallout {
  const _MdCallout({required this.kind, required this.lines});
  final String kind;
  final List<String> lines;
}

class _MdDividerBlock extends _MdBlock {
  const _MdDividerBlock();
}

class _MdPlanBlock extends _MdBlock {
  const _MdPlanBlock(this.startLine, this.body, this.markdown);
  final int startLine;
  final List<_MdBlock> body;
  final String markdown;
}

class _MdPlanAskBlock extends _MdBlock {
  const _MdPlanAskBlock(this.startLine, this.source, this.questions);
  final int startLine;
  final String source;
  final OxPlanQuestionnaire? questions;
}

class _MdListItem {
  const _MdListItem({
    required this.text,
    required this.orderedNumber,
    required this.checked,
    required this.indentation,
  });
  final String text;
  final String? orderedNumber;
  final bool? checked;
  final int indentation;
}

class _MdListBlock extends _MdBlock {
  const _MdListBlock(this.items);
  final List<_MdListItem> items;
}

class _MdTableBlock extends _MdBlock {
  const _MdTableBlock({required this.headers, required this.rows});
  final List<String> headers;
  final List<List<String>> rows;
}
