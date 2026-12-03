import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_skin_fonts.dart';
import 'package:orionekox/features/chat/widgets/ox_live_markdown.dart';
import 'package:orionekox/main.dart' show OxApp;
import 'package:ox_chat/ox_chat.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late OxSkinFont imported;
  setUpAll(() async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    final families = {
      for (final entry in manifest.cast<Map<String, dynamic>>())
        entry['family'] as String: entry['fonts'] as List,
    };
    expect(families['JetBrains Mono'], [
      {'asset': 'assets/fonts/JetBrainsMono-Variable.ttf'},
      {
        'asset': 'assets/fonts/JetBrainsMono-Italic-Variable.ttf',
        'style': 'italic',
      },
    ]);
    for (final family in [monoFontFamily, paperFontFamily]) {
      final loader = FontLoader(family);
      for (final file in families[family]!.cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(file['asset'] as String));
      }
      await loader.load();
    }
    final font = await rootBundle.load('assets/fonts/IBMPlexSans-Regular.ttf');
    imported = await OxSkinFont.preview(
      font.buffer.asUint8List(font.offsetInBytes, font.lengthInBytes),
    );
  });

  test('实际字体在 20 像素字号下绘制等宽拉丁字符和全角中文', () {
    final style = OxThemes.paperInk.typography.mono.copyWith(fontSize: 20);
    double width(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    for (final face in [
      style,
      style.copyWith(fontWeight: FontWeight.w700),
      style.copyWith(fontStyle: FontStyle.italic),
    ]) {
      for (final char in ['i', 'W', '0', '1', 'O', '→', '─']) {
        expect(width(char, face), closeTo(12, 0.01), reason: char);
      }
    }
    expect(style.fontFamilyFallback!.take(2), [
      monoFontFamily,
      paperFontFamily,
    ]);
    expect(width('中文，Ａ１', style), closeTo(100, 0.01));
    expect(width('id42中文', style), closeTo(88, 0.01));
  });

  testWidgets('聊天正文、行内代码和代码块分别使用选定字体', (tester) async {
    final defaults = OxAppearanceConfig.forVariant(OxThemeVariant.paperInk);
    final saved = OxAppearanceConfig.fromJson({
      ...defaults.toJson(),
      'monoFont': 'IBM Plex Mono',
    });
    for (final choice in [
      (config: defaults, preview: null, expected: 'JetBrains Mono'),
      (config: saved, preview: null, expected: 'IBM Plex Mono'),
      (
        config: saved,
        preview: (chat: null, code: imported.family),
        expected: imported.family,
      ),
    ]) {
      final tokens = OxSkinProjection.project(
        choice.config,
        previewFonts: choice.preview,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxEditorialMarkdown(
              text: '正文\n\n`行内`\n\n```dart\nfinal id = 42; // 中文\n```',
              theme: buildOxReplyMarkdownTheme(tokens),
            ),
          ),
        ),
      );
      TextStyle renderedStyle(String content) {
        final text = tester.widget<Text>(
          find.text(content, findRichText: false),
        );
        return (text.textSpan?.style ?? text.style)!;
      }

      expect(renderedStyle('正文').fontFamily, paperFontFamily);
      for (final code in ['行内', 'final id = 42; // 中文']) {
        final style = renderedStyle(code);
        expect(style.fontFamily, choice.expected);
        expect(
          style.fontFamilyFallback,
          containsAllInOrder([monoFontFamily, paperFontFamily]),
        );
      }
    }
  });

  testWidgets('关于页面的许可列表可读取随包字体与配色的完整授权', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-asset-licenses-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final state = OxPersistenceService(filePath: '${dir.path}/state.json');
    await tester.pumpWidget(OxApp(persistence: state));
    final entries = await tester.runAsync(
      () => LicenseRegistry.licenses.toList(),
    );
    final notices = {
      for (final entry in entries!)
        for (final family in entry.packages)
          family: entry.paragraphs
              .map((paragraph) => paragraph.text)
              .join('\n'),
    };
    for (final family in ['Noto Serif SC', 'IBM Plex Sans', 'JetBrains Mono']) {
      expect(notices[family], contains('SIL OPEN FONT LICENSE'));
      expect(notices[family], contains('DISCLAIMER'));
    }
    expect(notices['Flexoki'], contains('Copyright (c) 2023 Steph Ango'));
    expect(notices['Flexoki'], contains('DEALINGS IN THE SOFTWARE'));
    expect(notices['Unicode Character Database'], contains('UNICODE LICENSE V3'));
    expect(notices['Unicode Character Database'], contains('Unicode, Inc.'));
    await tester.pumpWidget(const SizedBox());
  });
}
