import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/core/services/desktop/ox_chromium_session.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_browser.dart';

Future<bool> _showsPageBackground(
  OxDesktopBrowser browser, {
  required Color color,
  Size? expectedSize,
}) async {
  final frame = browser.frames.value;
  if (!browser.inputFrameReady || frame == null) return false;
  final codec = await instantiateImageCodec(frame);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      if (expectedSize != null &&
          (image.width != expectedSize.width ||
              image.height != expectedSize.height)) {
        return false;
      }
      final pixels = await image.toByteData();
      final offset =
          (image.width * (image.height * 3 ~/ 4) + image.width ~/ 2) * 4;
      return pixels != null &&
          (pixels.getUint8(offset) - (color.r * 255).round()).abs() < 12 &&
          (pixels.getUint8(offset + 1) - (color.g * 255).round()).abs() < 12 &&
          (pixels.getUint8(offset + 2) - (color.b * 255).round()).abs() < 12;
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

void main() {
  test('分栏预览按同一比例限制尺寸，保留矮窗口的网页高度', () {
    expect(
      OxDesktopBrowser.fittedViewport(const Size(920, 175)),
      const Size(920, 175),
    );
    expect(
      OxDesktopBrowser.fittedViewport(const Size(2560, 1080)),
      const Size(1440, 608),
    );
    expect(
      OxDesktopBrowser.fittedViewport(const Size(1400, 2100)),
      const Size(667, 1000),
    );
  });

  test(
    'Chromium 网页预览、控件点击和用户接管使用同一个标签',
    () async {
      const formColor = Color(0xff2b5478);
      const nextColor = Color(0xffe46334);
      final root = await Directory.systemTemp.createTemp('ox-browser-test-');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.headers.contentType = ContentType.html;
        request.response.write(
          request.uri.path == '/next'
              ? '''<!doctype html><title>Another page</title>
<style>html{background:#e46334;margin:0}</style><h1>Another page</h1>'''
              : '''
<!doctype html><html lang="en"><meta charset="utf-8"><title>Browser test</title>
<style>html{background:#2b5478;color:white;margin:0}a{color:white}</style>
<a href="/next" style="position:absolute;left:8px;top:8px;padding:4px">Next page</a>
<h1 style="margin-top:44px">Workspace form</h1>
<label for="note">Note</label><input id="note" />
<button onclick="document.querySelector('h1').textContent = document.querySelector('#note').value">Apply note</button>
''',
        );
        await request.response.close();
      });
      final browser = OxDesktopBrowser(root);
      addTearDown(() async {
        await browser.close();
        browser.dispose();
        await server.close(force: true);
        await _removeProfile(root);
      });
      const owner = (agentId: 'workspace', sessionId: 'form');
      const otherOwner = (agentId: 'workspace', sessionId: 'other');
      Future<Map<String, dynamic>> snapshot() =>
          browser.agentAction(owner, {'action': 'snapshot'}, () => true);

      await browser.open(owner);
      await browser.resize(const Size(760, 480));
      await browser.openUrl('http://127.0.0.1:${server.port}/');
      await browser.setVisible(true);
      browser.setAgentControl(true);
      final deadline = Stopwatch()..start();
      Map<String, dynamic> available;
      do {
        available = await snapshot();
        if (available['nodes'].any((node) => node['name'] == 'Apply note') &&
            browser.activeTab?.title == 'Browser test' &&
            browser.frames.value != null) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 70));
      } while (deadline.elapsed < const Duration(seconds: 8));
      final nodes = available['nodes'] as List;
      final editor = nodes.firstWhere((node) => node['name'] == 'Note');
      final apply = nodes.firstWhere((node) => node['name'] == 'Apply note');
      final click = {
        'action': 'click',
        'element': apply['element'],
        'snapshot': available['snapshot'],
      };
      expect(browser.activeTab?.title, 'Browser test');
      expect(browser.frames.value, isNotEmpty);
      await expectLater(
        browser.agentAction(otherOwner, click, () => true),
        throwsA(isA<OxBrowserException>()),
      );
      await browser.agentAction(owner, {
        'action': 'type',
        'element': editor['element'],
        'snapshot': available['snapshot'],
        'text': '已保存工作记录',
      }, () => true);
      await browser.agentAction(owner, click, () => true);
      expect(
        (await snapshot())['nodes'].any((node) => node['name'] == '已保存工作记录'),
        isTrue,
      );

      browser.setAgentControl(false);
      await expectLater(
        browser.agentAction(owner, click, () => true),
        throwsA(isA<OxBrowserException>()),
      );
      final navigation = Stopwatch()..start();
      while (!browser.inputFrameReady &&
          navigation.elapsed < const Duration(seconds: 4)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(browser.inputFrameReady, isTrue);
      Future<void> expectPage(String path, String title, Color color) async {
        final deadlinePreview = Stopwatch()..start();
        while (deadlinePreview.elapsed < const Duration(seconds: 6)) {
          if (browser.activeTab?.url.endsWith(path) == true &&
              browser.activeTab?.title == title &&
              await _showsPageBackground(browser, color: color)) {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 45));
        }
        fail('地址、标签和网页画面应同步显示 $title，实际标签为 ${browser.activeTab}');
      }

      await browser.userClick(const Offset(25, 18));
      await expectPage('/next', 'Another page', nextColor);
      await browser.userHistory(-1);
      await expectPage('/', 'Browser test', formColor);
      await browser.userHistory(1);
      await expectPage('/next', 'Another page', nextColor);
      final initial = browser.activeTab!.id;
      await browser.newTab();
      expect(browser.activeTab!.id, isNot(initial));
      expect(browser.tabs, hasLength(2));
      await browser.selectTab(initial);
      expect(browser.activeTab!.id, initial);
      browser.setAgentControl(true);
      final hidden = browser.setVisible(false);
      expect(browser.agentControls, isFalse);
      await hidden;
      await expectLater(snapshot(), throwsA(isA<OxBrowserException>()));
      await browser.setVisible(true);
      expect(browser.agentControls, isFalse);
      final beforeResize = browser.frames.value;
      expect(beforeResize, isNotEmpty);
      const narrowViewport = Size(860, 176);
      final resize = browser.resize(narrowViewport);
      expect(browser.inputFrameReady, isFalse);
      expect(browser.frames.value, same(beforeResize));
      await resize;
      final wait = Stopwatch()..start();
      while (!browser.inputFrameReady &&
          wait.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      expect(browser.inputFrameReady, isTrue);
      expect(browser.viewport, narrowViewport);
      expect(
        await _showsPageBackground(
          browser,
          color: nextColor,
          expectedSize: narrowViewport,
        ),
        isTrue,
        reason: 'Chromium 回传与浅分栏同高的完整网页帧',
      );
    },
    skip: Platform.environment['OX_TEST_DESKTOP_BROWSER'] != '1'
        ? 'Set OX_TEST_DESKTOP_BROWSER=1 on a desktop with Chromium installed.'
        : false,
  );
  test(
    '普通聊天使用真实浏览器工具完成表单，收起后下轮移除工具',
    () async {
      debugDefaultTargetPlatformOverride = Platform.isWindows
          ? TargetPlatform.windows
          : TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final root = await Directory.systemTemp.createTemp('ox-browser-chat-');
      final network = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final state = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${root.path}/state.json'),
      )..ensureBuiltinTools();
      final chat = OxChatRuntimeController(
        appProviders: state,
        seedInitialDemo: false,
      );
      state.upsertProvider(
        OxProviderConfig(
          id: 'local-form',
          name: '表单测试',
          endpoint: 'http://127.0.0.1:${network.port}/v1',
          models: const ['form'],
          selectedModel: 'form',
        ),
      );
      state.upsertAgent(
        const OxAgentSummary(
          id: 'operator',
          name: '测试助手',
          providerId: 'local-form',
          model: 'form',
        ),
      );
      chat.createSession('填写表单', agentId: 'operator');
      final browser = state.desktopBrowser!;
      addTearDown(() async {
        await browser.close();
        chat.dispose();
        state.dispose();
        await network.close(force: true);
        await _removeProfile(root);
      });
      final offered = <Set<String>>[];
      final calls = <Map>[];
      final submitted = Completer<String>();
      var round = 0;
      network.listen((request) async {
        if (request.uri.path == '/form') {
          request.response.headers.contentType = ContentType.html;
          request.response.write(
            '''<!doctype html><meta charset="utf-8"><label>短句<input id="words"></label>
          <button onclick="fetch('/submit', {method:'POST',body:document.querySelector('input').value})">递交</button>''',
          );
        } else if (request.uri.path == '/submit') {
          final text = await utf8.decoder.bind(request).join();
          if (!submitted.isCompleted) submitted.complete(text);
        } else if (request.uri.path != '/v1/chat/completions') {
          request.response.statusCode = 404;
        } else {
          final body =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          offered.add({
            for (final t in (body['tools'] as List? ?? []))
              t['function']['name'] as String,
          });
          final messages = body['messages'] as List;
          if (messages.last['role'] == 'tool') {
            final content = messages.last['content'];
            if (content is! String || !content.startsWith('{')) {
              request.response.statusCode = 422;
              await request.response.close();
              fail('浏览器工具回执：$content');
            }
            final decoded = jsonDecode(content);
            if (decoded is Map) calls.add(decoded);
          }
          round++;
          Map? args;
          if (round == 1) args = {'action': 'snapshot'};
          if (round == 2 || round == 3) {
            final snap = calls.first;
            final node = (snap['nodes'] as List).firstWhere(
              (v) =>
                  v['element'] is int &&
                  v['role'] == (round == 2 ? 'textbox' : 'button') &&
                  v['name'] == (round == 2 ? '短句' : '递交'),
            );
            args = {
              'action': round == 2 ? 'type' : 'click',
              'element': node['element'],
              'snapshot': snap['snapshot'],
              if (round == 2) 'text': '窗边的风',
            };
          }
          final delta = args == null
              ? {'content': '已处理'}
              : {
                  'tool_calls': [
                    {
                      'index': 0,
                      'id': 'browser_form_$round',
                      'type': 'function',
                      'function': {
                        'name': 'browser_control',
                        'arguments': jsonEncode(args),
                      },
                    },
                  ],
                };
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          request.response.write(
            'data: ${jsonEncode({
              'choices': [
                {'delta': delta, 'finish_reason': args == null ? 'stop' : 'tool_calls'},
              ],
            })}\n\ndata: [DONE]\n\n',
          );
        }
        await request.response.close();
      });
      await browser.open((
        agentId: 'operator',
        sessionId: chat.activeSessionId,
      ));
      await browser.setVisible(true);
      await browser.openUrl('http://127.0.0.1:${network.port}/form');
      browser.setAgentControl(true);
      final watch = Stopwatch()..start();
      while (browser.loading && watch.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      expect(await chat.sendMessageWithActiveConfig('在表单中填入短句并递交'), isTrue);
      expect(
        await submitted.future.timeout(const Duration(seconds: 8)),
        '窗边的风',
      );
      expect(offered.first, contains('browser_control'));
      expect(chat.messages.last.text, '已处理');
      await browser.setVisible(false);
      expect(await chat.sendMessageWithActiveConfig('继续'), isTrue);
      expect(offered.last, isNot(contains('browser_control')));
    },
    skip: Platform.environment['OX_TEST_DESKTOP_BROWSER'] != '1'
        ? 'Set OX_TEST_DESKTOP_BROWSER=1 on a desktop with Chromium installed.'
        : false,
  );
}

// Windows may keep a profile open briefly while Chromium workers exit.
Future<void> _removeProfile(Directory root) async {
  final elapsed = Stopwatch()..start();
  const retry = Duration(milliseconds: 200);
  while (true) {
    try {
      await root.delete(recursive: true);
      return;
    } on FileSystemException catch (e) {
      if (!Platform.isWindows ||
          e.osError?.errorCode != 32 ||
          elapsed.elapsed + retry > const Duration(seconds: 10)) {
        rethrow;
      }
      await Future<void>.delayed(retry);
    }
  }
}
