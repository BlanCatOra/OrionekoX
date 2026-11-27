import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'ox_memory_store.dart';
import 'ox_memory_markdown_codec.dart';
import 'ox_memory_markdown_file.dart' show OxMemoryMarkdownFile;

class OxDreamingScheduler {
  static const _channel = MethodChannel('orionekox/dreaming');
  static bool get supported => Platform.isAndroid;

  static Future<void> restore(OxMemoryStore store) async {
    if (!supported) return;
    try {
      await configure(store.hasBackgroundDreamingRegistration);
    } on PlatformException {
      // 系统服务暂时不可用时，工作台仍保留注册和检查点。
    } on MissingPluginException {
      // 宿主没有注册通道时，沿用应用内的手动整理。
    }
  }

  static Future<void> configure(bool enabled) async {
    if (supported) await _channel.invokeMethod<void>('schedule', enabled);
  }
}

Future<void> oxRunDreamingWorker() async {
  const channel = MethodChannel('orionekox/dreaming-worker');
  OxMemoryStore? store;
  var retry = true;
  try {
    final job = await channel.invokeMapMethod<String, Object?>('open');
    if (job == null) return;
    final path = job['statePath'] as String;
    final tier = job['tier'] as String;
    final limit = Duration(milliseconds: job['remainingMs'] as int);
    final elapsed = Stopwatch()..start();
    Future<bool> allowed() async =>
        elapsed.elapsed < limit &&
        await channel.invokeMethod<bool>('allowed') == true;
    final file = File(path);
    Map<String, dynamic> readChat() =>
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final registrations = OxMemoryMarkdownCodec.dreamingFromHeader(
      await OxMemoryMarkdownFile(path).readHeader(),
    );
    final owners = <String>[];
    Map<String, dynamic>? initialChat;
    for (final registration in registrations.entries) {
      final policy = registration.value.background;
      if (!policy.enabled) continue;
      final chat = OxDreamingChatSnapshot(
        initialChat ??= readChat(),
        registration.key,
        policy.epoch,
        restoredEpochs: policy.restoredEpochs,
      );
      if (chat.activeOwner &&
          (policy.batch != null || chat.pendingKeys(policy).length == 50)) {
        owners.add(registration.key);
      }
    }
    // 登记轮次不足一批时不打开记忆正文；选批时再按召回状态核对。
    if (owners.isEmpty || !await allowed()) {
      retry = false;
      return;
    }
    store = OxMemoryStore.withStateFile(path, () => const {});
    var progress = true;
    while (progress && await allowed()) {
      progress = false;
      for (final owner in owners) {
        final advanced = await store.advanceBackgroundDreaming(
          owner,
          tier: tier,
          readChat: readChat,
          allowed: allowed,
        );
        progress = progress || advanced;
      }
    }
    retry = false;
  } on OxMemoryStorageException {
    // 使用中有其他窗口保存时，保留最后一个完整检查点。
    retry = true;
  } on FileSystemException {
    retry = true;
  } on FormatException {
    retry = true;
  } finally {
    store?.dispose();
    await channel.invokeMethod<void>('finished', retry);
  }
}
