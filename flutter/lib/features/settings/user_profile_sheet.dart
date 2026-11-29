import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';
import 'package:orionekox/core/widgets/ox_avatar_crop.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/assessments/ox_assessment_page.dart';

abstract final class OxUserProfileSheet {
  static Future<void> show(
    BuildContext context,
    OxAppProviders providers, {
    String saveLabel = '保存',
    BuildContext? trigger,
  }) async {
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final originalName = providers.userNickname;
    final originalAvatar = providers.userAvatar;
    var draft = OxAvatarChoice(originalAvatar);
    bool busy = false;
    await OxSheet.show<void>(
      context,
      title: '个人资料',
      trigger: trigger,
      child: OxModalControllers(
        create: () => [TextEditingController(text: originalName)],
        builder: (_, controllers) {
          final name = controllers.first;
          return StatefulBuilder(
            builder: (ctx, refresh) {
              final t = OxThemeScope.of(ctx);
              Future<void> choose() async {
                if (busy) return;
                refresh(() => busy = true);
                try {
                  final choice = await OxAvatarCrop.pick(ctx);
                  if (ctx.mounted && choice != null) {
                    refresh(() => draft = choice);
                  }
                } finally {
                  if (ctx.mounted) refresh(() => busy = false);
                }
              }

              Future<void> save() async {
                if (busy) return;
                refresh(() => busy = true);
                try {
                  final saved = await draft.commit(
                    providers.persistence?.filePath,
                    (spec) {
                      if (!ctx.mounted ||
                          ModalRoute.of(ctx)?.isCurrent == false) {
                        return false;
                      }
                      return providers.saveUserProfile(
                        nickname: name.text == originalName ? null : name.text,
                        avatar: spec == originalAvatar ? null : spec,
                      );
                    },
                  );
                  if (!ctx.mounted) return;
                  if (!saved) {
                    OxToast.show(ctx, '资料未保存，请重试。');
                    return;
                  }
                  Navigator.of(ctx).pop();
                } on FileSystemException {
                  if (ctx.mounted) OxToast.show(ctx, '头像未保存，请检查存储空间。');
                } finally {
                  if (ctx.mounted) refresh(() => busy = false);
                }
              }

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: OxAvatar(
                      name: name.text.trim().isEmpty ? '我' : name.text.trim(),
                      avatarSpec: draft.spec,
                      previewBytes: draft.png,
                      size: 74,
                      circular: true,
                      showActiveRing: true,
                    ),
                  ),
                  SizedBox(height: t.spacing.sm),
                  Wrap(
                    spacing: t.spacing.sm,
                    alignment: WrapAlignment.center,
                    children: [
                      OxButton(
                        label: '从相册选择图片',
                        icon: Icons.photo_library_outlined,
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        onPressed: busy ? null : choose,
                      ),
                      if (!draft.isEmpty)
                        OxButton(
                          label: '恢复默认',
                          tone: OxButtonTone.ghost,
                          size: OxButtonSize.compact,
                          onPressed: busy
                              ? null
                              : () => refresh(
                                  () => draft = const OxAvatarChoice(''),
                                ),
                        ),
                    ],
                  ),
                  SizedBox(height: t.spacing.md),
                  OxTextField(
                    label: '昵称',
                    hint: '输入昵称',
                    maxLength: OxAppProviders.maxNicknameLength,
                    controller: name,
                    onChanged: (_) => refresh(() {}),
                  ),
                  SizedBox(height: t.spacing.md),
                  OxButton(
                    label: saveLabel,
                    expanded: true,
                    onPressed: busy ? null : save,
                  ),
                  SizedBox(height: t.spacing.md),
                  OxListTile(
                    title: '心理测评',
                    leading: Icon(
                      Icons.fact_check_outlined,
                      color: t.colors.accentInk,
                    ),
                    horizontalPadding: 0,
                    showDivider: false,
                    showChevron: true,
                    onTap: busy
                        ? null
                        : () => oxPushPage<void>(
                            ctx,
                            OxAssessmentPage(store: providers.assessmentStore),
                          ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
