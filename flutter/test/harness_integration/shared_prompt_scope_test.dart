import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_writing_style.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

void main() {
  test('共享范围区分全部、空选与指定，损坏的范围保持未选', () {
    const original = OxPromptModule.casualChat;
    expect(original.enabled, isFalse);
    expect(original.appliesTo('future'), isTrue);
    final empty = original.copyWith(agentIds: []);
    expect(OxPromptModule.fromJson(empty.toJson()).appliesTo('a'), isFalse);
    expect(empty.copyWith(allAgents: true).appliesTo('b'), isTrue);
    final broken = OxPromptModule.fromJson({...original.toJson(), 'agentIds': 3});
    expect(broken.appliesTo('a'), isFalse);
  });

  test('一份词库和写作指令只用于选中的 Agent，切换词例保持前缀', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = OxPersistenceService(filePath: '${dir.path}/state.json');
    final app = OxAppProviders(persistence: store);
    addTearDown(app.dispose);
    const a = OxAgentSummary(id: 'a', name: '书店');
    const b = OxAgentSummary(id: 'b', name: '画室');
    app.upsertAgent(a);
    app.upsertAgent(b);
    const book = '### 1. 拾起星光\n- **含义**：今天找到一件小小的好事。';
    final plugin = OxPromptModule.casualChat.copyWith(
      enabled: true, agentIds: ['a'], dictionary: book,
    );
    expect(await app.savePromptModule(plugin), isTrue);
    expect(await app.saveWritingStyles(
      {OxWritingStyle.deai: OxStyleLevel.medium},
      texts: {OxWritingStyle.deai: '说说具体的细节。'},
      scopes: {OxWritingStyle.deai: ['b']},
    ), isTrue);
    final restored = OxAppProviders(persistence: store)..restoreFromDisk();
    addTearDown(restored.dispose);
    for (final registry in [app, restored]) {
      final render = registry.captureTurnPrompt(a);
      final hit = render(a, 'chat', [{'role': 'user', 'content': '拾起星光'}]);
      final miss = render(a, 'chat', [{'role': 'user', 'content': '早餐'}]);
      expect(hit.messages.first, miss.messages.first);
      expect(hit.hostText, contains('小小的好事'));
      expect(miss.hostText, isNot(contains('小小的好事')));
      expect(miss.hostText, isNot(contains('说说具体的细节。')));
      final other = registry.captureTurnPrompt(b)(b, 'chat', [
        {'role': 'user', 'content': '拾起星光'},
      ]);
      expect(other.hostText, contains('说说具体的细节。'));
      expect(other.hostText, isNot(contains('日常聊天')));
    }
  });
}
