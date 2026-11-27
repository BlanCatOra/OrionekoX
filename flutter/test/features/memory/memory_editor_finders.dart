import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';

Finder get memoryEditorBody => find.descendant(
  of: find.widgetWithText(OxTextField, '记忆内容'),
  matching: find.byType(TextField),
);
