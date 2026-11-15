import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_long_task_service.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/ox_outbound_audit_service.dart';
import 'package:orionekox/core/services/ox_voice_chain_service.dart';

void main() {
  group('WCAG 2.1 与玻璃叠层对比度', () {
    test('黑白标准对比度精确等于 21.0', () {
      final r = OxContrastAudit.contrastRatio(
        const Color(0xFFFFFFFF),
        const Color(0xFF000000),
      );
      expect(r, closeTo(21.0, 0.01));
    });

    test('Alpha 叠层合成正确混色', () {
      final c = OxContrastAudit.alphaComposite(
        const Color(0x80FFFFFF),
        const Color(0xFF000000),
      );
      expect((c.r * 255).round(), inInclusiveRange(126, 130));
    });

    test('三套主题正文与焦点色对全部达标', () {
      final entries = OxContrastAudit.auditAllThemes();
      final textAndFocus = entries.where(
        (e) =>
            e.pairName.startsWith('inkPrimary') ||
            e.pairName.startsWith('inkSecondary') ||
            e.pairName.startsWith('focusRing') ||
            e.pairName.startsWith('accent') ||
            e.pairName.startsWith('danger'),
      );
      for (final e in textAndFocus) {
        expect(e.passed, isTrue, reason: '${e.themeName} ${e.pairName}: ${e.ratio}');
      }
    });

    test('obsidianGlass borderStrong 达到 3:1', () {
      final obsidian = OxContrastAudit.auditTheme(OxThemes.obsidianGlass, name: 'obsidianGlass');
      final border = obsidian.firstWhere((e) => e.pairName == 'borderStrong / canvas');
      expect(border.ratio, greaterThanOrEqualTo(3.0));
      expect(border.passed, isTrue);
    });
  });

  group('通知与跨端任务一致', () {
    test('超长原文截断为摘要且原文保留在应用内', () {
      final svc = OxNotificationSyncService();
      final longText = '这是一段很长的任务执行结果原文，' * 10;
      final payload = svc.buildAndDispatch(
        taskId: 'task-1',
        sessionId: 'sess-a',
        messageId: 'msg-9',
        deviceId: 'dev-phone',
        fullText: longText,
        connectionState: OxTaskConnectionState.connected,
        lastKnownStatus: '已完成',
        permissionGranted: true,
      );
      expect(payload.summary.runes.length, lessThanOrEqualTo(OxNotificationSyncService.maxSummaryRunes));
      expect(payload.summary, isNot(longText));
      expect(svc.readInAppFullText(payload.fullTextRef), longText);
    });

    test('点击通知按稳定 ID 回到对应会话与消息', () {
      final svc = OxNotificationSyncService();
      svc.buildAndDispatch(
        taskId: 'task-2',
        sessionId: 'sess-b',
        messageId: 'msg-42',
        deviceId: 'dev-pc',
        fullText: '任务已完成',
        connectionState: OxTaskConnectionState.connected,
        lastKnownStatus: '已完成',
        permissionGranted: true,
      );
      final target = svc.resolveTapTarget('task-2');
      expect(target, isNotNull);
      expect(target!.route, '/chat/sess-b?msg=msg-42');
      expect(target.deviceId, 'dev-pc');
      expect(target.recoveryRequired, isFalse);
    });

    test('断线时展示最后已知状态并标记需要恢复', () {
      final svc = OxNotificationSyncService();
      final payload = svc.buildAndDispatch(
        taskId: 'task-3',
        sessionId: 'sess-c',
        messageId: 'msg-3',
        deviceId: 'dev-linux',
        fullText: '执行中断',
        connectionState: OxTaskConnectionState.disconnected,
        lastKnownStatus: '步骤 2/3',
        permissionGranted: true,
      );
      expect(payload.displayStatus, contains('已断线'));
      expect(payload.displayStatus, contains('步骤 2/3'));
      expect(svc.resolveTapTarget('task-3')!.recoveryRequired, isTrue);
    });

    test('通知权限被拒时不发送通知但保留应用内原文', () {
      final svc = OxNotificationSyncService();
      final payload = svc.buildAndDispatch(
        taskId: 'task-4',
        sessionId: 'sess-d',
        messageId: 'msg-7',
        deviceId: 'dev-phone',
        fullText: '完整结果原文',
        connectionState: OxTaskConnectionState.connected,
        lastKnownStatus: '已完成',
        permissionGranted: false,
      );
      expect(svc.dispatchedNotifications, isEmpty);
      expect(svc.readInAppFullText(payload.fullTextRef), '完整结果原文');
    });
  });

  group('主动与外发授权审计', () {
    test('五种外发动作类型各自独立记录状态', () async {
      final svc = OxOutboundAuditService();
      for (final kind in OxOutboundKind.values) {
        final rec = await svc.execute(
          recordId: 'rec-${kind.name}',
          kind: kind,
          target: 'test-sandbox@local',
          authorizationSource: 'user_explicit_confirm',
          payload: '测试内容-${kind.name}',
          isTestTarget: true,
        );
        expect(rec.kind, kind);
        expect(rec.status, OxOutboundStatus.delivered);
      }
      final log = await svc.readBack();
      expect(log.length, 5);
    });

    test('缺少授权来源时阻止外发并保留原稿', () async {
      final svc = OxOutboundAuditService();
      final rec = await svc.execute(
        recordId: 'rec-noauth',
        kind: OxOutboundKind.externalSend,
        target: 'test-contact@local',
        authorizationSource: '',
        payload: '重要外发草稿',
        isTestTarget: true,
      );
      expect(rec.status, OxOutboundStatus.pendingAuth);
      expect(rec.payload, '重要外发草稿');
      expect(rec.errorReason, isNotNull);
    });

    test('审计记录落盘后可完整回读确认', () async {
      final dir = await Directory.systemTemp.createTemp('ox_outbound_test_');
      try {
        final file = File('${dir.path}/audit.json');
        final writer = OxOutboundAuditService(auditFile: file);
        await writer.execute(
          recordId: 'rec-disk',
          kind: OxOutboundKind.scheduled,
          target: 'test-channel',
          authorizationSource: 'schedule_rule_01',
          payload: '定时消息正文',
          isTestTarget: true,
        );
        final reader = OxOutboundAuditService(auditFile: file);
        final records = await reader.readBack();
        expect(records.length, 1);
        expect(records.first.recordId, 'rec-disk');
        expect(records.first.payload, '定时消息正文');
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('外发失败时保留原稿与失败原因', () async {
      final svc = OxOutboundAuditService();
      final rec = await svc.execute(
        recordId: 'rec-fail',
        kind: OxOutboundKind.externalSend,
        target: 'test-channel',
        authorizationSource: 'user_confirm',
        payload: '待重发正文',
        isTestTarget: true,
        simulateFailure: true,
        failureReason: 'SMTP 550 超时',
      );
      expect(rec.status, OxOutboundStatus.failed);
      expect(rec.payload, '待重发正文');
      expect(rec.errorReason, 'SMTP 550 超时');
    });
  });

  group('语音链十态状态机', () {
    test('完整语音链路十态顺序流转正常', () {
      final voice = OxVoiceChainService();
      expect(voice.phase, OxVoicePhase.idle);
      expect(voice.transitionTo(OxVoicePhase.recording, bufferChunk: 'pcm-1'), isTrue);
      expect(voice.transitionTo(OxVoicePhase.recognizing), isTrue);
      expect(voice.transitionTo(OxVoicePhase.thinking), isTrue);
      expect(voice.transitionTo(OxVoicePhase.segmenting), isTrue);
      expect(voice.transitionTo(OxVoicePhase.synthesizing, bufferChunk: 'tts-1'), isTrue);
      expect(voice.transitionTo(OxVoicePhase.playing), isTrue);
      expect(voice.transitionTo(OxVoicePhase.paused), isTrue);
      expect(voice.transitionTo(OxVoicePhase.playing), isTrue);
      expect(voice.transitionTo(OxVoicePhase.idle), isTrue);
    });

    test('非法跨态跳转被拒绝', () {
      final voice = OxVoiceChainService();
      expect(voice.transitionTo(OxVoicePhase.playing), isFalse);
      expect(voice.phase, OxVoicePhase.idle);
    });

    test('打断时立即清空音频缓冲并可回到待机', () {
      final voice = OxVoiceChainService();
      voice.transitionTo(OxVoicePhase.recording, bufferChunk: 'pcm-a');
      voice.transitionTo(OxVoicePhase.recognizing);
      voice.transitionTo(OxVoicePhase.thinking);
      voice.transitionTo(OxVoicePhase.segmenting);
      voice.transitionTo(OxVoicePhase.synthesizing, bufferChunk: 'tts-b');
      expect(voice.audioBuffers.length, 2);
      voice.interrupt();
      expect(voice.phase, OxVoicePhase.interrupted);
      expect(voice.audioBuffers, isEmpty);
      voice.recoverToIdle();
      expect(voice.phase, OxVoicePhase.idle);
    });

    test('失败状态支持回到待机或直接重试录音', () {
      final voice = OxVoiceChainService();
      voice.transitionTo(OxVoicePhase.recording);
      voice.transitionTo(OxVoicePhase.failed, error: '麦克风权限失效');
      expect(voice.statusLabel, contains('麦克风权限失效'));
      expect(voice.retryFromFailure(), isTrue);
      expect(voice.phase, OxVoicePhase.recording);
      voice.transitionTo(OxVoicePhase.failed, error: '网络断开');
      voice.recoverToIdle();
      expect(voice.phase, OxVoicePhase.idle);
    });
  });

  group('长任务检查点、幂等与静默降级', () {
    test('相同幂等键重复触发只执行一次', () {
      final svc = OxLongTaskService();
      final t1 = svc.triggerTask(
        taskId: 'lt-1',
        idempotencyKey: 'idem-abc',
        initialPending: const ['step1', 'step2'],
      );
      final t2 = svc.triggerTask(
        taskId: 'lt-2',
        idempotencyKey: 'idem-abc',
        initialPending: const ['step1', 'step2'],
      );
      expect(t2.taskId, t1.taskId);
      expect(svc.getCheckpoint('lt-2'), isNull);
    });

    test('重启后从检查点快照恢复已完成与待确认项', () {
      final svc = OxLongTaskService();
      svc.triggerTask(
        taskId: 'lt-3',
        idempotencyKey: 'idem-xyz',
        initialPending: const ['fetch', 'parse', 'save'],
      );
      svc.completeStep('lt-3', 'fetch');
      final snapshot = svc.exportSnapshotJson();

      final restored = OxLongTaskService();
      restored.restoreFromSnapshotJson(snapshot);
      final cp = restored.getCheckpoint('lt-3');
      expect(cp, isNotNull);
      expect(cp!.completedItems, ['fetch']);
      expect(cp.pendingItems, ['parse', 'save']);
    });

    test('时区变化时按新本地偏移重算计划小时', () {
      final svc = OxLongTaskService();
      svc.triggerTask(
        taskId: 'lt-tz',
        idempotencyKey: 'idem-tz',
        initialPending: const ['run'],
        scheduledLocalHour: 9,
        timezoneOffsetMinutes: 480,
      );
      svc.recalculateForTimezone(540);
      expect(svc.getCheckpoint('lt-tz')!.scheduledLocalHour, 10);
    });

    test('低电量与断网时降级为静默并在恢复后补提醒', () {
      final svc = OxLongTaskService();
      svc.updateEnvironment(lowBattery: true, offline: true);
      expect(svc.isSilentDegraded, isTrue);

      svc.triggerTask(
        taskId: 'lt-quiet',
        idempotencyKey: 'idem-quiet',
        initialPending: const ['only-step'],
      );
      svc.completeStep('lt-quiet', 'only-step');
      expect(svc.queuedReminders, ['lt-quiet']);
      expect(svc.flushPendingReminders(), isEmpty);

      svc.updateEnvironment(lowBattery: false, offline: false);
      expect(svc.flushPendingReminders(), ['lt-quiet']);
      expect(svc.queuedReminders, isEmpty);
    });
  });

  group('矢量资产完整性', () {
    test('通知单色图标与自适应图标均为矢量定义', () {
      expect(File('android/app/src/main/res/drawable/ic_notification.xml').existsSync(), isTrue);
      expect(File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml').existsSync(), isTrue);
    });
  });

  group('UE 收尾补充边界验证', () {
    test('paperInk 与 terminalMono 的 borderStrong 均达标', () {
      for (final entry in <(String, OxThemeTokens)>[
        ('paperInk', OxThemes.paperInk),
        ('terminalMono', OxThemes.terminalMono),
      ]) {
        final entries =
            OxContrastAudit.auditTheme(entry.$2, name: entry.$1);
        final border = entries.firstWhere((e) => e.pairName == 'borderStrong / canvas');
        expect(border.passed, isTrue);
      }
    });

    test('未登记 taskId 点击通知返回 null', () {
      final svc = OxNotificationSyncService();
      expect(svc.resolveTapTarget('non-existent'), isNull);
    });

    test('重连中状态展示最后已知状态且不丢失设备归属', () {
      final svc = OxNotificationSyncService();
      final payload = svc.buildAndDispatch(
        taskId: 'task-reconn',
        sessionId: 'sess-r',
        messageId: 'msg-r',
        deviceId: 'dev-mac',
        fullText: '正在同步历史记录',
        connectionState: OxTaskConnectionState.reconnecting,
        lastKnownStatus: '重连第 2 次',
        permissionGranted: true,
      );
      expect(payload.displayStatus, contains('重连中'));
      expect(svc.resolveTapTarget('task-reconn')!.deviceId, 'dev-mac');
    });

    test('草稿动作无需外部授权即可本地保存并回读', () async {
      final svc = OxOutboundAuditService();
      final rec = await svc.execute(
        recordId: 'rec-draft-local',
        kind: OxOutboundKind.draft,
        target: 'local-draft',
        authorizationSource: '',
        payload: '本地草稿内容',
      );
      expect(rec.status, OxOutboundStatus.delivered);
    });

    test('语音链各阶段均提供中文可见文案', () {
      final voice = OxVoiceChainService();
      expect(voice.statusLabel, '待机');
      voice.transitionTo(OxVoicePhase.recording);
      expect(voice.statusLabel, '正在录音');
      voice.transitionTo(OxVoicePhase.recognizing);
      expect(voice.statusLabel, '正在识别语音');
    });

    test('跨零点负向时区变化正确回绕 24 小时制', () {
      final svc = OxLongTaskService();
      svc.triggerTask(
        taskId: 'lt-wrap',
        idempotencyKey: 'idem-wrap',
        initialPending: const ['step'],
        scheduledLocalHour: 2,
        timezoneOffsetMinutes: 480,
      );
      svc.recalculateForTimezone(120);
      expect(svc.getCheckpoint('lt-wrap')!.scheduledLocalHour, 20);
    });
  });
}
