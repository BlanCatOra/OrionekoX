import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_music_invitation.dart';
import 'package:orionekox/core/widgets/ox_card.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';

class OxMusicInvitationCard extends StatelessWidget {
  const OxMusicInvitationCard({
    super.key,
    this.onTap,
    this.highlighted = false,
    this.showChevron = true,
  });

  final VoidCallback? onTap;
  final bool highlighted;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final colors = t.colors;
    return OxCard(
      padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
      highlighted: highlighted,
      child: OxListTile(
        title: OxMusicInvitation.title,
        subtitle: OxMusicInvitation.source,
        horizontalPadding: t.spacing.md,
        leading: Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.brandPrimary.withValues(alpha: 0.12),
            borderRadius: t.radius.controlBorderRadius,
          ),
          child: Icon(
            Icons.headphones_rounded,
            size: 16,
            color: colors.brandPrimary,
          ),
        ),
        showDivider: false,
        showChevron: showChevron && onTap != null,
        onTap: onTap,
      ),
    );
  }
}
