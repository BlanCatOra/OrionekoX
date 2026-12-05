import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

/// Optical alignment and balanced vertical gap metrics for a chat message turn.
///
/// Compensates for Material icon internal canvas margins, rounded-corner optical
/// recession on avatars/bubbles, and typography half-leading in borderless mode.
@immutable
class OxChatOpticalMetrics {
  const OxChatOpticalMetrics({
    required this.avatarStartOffset,
    required this.actionBarOpticalStartInset,
    required this.gapAboveReply,
    required this.gapBelowReply,
    required this.actionBarVerticalTranslate,
  });

  /// Horizontal offset from the reading axis start for the avatar header.
  /// Negative in borderless mode (subtle circular overhang); non-negative in
  /// card/bubble mode (subtle corner-curve tuck above topStart).
  final double avatarStartOffset;

  /// Horizontal inset from the reading axis start for the painted ink of the
  /// first action icon and wrapped metadata below a rounded bubble/card.
  final double actionBarOpticalStartInset;

  /// Physical gap between the avatar header and reply slot so Visual Gap 1
  /// matches `baseSpacing`.
  final double gapAboveReply;

  /// Physical gap between the reply slot and action bar (`>= 0`).
  final double gapBelowReply;

  /// Non-positive vertical translate (`<= 0`) applied to the action bar when
  /// borderless half-leading + icon top inset exceeds `baseSpacing`.
  final double actionBarVerticalTranslate;

  static bool startsWithPlainText(String text) {
    final trimmed = text.trimLeft();
    if (trimmed.isEmpty) return false;
    return !(trimmed.startsWith('```') ||
        trimmed.startsWith('~~~') ||
        trimmed.startsWith('|') ||
        trimmed.startsWith('---') ||
        trimmed.startsWith('***') ||
        trimmed.startsWith('___') ||
        trimmed.startsWith('>') ||
        trimmed.startsWith('#'));
  }

  static bool endsWithPlainText(String text) {
    final trimmed = text.trimRight();
    if (trimmed.isEmpty) return false;
    return !(trimmed.endsWith('```') ||
        trimmed.endsWith('~~~') ||
        trimmed.endsWith('|') ||
        trimmed.endsWith('---') ||
        trimmed.endsWith('***') ||
        trimmed.endsWith('___'));
  }

  static double halfLeading(double fontSize, double lineHeight) =>
      math.max(0.0, fontSize * (lineHeight - 1.0) / 2.0);

  static OxChatOpticalMetrics resolve({
    required bool hasVisibleBubble,
    required double topStartRadius,
    required double bottomStartRadius,
    required double contentHorizontalPadding,
    required double avatarSize,
    required double avatarRoundness,
    required double bodyFontSize,
    required double bodyLineHeight,
    required double baseSpacing,
    required double actionBarOpticalTopInset,
    required bool trimReplyTopHalfLeading,
    required bool trimReplyBottomHalfLeading,
  }) {
    final avatarRadius = avatarSize * avatarRoundness.clamp(0.0, 1.0) / 2.0;
    final double avatarStartOffset = hasVisibleBubble
        ? (math.max(0.0, topStartRadius - avatarRadius) * 0.16).clamp(0.0, 3.0)
        : -(avatarRadius * 0.10).clamp(0.0, 1.5);

    final double actionBarOpticalStartInset = hasVisibleBubble
        ? (bottomStartRadius * 0.25).clamp(0.0, contentHorizontalPadding * 0.5)
        : 0.0;

    final hl = halfLeading(bodyFontSize, bodyLineHeight);
    final double topTrim = trimReplyTopHalfLeading
        ? hl.clamp(0.0, math.max(0.0, baseSpacing - 2.0))
        : 0.0;
    final double bottomTrim = trimReplyBottomHalfLeading
        ? hl.clamp(0.0, math.max(0.0, baseSpacing))
        : 0.0;

    final gapAboveReply = math.max(2.0, baseSpacing - topTrim);
    final rawGapBelow = baseSpacing - actionBarOpticalTopInset - bottomTrim;
    final gapBelowReply = rawGapBelow > 0.0 ? rawGapBelow : 0.0;
    final actionBarVerticalTranslate = rawGapBelow < 0.0 ? rawGapBelow : 0.0;

    return OxChatOpticalMetrics(
      avatarStartOffset: avatarStartOffset,
      actionBarOpticalStartInset: actionBarOpticalStartInset,
      gapAboveReply: gapAboveReply,
      gapBelowReply: gapBelowReply,
      actionBarVerticalTranslate: actionBarVerticalTranslate,
    );
  }
}
