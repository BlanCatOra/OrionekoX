import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/cross_platform/desktop_gui_handoff_sheet.dart';

class _Providers extends OxAppProviders {
  _Providers(this.desktopHarnessHost, {required super.harnessService});
  @override
  final OxDesktopHarnessHost desktopHarnessHost;
}

class _Host extends OxHarnessService {
  OxGuiShareStatus? status;
  bool unavailable = false;
  int reads = 0;
  final revoked = <String>[];

  @override
  Future<OxGuiShareStatus?> readGuiShareStatus(
    OxHarnessConnectionConfig config,
    String owner, {
    required String expectedNative,
    required OxHarnessCall call,
  }) async {
    reads++;
    if (unavailable) throw const OxHarnessException('暂时离线');
    return status;
  }

  @override
  Future<OxGuiShare?> shareGuiConversation(
    OxHarnessConnectionConfig config,
    String owner, {
    required String expectedNative,
    required String? title,
    required OxHarnessCall call,
    List<OxGuiRecentMessage> recentMessages = const [],
  }) async {
    expect(title, isNull, reason: '另一窗口已共享时不能重复发布');
    expect(expectedNative, 'original');
    revoked.add(owner);
    status = null;
    return null;
  }
}

void main() {
  testWidgets(
    '共享状态未知时可撤回，面板核对外部更新和到期且不改草稿',
    (tester) async {
      final host = _Host()..unavailable = true;
      final root = Directory.systemTemp.createTempSync("ox-share-");
      addTearDown(() => root.deleteSync(recursive: true));
      final desktop = OxDesktopHarnessHost(dataDirectory: root);
      addTearDown(desktop.close);
      final providers = _Providers(desktop, harnessService: host)
        ..upsertAgent(
          OxAgentSummary(
            id: 'desk',
            name: '项目',
            harness: 'pi',
            harnessEndpoint: oxDesktopHarnessEndpoint,
            harnessCwd: root.path,
          ),
        );
      addTearDown(providers.dispose);
      final chat = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
        resumeHarness: false,
      );
      addTearDown(chat.dispose);
      chat.createSession('笔记', agentId: 'desk');
      chat.messages.add(
        OxChatMessage(
          id: 'reply',
          isUser: false,
          text: '已完成',
          turnId: 'question',
          backend: 'pi',
          nativeSession: 'original',
        ),
      );
      chat.saveDraft('尚未发送');
      final target = chat.localDesktopTarget!;
      final sharing = OxDesktopGuiSharing();
      addTearDown(sharing.dispose);
      await tester.pumpWidget(
        OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => OxButton(
                  label: '分享',
                  onPressed: () =>
                      showDesktopGuiHandoff(context, chat, target, sharing),
                ),
              ),
            ),
          ),
        ),
      );

      Future<void> tap(String label) async {
        final f = find.text(label);
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      const start = '开启 15 分钟共享';
      const stop = '停止共享';
      const initial = (title: '笔记', expiresIn: 3, recentMessageCount: 0);
      const replacement = (title: '新共享', expiresIn: 120, recentMessageCount: 2);
      host.status = initial;
      await tap('分享');
      expect(find.text(start), findsNothing);
      expect(find.text('刷新状态'), findsOneWidget);
      await tap(stop);
      expect(host.revoked, [target.owner]);
      host.unavailable = false;
      host.status = initial;
      await tap(start);
      expect(find.textContaining('「笔记」已共享'), findsOneWidget);
      host.status = replacement;
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.textContaining('「新共享」已共享'), findsOneWidget);
      expect(find.text(start), findsNothing);
      host.unavailable = true;
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.text(start), findsNothing);
      host.unavailable = false;
      await tap('刷新状态');
      expect(find.textContaining('「新共享」已共享'), findsOneWidget);
      host.status = null;
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.text(start), findsOneWidget);
      expect(chat.currentDraft, '尚未发送');
      chat.createSession('另一对话', agentId: 'desk');
      await tester.pumpAndSettle();
      final reads = host.reads;
      await tester.pump(const Duration(seconds: 30));
      expect(host.reads, reads);
      expect(find.text(start), findsNothing);
      expect(find.text(stop), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !Platform.isLinux,
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
