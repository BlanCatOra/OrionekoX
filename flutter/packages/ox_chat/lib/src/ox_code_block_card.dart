import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:ox_motion/ox_motion.dart';

import 'ox_syntax_highlighter.dart';

/// 独立可复用的书刊级语法高亮代码/日志卡片（[OxCodeBlockCard]）。
///
/// 统一封装：
/// - 顶栏语言徽章 + 可选文件名 + 行数计量 + 一键复制反馈（[OxCopyFeedbackButton]）
/// - 可选等宽行号边栏（`showLineNumbers`）
/// - 四套主题自适应语法高亮（[OxSyntaxHighlighter]）
/// - 横向安全滚动，确保 `360dp` 窄屏与 `1.35x` 字体缩放下零溢出
class OxCodeBlockCard extends StatelessWidget {
  const OxCodeBlockCard({
    super.key,
    required this.code,
    this.language = '',
    this.title,
    this.showLineNumbers = true,
    this.showCopyButton = true,
    required this.surfaceColor,
    required this.headerColor,
    required this.borderColor,
    required this.mutedColor,
    required this.copyBadgeBg,
    required this.copyBadgeFg,
    required this.successColor,
    required this.palette,
    this.monoStyle,
    this.labelStyle,
    this.borderRadius = 11.0,
    this.onCopied,
    this.copyText,
  });

  final String code;
  final String language;
  final String? title;
  final bool showLineNumbers;
  final bool showCopyButton;
  final Color surfaceColor;
  final Color headerColor;
  final Color borderColor;
  final Color mutedColor;
  final Color copyBadgeBg;
  final Color copyBadgeFg;
  final Color successColor;
  final OxSyntaxPalette palette;
  final TextStyle? monoStyle;
  final TextStyle? labelStyle;
  final double borderRadius;
  final VoidCallback? onCopied;
  /// 预览省略长内容时，复制此处提供的全文。
  final String? copyText;

  @override
  Widget build(BuildContext context) {
    final normalizedCode = code.trimRight();
    final lines = normalizedCode.isEmpty
        ? const <String>['']
        : normalizedCode.split('\n');
    final langLabel = language.trim().isEmpty
        ? 'TEXT'
        : OxSyntaxHighlighter.displayLanguage(language).toUpperCase();
    final resolvedCodeSize = (monoStyle?.fontSize ?? 12.2).clamp(11.0, 18.0);
    final codeTextStyle = (monoStyle ??
            const TextStyle(
              fontFamily: 'monospace',
              height: 1.55,
            ))
        .copyWith(
      fontSize: resolvedCodeSize,
      height: 1.55,
    );
    final resolvedMetaSize = ((labelStyle?.fontSize ?? 11.5) * 0.92).clamp(10.0, 15.0);
    final metaStyle = (labelStyle ??
            const TextStyle(
              fontWeight: FontWeight.w600,
              letterSpacing: 0.7,
            ))
        .copyWith(
      fontSize: resolvedMetaSize,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.7,
      color: mutedColor,
    );

    final gutterDigits = lines.length.toString().length.clamp(2, 4);
    final highlighted = OxSyntaxHighlighter.highlight(
      normalizedCode,
      language: language,
      baseStyle: codeTextStyle,
      palette: palette,
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: borderColor, width: 0.85),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // 顶栏：语言标签 / 标题 / 行数 + 一键复制
            Container(
              padding: const EdgeInsets.fromLTRB(11, 7, 9, 7),
              decoration: BoxDecoration(
                color: headerColor,
                border: Border(
                  bottom: BorderSide(color: borderColor, width: 0.75),
                ),
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: surfaceColor,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: borderColor, width: 0.7),
                    ),
                    child: Text(
                      langLabel,
                      maxLines: 1,
                      style: metaStyle.copyWith(
                        fontSize: 9.8,
                        color: palette.keyword,
                      ),
                    ),
                  ),
                  if (title != null && title!.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title!.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: metaStyle.copyWith(
                          letterSpacing: 0.2,
                          color: palette.plain,
                        ),
                      ),
                    ),
                  ] else
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          '${lines.length} LINES',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: metaStyle.copyWith(
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (showCopyButton) ...<Widget>[
                    const SizedBox(width: 8),
                    OxCopyFeedbackButton.clipboard(
                      textToCopy: copyText ?? normalizedCode,
                      copiedLabel: '已复制',
                      badgeBackgroundColor: copyBadgeBg,
                      badgeTextColor: copyBadgeFg,
                      onCopied: onCopied,
                      idleIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.copy_rounded,
                            size: 13.5,
                            color: mutedColor,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '复制',
                            style: metaStyle.copyWith(letterSpacing: 0.2),
                          ),
                        ],
                      ),
                      copiedIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.check_rounded,
                            size: 14.0,
                            color: successColor,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '已复制',
                            style: metaStyle.copyWith(
                              letterSpacing: 0.2,
                              color: successColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // 正文区：可选行号边栏 + 横向可滚语法高亮代码
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(10, 10, 14, 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (showLineNumbers) ...<Widget>[
                    Padding(
                      padding: const EdgeInsets.only(right: 11),
                      child: Text(
                        List<String>.generate(
                          lines.length,
                          (i) => (i + 1).toString().padLeft(gutterDigits, ' '),
                        ).join('\n'),
                        textAlign: TextAlign.right,
                        style: codeTextStyle.copyWith(
                          color: mutedColor.withValues(alpha: 0.56),
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  ],
                  Text.rich(highlighted),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
