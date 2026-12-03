import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/desktop/ox_chromium_session.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_browser.dart';

void main() {
  test(
    'Chromium 分离后恢复原标签，关闭标签后切换到另一标签',
    () async {
      final root = await Directory.systemTemp.createTemp('ox-tab-');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requests = <String, int>{};
      server.listen((request) async {
        final path = request.uri.path;
        requests.update(path, (count) => count + 1, ifAbsent: () => 1);
        request.response.headers.contentType = ContentType.html;
        request.response.write(
          path == '/alpha'
              ? '''<!doctype html><meta charset="utf-8"><title>Alpha</title>
<style>html{background:#24466a;color:white}</style><h1>Alpha</h1>
<label for="note">Note</label><input id="note" />
<button onclick="document.querySelector('h1').textContent = document.querySelector('#note').value">Apply note</button>'''
              : '''<!doctype html><meta charset="utf-8"><title>Beta</title>
<style>html{background:#d45b37}</style><h1>Beta independent page</h1>''',
        );
        await request.response.close();
      });

      late OxChromiumSession engine;
      StreamSubscription<Map<String, dynamic>>? events;
      final attached = <String, String>{};
      final detached = <String>{};
      final destroyed = <String>{};
      var launches = 0;
      final browser = OxDesktopBrowser(
        root,
        startSession: (profile) async {
          launches++;
          engine = await OxChromiumSession.start(profile);
          events = engine.events.listen((event) {
            switch (event) {
              case {
                'method': 'Target.attachedToTarget',
                'params': {
                  'sessionId': final String session,
                  'targetInfo': {'targetId': final String target},
                },
              }:
                attached[target] = session;
              case {
                'method': 'Target.detachedFromTarget',
                'params': {'sessionId': final String session},
              }:
                detached.add(session);
              case {
                'method': 'Target.targetDestroyed',
                'params': {'targetId': final String target},
              }:
                destroyed.add(target);
            }
          });
          return engine;
        },
      );
      addTearDown(() async {
        await browser.close();
        browser.dispose();
        await events?.cancel();
        await server.close(force: true);
        await root.delete(recursive: true);
      });

      const owner = (agentId: 'workspace', sessionId: 'continuity');
      Future<Map<String, dynamic>> snapshot() =>
          browser.agentAction(owner, {'action': 'snapshot'}, () => true);
      Future<void> waitFor(bool Function() done, String reason) async {
        final watch = Stopwatch()..start();
        while (!done() && watch.elapsed < const Duration(seconds: 6)) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        expect(done(), isTrue, reason: reason);
      }

      final origin = 'http://127.0.0.1:${server.port}';
      await browser.open(owner);
      final alpha = browser.activeTab!.id;
      await browser.resize(const Size(720, 460));
      await browser.setVisible(true);
      await browser.openUrl('$origin/alpha');
      await waitFor(
        () => browser.inputFrameReady && browser.activeTab?.title == 'Alpha',
        'Alpha 页面与预览就绪',
      );
      await browser.newTab();
      final beta = browser.activeTab!.id;
      await browser.openUrl('$origin/beta');
      await waitFor(
        () => browser.inputFrameReady && browser.activeTab?.title == 'Beta',
        'Beta 页面与预览就绪',
      );
      final betaFrame = browser.frames.value!;
      await browser.selectTab(alpha);
      expect(browser.inputFrameReady, isTrue);
      expect(browser.tabs.map((tab) => tab.id), [alpha, beta]);

      browser.setAgentControl(true);
      final initial = await snapshot();
      final nodes = initial['nodes'] as List;
      final note = nodes.firstWhere((node) => node['name'] == 'Note');
      final button = nodes.firstWhere((node) => node['name'] == 'Apply note');
      await browser.agentAction(owner, {
        'action': 'type',
        'element': note['element'],
        'snapshot': initial['snapshot'],
        'text': 'Session form state',
      }, () => true);
      await browser.agentAction(owner, {
        'action': 'click',
        'element': button['element'],
        'snapshot': initial['snapshot'],
      }, () => true);
      final edited = await snapshot();
      final editedNodes = edited['nodes'] as List;
      expect(
        editedNodes.any((node) => node['name'] == 'Session form state'),
        isTrue,
      );

      final original = attached[alpha]!;
      final alphaRequests = requests['/alpha'];
      final phases = <({bool ready, bool granted, String? tab})>[];
      void recordPage() => phases.add((
        ready: browser.ready,
        granted: browser.agentControls,
        tab: browser.activeTab?.id,
      ));
      browser.addListener(recordPage);
      addTearDown(() => browser.removeListener(recordPage));
      final pending = expectLater(
        engine.command('Runtime.evaluate', {
          'expression': 'new Promise(() => {})',
          'awaitPromise': true,
        }, original),
        throwsA(isA<OxBrowserException>()),
      );
      await engine.command('Target.detachFromTarget', {'sessionId': original});
      await pending.timeout(const Duration(seconds: 3));
      await waitFor(
        () => browser.inputFrameReady && attached[alpha] != original,
        '原标签取得新调试会话和预览',
      );
      expect(detached, contains(original));
      expect(destroyed, isNot(contains(alpha)));
      expect(phases, contains((ready: false, granted: false, tab: alpha)));
      expect(browser.activeTab?.id, alpha);
      expect(browser.tabs.map((tab) => tab.id), [alpha, beta]);
      expect(listEquals(browser.frames.value, betaFrame), isFalse);
      expect(requests['/alpha'], alphaRequests);
      expect(engine.connected, isTrue);
      expect(launches, 1);
      expect(browser.availableTo(owner.agentId, owner.sessionId), isFalse);
      await expectLater(snapshot(), throwsA(isA<OxBrowserException>()));

      await browser.setVisible(false);
      await browser.open(owner);
      await browser.setVisible(true);
      expect(browser.activeTab?.id, alpha);
      expect(launches, 1);
      browser.setAgentControl(true);
      final oldButton = editedNodes.firstWhere(
        (node) => node['name'] == 'Apply note',
      );
      await expectLater(
        browser.agentAction(owner, {
          'action': 'click',
          'element': oldButton['element'],
          'snapshot': edited['snapshot'],
        }, () => true),
        throwsA(isA<OxBrowserException>()),
      );
      final current = (await snapshot())['nodes'] as List;
      expect(
        current.any((node) => node['name'] == 'Session form state'),
        isTrue,
      );
      final editedFrame = browser.frames.value!;
      final recoveredSession = attached[alpha];
      browser.setAgentControl(false);
      final loaded = engine.events.firstWhere(
        (event) =>
            event['method'] == 'Page.loadEventFired' &&
            event['sessionId'] == recoveredSession,
      );
      await Future.wait<void>([
        browser.reload(),
        loaded.timeout(const Duration(seconds: 6)).then<void>((_) {}),
      ]);
      await waitFor(
        () =>
            browser.inputFrameReady &&
            !listEquals(browser.frames.value, editedFrame),
        '重新附加后的 Alpha 刷新并显示新的页面帧',
      );
      expect(requests['/alpha']!, greaterThan(alphaRequests!));
      final alphaFrame = browser.frames.value!;

      browser.setAgentControl(true);
      final closed = await engine.command('Target.closeTarget', {
        'targetId': alpha,
      });
      expect(closed['success'], isTrue);
      await waitFor(
        () =>
            browser.inputFrameReady &&
            !browser.loading &&
            browser.activeTab?.id == beta,
        '真正销毁 Alpha 后切到原有 Beta',
      );
      expect(destroyed, contains(alpha));
      expect(browser.tabs.map((tab) => tab.id), [beta]);
      expect(browser.agentControls, isFalse);
      expect(listEquals(browser.frames.value, alphaFrame), isFalse);
      final betaRequests = requests['/beta']!;
      await browser.reload();
      await waitFor(() => requests['/beta']! > betaRequests, 'Beta 收到刷新请求');

      browser.setAgentControl(true);
      await engine.close();
      await waitFor(
        () => !browser.ready && !browser.agentControls,
        '引擎退出后撤销接管',
      );
      expect(engine.connected, isFalse);
      expect(launches, 1);
    },
    skip: Platform.environment['OX_TEST_DESKTOP_BROWSER'] != '1'
        ? 'Set OX_TEST_DESKTOP_BROWSER=1 on a desktop with Chromium installed.'
        : false,
  );
}
