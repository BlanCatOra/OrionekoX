import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/features/chat/ox_chat_optical_metrics.dart';

void main() {
  group('OxChatOpticalMetrics', () {
    test('minimal 模式在圆形与方形头像及不同行高下保持视觉双间隔一致', () {
      for (final lineHeight in const [1.4, 1.55, 2.0]) {
        const fontSize = 15.5;
        const baseSpacing = 8.0;
        const actionTopInset = 6.125;
        final mCircle = OxChatOpticalMetrics.resolve(
          hasVisibleBubble: false,
          topStartRadius: 0,
          bottomStartRadius: 0,
          contentHorizontalPadding: 12,
          avatarSize: 26,
          avatarRoundness: 1.0,
          bodyFontSize: fontSize,
          bodyLineHeight: lineHeight,
          baseSpacing: baseSpacing,
          actionBarOpticalTopInset: actionTopInset,
          trimReplyTopHalfLeading: true,
          trimReplyBottomHalfLeading: true,
        );
        final mSquare = OxChatOpticalMetrics.resolve(
          hasVisibleBubble: false,
          topStartRadius: 0,
          bottomStartRadius: 0,
          contentHorizontalPadding: 12,
          avatarSize: 26,
          avatarRoundness: 0.0,
          bodyFontSize: fontSize,
          bodyLineHeight: lineHeight,
          baseSpacing: baseSpacing,
          actionBarOpticalTopInset: actionTopInset,
          trimReplyTopHalfLeading: true,
          trimReplyBottomHalfLeading: true,
        );

        expect(mCircle.avatarStartOffset, closeTo(-1.3, 0.01));
        expect(mSquare.avatarStartOffset, 0.0);
        expect(mCircle.actionBarOpticalStartInset, 0.0);

        final hl = OxChatOpticalMetrics.halfLeading(fontSize, lineHeight);
        final visualGap1 = mCircle.gapAboveReply + hl;
        final visualGap2 =
            hl + mCircle.gapBelowReply + mCircle.actionBarVerticalTranslate + actionTopInset;
        if (hl <= baseSpacing - 2.0) {
          expect(visualGap1, closeTo(baseSpacing, 0.01));
        }
        if (hl <= baseSpacing) {
          expect(visualGap2, closeTo(baseSpacing, 0.01));
        }
      }
    });

    test('paper 与 bubble 模式按圆角半径补偿角部内收与视觉双间隔', () {
      const baseSpacing = 8.0;
      const actionTopInset = 6.125;

      final sharpPaper = OxChatOpticalMetrics.resolve(
        hasVisibleBubble: true,
        topStartRadius: 0,
        bottomStartRadius: 0,
        contentHorizontalPadding: 12,
        avatarSize: 26,
        avatarRoundness: 0.6,
        bodyFontSize: 15.5,
        bodyLineHeight: 1.55,
        baseSpacing: baseSpacing,
        actionBarOpticalTopInset: actionTopInset,
        trimReplyTopHalfLeading: false,
        trimReplyBottomHalfLeading: false,
      );
      expect(sharpPaper.avatarStartOffset, 0.0);
      expect(sharpPaper.actionBarOpticalStartInset, 0.0);

      final roundPaper = OxChatOpticalMetrics.resolve(
        hasVisibleBubble: true,
        topStartRadius: 14,
        bottomStartRadius: 14,
        contentHorizontalPadding: 12,
        avatarSize: 26,
        avatarRoundness: 0.6,
        bodyFontSize: 15.5,
        bodyLineHeight: 1.55,
        baseSpacing: baseSpacing,
        actionBarOpticalTopInset: actionTopInset,
        trimReplyTopHalfLeading: false,
        trimReplyBottomHalfLeading: false,
      );
      expect(roundPaper.avatarStartOffset, greaterThan(0.0));
      expect(roundPaper.actionBarOpticalStartInset, closeTo(3.5, 0.01));
      expect(roundPaper.actionBarVerticalTranslate, 0.0);
      expect(roundPaper.gapAboveReply, closeTo(baseSpacing, 0.01));
      expect(
        roundPaper.gapBelowReply + actionTopInset,
        closeTo(baseSpacing, 0.01),
      );

      final largePaper = OxChatOpticalMetrics.resolve(
        hasVisibleBubble: true,
        topStartRadius: 28,
        bottomStartRadius: 28,
        contentHorizontalPadding: 12,
        avatarSize: 26,
        avatarRoundness: 0.6,
        bodyFontSize: 15.5,
        bodyLineHeight: 1.55,
        baseSpacing: baseSpacing,
        actionBarOpticalTopInset: actionTopInset,
        trimReplyTopHalfLeading: false,
        trimReplyBottomHalfLeading: false,
      );
      expect(largePaper.avatarStartOffset, closeTo(3.0, 0.01));
      expect(largePaper.actionBarOpticalStartInset, closeTo(6.0, 0.01));

      final bubble = OxChatOpticalMetrics.resolve(
        hasVisibleBubble: true,
        topStartRadius: 22,
        bottomStartRadius: 6,
        contentHorizontalPadding: 12,
        avatarSize: 26,
        avatarRoundness: 0.6,
        bodyFontSize: 15.5,
        bodyLineHeight: 1.55,
        baseSpacing: baseSpacing,
        actionBarOpticalTopInset: actionTopInset,
        trimReplyTopHalfLeading: false,
        trimReplyBottomHalfLeading: false,
      );
      expect(bubble.avatarStartOffset, closeTo((22 - 7.8) * 0.16, 0.01));
      expect(bubble.actionBarOpticalStartInset, closeTo(1.5, 0.01));
      expect(bubble.actionBarVerticalTranslate, 0.0);
      expect(bubble.gapAboveReply, closeTo(baseSpacing, 0.01));
      expect(bubble.gapBelowReply + actionTopInset, closeTo(baseSpacing, 0.01));
    });
  });
}
