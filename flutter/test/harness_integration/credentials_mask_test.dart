import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_secret_mask.dart';
import 'package:orionekox/features/data_security/credentials_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cred_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
  });

  tearDown(() async {
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(builder: (context) => page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('脱敏', () {
    test('长值保留首尾四位', () {
      expect(maskSecret('AIzaSyD1234567890abcd7F2A'), 'AIza••••7F2A');
    });

    test('短值整体隐藏，不泄露长度', () {
      expect(maskSecret('short'), '••••');
      expect(maskSecret('12345678'), '••••');
    });

    test('空值返回空串', () {
      expect(maskSecret(''), '');
      expect(maskSecret('   '), '');
    });

    test('hasSecret 判断非空', () {
      expect(hasSecret('k'), isTrue);
      expect(hasSecret('  '), isFalse);
    });
  });

  group('凭据页', () {
    testWidgets('无密钥时显示空态', (tester) async {
      await pump(tester, CredentialsPage(providers: providers));
      expect(find.textContaining('还没有设置任何 Provider 密钥'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('有密钥时只显示脱敏值', (tester) async {
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'p1',
          name: '我的 Gemini',
          endpoint: 'https://example.test',
          models: <String>['m1'],
          selectedModel: 'm1',
          apiKey: 'AIzaSyD1234567890abcd7F2A',
        ),
      );
      await pump(tester, CredentialsPage(providers: providers));
      expect(find.text('我的 Gemini'), findsOneWidget);
      expect(find.textContaining('AIza••••7F2A'), findsOneWidget);
      // 完整密钥绝不能出现在页面上。
      expect(find.textContaining('AIzaSyD1234567890abcd7F2A'), findsNothing);
    });

    testWidgets('未配置密钥的 Provider 不列出', (tester) async {
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'p1',
          name: '空密钥',
          endpoint: 'https://example.test',
          models: <String>['m1'],
          selectedModel: 'm1',
        ),
      );
      await pump(tester, CredentialsPage(providers: providers));
      expect(find.text('空密钥'), findsNothing);
      expect(find.textContaining('还没有设置'), findsOneWidget);
    });

    testWidgets('未传 providers 时用演示条目', (tester) async {
      await pump(tester, const CredentialsPage());
      expect(find.text('Google Gemini Key'), findsOneWidget);
      expect(find.textContaining('演示数据'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
