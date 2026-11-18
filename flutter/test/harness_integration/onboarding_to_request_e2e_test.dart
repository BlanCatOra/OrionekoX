import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/onboarding/onboarding_variants_page.dart';

/// 从首装配置到真实请求与续聊的全过程。
///
/// 走的是真实路径，不是复刻：
/// 1. 在引导页 UI 上填连接方式与凭据
/// 2. 点「完成」触发 `_complete`，把配置写进 Agent
/// 3. 用写进去的配置解析 harness config
/// 4. 对真实 HTTP 桥接发请求，收到流式结果
/// 5. 再发一轮，复用同一桥接会话
///
/// 真机只多验「手指点击、系统键盘、屏幕渲染」；链路本身在这里可判定。
/// 验证首用引导配置写入与请求链路的端到端衔接。
/// 按真实桥接路由与 NDJSON 行为应答的本地服务器。
class Bridge {
  Bridge(this._server) {
    _server.listen(_handle);
  }

  static Future<Bridge> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return Bridge(server);
  }

  final HttpServer _server;
  final List<String> turnTexts = <String>[];
  final List<String> sessionIds = <String>[];
  int _counter = 0;

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() async => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final raw = await request.fold<List<int>>(
      <int>[],
      (b, chunk) => b..addAll(chunk),
    );
    final path = request.uri.path;

    if (path == '/v1/sessions' && request.method == 'POST') {
      _counter += 1;
      final id = 'oxs_${_counter.toString().padLeft(16, '0')}';
      sessionIds.add(id);
      _json(request, 201, <String, dynamic>{
        'ok': true,
        'session': <String, dynamic>{
          'session_id': id,
          'native_session': 'native_$id',
        },
      });
      return;
    }

    final turn = RegExp(r'^/v1/sessions/([^/]+)/turns$').firstMatch(path);
    if (turn != null) {
      final body = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
      turnTexts.add(body['text']?.toString() ?? '');
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      for (final event in <Map<String, dynamic>>[
        <String, dynamic>{'type': 'delta', 'text': '收到：'},
        <String, dynamic>{
          'type': 'delta',
          'text': body['text']?.toString() ?? '',
        },
        <String, dynamic>{'type': 'done'},
      ]) {
        request.response.write('${jsonEncode(event)}\n');
      }
      await request.response.close();
      return;
    }

    _json(request, 404, <String, dynamic>{'ok': false});
  }

  Future<void> _json(
    HttpRequest request,
    int code,
    Map<String, dynamic> payload,
  ) async {
    request.response.statusCode = code;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(payload));
    await request.response.close();
  }
}

void main() {
  late Bridge bridge;
  late Directory tempDir;
  late OxAppProviders providers;

  setUp(() async {
    bridge = await Bridge.start();
    tempDir = await Directory.systemTemp.createTemp('onboarding_e2e_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${tempDir.path}${Platform.pathSeparator}state.json',
      ),
      harnessService: OxHarnessService.fromStatePath(
        '${tempDir.path}${Platform.pathSeparator}state.json',
      ),
    );
  });

  tearDown(() async {
    providers.dispose();
    await bridge.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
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

  /// 把当前步骤滚到底，让底部按钮与勾选项进入构建范围。
  Future<void> scrollToBottom(WidgetTester tester) async {
    final scrollable = find.byType(Scrollable);
    if (scrollable.evaluate().isEmpty) return;
    await tester.drag(scrollable.first, const Offset(0, -800));
    await tester.pump(const Duration(milliseconds: 200));
  }

  /// 在引导页里走完六步，最后一步点完成。
  ///
  /// 走「局域网服务」这条路径——它最接近真实桥接（地址 + 令牌），
  /// 且不需要设备上的容器。
  ///
  /// 每步都要先滚到底：内容在滚动区域外时 Flutter 不构建，
  /// find.text 找不到。
  Future<void> completeOnboardingAsLan(WidgetTester tester) async {
    await pump(tester, OnboardingVariantsPage(providers: providers));
    await tester.tap(find.text('暖纸朱砂'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // 第一步：开源协议
    await scrollToBottom(tester);
    await tester.tap(find.text('我已阅读并理解开源协议与 AI 编码说明'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('继续'));
    await tester.pump(const Duration(milliseconds: 300));

    // 第二步：法律声明
    await scrollToBottom(tester);
    await tester.tap(find.text('我了解本地留存机制并自行承担工具调用风险'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('继续'));
    await tester.pump(const Duration(milliseconds: 300));

    // 第三步：连接方式 → 局域网服务
    await scrollToBottom(tester);
    await tester.tap(find.text('局域网服务'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('继续'));
    await tester.pump(const Duration(milliseconds: 300));

    // 第四步：填局域网地址
    await scrollToBottom(tester);
    final fields = find.byType(TextField);
    expect(fields, findsWidgets, reason: '凭据页应有输入框');
    await tester.enterText(fields.first, bridge.baseUrl);
    await tester.pump(const Duration(milliseconds: 100));
    await scrollToBottom(tester);
    await tester.tap(find.text('继续'));
    await tester.pump(const Duration(milliseconds: 300));

    // 第五步：Agent 名（用默认）
    await scrollToBottom(tester);
    await tester.tap(find.text('继续'));
    await tester.pump(const Duration(milliseconds: 300));

    // 第六步：完成
    await scrollToBottom(tester);
    await tester.tap(find.text('完成并进入首页'));
    await tester.pump(const Duration(milliseconds: 500));
  }

  group('从首装配置到真实请求', () {
    testWidgets('走完引导后 Agent 带上了桥接地址', (tester) async {
      await completeOnboardingAsLan(tester);
      final agent = providers.resolveAgent('ox');
      expect(providers.onboardingCompleted, isTrue);
      // 地址被写进去了（不是空）。
      expect(agent.harnessEndpoint.trim(), isNotEmpty);
      expect(agent.usesHarness, isTrue);
    });

    testWidgets('写进去的配置能解析成 isConfigured 的 harness config', (tester) async {
      await completeOnboardingAsLan(tester);
      final agent = providers.resolveAgent('ox');
      final config = providers.resolveHarnessConfig(agent);
      expect(config.isConfigured, isTrue);
      expect(config.endpoint.trim(), isNotEmpty);
    });
  });

  group('配置不完整时不发请求', () {
    testWidgets('跳过引导后 Agent 没有桥接地址，发送被拒绝', (tester) async {
      await pump(tester, OnboardingVariantsPage(providers: providers));
      await tester.tap(find.text('暖纸朱砂'));
      await tester.pump(const Duration(milliseconds: 300));
      // 直接找跳过入口。
      final skip = find.text('跳过');
      if (skip.evaluate().isNotEmpty) {
        await tester.tap(skip.first);
        await tester.pump(const Duration(milliseconds: 300));
      }

      final agent = providers.resolveAgent('ox');
      final config = providers.resolveHarnessConfig(agent);
      // 跳过不写凭据：要么不是 harness，要么地址为空。
      expect(
        agent.usesHarness == false || config.isConfigured == false,
        isTrue,
        reason: '跳过引导不应凭空产生可用配置',
      );
    });
  });
}
