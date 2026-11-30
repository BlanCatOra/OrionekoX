import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/cross_platform/remote_gui_handoff_sheet.dart';

const _shareId = 'oxg_1234567890abcdef1234567890abcdef';
const _shareTitle = '日程安排';
const _backup = 'https://backup.example.invalid/host';
const _newBackup = 'https://standby.example.invalid/host';
const _addressLabel = '备用地址或配对邀请';

class _BackupService extends OxHarnessService {
  final active = ValueNotifier<String?>(null);
  int listReads = 0;
  String? saved;
  bool unreadable = false;
  bool removalPending = false;
  int interruptedRemovals = 0;
  final pairings = <OxHarnessPairingInvite>[];
  OxHarnessCall? pairingCall;
  Completer<void>? pairingGate;

  @override
  Listenable get guiBackupRouteChanges => active;

  @override
  String? activeGuiBackupEndpoint(OxHarnessConnectionConfig source) =>
      active.value;

  @override
  Future<OxGuiBackupStatus?> guiBackupStatus(
    OxHarnessConnectionConfig source,
  ) async {
    if (unreadable) {
      throw const OxHarnessException('无法读取本机备用连接，请重新配对。');
    }
    final endpoint = saved;
    return endpoint == null
        ? null
        : (
            endpoint: endpoint,
            removalPending: removalPending,
            fingerprint: endpoint,
          );
  }

  @override
  Future<void> pairGuiBackup(
    OxHarnessConnectionConfig source, {
    required String endpoint,
    required String code,
    required String name,
    required bool Function() stillCurrent,
    required OxHarnessCall call,
  }) async {
    expect(stillCurrent(), isTrue);
    pairingCall = call;
    pairings.add((endpoint: endpoint, code: code));
    await pairingGate?.future;
    if (stillCurrent()) {
      saved = endpoint;
      unreadable = false;
    }
  }

  @override
  Future<void> removeGuiBackup(
    OxHarnessConnectionConfig source, {
    String? expectedFingerprint,
    required bool Function() stillCurrent,
    required OxHarnessCall call,
  }) async {
    expect(stillCurrent(), isTrue);
    expect(expectedFingerprint, saved);
    if (interruptedRemovals > 0) {
      interruptedRemovals--;
      removalPending = true;
      active.value = null;
      throw const OxGuiConnectionInterrupted('暂时无法联系到电脑。');
    }
    saved = null;
    removalPending = false;
  }

  @override
  Future<List<OxGuiShare>> listGuiShares(
    OxHarnessConnectionConfig config, {
    required OxHarnessCall call,
  }) async {
    listReads++;
    return [
      OxGuiShare(
        id: _shareId,
        title: _shareTitle,
        harness: 'codex',
        model: 'fixture',
        receipt: 'R' * 43,
        after: 0,
        expiresIn: 600,
      ),
    ];
  }

  @override
  Future<OxGuiHistoryPage> readGuiHistory(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required int after,
    required OxHarnessCall call,
  }) async => const OxGuiHistoryPage(
    after: 0,
    nextAfter: 0,
    retainedAfter: 0,
    hasMore: false,
    turns: [],
  );
}

Future<OxAppProviders> _show(
  WidgetTester tester,
  _BackupService service, {
  bool openShare = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 700);
  final dispatcher = tester.binding.platformDispatcher;
  dispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.view.reset);
  addTearDown(dispatcher.clearTextScaleFactorTestValue);
  final providers = OxAppProviders(harnessService: service)
    ..upsertAgent(
      OxAgentSummary(
        id: 'remote',
        name: '书房电脑',
        harness: 'codex',
        harnessEndpoint: 'https://primary.example.invalid/host',
        harnessToken: 'oxdt_${'A' * 43}',
      ),
    );
  addTearDown(providers.dispose);
  addTearDown(service.active.dispose);
  await tester.pumpWidget(
    OxThemeScope(
      tokens: openShare ? OxThemes.paperInkDark : OxThemes.paperInk,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => OxRemoteGuiHandoffSheet.show(
                context,
                providers,
                agentId: openShare ? 'remote' : null,
                shareId: openShare ? _shareId : null,
              ),
              child: const Text('打开共享聊天'),
            ),
          ),
        ),
      ),
    ),
  );
  await _tap(tester, find.text('打开共享聊天'));
  return providers;
}

Finder _button(String label) => find.widgetWithText(OxButton, label);

Finder _backupIcon() => find.byWidgetPredicate(
  (widget) => widget is OxIconButton && widget.semanticLabel == '备用连接',
);

Finder _field(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) =>
        widget is OxTextField &&
        (widget.label == label || widget.semanticLabel == label),
  ),
  matching: find.byType(EditableText),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _continueWith(WidgetTester tester, String value) async {
  final field = _field(_addressLabel);
  await tester.ensureVisible(field);
  await tester.pump();
  await tester.enterText(field, value);
  await _tap(tester, _button('继续配对'));
}

Future<void> _closeBackup(WidgetTester tester) =>
    _tap(tester, find.bySemanticsLabel('关闭面板').last);

void main() {
  testWidgets('备用连接配对、重配对和移除保留共享草稿，切换提示自动消失', (tester) async {
    final service = _BackupService()..unreadable = true;
    await _show(tester, service);
    await _tap(tester, find.text('书房电脑'));
    expect(service.listReads, 1);
    expect(tester.getSemantics(_backupIcon()).flagsCollection.isButton, isTrue);

    await _tap(tester, _backupIcon());
    expect(find.text('无法读取本机备用连接，请重新配对。'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 290);
    await tester.pumpAndSettle();
    await _continueWith(tester, 'https://primary.example.invalid/host/');
    expect(find.text('请填写电脑的另一条局域网 IP 或 HTTPS 地址。'), findsOneWidget);
    expect(service.pairings, isEmpty);
    const invite = (endpoint: _backup, code: '372615');
    await _continueWith(tester, encodeOxHarnessPairingInvite(invite));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<OxOtpCapsuleInput>(find.byType(OxOtpCapsuleInput))
          .initialCode,
      invite.code,
    );
    await _tap(tester, _button('配对并保存'));
    expect(service.pairings, [invite]);
    expect(find.text(_backup), findsOneWidget);
    await _closeBackup(tester);
    expect(service.listReads, 2);

    await _tap(tester, find.text(_shareTitle));
    expect(tester.getSemantics(_backupIcon()).flagsCollection.isButton, isTrue);
    const draft = '保留这条草稿';
    final composer = _field('下一条消息');
    await tester.ensureVisible(composer);
    await tester.enterText(composer, draft);
    await _tap(tester, _backupIcon());
    expect(find.text(_backup), findsOneWidget);

    await _tap(tester, _button('重新配对'));
    await _continueWith(tester, _newBackup);
    final code = find
        .descendant(
          of: find.byType(OxOtpCapsuleInput),
          matching: find.byType(EditableText),
        )
        .first;
    await tester.ensureVisible(code);
    await tester.enterText(code, '481729');
    await _tap(tester, _button('配对并保存'));
    expect(service.pairings.last, (endpoint: _newBackup, code: '481729'));
    expect(find.text(_newBackup), findsOneWidget);
    await _closeBackup(tester);
    expect(find.text(_shareTitle), findsOneWidget);
    expect(tester.widget<EditableText>(composer).controller.text, draft);

    final switched = find.text('已切换到备用连接');
    expect(switched, findsNothing);
    service.active.value = _newBackup;
    await tester.pump();
    expect(switched, findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(switched, findsNothing);
    expect(find.text(_shareTitle), findsOneWidget);

    await _tap(tester, _backupIcon());
    await _tap(tester, _button('移除备用连接'));
    expect(service.saved, isNull);
    expect(find.text('已移除备用连接。'), findsOneWidget);
    expect(_field(_addressLabel), findsOneWidget);
    await _closeBackup(tester);
    expect(find.text(_newBackup), findsNothing);
    expect(tester.widget<EditableText>(composer).controller.text, draft);
    expect(tester.takeException(), isNull);
  });

  testWidgets('配对中的 Agent 连接变更会取消请求，普通令牌没有备用连接入口', (tester) async {
    final gate = Completer<void>();
    final service = _BackupService()..pairingGate = gate;
    final providers = await _show(tester, service, openShare: true);
    await _tap(tester, _backupIcon());
    await _continueWith(
      tester,
      encodeOxHarnessPairingInvite((endpoint: _backup, code: '372615')),
    );
    final submit = _button('配对并保存');
    await tester.ensureVisible(submit);
    await tester.pump();
    await tester.tap(submit);
    await tester.pump();
    expect(service.pairingCall?.isCancelled, isFalse);

    final agent = providers.activeAgentById('remote')!;
    providers.upsertAgent(agent.copyWith(harnessToken: 'fixture-token'));
    await tester.pump();
    expect(service.pairingCall?.isCancelled, isTrue);
    gate.complete();
    await tester.pumpAndSettle();
    expect(service.saved, isNull);
    expect(find.text('电脑连接或共享对话已变更，请重新打开备用连接。'), findsOneWidget);

    await _closeBackup(tester);
    await _tap(tester, find.text('书房电脑'));
    expect(_backupIcon(), findsNothing);
    await _tap(tester, find.text(_shareTitle));
    expect(_backupIcon(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('备用连接移除待确认可关闭面板后重试，保留共享对话与草稿', (tester) async {
    final service = _BackupService()
      ..saved = _backup
      ..interruptedRemovals = 2;
    await _show(tester, service, openShare: true);
    final composer = _field('下一条消息');
    const draft = '核对会议时间';
    await tester.ensureVisible(composer);
    await tester.enterText(composer, draft);

    final pending = find.text('备用连接移除待确认。请恢复主连接后重试。');
    final success = find.text('已移除备用连接。');
    final retry = _button('重试移除');
    await _tap(tester, _backupIcon());
    await _tap(tester, _button('移除备用连接'));
    expect(pending, findsOneWidget);
    expect(success, findsNothing);
    expect(_button('重新配对'), findsNothing);
    expect(find.text(_backup), findsOneWidget);

    await _closeBackup(tester);
    await _tap(tester, _backupIcon());
    expect(pending, findsOneWidget);
    await _tap(tester, retry);
    expect(pending, findsOneWidget);
    expect(success, findsNothing);
    await _tap(tester, retry);
    expect(pending, findsNothing);
    expect(success, findsOneWidget);
    expect(_field(_addressLabel), findsOneWidget);
    await _closeBackup(tester);
    expect(find.text(_shareTitle), findsOneWidget);
    expect(tester.widget<EditableText>(composer).controller.text, draft);
    expect(tester.takeException(), isNull);
  });
}
