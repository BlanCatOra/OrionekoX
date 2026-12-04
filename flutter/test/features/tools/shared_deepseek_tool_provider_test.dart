import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/providers/ox_deepseek_app_api.dart';
import 'package:orionekox/core/services/providers/ox_web_settings.dart';
import 'package:orionekox/core/services/tools/ox_deepseek_ocr_tool.dart';
import 'package:orionekox/core/services/tools/ox_provider_web_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/voice/ox_voice_http.dart';

void main() {
  Future<OxAppProviders> createProviders(Directory dir) async {
    final providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    providers.ensureBuiltinTools();
    providers.upsertProvider(
      const OxProviderConfig(
        id: 'openai_main',
        name: 'OpenAI Chat',
        protocol: 'openai',
        endpoint: 'https://api.openai.com/v1',
        apiKey: 'sk-openai-chat-key',
        models: ['gpt-4o'],
        selectedModel: 'gpt-4o',
        webSettings: oxNoWeb,
      ),
    );
    providers.upsertProvider(
      const OxProviderConfig(
        id: 'deepseek_official',
        name: 'DeepSeek 官方',
        protocol: 'openai',
        endpoint: 'https://api.deepseek.com',
        apiKey: 'sk-deepseek-tool-key',
        models: ['deepseek-chat'],
        selectedModel: 'deepseek-chat',
      ),
    );
    providers.setActiveProvider('openai_main');
    providers.setSessionToolMode(
      'sess-shared',
      'ox',
      OxToolPermissionMode.full,
    );
    return providers;
  }

  test('默认关闭、支持持久化保存并在删除或修改 Provider 后自动清理', () async {
    final dir = await Directory.systemTemp.createTemp('ox-shared-tools-persist-');
    addTearDown(() => dir.delete(recursive: true));

    final providers = await createProviders(dir);
    expect(providers.sharedToolProviderId, isEmpty);
    expect(providers.sharedToolCapabilities, isEmpty);
    expect(providers.sharedToolProvider, isNull);
    expect(providers.officialDeepSeekProviders.map((p) => p.id), [
      'deepseek_official',
    ]);

    providers.setSharedToolProvider(
      providerId: 'deepseek_official',
      capabilities: {'web_search', 'ocr', 'stt'},
    );
    expect(providers.sharedToolProvider?.id, 'deepseek_official');
    expect(providers.sharedToolProviderFor('web_search')?.id, 'deepseek_official');
    expect(providers.sharedToolProviderFor('web_fetch'), isNull);
    expect(providers.sharedToolProviderFor('ocr')?.id, 'deepseek_official');
    expect(providers.sharedToolProviderFor('stt')?.id, 'deepseek_official');
    expect(providers.sharedToolProviderFor('tts'), isNull);

    final reloaded = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    )..restoreFromDisk();
    expect(reloaded.sharedToolProviderId, 'deepseek_official');
    expect(reloaded.sharedToolCapabilities, {'web_search', 'ocr', 'stt'});

    providers.upsertProvider(
      providers.providers
          .firstWhere((p) => p.id == 'deepseek_official')
          .copyWith(endpoint: 'https://proxy.example.com/v1'),
    );
    expect(providers.sharedToolProviderId, isEmpty);
    expect(providers.sharedToolCapabilities, isEmpty);

    providers.setSharedToolProvider(
      providerId: 'deepseek_official',
      capabilities: {'web_search'},
    );
    expect(providers.sharedToolProvider, isNull);

    providers.upsertProvider(
      const OxProviderConfig(
        id: 'deepseek_official',
        name: 'DeepSeek 官方',
        protocol: 'openai',
        endpoint: 'https://api.deepseek.com',
        apiKey: 'sk-deepseek-tool-key',
        models: ['deepseek-chat'],
        selectedModel: 'deepseek-chat',
      ),
    );
    providers.setSharedToolProvider(
      providerId: 'deepseek_official',
      capabilities: {'web_search'},
    );
    expect(providers.sharedToolProvider?.id, 'deepseek_official');
    providers.removeProvider('deepseek_official');
    expect(providers.sharedToolProviderId, isEmpty);
    expect(providers.sharedToolCapabilities, isEmpty);
  });

  test('非 DeepSeek Agent 可通过共享服务调用搜索、读取与 OCR 接口并受权限保护', () async {
    final dir = await Directory.systemTemp.createTemp('ox-shared-tools-http-');
    addTearDown(() => dir.delete(recursive: true));

    final requests = <({String path, String? auth, Map<String, dynamic> body})>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      final raw = await utf8.decoder.bind(req).join();
      requests.add((
        path: req.uri.path,
        auth: req.headers.value('authorization'),
        body: (jsonDecode(raw) as Map).cast<String, dynamic>(),
      ));
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path == '/v1/tools/search') {
        req.response.write(
          jsonEncode({
            'results': [
              {'title': 'OrionekoX', 'url': 'https://example.com', 'snippet': 'ok'},
            ],
          }),
        );
      } else if (req.uri.path == '/v1/tools/fetch') {
        req.response.write(
          jsonEncode({'title': 'Example', 'content': 'Body text'}),
        );
      } else if (req.uri.path == '/v1/tools/ocr') {
        req.response.write(jsonEncode({'text': 'Recognized OCR text'}));
      } else {
        req.response.statusCode = HttpStatus.notFound;
      }
      await req.response.close();
    });

    OxDeepSeekAppApi.officialOverrideForTest = (p) =>
        p.id == 'deepseek_official';
    OxDeepSeekAppApi.endpointOverrideForTest = (p, action) =>
        Uri.parse('http://127.0.0.1:${server.port}/v1/tools/$action');
    addTearDown(() {
      OxDeepSeekAppApi.officialOverrideForTest = null;
      OxDeepSeekAppApi.endpointOverrideForTest = null;
    });

    final providers = await createProviders(dir);
    providers.updatePermNetAccess(true);
    providers.setSharedToolProvider(
      providerId: 'deepseek_official',
      capabilities: {'web_search', 'web_fetch', 'ocr'},
    );

    final sampleImage = File('${dir.path}/sample.png');
    await sampleImage.writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10]);
    final imported = await providers.workspaceOriginalFiles!.importFile(
      sampleImage.path,
      'ox',
    );
    providers.workspaceStore.upsert(
      OxWorkspaceFile(
        path: 'shots/sample.png',
        ownerId: 'ox',
        original: imported,
        kind: OxWorkspaceFileKind.image,
      ),
    );

    const OxToolContext context = (agentId: 'ox', sessionId: 'sess-shared');
    final searchOut = await providers.toolExecutor.execute(
      callId: 'c1',
      toolName: OxProviderWebTool.search,
      arguments: {'query': 'orionekox docs'},
      confirmed: true,
      context: context,
    );
    expect(searchOut.ok, isTrue);
    expect(searchOut.output, contains('"engine":"DeepSeek"'));
    expect(searchOut.output, contains('OrionekoX'));

    final fetchOut = await providers.toolExecutor.execute(
      callId: 'c2',
      toolName: OxProviderWebTool.fetch,
      arguments: {'url': 'https://example.com'},
      confirmed: true,
      context: context,
    );
    expect(fetchOut.ok, isTrue);
    expect(fetchOut.output, contains('"engine":"DeepSeek"'));
    expect(fetchOut.output, contains('Body text'));

    final ocrOut = await providers.toolExecutor.execute(
      callId: 'c3',
      toolName: OxDeepSeekOcrTool.name,
      arguments: {'path': 'shots/sample.png'},
      confirmed: true,
      context: context,
    );
    expect(ocrOut.ok, isTrue);
    expect(ocrOut.output, contains('Recognized OCR text'));

    expect(requests.length, 3);
    for (final req in requests) {
      expect(req.auth, 'Bearer sk-deepseek-tool-key');
    }
    expect(requests[0].path, '/v1/tools/search');
    expect(requests[1].path, '/v1/tools/fetch');
    expect(requests[2].path, '/v1/tools/ocr');
    expect(requests[2].body['image'], startsWith('data:image/png;base64,'));

    // 路径穿越被拒绝。
    final traversal = await providers.toolExecutor.execute(
      callId: 'c4',
      toolName: OxDeepSeekOcrTool.name,
      arguments: {'path': '../etc/passwd'},
      confirmed: true,
      context: context,
    );
    expect(traversal.ok, isFalse);

    // 关闭联网权限后拒绝调用。
    providers.updatePermNetAccess(false);
    final noNet = await providers.toolExecutor.execute(
      callId: 'c5',
      toolName: OxDeepSeekOcrTool.name,
      arguments: {'path': 'shots/sample.png'},
      confirmed: true,
      context: context,
    );
    expect(noNet.ok, isFalse);
    providers.updatePermNetAccess(true);

    // 关闭单项能力后拒绝调用。
    providers.setSharedToolProvider(
      providerId: 'deepseek_official',
      capabilities: {'web_search'},
    );
    final capOff = await providers.toolExecutor.execute(
      callId: 'c6',
      toolName: OxDeepSeekOcrTool.name,
      arguments: {'path': 'shots/sample.png'},
      confirmed: true,
      context: context,
    );
    expect(capOff.ok, isFalse);
  });

  test('开启共享语音能力后为未单独配置语音的 Agent 提供 DeepSeek 语音回退', () async {
    final dir = await Directory.systemTemp.createTemp('ox-shared-tools-voice-');
    addTearDown(() => dir.delete(recursive: true));

    final providers = await createProviders(dir);
    final agent = providers.activeAgentById('ox')!;
    final before = OxSpeechSettings.profileForAgent(providers, agent);
    expect(before.providerId, 'openai_main');

    providers.setSharedToolProvider(
      providerId: 'deepseek_official',
      capabilities: {'stt', 'tts'},
    );
    final shared = OxSpeechSettings.profileForAgent(providers, agent);
    expect(shared.providerId, 'deepseek_official');
    expect(shared.speechProtocol, OxSpeechProtocol.deepSeek);
    expect(shared.sttModel, OxSpeechSettings.deepSeekAsr);
    expect(shared.ttsModel, OxSpeechSettings.deepSeekTts);

    const explicitProfile = OxAgentVoiceProfile(
      providerId: 'openai_main',
      sttModel: 'whisper-1',
      ttsModel: 'tts-1',
      voice: 'alloy',
    );
    final explicit = OxSpeechSettings.profileForAgent(
      providers,
      agent.copyWith(voiceProfile: explicitProfile),
    );
    expect(explicit.providerId, 'openai_main');
    expect(explicit.sttModel, 'whisper-1');
  });
}
