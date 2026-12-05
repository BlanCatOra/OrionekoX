import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/agents/ox_network_resources.dart';
import 'package:orionekox/features/agent/network_resource_section.dart';

void main() {
  test('OxNetworkResources exposes all 9 built-in items and attribution', () {
    expect(OxNetworkResources.items.length, 9);
    expect(
      OxNetworkResources.items.map((e) => e.id).toList(),
      const [
        'casual_slang',
        'nuwa-skill',
        'last30days-skill',
        'social-media-research-skills',
        'muse-grok-x-search',
        'scrapling',
        'concat',
        'muse-skills',
        'museai-skills',
      ],
    );
    expect(OxNetworkResources.attributionNotice, contains('Issues'));
    for (final item in OxNetworkResources.items) {
      final entry = OxNetworkResources.readModuleEntry(item.moduleSkillName);
      expect(entry, isNotNull);
      expect(entry!.body, contains(item.sourceRepo));
    }
  });

  test('buildPromptInjection adapts between index mode and direct mode', () {
    final ids = {'casual_slang', 'nuwa-skill', 'concat'};
    final indexed = OxNetworkResources.buildPromptInjection(
      ids,
      supportsIndex: true,
      casualHints: '哈哈确实',
    );
    expect(indexed, contains('按需索引'));
    expect(indexed, contains('skill_read'));
    expect(indexed, contains('net:nuwa-skill'));
    expect(indexed, contains('哈哈确实'));
    expect(indexed, isNot(contains('## 女娲 · 专家视角蒸馏框架')));

    final direct = OxNetworkResources.buildPromptInjection(
      ids,
      supportsIndex: false,
      casualHints: '哈哈确实',
    );
    expect(direct, contains('直接注入'));
    expect(direct, contains('## 女娲 · 专家视角蒸馏框架'));
    expect(direct, contains('## Concat 视频剪辑与时间线编排规范'));
    expect(direct, contains('哈哈确实'));
  });

  test('OxAppProviders syncs casual_slang with casualChat and persists', () async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);

    expect(providers.enabledNetworkResources, isEmpty);
    await providers.setNetworkResourceEnabled('nuwa-skill', true);
    await providers.setNetworkResourceEnabled(
      OxNetworkResources.casualSlangId,
      true,
    );

    expect(providers.isNetworkResourceEnabled('nuwa-skill'), isTrue);
    expect(
      providers.isNetworkResourceEnabled(OxNetworkResources.casualSlangId),
      isTrue,
    );
    final casualMod = providers.promptModules
        .singleWhere((m) => m.id == OxPromptModule.casualChat.id);
    expect(casualMod.enabled, isTrue);

    await providers.setPromptModuleEnabled(
      OxPromptModule.casualChat.id,
      false,
    );
    expect(
      providers.isNetworkResourceEnabled(OxNetworkResources.casualSlangId),
      isFalse,
    );
  });

  testWidgets('OxNetworkResourceSection toggles items with OxSwitch', (
    tester,
  ) async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: Scaffold(
            body: SingleChildScrollView(
              child: OxNetworkResourceSection(providers: providers),
            ),
          ),
        ),
      ),
    );

    expect(find.text('网络资源'), findsOneWidget);
    expect(find.text('已启用 0/9'), findsOneWidget);
    expect(find.text('日常聊天与本地梗词库'), findsOneWidget);
    expect(find.text('女娲 · 专家视角蒸馏 (nuwa-skill)'), findsOneWidget);
  });
}
