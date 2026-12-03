import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_agent_identity_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _Loopback extends HttpOverrides {}

class _Disk extends OxPersistenceService {
  _Disk({required super.filePath});
  bool reject = false;
  @override
  Future<void> saveConfirmed(
    Map<String, dynamic> state, {
    Set<String> deletedSlots = const {},
  }) {
    if (reject) throw FileSystemException('无法写入', filePath);
    return super.saveConfirmed(state, deletedSlots: deletedSlots);
  }
}

const _self = 'reader';
const _read = OxAgentIdentityTool.read;
const _update = OxAgentIdentityTool.update;
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late OxAppProviders app;
  late _Disk disk;
  late File image;
  OxAgentSummary self() => app.activeAgentById(_self)!;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('identity-tool-');
    addTearDown(() => dir.deleteSync(recursive: true));
    disk = _Disk(filePath: '${dir.path}/state.json');
    image = File('${dir.path}/private-location.png')
      ..writeAsBytesSync(base64Decode(_png));
    app = OxAppProviders(persistence: disk)
      ..ensureBuiltinTools()
      ..upsertAgent(
        const OxAgentSummary(
          id: _self,
          name: '青舟',
          avatar: 'emoji:🐈',
          providerId: 'local',
        ),
      )
      ..upsertAgent(
        const OxAgentSummary(id: 'peer', name: '远港', avatar: 'emoji:🌿'),
      );
    addTearDown(app.dispose);
  });

  Future<OxToolExecutionResult> execute(
    String tool,
    Map<String, dynamic> args, {
    bool confirmed = true,
    bool workflow = false,
    bool hasOwner = true,
    bool hasInvocation = true,
    String? imageDigest,
  }) => app.toolExecutor.execute(
    toolName: tool,
    arguments: args,
    callId: 'test',
    confirmed: confirmed,
    context: hasOwner ? (agentId: _self, sessionId: 'session') : null,
    chatInvocation: !hasInvocation
        ? null
        : OxChatToolInvocation(
            turnId: 'turn',
            messageId: 'reply',
            callId: 'test',
            sourceMessageDigest: 'digest',
            replayId: null,
            previousWrites: const [],
            workflow: workflow,
            supportsToolImages: true,
            identityImages: [
              if (imageDigest != null)
                (
                  path: image.path,
                  bytes: image.lengthSync(),
                  sha256: imageDigest,
                ),
            ],
          ),
  );

  test('本人资料始终可辨认，修改需授权且只影响发起者', () async {
    final original = self();
    final prompt = app.captureSystemPrompt(original);
    final before = prompt(original);
    expect(before, contains('青舟'));
    expect(before, contains('🐈'));
    expect(before, isNot(contains('远港')));
    expect(prompt(original), before);
    expect(
      (await execute(_update, {
        'name': '云海',
      }, confirmed: false)).needsConfirmation,
      isTrue,
    );
    for (final args in <Map<String, dynamic>>[
      {'agentId': 'peer', 'name': '越界'},
      {'name': ' '},
      {'avatar': 'image:${image.path}'},
      {'image_index': 1},
      {'emoji': '🐈'},
      {'avatar': 'emoji:cat'},
      {'avatar': 'default', 'image_index': 1},
    ]) {
      expect((await execute(_update, args)).ok, isFalse);
      expect(self().name, original.name);
      expect(self().avatar, original.avatar);
    }
    expect((await execute(_read, {}, hasOwner: false)).ok, isFalse);
    expect((await execute(_read, {}, hasInvocation: false)).ok, isFalse);
    expect(
      (await execute(_update, {'name': '越界'}, workflow: true)).ok,
      isFalse,
    );
    app.toolRegistry.setPolicy(_update, OxToolPolicy.deny);
    expect((await execute(_update, {'name': '越界'})).ok, isFalse);
    app.toolRegistry.setPolicy(_update, OxToolPolicy.ask);
    final changed = await execute(_update, {
      'name': '云海',
      'avatar': 'color:#aa3344',
    });
    expect(changed.ok, isTrue, reason: changed.error);
    expect(prompt(self()), contains('云海'));
    expect(prompt(self()), contains('#aa3344'));
    expect(app.activeAgentById('peer')!.avatar, 'emoji:🌿');
    expect(app.activeAgentById('peer')!.name, '远港');
    final cold = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(cold.dispose);
    expect(cold.activeAgentById(_self)!.name, '云海');
    expect(cold.activeAgentById(_self)!.avatar, 'color:#aa3344');
    expect((await execute(_update, {'avatar': 'default'})).ok, isTrue);
    expect(self().avatar, isEmpty);
    expect(prompt(self()), contains('名字首字 云'));
  });

  test('原件摘要改变或落盘失败时保留旧资料，清理暂存头像', () async {
    final digest = sha256.convert(image.readAsBytesSync()).toString();
    for (final altered in [true, false]) {
      disk.reject = !altered;
      final result = await execute(_update, {
        'name': '云海',
        'image_index': 1,
      }, imageDigest: altered ? '0' * 64 : digest);
      expect(result.ok, isFalse);
      expect(result.error, isNot(contains(image.parent.path)));
      expect(self().name, '青舟');
      expect(self().avatar, 'emoji:🐈');
      expect(image.readAsBytesSync(), base64Decode(_png));
      final photos = Directory('${disk.filePath}.avatars');
      if (photos.existsSync()) expect(photos.listSync(), isEmpty);
    }
  });

  test('图片只在请求查看时返回并在头像或授权变化时失效', () async {
    app.upsertAgent(self().copyWith(avatar: 'image:${image.path}'));
    final info = await execute(_read, {});
    expect(info.image, isNull);
    expect(info.output, isNot(contains(image.path)));
    final view = await execute(_read, {'view': true});
    expect(view.ok, isTrue, reason: view.error);
    expect(view.image!.mime, 'image/png');
    expect(await view.image!.stillAuthorized(), isTrue);
    app.toolRegistry.setEnabled(_read, false);
    expect(await view.image!.stillAuthorized(), isFalse);
    app.toolRegistry.setEnabled(_read, true);
    image.deleteSync();
    final failed = await execute(_read, {'view': true});
    expect(failed.ok, isFalse);
    expect(failed.error, isNot(contains(image.path)));
    app.upsertAgent(self().copyWith(avatar: 'emoji:🌙'));
    expect(await view.image!.stillAuthorized(), isFalse);
  });

  for (final (visual, avatar, label) in [
    (true, '', ''),
    (false, 'image', '自定义图片'),
    (false, 'emoji:🌙', '🌙'),
    (false, 'color:#FF7733', '名字首字 青，底色 #FF7733'),
    (false, '', '默认头像，名字首字 青'),
  ]) {
    test(visual ? '用户批准后使用本轮图片更换头像，视觉端收到实际像素' : '文字模型获得身份但不接收画面 · $label', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final received = <Map<String, dynamic>>[];
        final finalRequest = Completer<void>();
        server.listen((request) async {
          received.add(
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>,
          );
          final index = received.length;
          final modify = visual && index == 1;
          final done = index == (visual ? 3 : 2);
          final delta = done
              ? {'content': '已查看资料。'}
              : {
                  'tool_calls': [
                    {
                      'index': 0,
                      'id': 'call-$index',
                      'type': 'function',
                      'function': {
                        'name': modify ? _update : _read,
                        'arguments': jsonEncode(
                          modify
                              ? {'name': '云海', 'image_index': 1}
                              : {'view': true},
                        ),
                      },
                    },
                  ],
                };
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          final frame = jsonEncode({
            'choices': [
              {'delta': delta},
            ],
          });
          request.response.write('data: $frame\n\ndata: [DONE]\n\n');
          await request.response.close();
          if (done) finalRequest.complete();
        });
        app.upsertProvider(
          OxProviderConfig(
            id: 'local',
            name: '本机',
            endpoint: 'http://127.0.0.1:${server.port}/v1',
            selectedModel: 'model',
            models: const ['model'],
            supportsVision: visual,
          ),
        );
        if (!visual) {
          app.upsertAgent(self().copyWith(
            avatar: avatar == 'image' ? 'image:${image.path}' : avatar,
          ));
          image.deleteSync();
        }
        final chat = OxChatRuntimeController(
          appProviders: app,
          persistence: disk,
          seedInitialDemo: false,
          resumeHarness: false,
        );
        addTearDown(chat.dispose);
        chat.createSession('查看资料', agentId: _self);
        if (visual) {
          chat.addPendingAttachment(
            OxChatAttachment.local(
              id: 'a',
              name: '图.png',
              path: image.path,
              bytes: image.lengthSync(),
              mime: 'image/png',
              sha256: sha256.convert(image.readAsBytesSync()).toString(),
            ),
          );
        }
        await chat.sendMessageWithActiveConfig(
          visual ? '用这张图作头像，并看看新头像' : '看看自己的头像',
        );
        final reply = chat.messages.last;
        if (visual) {
          expect(reply.approvalStatus, OxApprovalStatus.pending);
          expect(self().name, '青舟');
          chat.resolveApproval(reply.id, OxApprovalStatus.approved);
        }
        await finalRequest.future.timeout(const Duration(seconds: 8));
        for (var i = 0; i < 200 && reply.text.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(reply.text, '已查看资料。');
        expect(jsonEncode(received), isNot(contains(image.path)));
        expect(jsonEncode(received), isNot(contains('远港')));
        final last = jsonEncode(received.last['messages']);
        if (visual) {
          expect(chat.agentLabelOf(_self), '云海');
          expect(self().avatar, startsWith('image:'));
          final copy = File(self().avatar.substring(6));
          expect(copy.path, isNot(image.path));
          final encoded = base64Encode(copy.readAsBytesSync());
          expect(last, contains('这是你当前的头像'));
          expect(last, contains('data:image/png;base64,$encoded'));
          expect(last, isNot(contains(copy.path)));
          expect(jsonEncode(reply.toJson()), isNot(contains(encoded)));
          expect(image.readAsBytesSync(), base64Decode(_png));
        } else {
          expect(reply.toolChain.last.resolvedOutcome, OxToolCallOutcome.success);
          final result = (received.last['messages'] as List).singleWhere(
            (item) => item['role'] == 'tool',
          );
          final info = jsonDecode(result['content'] as String);
          expect(info['name'], '青舟');
          expect(info['avatar'], label);
          if (avatar == 'image') {
            expect(info['note'], contains('未启用视觉'));
          } else {
            expect(info['note'], isNull);
          }
          expect(last, isNot(contains('data:image')));
        }
      }, _Loopback());
    });
  }

  testWidgets('窄屏资料审批卡明确说明改名与选中的图片', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const args = '{"name":"云海","image_index":2}';
    const pending = OxToolCallTrace(
      id: 'pending-profile',
      toolName: _update,
      argsSummary: args,
      outputSummary: '',
      durationMs: 0,
      success: false,
    );
    final message = OxChatMessage(
      id: 'profile-message',
      isUser: false,
      text: '',
      toolChain: const [pending],
      approvalStatus: OxApprovalStatus.pending,
    );
    final decisions = <OxApprovalStatus>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(1.8),
              highContrast: true,
            ),
            child: OxThemeScope(
              tokens: OxThemes.paperInk,
              child: SingleChildScrollView(
                child: OxToolCallCard(
                  message: message,
                  approval: (tool: pending, decide: decisions.add),
                  expanded: false,
                  highlighted: false,
                  onToggle: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('修改自己的资料').hitTestable(), findsOneWidget);
    expect(find.text('名称改为「云海」\n第 2 张图居中作头像'), findsOneWidget);
    expect(find.text(args), findsNothing);
    expect(find.text('批准执行'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.widgetWithText(OxButton, '拒绝'));
    await tester.tap(find.widgetWithText(OxButton, '确认修改'));
    expect(decisions, [OxApprovalStatus.rejected, OxApprovalStatus.approved]);
  });
}
