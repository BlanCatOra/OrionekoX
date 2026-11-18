import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/agents/ox_file_templates.dart';

void main() {
  group('AGENTS.md 模板', () {
    test('含四个中性小节', () {
      final t = agentsMdTemplate('审阅者');
      expect(t, startsWith('# 审阅者'));
      expect(t, contains('## 身份'));
      expect(t, contains('## 语气与表达'));
      expect(t, contains('## 边界'));
      expect(t, contains('## 禁止'));
    });

    test('名称为空时用中性占位', () {
      expect(agentsMdTemplate(''), startsWith('# 这个 Agent'));
      expect(agentsMdTemplate(null), startsWith('# 这个 Agent'));
      expect(agentsMdTemplate('   '), startsWith('# 这个 Agent'));
    });

    test('不含具体人设细节', () {
      final t = agentsMdTemplate('X');
      // 只写占位说明，不写具体人设。
      expect(t, contains('（在这里写它是谁'));
      expect(t, isNot(contains('你是 OrionekoX')));
    });
  });

  group('waifu.md 模板', () {
    test('是空骨架而非具体语气', () {
      final t = waifuMdTemplate();
      expect(t, startsWith('# waifu'));
      expect(t, contains('称呼：'));
      expect(t, contains('语气：'));
      expect(t, contains('切句：'));
      // 不能预填具体语气内容。
      expect(t, isNot(contains('自然平和')));
      expect(t, isNot(contains('支持型协作者')));
    });

    test('说明字段留空即默认', () {
      expect(waifuMdTemplate(), contains('字段留空即使用默认行为'));
    });
  });

  group('预置策略', () {
    test('只预置 AGENTS.md 与 waifu.md', () {
      expect(seededFileNames, contains('AGENTS.md'));
      expect(seededFileNames, contains('waifu.md'));
    });

    test('memory.md 与 core.md 不预置', () {
      expect(seededFileNames.contains('memory.md'), isFalse,
          reason: '程序维护，塞模板会被下次重写丢弃并误导用户');
      expect(seededFileNames.contains('core.md'), isFalse);
      expect(templateFor('memory.md'), isNull);
      expect(templateFor('core.md'), isNull);
    });

    test('templateFor 按名分发', () {
      expect(templateFor('AGENTS.md', agentName: 'A'), contains('# A'));
      expect(templateFor('waifu.md'), contains('称呼：'));
      expect(templateFor('unknown.md'), isNull);
    });
  });

  group('铺模板条件', () {
    test('文件不存在才铺', () {
      expect(shouldSeedTemplate(fileExists: false), isTrue);
    });

    test('文件存在一律不动，哪怕被清空', () {
      expect(shouldSeedTemplate(fileExists: true), isFalse,
          reason: '存在即视为用户领地，避免覆盖手写内容');
    });
  });
}
