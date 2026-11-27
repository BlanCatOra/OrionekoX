import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/onboarding/first_setup_page.dart';
import 'package:orionekox/main.dart';

void main() {
  testWidgets('普通启动可从欢迎进入 OxShell', (tester) async {
    final state = Directory.systemTemp.createTempSync('ox-boot-');
    addTearDown(() => state.deleteSync(recursive: true));
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      OxApp(
        persistence: OxPersistenceService(filePath: '${state.path}/state.json'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FirstSetupPage), findsOneWidget);
    await tester.tap(find.text('稍后'));
    await tester.pumpAndSettle();
    expect(find.byType(OxShell), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
