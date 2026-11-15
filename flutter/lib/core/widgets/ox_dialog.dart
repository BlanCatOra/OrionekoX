import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_keyboard_geometry.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';

abstract final class OxDialog {
  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = '确认',
    String cancelLabel = '取消',
    bool destructive = false,
  }) async {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          namesRoute: true,
          label: title,
          child: Dialog(
            backgroundColor: c.surfaceElevated,
            shape: RoundedRectangleBorder(
              borderRadius: t.radius.cardBorderRadius,
              side: BorderSide(color: c.borderStrong),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SingleChildScrollView(
                padding: EdgeInsets.all(sp.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.typography.cardTitle),
                    SizedBox(height: sp.sm),
                    Text(message, style: t.typography.bodyMuted),
                    SizedBox(height: sp.lg),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: sp.sm,
                      runSpacing: sp.sm,
                      children: [
                        OxButton(
                          label: cancelLabel,
                          tone: OxButtonTone.secondary,
                          onPressed: () =>
                              Navigator.of(dialogContext).pop(false),
                        ),
                        OxButton(
                          label: confirmLabel,
                          tone: destructive
                              ? OxButtonTone.danger
                              : OxButtonTone.primary,
                          onPressed: () =>
                              Navigator.of(dialogContext).pop(true),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    return result ?? false;
  }

  static Future<void> alert(
    BuildContext context, {
    required String title,
    required String message,
    String closeLabel = '知道了',
  }) async {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: c.surfaceElevated,
          shape: RoundedRectangleBorder(
            borderRadius: t.radius.cardBorderRadius,
            side: BorderSide(color: c.borderStrong),
          ),
          child: Padding(
            padding: EdgeInsets.all(sp.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.typography.cardTitle),
                SizedBox(height: sp.sm),
                Text(message, style: t.typography.bodyMuted),
                SizedBox(height: sp.lg),
                Align(
                  alignment: Alignment.centerRight,
                  child: OxButton(
                    label: closeLabel,
                    tone: OxButtonTone.tintedCapsule,
                    onPressed: () => Navigator.of(dialogContext).pop(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static Future<String?> prompt(
    BuildContext context, {
    required String title,
    String? label,
    String initialValue = '',
    String confirmLabel = '保存',
    String cancelLabel = '取消',
  }) async {
    final ctrl = TextEditingController(text: initialValue);
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: c.surfaceElevated,
          shape: RoundedRectangleBorder(
            borderRadius: t.radius.cardBorderRadius,
            side: BorderSide(color: c.borderStrong),
          ),
          child: Padding(
            padding: EdgeInsets.all(sp.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.typography.cardTitle),
                SizedBox(height: sp.md),
                OxTextField(label: label, controller: ctrl),
                SizedBox(height: sp.lg),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OxButton(
                      label: cancelLabel,
                      tone: OxButtonTone.secondary,
                      onPressed: () => Navigator.of(dialogContext).pop(null),
                    ),
                    SizedBox(width: sp.sm),
                    OxButton(
                      label: confirmLabel,
                      onPressed: () =>
                          Navigator.of(dialogContext).pop(ctrl.text.trim()),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    ctrl.dispose();
    return result;
  }
}

abstract final class OxSheet {
  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required Widget child,
  }) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    return showModalBottomSheet<T>(
      context: context,
      backgroundColor: c.surfaceElevated,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(t.radius.lg),
        ),
        side: BorderSide(color: c.border),
      ),
      builder: (sheetContext) {
        final kb = OxKeyboardGeometry.of(sheetContext);
        final bottomInset = kb.keyboardHeight;
        return Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          namesRoute: true,
          label: title,
          child: SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                sp.lg,
                sp.lg,
                sp.lg,
                sp.lg + bottomInset,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(sheetContext).size.height * 0.82,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: t.typography.sectionTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: '关闭面板',
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => Navigator.of(sheetContext).pop(),
                            child: Padding(
                              padding: EdgeInsets.all(sp.xs),
                              child: Icon(
                                Icons.close,
                                size: t.components.iconMd,
                                color: c.inkMuted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: sp.md),
                    Flexible(
                      child: SingleChildScrollView(child: child),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

abstract final class OxToast {
  static void show(BuildContext context, String message) {
    final t = OxThemeScope.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: t.colors.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: t.radius.controlBorderRadius,
          side: BorderSide(color: t.colors.borderStrong),
        ),
        content: Text(message, style: t.typography.body),
      ),
    );
  }
}
