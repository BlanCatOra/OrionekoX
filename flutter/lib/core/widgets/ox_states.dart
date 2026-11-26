import 'dart:ui' show SemanticsRole;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_badge.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_card.dart';
import 'package:ox_motion/ox_motion.dart';

/// 覆盖全应用的十种边界状态。
enum OxStateKind {
  firstEmpty,
  noResults,
  loading,
  partial,
  failed,
  noPermission,
  deleted,
  unavailable,
  unknownResult,
  timeout,
}

class OxEmptyState extends StatelessWidget {
  const OxEmptyState({
    super.key,
    required this.title,
    required this.actionHint,
    required this.actionLabel,
    required this.onAction,
    this.icon = Icons.inbox_outlined,
    this.actionTone = OxButtonTone.primary,
  });

  final String title;
  final String actionHint;
  final String actionLabel;
  final VoidCallback onAction;
  final IconData icon;
  final OxButtonTone actionTone;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: c.surfaceMuted,
              borderRadius: t.radius.controlBorderRadius,
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 19, color: c.contentPrimary),
          ),
          SizedBox(height: sp.sm),
          Text(title, style: t.typography.cardTitle),
          SizedBox(height: sp.xs),
          Text(actionHint, style: t.typography.bodyMuted),
          SizedBox(height: sp.md),
          OxButton(
            label: actionLabel,
            tone: actionTone,
            onPressed: onAction,
          ),
        ],
      ),
    );
  }
}

class OxErrorState extends StatelessWidget {
  const OxErrorState({
    super.key,
    required this.whatHappened,
    required this.howToFix,
    this.retryLabel = '重试',
    this.onRetry,
    this.secondaryLabel,
    this.onSecondary,
    this.preservedWorkNote,
  });

  final String whatHappened;
  final String howToFix;
  final String retryLabel;
  final VoidCallback? onRetry;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final String? preservedWorkNote;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline, size: 18, color: c.danger),
              SizedBox(width: sp.xs + 2),
              Expanded(
                child: Text(
                  whatHappened,
                  style: t.typography.cardTitle.copyWith(color: c.danger),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          SizedBox(height: sp.sm),
          Text(howToFix, style: t.typography.body),
          if (preservedWorkNote != null && preservedWorkNote!.isNotEmpty) ...[
            SizedBox(height: sp.xs + 2),
            OxBadge(label: preservedWorkNote!, tone: OxBadgeTone.success),
          ],
          if (onRetry != null || onSecondary != null) ...[
            SizedBox(height: sp.md),
            Wrap(
              spacing: sp.sm,
              runSpacing: sp.sm,
              children: [
                if (onRetry != null)
                  OxButton(
                    label: retryLabel,
                    tone: OxButtonTone.primary,
                    onPressed: onRetry,
                  ),
                if (onSecondary != null && secondaryLabel != null)
                  OxButton(
                    label: secondaryLabel!,
                    tone: OxButtonTone.secondary,
                    onPressed: onSecondary,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class OxLoadingState extends StatelessWidget {
  const OxLoadingState({
    super.key,
    required this.title,
    this.progress,
    this.stage,
    this.leadingIcon,
  });

  final String title;
  final double? progress;
  final String? stage;
  final IconData? leadingIcon;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final clamped = progress?.clamp(0.0, 1.0);
    final percentText =
        clamped != null ? '${(clamped * 100).round()}%' : null;

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (leadingIcon != null) ...[
                Icon(leadingIcon, size: 19, color: c.accent),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title,
                  style: t.typography.cardTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (percentText != null)
                OxBadge(label: percentText, tone: OxBadgeTone.accent)
              else if (stage != null)
                OxBadge(label: stage!, tone: OxBadgeTone.neutral),
            ],
          ),
          SizedBox(height: sp.md),
          if (clamped != null)
            OxSpringProgressBar(
              value: clamped,
              height: 6,
              trackColor: c.surfaceMuted,
              fillColor: c.accent,
              borderRadius: t.radius.chipBorderRadius.topLeft.x,
            )
          else
            ClipRRect(
              borderRadius: t.radius.chipBorderRadius,
              child: OxMotionScope.of(context).isReduced
                  ? Semantics(
                      role: SemanticsRole.loadingSpinner,
                      child: Container(
                        height: 6,
                        color: c.surfaceSubtle,
                        alignment: Alignment.center,
                        child: Container(
                          width: sp.lg,
                          height: 6,
                          decoration: BoxDecoration(
                            color: c.accent,
                            borderRadius: t.radius.chipBorderRadius,
                          ),
                        ),
                      ),
                    )
                  : LinearProgressIndicator(
                      minHeight: 6,
                      backgroundColor: c.surfaceSubtle,
                      valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                    ),
            ),
        ],
      ),
    );
  }
}

/// 统一十态边界视图：覆盖首次、无结果、加载、部分内容、失败、无权限、
/// 已删除、不可用、结果未知与超时，并明确呈现已保留内容与下一步操作。
class OxBoundaryStateView extends StatelessWidget {
  const OxBoundaryStateView({
    super.key,
    required this.kind,
    required this.title,
    required this.description,
    this.preservedWork,
    this.primaryLabel,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  final OxStateKind kind;
  final String title;
  final String description;
  final String? preservedWork;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  String _kindLabel() {
    switch (kind) {
      case OxStateKind.firstEmpty:
        return '首次空态';
      case OxStateKind.noResults:
        return '无结果';
      case OxStateKind.loading:
        return '加载中';
      case OxStateKind.partial:
        return '部分内容';
      case OxStateKind.failed:
        return '失败';
      case OxStateKind.noPermission:
        return '无权限';
      case OxStateKind.deleted:
        return '已删除';
      case OxStateKind.unavailable:
        return '不可用';
      case OxStateKind.unknownResult:
        return '结果未知';
      case OxStateKind.timeout:
        return '已超时';
    }
  }

  OxBadgeTone _kindTone() {
    switch (kind) {
      case OxStateKind.failed:
      case OxStateKind.noPermission:
      case OxStateKind.deleted:
      case OxStateKind.timeout:
        return OxBadgeTone.danger;
      case OxStateKind.partial:
      case OxStateKind.unavailable:
      case OxStateKind.unknownResult:
        return OxBadgeTone.warning;
      case OxStateKind.loading:
        return OxBadgeTone.accent;
      case OxStateKind.firstEmpty:
      case OxStateKind.noResults:
        return OxBadgeTone.neutral;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxCard(
      highlighted: kind == OxStateKind.partial ||
          kind == OxStateKind.unknownResult ||
          kind == OxStateKind.timeout,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: t.typography.cardTitle)),
              OxBadge(label: _kindLabel(), tone: _kindTone()),
            ],
          ),
          SizedBox(height: sp.xs),
          Text(description, style: t.typography.bodyMuted),
          if (preservedWork != null && preservedWork!.isNotEmpty) ...[
            SizedBox(height: sp.sm),
            OxBadge(label: '已保留：$preservedWork', tone: OxBadgeTone.success),
          ],
          if (primaryLabel != null && onPrimary != null) ...[
            SizedBox(height: sp.md),
            Wrap(
              spacing: sp.sm,
              runSpacing: sp.sm,
              children: [
                OxButton(
                  label: primaryLabel!,
                  tone: OxButtonTone.tintedCapsule,
                  onPressed: onPrimary,
                ),
                if (secondaryLabel != null && onSecondary != null)
                  OxButton(
                    label: secondaryLabel!,
                    tone: OxButtonTone.secondary,
                    onPressed: onSecondary,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
