import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_waifu_store.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

void main() {
  late Directory dir;
  late OxWaifuStore store;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('waifu_store_');
    store = OxWaifuStore('${dir.path}/state.json');
  });
  tearDown(() => dir.deleteSync(recursive: true));
  test('草稿冲突、重复保存、原子更换与恢复只作用于对应 Agent', () {
    final first = OxReplyRules.template;
    final second = first.replaceFirst('"inherit"', '"short"');
    store.save('one', first, previous: null);
    store.save('two', first, previous: null);
    store.save('one', second, previous: first);
    store.save('one', second, previous: first);
    expect(
      () => store.save('one', first, previous: null),
      throwsFormatException,
    );
    expect(() => store.inherit('one', previous: first), throwsFormatException);
    expect(store.read('one'), second);
    expect(store.resolve('one', OxReplyMode.off).mode, 'short');
    store.inherit('one', previous: second);
    expect(store.read('two'), first);
    expect(store.resolve('one', OxReplyMode.off).mode, 'off');
    final p = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    )..updateReplyMode(OxReplyMode.longform);
    final cold = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    )..restoreFromDisk();
    addTearDown(p.dispose);
    addTearDown(cold.dispose);
    expect(cold.replyMode, OxReplyMode.longform);
    expect(cold.waifuStore.resolve('one', cold.replyMode).mode, 'longform');
  });
  test('旧文件可修正，超限和非 UTF-8 原始字节移存后可沿用全局', () {
    final file = File('${dir.path}/oxworkspace/one/waifu.md');
    file.parent.createSync(recursive: true);
    const old = '这是以前手写的说明。\n';
    file.writeAsStringSync(old);
    expect(store.read('one'), old);
    expect(
      () => store.resolve('one', OxReplyMode.short),
      throwsFormatException,
    );
    store.save('one', old + OxReplyRules.template, previous: old);
    expect(store.read('one'), startsWith(old));
    for (final bytes in [
      [0xff, 0xff],
      utf8.encode('花' * 12000),
    ]) {
      file.writeAsBytesSync(bytes);
      expect(() => store.read('one'), throwsFormatException);
      store.preserveInvalid('one');
      expect(store.read('one'), isNull);
      expect(
        file.parent.listSync().whereType<File>().any(
          (f) =>
              f.lengthSync() == bytes.length &&
              base64Encode(f.readAsBytesSync()) == base64Encode(bytes),
        ),
        true,
      );
    }
  });
  test('工作区和规则文件上的链接均不能读写目标文件', () {
    final outside = File('${dir.path}/outside.md')..writeAsStringSync('本机资料');
    final file = File('${dir.path}/oxworkspace/a/waifu.md');
    file.parent.createSync(recursive: true);
    Link(file.path).createSync(outside.path);
    for (final id in ['a', '..', '../a', 'x/y', r'x\y']) {
      expect(() => store.read(id), throwsFormatException);
      expect(
        () => store.save(id, OxReplyRules.template, previous: null),
        throwsFormatException,
      );
    }
    expect(() => store.inherit('a', previous: '本机资料'), throwsFormatException);
    expect(outside.readAsStringSync(), '本机资料');
  });
}
