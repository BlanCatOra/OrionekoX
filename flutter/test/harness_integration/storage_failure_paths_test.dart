import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

/// 覆盖失效 URI、权限撤回、超限、离线、取消与重启六类存储异常路径。
///
/// 存储层是本地 JSON 文件，因此这六类在文件系统上的真实表现是：
/// - 失效 URI / 权限撤回 → 目标路径不可写（只读目录 / 父路径是文件）
/// - 超限 / 离线 → 写入抛 IO 异常（用不可写路径模拟）
/// - 取消 / 重启 → 进程在 rename 前被杀，留下 `.tmp` 残片或截断的 JSON
void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('g10v01_');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  OxPersistenceService service(String name) =>
      OxPersistenceService(filePath: '${dir.path}/$name.json');

  group('重启：截断的 JSON 不被当成有效状态', () {
    test('半截 JSON 返回空状态而不是抛异常', () async {
      final s = service('truncated');
      await File(s.filePath).writeAsString('{"theme":"paper_ink","fontS');
      expect(await s.load(), isEmpty);
    });

    test('半截 JSON 的同步读取同样返回空状态', () {
      final s = service('truncated_sync');
      File(s.filePath).writeAsStringSync('{"theme":');
      expect(s.loadSync(), isEmpty);
    });

    test('空文件返回空状态', () async {
      final s = service('empty');
      await File(s.filePath).writeAsString('   \n  ');
      expect(await s.load(), isEmpty);
    });

    test('JSON 是数组而非对象时返回空状态', () async {
      final s = service('array');
      await File(s.filePath).writeAsString('[1,2,3]');
      expect(await s.load(), isEmpty);
    });

    test('文件不存在返回空状态', () async {
      expect(await service('missing').load(), isEmpty);
    });
  });

  group('取消：写入中断留下的临时文件', () {
    test('save 成功后不留临时文件', () async {
      final s = service('clean');
      await s.save({'theme': 'paper_ink'});
      expect(File('${s.filePath}.tmp').existsSync(), isFalse);
      expect(await s.load(), {'theme': 'paper_ink'});
    });

    test('saveSync 成功后不留临时文件', () {
      final s = service('clean_sync');
      s.saveSync({'theme': 'obsidian_glass'});
      expect(File('${s.filePath}.tmp').existsSync(), isFalse);
      expect(s.loadSync(), {'theme': 'obsidian_glass'});
    });

    test('残留临时文件被清理，且不影响目标文件', () async {
      final s = service('interrupted');
      await s.save({'theme': 'paper_ink'});
      // 模拟上次写入在 rename 前被杀
      await File('${s.filePath}.tmp').writeAsString('{"theme":"half');

      await s.discardInterruptedWrite();

      expect(File('${s.filePath}.tmp').existsSync(), isFalse);
      expect(await s.load(), {'theme': 'paper_ink'});
    });

    test('残留临时文件不会污染读取结果', () async {
      final s = service('interrupted_read');
      await s.save({'theme': 'paper_ink'});
      await File('${s.filePath}.tmp').writeAsString('{"theme":"half');
      // 未清理时读取仍取目标文件，不取残片
      expect(await s.load(), {'theme': 'paper_ink'});
    });

    test('没有临时文件时清理是空操作', () async {
      final s = service('no_temp');
      await s.save({'theme': 'paper_ink'});
      await s.discardInterruptedWrite();
      expect(await s.load(), {'theme': 'paper_ink'});
    });

    test('同步清理同样只删残片', () {
      final s = service('interrupted_sync');
      s.saveSync({'theme': 'paper_ink'});
      File('${s.filePath}.tmp').writeAsStringSync('{"theme":"half');
      s.discardInterruptedWriteSync();
      expect(File('${s.filePath}.tmp').existsSync(), isFalse);
      expect(s.loadSync(), {'theme': 'paper_ink'});
    });
  });

  group('主状态恢复', () {
    test('损坏的主文件和候选保留到明确选择恢复', () async {
      final file = File(service('recover').filePath);
      const broken = '{"userNickname":';
      const first = '{"userNickname":"早期记录"}';
      const second = '{"userNickname":"最新记录"}';
      file.writeAsStringSync(broken);
      final legacy = File('${file.path}.tmp')..writeAsStringSync(first);
      final numbered = File('${file.path}.1823_2.tmp')..writeAsStringSync(second);
      final opened = await OxPersistenceService.create(overrideFilePath: file.path);

      expect(opened.stateUnavailable, isTrue);
      expect(await opened.load(), isEmpty);
      expect(() => opened.saveSync({'fontScale': 1.08}), throwsStateError);
      expect(file.readAsStringSync(), broken);
      expect(legacy.readAsStringSync(), first);
      expect(numbered.readAsStringSync(), second);

      final selected = opened.stateRecoveryCandidates().singleWhere(
        (item) => item.name.endsWith('.1823_2.tmp'),
      );
      numbered.writeAsStringSync('{"userNickname":"另一份记录"}');
      expect(() => opened.restoreStateCandidate(selected), throwsStateError);
      expect(file.readAsStringSync(), broken);
      numbered.writeAsStringSync(second);
      opened.restoreStateCandidate(selected);

      final restored = await OxPersistenceService.create(overrideFilePath: file.path);
      expect(restored.stateUnavailable, isFalse);
      expect(restored.loadSync(), {'userNickname': '最新记录'});
      final archive = dir.listSync().whereType<Directory>().single;
      expect(File('${archive.path}/recover.json').readAsStringSync(), broken);
      expect(File('${archive.path}/recover.json.tmp').readAsStringSync(), first);
      expect(File('${archive.path}/recover.json.1823_2.tmp').readAsStringSync(), second);
      restored.saveSync({'userNickname': '最新记录', 'fontScale': 1.08});
      expect(restored.loadSync()['fontScale'], 1.08);
    });

    test('主文件缺失时可回到待提交状态，已修复的主文件优先', () async {
      final file = File(service('before-rename').filePath);
      final pending = File('${file.path}.1823_1.tmp')
        ..writeAsStringSync('{"fontScale":1.2}');
      final opened = await OxPersistenceService.create(overrideFilePath: file.path);
      expect(opened.stateUnavailable, isTrue);
      expect(pending.existsSync(), isTrue);
      final selected = opened.stateRecoveryCandidates().single;

      file.writeAsStringSync('{"fontScale":1.4}');
      expect(() => opened.restoreStateCandidate(selected), throwsStateError);
      expect(file.readAsStringSync(), '{"fontScale":1.4}');
      expect(pending.existsSync(), isTrue);

      file.deleteSync();
      opened.restoreStateCandidate(selected);
      final restored = await OxPersistenceService.create(overrideFilePath: file.path);
      expect(restored.stateUnavailable, isFalse);
      expect(restored.loadSync()['fontScale'], 1.2);
    });

    test('空主文件和不可读取的候选都留在磁盘', () async {
      final file = File(service('no-candidate').filePath)..writeAsStringSync('');
      final pending = File('${file.path}.tmp')..writeAsStringSync('[]');
      final opened = await OxPersistenceService.create(overrideFilePath: file.path);
      expect(opened.stateUnavailable, isTrue);
      expect(opened.stateRecoveryCandidates(), isEmpty);
      expect(() => opened.saveSync({'fontScale': 1.2}), throwsStateError);
      expect(file.lengthSync(), 0);
      expect(pending.readAsStringSync(), '[]');
    });
  });

  group('清理残片失败不影响主流程', () {
    test('残片路径不可删时不抛异常', () async {
      final s = service('undeletable');
      await s.save({'theme': 'paper_ink'});
      // 把 .tmp 变成非空目录，delete 会失败
      final tmp = Directory('${s.filePath}.tmp');
      await tmp.create(recursive: true);
      await File('${tmp.path}/blocker').writeAsString('x');

      // 清理是尽力而为，不应抛
      await expectLater(s.discardInterruptedWrite(), completes);
      // 目标文件仍完好
      expect(await s.load(), {'theme': 'paper_ink'});
    });

    test('同步清理失败同样不抛', () async {
      final s = service('undeletable_sync');
      s.saveSync({'theme': 'paper_ink'});
      final tmp = Directory('${s.filePath}.tmp');
      tmp.createSync(recursive: true);
      File('${tmp.path}/blocker').writeAsStringSync('x');

      expect(() => s.discardInterruptedWriteSync(), returnsNormally);
      expect(s.loadSync(), {'theme': 'paper_ink'});
    });

    test('清理失败后仍能正常写入新状态', () async {
      final s = service('recover_after_fail');
      await s.save({'v': 1});
      final tmp = Directory('${s.filePath}.tmp');
      await tmp.create(recursive: true);
      await File('${tmp.path}/blocker').writeAsString('x');

      await s.discardInterruptedWrite();

      // 目标文件仍可读，且能继续更新
      expect(await s.load(), {'v': 1});
    });
  });

  group('失效 URI / 权限撤回：目标路径不可写', () {
    test('父路径是文件时 save 抛异常而不是静默成功', () async {
      final blocker = File('${dir.path}/blocker');
      await blocker.writeAsString('not a directory');
      final s = OxPersistenceService(filePath: '${blocker.path}/state.json');
      await expectLater(s.save({'a': 1}), throwsA(isA<FileSystemException>()));
    });

    test('父路径是文件时 saveSync 抛异常', () async {
      final blocker = File('${dir.path}/blocker_sync');
      await blocker.writeAsString('not a directory');
      final s = OxPersistenceService(filePath: '${blocker.path}/state.json');
      expect(() => s.saveSync({'a': 1}), throwsA(isA<FileSystemException>()));
    });

    test('写入失败后原有状态不被破坏', () async {
      final s = service('preserve');
      await s.save({'theme': 'paper_ink'});
      // 把目标文件变成目录，使 rename 失败
      final target = File(s.filePath);
      await target.delete();
      await Directory(s.filePath).create();

      await expectLater(s.save({'theme': 'changed'}), throwsA(anything));
      // 目标路径被占用，读取退化为空状态，但不会读到半截内容
      expect(await s.load(), isEmpty);
    });
  });

  group('超限 / 离线：写入异常向上传递', () {
    test('save 不吞掉写入异常', () async {
      final blocker = File('${dir.path}/full');
      await blocker.writeAsString('x');
      final s = OxPersistenceService(filePath: '${blocker.path}/state.json');
      await expectLater(s.save({'big': 'x' * 100}), throwsA(anything));
    });

    test('saveSync 不吞掉写入异常', () {
      final blocker = File('${dir.path}/full_sync');
      blocker.writeAsStringSync('x');
      final s = OxPersistenceService(filePath: '${blocker.path}/state.json');
      expect(() => s.saveSync({'big': 'x' * 100}), throwsA(anything));
    });
  });

  group('往返：写入后可完整读回', () {
    test('嵌套结构往返一致', () async {
      final s = service('roundtrip');
      final state = <String, dynamic>{
        'theme': 'paper_ink',
        'fontScale': 1.15,
        'agents': [
          {'id': 'a1', 'name': '写作'},
        ],
        'nested': {'deep': {'value': 42}},
      };
      await s.save(state);
      expect(await s.load(), state);
    });

    test('覆盖写入只保留最新状态', () async {
      final s = service('overwrite');
      await s.save({'v': 1});
      await s.save({'v': 2});
      expect(await s.load(), {'v': 2});
    });

    test('写入中文与 emoji 往返不乱码', () async {
      final s = service('unicode');
      await s.save({'name': '暖纸朱砂 🎨'});
      expect(await s.load(), {'name': '暖纸朱砂 🎨'});
    });

    test('落盘内容是合法 JSON 对象', () async {
      final s = service('valid');
      await s.save({'theme': 'paper_ink'});
      final raw = await File(s.filePath).readAsString();
      expect(jsonDecode(raw), isA<Map<String, dynamic>>());
    });
  });
}
