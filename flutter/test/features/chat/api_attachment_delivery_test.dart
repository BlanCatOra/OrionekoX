import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

import '../../data_migration/synthetic_keyed_vault.dart';

class _HttpBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
const _body = '  版本 α\r\n行尾 🌙\n';

class _Endpoint {
  _Endpoint(this.server, this.protocol) {
    server.listen((req) async {
      final raw = await utf8.decoder.bind(req).join();
      received.add(jsonDecode(raw) as Map);
      receivedBytes.add(utf8.encode(raw).length);
      await beforeReply?.call();
      if (reject) {
        req.response.statusCode = 415;
        req.response.write('media rejected');
      } else {
        req.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        final lines = switch (protocol) {
          'openai-responses' => [
            '{"type":"response.output_text.delta","delta":"收到"}',
            '{"type":"response.completed","response":{"status":"completed"}}',
          ],
          'anthropic' => [
            '{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"收到"}}',
            '{"type":"message_delta","delta":{"stop_reason":"end_turn"}}',
            '{"type":"message_stop"}',
          ],
          'gemini' => [
            '{"candidates":[{"content":{"parts":[{"text":"收到"}]},"finishReason":"STOP"}]}',
          ],
          _ => [
            '{"choices":[{"delta":{"content":"收到"},"finish_reason":"stop"}]}',
            '[DONE]',
          ],
        };
        for (final line in lines) {
          req.response.write('data: $line\n\n');
        }
      }
      await req.response.close();
    });
  }
  final HttpServer server;
  final String protocol;
  bool reject = false;
  final received = <Map>[];
  final receivedBytes = <int>[];
  Future<void> Function()? beforeReply;

  void bind(
    OxAppProviders app,
    OxChatRuntimeController chat, {
    bool vision = true,
  }) {
    app.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本机',
        protocol: protocol,
        endpoint:
            'http://127.0.0.1:${server.port}/${protocol == 'gemini' ? 'v1beta' : 'v1'}',
        models: const ['test-model'],
        selectedModel: 'test-model',
        modelCapabilities: {
          'test-model': OxModelCapabilities(supportsVision: vision),
        },
      ),
    );
    app.upsertAgent(
      const OxAgentSummary(
        id: 'reader',
        name: '阅读',
        providerId: 'local',
        model: 'test-model',
      ),
    );
    chat.updateActiveSessionBinding(agentId: 'reader');
  }

  static Future<_Endpoint> open(String protocol) async {
    final e = _Endpoint(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      protocol,
    );
    addTearDown(() => e.server.close(force: true));
    return e;
  }
}

OxChatAttachment attach(File f, {String? name, String sha = ''}) =>
    OxChatAttachment.local(
      id: f.path,
      name: name ?? f.uri.pathSegments.last,
      path: f.path,
      bytes: f.lengthSync(),
      sha256: sha,
    );

void main() {
  _HttpBinding();
  late Directory dir;
  late OxPersistenceService disk;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('chat_files_');
    disk = OxPersistenceService(
      filePath: '${dir.path}/state.json',
      vaultClient: SyntheticKeyedVault(),
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));
  File sample(String name, List<int> bytes) =>
      File('${dir.path}/$name')..writeAsBytesSync(bytes);
  OxChatRuntimeController runtime(_Endpoint e, {bool vision = true}) {
    final app = OxAppProviders();
    final chat = OxChatRuntimeController(
      appProviders: app,
      persistence: disk,
      seedInitialDemo: false,
    );
    addTearDown(app.dispose);
    addTearDown(chat.dispose);
    e.bind(app, chat, vision: vision);
    return chat;
  }

  for (final protocol in [
    'openai',
    'openai-responses',
    'anthropic',
    'gemini',
  ]) {
    test('$protocol 发送已选择文本的换行与空白，并按实际图片字节编码', () async {
      final e = await _Endpoint.open(protocol);
      final chat = runtime(e);
      chat.addPendingAttachment(
        attach(sample('facts.txt', utf8.encode(_body))),
      );
      chat.addPendingAttachment(
        attach(sample('renamed.jpg', base64Decode(_png))),
      );
      expect(await chat.sendMessageWithActiveConfig('说明'), isTrue);
      expect(chat.messages.last.text, '收到');
      final u =
          (e.received.single[switch (protocol) {
                        'openai-responses' => 'input',
                        'gemini' => 'contents',
                        _ => 'messages',
                      }]
                      as List)
                  .last
              as Map;
      final parts = (u['content'] ?? u['parts']) as List;
      expect(
        parts.where((p) => p['text'] != null).single['text'],
        '说明\n\n[附件: facts.txt]\n$_body',
      );
      final picture = parts.where((p) => p['text'] == null).single;
      switch (protocol) {
        case 'anthropic':
          expect(picture['source'], {
            'type': 'base64',
            'media_type': 'image/png',
            'data': _png,
          });
        case 'gemini':
          expect(picture['inlineData'], {
            'mimeType': 'image/png',
            'data': _png,
          });
        case 'openai-responses':
          expect(picture['image_url'], 'data:image/png;base64,$_png');
        default:
          expect(picture['image_url']['url'], 'data:image/png;base64,$_png');
      }
      expect(chat.pendingAttachments, isEmpty);
      expect(
        chat.messages.first.attachments.every((f) => f.sha256.length == 64),
        isTrue,
      );
    });
  }

  test('附件请求按实际 JSON 字节报告进度，收到回复后结束', () async {
    final e = await _Endpoint.open('openai');
    final chat = runtime(e);
    final received = Completer<void>();
    final sent = Completer<void>();
    final reply = Completer<void>();
    e.beforeReply = () {
      received.complete();
      return reply.future;
    };
    final image = sample('sample.png', base64Decode(_png));
    image.openSync(mode: FileMode.append)
      ..truncateSync(330 * 1024)
      ..closeSync();
    chat.addPendingAttachment(attach(image));
    final progress = <({int sentBytes, int totalBytes})>[];
    chat.addListener(() {
      if (chat.messages.lastOrNull?.providerAttachmentProgress
          case final update?) {
        if (progress.lastOrNull != update) progress.add(update);
        if (update.totalBytes > 0 &&
            update.sentBytes == update.totalBytes &&
            !sent.isCompleted) {
          sent.complete();
        }
      }
    });
    final sending = chat.sendMessageWithActiveConfig('读取附件');
    try {
      await received.future.timeout(const Duration(seconds: 5));
      await sent.future.timeout(const Duration(seconds: 5));
      final limit = e.receivedBytes.single;
      expect(progress, contains((sentBytes: 0, totalBytes: limit)));
      expect(
        progress.any((p) => p.sentBytes > 0 && p.sentBytes < limit),
        isTrue,
      );
      expect(progress.last, (sentBytes: limit, totalBytes: limit));
      expect(chat.messages.last.deliveryState, 'streaming');
    } finally {
      reply.complete();
    }
    expect(await sending, isTrue);
    expect(chat.messages.last.text, '收到');
    expect(chat.messages.last.providerAttachmentProgress, isNull);
  });

  test('附件读取期间停止，保留草稿且没有请求发出', () async {
    final e = await _Endpoint.open('openai');
    final chat = runtime(e);
    final file = attach(sample('notes.txt', utf8.encode('准备阶段')));
    chat.saveDraft('核对附件');
    chat.addPendingAttachment(file);
    var stopped = false;
    chat.addListener(() {
      if (!stopped && chat.preparingAttachmentSession == chat.activeSessionId) {
        stopped = true;
        chat.stopStream();
      }
    });
    expect(await chat.sendMessageWithActiveConfig('核对附件'), isFalse);
    expect(stopped, isTrue);
    expect(chat.preparingAttachmentSession, isNull);
    expect(chat.currentDraft, '核对附件');
    expect(chat.pendingAttachments, [file]);
    expect(chat.messages, isEmpty);
    expect(e.received, isEmpty);
  });

  test('本轮坏文件整批保留，可移除后重发；历史只重读同摘要的原件', () async {
    final e = await _Endpoint.open('openai');
    final chat = runtime(e);
    final f = sample('note.txt', utf8.encode('source-cat'));
    final ok = attach(f);
    final gone = sample('gone.txt', [97]);
    final broken = attach(gone);
    gone.deleteSync();
    chat.saveDraft('核对附件');
    chat.addPendingAttachments([ok, broken], session: chat.activeSession);
    expect(await chat.sendMessageWithActiveConfig(chat.currentDraft), isFalse);
    expect(chat.lastErrorMessage, contains('gone.txt'));
    expect(chat.messages, isEmpty);
    expect(chat.currentDraft, '核对附件');
    expect(chat.pendingAttachments, [ok, broken]);
    expect(e.received, isEmpty);
    chat.removePendingAttachment(broken.id);
    expect(await chat.sendMessageWithActiveConfig(chat.currentDraft), isTrue);
    expect(jsonEncode(e.received.last), contains('source-cat'));
    final cold = runtime(e);
    expect(cold.messages.first.attachments.single.sha256, hasLength(64));
    expect(await cold.sendMessageWithActiveConfig('上条'), isTrue);
    expect(jsonEncode(e.received.last), contains('source-cat'));
    f.writeAsStringSync('secret-bat');
    expect(await cold.sendMessageWithActiveConfig('新问题'), isTrue);
    expect(jsonEncode(e.received.last), isNot(contains('secret-bat')));
    expect(jsonEncode(e.received.last), isNot(contains('[附件:')));
    expect(await cold.regenerateMessage(cold.messages[1].id), isFalse);
    expect(e.received, hasLength(3));
    f.deleteSync();
    expect(await cold.sendMessageWithActiveConfig('另一个问题'), isTrue);
  });

  test('原件大小、摘要、格式与模型能力在发送前逐项校验', () async {
    final e = await _Endpoint.open('openai');
    final chat = runtime(e, vision: false);
    final f = sample('notes.txt', utf8.encode('ABCD'));
    final digest = await OxPickedFile(
      path: f.path,
      name: 'notes.txt',
      sizeBytes: 4,
    ).fingerprint();
    final changed = attach(f, sha: digest);
    f.writeAsStringSync('DCBA');
    final high = sample('large.jpg', [0xff]);
    high.openSync(mode: FileMode.append)
      ..truncateSync(12 * 1024 * 1024 + 1)
      ..closeSync();
    final largeImage = attach(high);
    final cases = [
      (changed, '已更改'),
      (changed.copyWith(bytes: 12), '已更改'),
      (attach(sample('empty.txt', [])), '为空'),
      (attach(sample('binary.txt', [65, 0, 66])), 'UTF-8'),
      (attach(sample('utf16.txt', [255, 254, 65, 0])), 'UTF-8'),
      (attach(sample('paper.pdf', utf8.encode('%PDF-1.5'))), '无法直接发送'),
      (attach(sample('long.txt', List.filled(65537, 97))), '64 KiB'),
      (attach(sample('ok.png', base64Decode(_png))), '视觉'),
    ];
    for (final (file, expected) in cases) {
      chat.addPendingAttachment(file);
      expect(await chat.sendMessageWithActiveConfig('阅读'), isFalse);
      expect(chat.lastErrorMessage, contains(expected));
      expect(chat.pendingAttachments, [file]);
      chat.removePendingAttachment(file.id);
    }
    e.bind(chat.appProviders!, chat);
    chat.addPendingAttachment(largeImage);
    expect(await chat.sendMessageWithActiveConfig('阅读'), isFalse);
    expect(chat.lastErrorMessage, contains('12 MiB'));
    expect(e.received, isEmpty);
  });

  test('总预算优先保留本轮，旧记录没有摘要时只保留历史问题', () async {
    final e = await _Endpoint.open('openai');
    final chat = runtime(e);
    final image = sample('wide.png', base64Decode(_png));
    image.openSync(mode: FileMode.append)
      ..truncateSync(9 * 1024 * 1024)
      ..closeSync();
    final first = attach(image);
    chat.addPendingAttachments([
      first,
      first.copyWith(path: '${image.path}.other'),
    ], session: chat.activeSession);
    image.copySync('${image.path}.other');
    expect(await chat.sendMessageWithActiveConfig('一起读'), isFalse);
    expect(chat.lastErrorMessage, contains('16 MiB'));
    expect(chat.pendingAttachments, hasLength(2));
    expect(e.received, isEmpty);
    chat.clearPendingAttachments();
    final f = sample('legacy.txt', utf8.encode('未校验原件'));
    chat.messages.add(
      OxChatMessage(
        id: 'old',
        isUser: true,
        text: '旧提问',
        attachments: [attach(f)],
      ),
    );
    expect(await chat.sendMessageWithActiveConfig('继续'), isTrue);
    final json = jsonEncode(e.received.single);
    expect(json, contains('旧提问'));
    expect(json, isNot(contains('未校验原件')));
  });

  testWidgets('聊天输入区显示配额，接口拒绝时保留可移除附件与输入草稿', (tester) async {
    disk.saveSync({'onboardingCompleted': true});
    final server = (await tester.runAsync(() => _Endpoint.open('openai')))!
      ..reject = true;
    final app = OxAppProviders(persistence: disk);
    addTearDown(app.dispose);
    await tester.pumpWidget(OxApp(persistence: disk, providers: app));
    await tester.pumpAndSettle();
    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    server.bind(app, chat);
    final source = OxChatMessage(id: 'before', isUser: false, text: '当班记录');
    chat.messages.add(source);
    expect(chat.selectQuote(source), isNull);
    chat.addPendingAttachment(
      attach(sample('rejected.txt', utf8.encode('private-file'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('rejected.txt'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '当前草稿');
    Future<void> submit(bool Function() finished) async {
      await tester.tap(find.bySemanticsLabel('发送'));
      for (int i = 0; i < 120 && !finished(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(
        finished(),
        isTrue,
        reason: '${chat.lastErrorMessage} · ${server.received.length}',
      );
      await tester.pump();
    }

    await submit(() => chat.messages.lastOrNull?.deliveryState == 'failed');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '当前草稿',
    );
    expect(chat.currentDraft, '当前草稿');
    expect(chat.currentQuote?.excerpt, '当班记录');
    expect(server.received, hasLength(1));
    expect(chat.pendingAttachments.single.name, 'rejected.txt');
    await tester.tap(find.bySemanticsLabel('移除附件 rejected.txt'));
    await tester.pump();
    server.reject = false;
    await submit(
      () =>
          chat.messages.lastOrNull?.deliveryState == 'sent' &&
          chat.messages.last.text == '收到',
    );
    expect(server.received, hasLength(2));
    expect(chat.currentQuote, isNull);
    expect(jsonEncode(server.received.last), contains('当班记录'));
    expect(jsonEncode(server.received.last), isNot(contains('private-file')));
    expect(chat.pendingAttachments, isEmpty);

    final sent = chat.messages.lastWhere((message) => message.isUser);
    final restored = OxChatMessage.fromJson(sent.toJson());
    expect(restored.sentQuote?.sourceMessageId, source.id);
    expect(restored.sentQuote?.bodyOf(restored.text), '当前草稿');
    expect(find.text('当前草稿'), findsWidgets);
    final quoteLink = find.byTooltip('查看引用原文').last;
    expect(quoteLink, findsOneWidget);
    await tester.ensureVisible(quoteLink);
    await tester.tap(quoteLink);
    await tester.pumpAndSettle();
    expect(chat.highlightedMessageId, source.id);
    await tester.tap(find.bySemanticsLabel('返回原位置'));
    await tester.pumpAndSettle();
    expect(chat.highlightedMessageId, isNull);
    expect(find.text('当前草稿'), findsWidgets);
  });
}
