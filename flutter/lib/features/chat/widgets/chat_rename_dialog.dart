import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';

Future<String?> showChatRenameDialog(
  BuildContext context,
  String currentTitle,
) {
  final desktop =
      !kIsWeb &&
      const {
        TargetPlatform.linux,
        TargetPlatform.macOS,
        TargetPlatform.windows,
      }.contains(defaultTargetPlatform);
  return OxDialog.prompt(
    context,
    title: '重命名对话',
    label: '会话标题',
    initialValue: currentTitle,
    selectInitialText: desktop,
    emptyErrorText: '请输入会话标题。',
  );
}
