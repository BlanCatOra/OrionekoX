import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAAD0lEQVR4nGPQSDnzv0MQAAo5AvFF9HtcAAAAAElFTkSuQmCC';
const _request = OxImageGenerationRequest(
  providerId: 'image-provider',
  prompt: '海边灯塔的水彩画',
  model: 'mock-illustration-engine',
  size: OxImageGenerationSize.landscape,
);

Future<HttpServer> _listen(Future<void> Function(HttpRequest) respond) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen(respond);
  addTearDown(() => server.close(force: true));
  return server;
}

Future<void> _wait(
  OxChatRuntimeController chat,
  bool Function() condition,
) async {
  if (condition()) return;
  final ready = Completer<void>();
  void onChange() {
    if (condition() && !ready.isCompleted) ready.complete();
  }

  chat.addListener(onChange);
  try {
    await ready.future.timeout(const Duration(seconds: 5));
  } finally {
    chat.removeListener(onChange);
  }
}

Future<void> _imageResponse(
  HttpRequest request,
  Map<String, String> item,
) async {
  request.response.headers.contentType = ContentType.json;
  request.response.write(
    jsonEncode({
      'data': [item],
    }),
  );
  await request.response.close();
}

class _LoopbackAssetOverride extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _LoopbackAssetClient(super.createHttpClient(context));
}

class _RealHttpBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

// 用本地 HTTP 服务检查下载路径、查询参数和请求头。
class _LoopbackAssetClient extends Fake implements HttpClient {
  _LoopbackAssetClient(this.inner);

  final HttpClient inner;

  @override
  set connectionTimeout(Duration? value) => inner.connectionTimeout = value;

  @override
  Future<HttpClientRequest> postUrl(Uri url) => inner.postUrl(url);

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    expect(url.scheme, 'https');
    expect(url.host, InternetAddress.loopbackIPv4.address);
    return inner.getUrl(url.replace(scheme: 'http'));
  }

  @override
  void close({bool force = false}) => inner.close(force: force);
}

void main() {
  _RealHttpBinding();
  late OxAppProviders providers;
  late OxPersistenceService persistence;
  late OxChatRuntimeController chat;

  OxChatRuntimeController openChat() => OxChatRuntimeController(
    appProviders: providers,
    persistence: persistence,
    seedInitialDemo: false,
    seedCardGreeting: false,
    resumeHarness: false,
  );

  void configureImageProvider(HttpServer server, {String auth = 'bearer'}) {
    providers.upsertProvider(
      OxProviderConfig(
        id: _request.providerId,
        name: '图片服务',
        endpoint:
            'http://127.0.0.1:${server.port}/gateway/v1/responses?tenant=example',
        protocol: 'openai-responses',
        models: const ['mock-chat-model'],
        selectedModel: 'mock-chat-model',
        authType: auth,
        apiKey: 'sample-credential',
        customHeaders: const {'X-Provider-Token': 'Key={key}'},
      ),
    );
  }

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('ox_generated_images_');
    addTearDown(() => dir.delete(recursive: true));
    providers = OxAppProviders();
    addTearDown(providers.dispose);
    persistence = OxPersistenceService(filePath: '${dir.path}/state.json');
    chat = openChat();
    addTearDown(() => chat.dispose());
  });

  test('图片 Provider 独立选用，完成后归档到原会话并排除在文字请求历史之外', () async {
    final receiveImageRequest = Completer<void>();
    final releaseImage = Completer<void>();
    final imageServer = await _listen((request) async {
      expect(request.method, 'POST');
      expect(request.uri.path, '/gateway/v1/images/generations');
      expect(request.uri.queryParameters, {'tenant': 'example'});
      expect(
        request.headers.value('Authorization'),
        'Bearer sample-credential',
      );
      expect(
        request.headers.value('X-Provider-Token'),
        'Key=sample-credential',
      );
      expect(jsonDecode(await utf8.decoder.bind(request).join()), {
        'model': _request.model,
        'prompt': _request.prompt,
        'size': '1536x1024',
        'n': 1,
      });
      receiveImageRequest.complete();
      await releaseImage.future;
      await _imageResponse(request, {'b64_json': _png});
    });
    final textServer = await _listen((request) async {
      final payload =
          jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      expect(payload['model'], 'text-model');
      final messages = (payload['messages'] as List).whereType<Map>();
      expect(messages.where((row) => row['role'] != 'system'), [
        {'role': 'user', 'content': '文字请求'},
      ]);
      expect(jsonEncode(payload), isNot(contains(_request.prompt)));
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"文字回复"},"finish_reason":"stop"}]}\n\n'
        'data: [DONE]\n\n',
      );
      await request.response.close();
    });
    configureImageProvider(imageServer);
    providers.upsertProvider(
      OxProviderConfig(
        id: 'text-provider',
        name: '文字服务',
        endpoint: 'http://127.0.0.1:${textServer.port}/v1',
        models: const ['text-model'],
        selectedModel: 'text-model',
      ),
    );
    final session = chat.activeSessionId;
    expect(
      chat.imageGenerationProvidersFor(session).map((p) => p.id),
      contains(_request.providerId),
    );
    chat.createSession('另一会话');
    final other = chat.activeSessionId;
    chat.switchSession(session);
    chat.saveDraft('保留这段草稿');
    chat.addPendingAttachment(
      const OxChatAttachment(
        id: 'pending',
        name: '笔记.txt',
        kind: OxAttachmentKind.file,
        sizeLabel: '20 B',
      ),
    );
    expect(await chat.generateImage(_request, sessionId: session), isTrue);
    final reply = chat.messages.last;
    expect(reply.isImageGenerationReply, isTrue);
    expect(reply.deliveryState, 'streaming');
    expect(chat.currentDraft, '保留这段草稿');
    expect(chat.pendingAttachments.single.id, 'pending');
    await receiveImageRequest.future.timeout(const Duration(seconds: 5));
    chat.switchSession(other);
    expect(await chat.sendMessageWithActiveConfig('忙碌时的文字请求'), isFalse);
    releaseImage.complete();
    await _wait(chat, () => reply.deliveryState != 'streaming');
    expect(reply.deliveryState, 'sent', reason: reply.imageGenerationError);
    expect(chat.activeSessionId, other);
    expect(chat.messages.where((row) => row.isImageGenerationReply), isEmpty);
    final attachment = reply.attachments.single;
    expect(attachment.mime, 'image/png');
    expect(attachment.sha256, sha256.convert(base64Decode(_png)).toString());
    expect(await File(attachment.path).readAsBytes(), base64Decode(_png));
    chat.dispose();
    chat = openChat();
    chat.switchSession(session);
    expect(chat.messages.last.attachments.single.path, attachment.path);
    expect(chat.messages.last.imageGenerationRequest?.model, _request.model);
    expect(chat.currentDraft, '保留这段草稿');
    expect(chat.pendingAttachments.single.id, 'pending');
    chat.clearPendingAttachments();
    expect(await chat.sendMessageWithActiveConfig('文字请求'), isTrue);
    expect(chat.messages.last.text, '文字回复');
  });

  test('下载 HTTPS 图片链接时保留签名参数，生成接口的鉴权只发送给 Provider', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final asset = await _listen((request) async {
        expect(request.method, 'GET');
        expect(request.uri.path, '/image.png');
        expect(request.uri.queryParameters, {'signature': 'example'});
        expect(request.headers.value('Authorization'), isNull);
        expect(request.headers.value('X-Provider-Token'), isNull);
        request.response.add(base64Decode(_png));
        await request.response.close();
      });
      final server = await _listen((request) async {
        expect(request.uri.queryParameters, {
          'tenant': 'example',
          'key': 'sample-credential',
        });
        expect(
          request.headers.value('X-Provider-Token'),
          'Key=sample-credential',
        );
        await request.drain<void>();
        await _imageResponse(request, {
          'url': 'https://127.0.0.1:${asset.port}/image.png?signature=example',
        });
      });
      configureImageProvider(server, auth: 'query');
      expect(
        await chat.generateImage(_request, sessionId: chat.activeSessionId),
        isTrue,
      );
      final reply = chat.messages.last;
      await _wait(chat, () => reply.deliveryState != 'streaming');
      expect(reply.deliveryState, 'sent', reason: reply.imageGenerationError);
      expect(
        await File(reply.attachments.single.path).readAsBytes(),
        base64Decode(_png),
      );
    }, _LoopbackAssetOverride());
  });

  test('服务商返回失败后在原位置重试，可保留输入框草稿', () async {
    var calls = 0;
    final server = await _listen((request) async {
      final payload =
          jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      expect(payload['size'], '1024x1536');
      if (++calls == 1) {
        request.response.statusCode = HttpStatus.unprocessableEntity;
        request.response.write('sample-credential');
        await request.response.close();
      } else {
        await _imageResponse(request, {'b64_json': _png});
      }
    });
    configureImageProvider(server);
    final session = chat.activeSessionId;
    const input = OxImageGenerationRequest(
      providerId: 'image-provider',
      prompt: '海滨城市的竖版海报',
      model: 'mock-illustration-engine',
      size: OxImageGenerationSize.portrait,
    );
    expect(await chat.generateImage(input, sessionId: session), isTrue);
    final reply = chat.messages.last;
    final rows = chat.messages.map((row) => row.id).toList();
    await _wait(chat, () => reply.deliveryState == 'failed');
    expect(reply.imageGenerationError, contains('HTTP 422'));
    expect(reply.imageGenerationError, isNot(contains('sample-credential')));
    expect(chat.retryableFailedMessage, isNull);
    chat.saveDraft('稍后发送');
    expect(
      await chat.retryImageGeneration(reply.id, sessionId: session),
      isTrue,
    );
    expect(reply.deliveryState, 'streaming');
    expect(chat.messages.map((row) => row.id), rows);
    expect(chat.currentDraft, '稍后发送');
    await _wait(chat, () => reply.deliveryState != 'streaming');
    expect(reply.deliveryState, 'sent', reason: reply.imageGenerationError);
    expect(reply.imageGenerationError, isEmpty);
    expect(calls, 2);
  });

  test('停止后可以发出下一次请求，重启把等待中的回复恢复为中断', () async {
    final requests = [Completer<HttpRequest>(), Completer<HttpRequest>()];
    var calls = 0;
    final server = await _listen((request) async {
      await request.drain<void>();
      requests[calls++].complete(request);
    });
    configureImageProvider(server);
    final session = chat.activeSessionId;
    expect(await chat.generateImage(_request, sessionId: session), isTrue);
    final first = chat.messages.last;
    await requests[0].future.timeout(const Duration(seconds: 5));
    chat.stopStream();
    expect(first.deliveryState, 'interrupted');
    expect(first.attachments, isEmpty);
    expect(await chat.generateImage(_request, sessionId: session), isTrue);
    final second = chat.messages.last;
    await requests[1].future.timeout(const Duration(seconds: 5));
    expect(second.deliveryState, 'streaming');
    expect(chat.runningNotificationTask?.message, second.id);
    chat.dispose();
    chat = openChat();
    expect(
      chat.messages
          .where((row) => row.isImageGenerationReply)
          .map((row) => row.deliveryState),
      ['interrupted', 'interrupted'],
    );
    expect(chat.messages.last.imageGenerationError, '上次图片生成已中断。');
    expect(chat.activeOperationToken, isNull);
    expect(chat.messages.last.attachments, isEmpty);
  });
}
