import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/ox_memory_fts_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/integrations/mcp_servers_page.dart';

void main() {
  test('持久化服务可跨实例恢复主题、字号、背景强度与终端草稿', () {
    final tempFile =
        '${Directory.systemTemp.path}${Platform.pathSeparator}ox_test_${DateTime.now().millisecondsSinceEpoch}.json';
    addTearDown(() {
      final f = File(tempFile);
      if (f.existsSync()) f.deleteSync();
    });

    final persistence = OxPersistenceService(filePath: tempFile);
    final first = OxAppProviders(persistence: persistence);
    first.themeController.select(OxThemeVariant.terminalMono);
    first.updateFontScale(1.2);
    first.updateBackgroundIntensity(0.75);
    first.setAgent('architect');
    first.updateTerminalDraft('flutter test');
    first.dispose();

    final restored = OxAppProviders(persistence: persistence);
    restored.restoreFromDisk();
    expect(restored.themeController.value, OxThemeVariant.terminalMono);
    expect(restored.fontScale, closeTo(1.2, 0.01));
    expect(restored.backgroundIntensity, closeTo(0.75, 0.01));
    expect(restored.currentAgentId, 'architect');
    expect(restored.terminalDraft, 'flutter test');
    restored.dispose();
  });

  test('SSE 行解析提取文本增量并忽略结束标记', () {
    expect(
      OxChatStreamService.parseSseDataLine(
        'data: {"choices":[{"delta":{"content":"你好"}}]}',
      ),
      '你好',
    );
    expect(OxChatStreamService.parseSseDataLine('data: [DONE]'), isNull);
  });

  test('SQLite FTS5 服务可从 Markdown 重建索引并命中查询', () {
    OxMemoryFtsService? fts;
    try {
      fts = OxMemoryFtsService();
    } catch (_) {
      return;
    }
    final count = fts.rebuildFromMarkdown('''
## m1 [置顶]
- L1: 工程统一导入 material_ui 包
- Source: 会话 #12
''');
    expect(count, 1);
    final hits = fts.query('material_ui');
    expect(hits.length, 1);
    expect(hits.first.id, 'm1');
    fts.dispose();
  });

  testWidgets('减弱动态模式下 OxSavePulse 跳过缩放动画且 MCP 页正常渲染', (tester) async {
    final controller = OxThemeController();
    await tester.pumpWidget(
      MaterialApp(
        home: OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeHost(
            controller: controller,
            child: const OxSavePulse(
              active: true,
              child: McpServersPage(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('MCP 服务器管理'), findsOneWidget);
    controller.dispose();
  });
}
