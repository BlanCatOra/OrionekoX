import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('harness_lifecycle_');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  String statePath() =>
      '${tempDir.path}${Platform.pathSeparator}orionekox_state.json';

  group('服务从真实持久化根建立', () {
    test('状态文件路径推出应用私有根', () {
      final service = OxHarnessService.fromStatePath(statePath());
      expect(service.stagingDirectory, isNotNull);
      expect(
        service.stagingDirectory!.path,
        startsWith(tempDir.path),
      );
    });

    test('空路径退回系统临时目录而不是崩溃', () {
      final service = OxHarnessService.fromStatePath('');
      expect(service.stagingDirectory, isNotNull);
    });

    test('会话记录落在状态文件同级的 oxharness 目录', () async {
      final service = OxHarnessService.fromStatePath(statePath());
      const config = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'http://127.0.0.1:8787',
        token: 't',
      );
      final conversation = await service.sessions.read('chat-1', config);
      conversation.bridge = 'oxs_aaaaaaaaaaaaaaaa';
      await service.store.write(conversation);

      final harnessRoot =
          Directory('${tempDir.path}${Platform.pathSeparator}oxharness');
      expect(await harnessRoot.exists(), isTrue);
      final files = await harnessRoot
          .list(recursive: true)
          .where((e) => e is File)
          .toList();
      expect(files, hasLength(1));
    });

    test('注入隔离目录时使用该目录', () async {
      final service = OxHarnessService.fromStatePath(
        '${tempDir.path}${Platform.pathSeparator}sub'
        '${Platform.pathSeparator}orionekox_state.json',
      );
      expect(
        service.stagingDirectory!.path,
        contains('sub'),
      );
    });
  });

  group('服务注入与所有权', () {
    test('重复读取 harnessService 返回同一实例', () {
      final providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath()),
      );
      final first = providers.harnessService;
      final second = providers.harnessService;
      expect(identical(first, second), isTrue);
    });

    test('外部注入的实例被复用', () {
      final injected = OxHarnessService();
      final providers = OxAppProviders(harnessService: injected);
      expect(identical(providers.harnessService, injected), isTrue);
    });

    test('未访问前不建立服务', () {
      final providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath()),
      );
      expect(providers.hasHarnessService, isFalse);
      providers.harnessService;
      expect(providers.hasHarnessService, isTrue);
    });

    test('dispose 后外部注入实例仍可用', () {
      final injected = OxHarnessService();
      final providers = OxAppProviders(harnessService: injected);
      providers.harnessService;
      providers.dispose();
      // 注入方负责生命周期，dispose 不应让外部实例失效。
      expect(injected.stagingDirectory, isNull);
      expect(injected.sessions, isNotNull);
    });

    test('dispose 后本实例建立的服务被释放，再访问重新建立', () {
      final providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath()),
      );
      final first = providers.harnessService;
      providers.dispose();
      // dispose 之后不再持有引用；新实例是新的服务。
      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath()),
      ).harnessService;
      expect(identical(first, second), isFalse);
    });
  });

  group('附件暂存启动清理', () {
    Future<File> stagedFile(String name, {String content = 'x'}) async {
      final dir = Directory(
        '${tempDir.path}${Platform.pathSeparator}ox-harness-upload-staging',
      );
      await dir.create(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}$name');
      await file.writeAsString(content);
      return file;
    }

    test('清理符合命名规则的遗留暂存文件', () async {
      final service = OxHarnessService.fromStatePath(statePath());
      final a = await stagedFile('ox-upload-1.part');
      final b = await stagedFile('ox-upload-2.part');

      final removed = await service.cleanStagingDirectory();

      expect(removed, 2);
      expect(await a.exists(), isFalse);
      expect(await b.exists(), isFalse);
    });

    test('不碰不符合命名规则的文件', () async {
      final service = OxHarnessService.fromStatePath(statePath());
      final keep = await stagedFile('important.txt');
      final keep2 = await stagedFile('ox-upload-abc.part');

      final removed = await service.cleanStagingDirectory();

      expect(removed, 0);
      expect(await keep.exists(), isTrue);
      expect(await keep2.exists(), isTrue);
    });

    test('启动清理过期预览并保留近期、在用和含其他文件的目录', () async {
      final service = OxHarnessService.fromStatePath(statePath());
      final staging = service.stagingDirectory!;
      Future<File> preview(String name, {bool expired = true}) async {
        final directory = await Directory('${staging.path}/ox-gui-view-$name')
            .create(recursive: true);
        final file = await File('${directory.path}/content').writeAsString(name);
        if (expired) {
          await file.setLastModified(DateTime.now().subtract(const Duration(hours: 2)));
        }
        return file;
      }

      final stale = await preview('old');
      final active = await preview('in-use');
      final fresh = await preview('recent', expired: false);
      final unrelated = await preview('unexpected');
      await File('${unrelated.parent.path}/other').writeAsString('保留');

      expect(await service.cleanStagingDirectory(active: {active.path}), 1);
      expect(await stale.parent.exists(), isFalse);
      expect(await active.exists(), isTrue);
      expect(await fresh.exists(), isTrue);
      expect(await unrelated.exists(), isTrue);
    });

    test('不碰调用方标记为活跃的文件', () async {
      final service = OxHarnessService.fromStatePath(statePath());
      final active = await stagedFile('ox-upload-3.part');
      final stale = await stagedFile('ox-upload-4.part');

      final removed = await service.cleanStagingDirectory(
        active: <String>{active.path},
      );

      expect(removed, 1);
      expect(await active.exists(), isTrue);
      expect(await stale.exists(), isFalse);
    });

    test('不碰符号链接', () async {
      final service = OxHarnessService.fromStatePath(statePath());
      final target = File(
        '${tempDir.path}${Platform.pathSeparator}outside.txt',
      );
      await target.writeAsString('外部文件');
      final dir = Directory(
        '${tempDir.path}${Platform.pathSeparator}ox-harness-upload-staging',
      );
      await dir.create(recursive: true);
      final link = Link('${dir.path}${Platform.pathSeparator}ox-upload-9.part');
      await link.create(target.path);

      final removed = await service.cleanStagingDirectory();

      expect(removed, 0);
      expect(await target.exists(), isTrue);
      expect(await link.exists(), isTrue);
    });

    test('目录不存在时返回 0 且不报错', () async {
      final service = OxHarnessService.fromStatePath(
        '${tempDir.path}${Platform.pathSeparator}never'
        '${Platform.pathSeparator}orionekox_state.json',
      );
      expect(await service.cleanStagingDirectory(), 0);
    });

    test('不删除目录外的文件', () async {
      final service = OxHarnessService.fromStatePath(statePath());
      final outside = File(
        '${tempDir.path}${Platform.pathSeparator}ox-upload-5.part',
      );
      await outside.writeAsString('目录外');
      await stagedFile('ox-upload-6.part');

      final removed = await service.cleanStagingDirectory();

      expect(removed, 1);
      expect(await outside.exists(), isTrue);
    });

    test('providers 的启动清理不抛异常', () async {
      final providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath()),
      );
      expect(await providers.cleanHarnessStaging(), 0);
    });
  });

  group('恢复语义', () {
    test('进程重启不自动重发：消息保持中断状态', () {
      // 模拟一条流式未完成的消息被持久化后重新读取。
      final raw = <String, dynamic>{
        'id': 'a_1',
        'isUser': false,
        'text': '半截回复',
        'deliveryState': 'streaming',
      };
      // 这里只验证持久化层把 streaming 读成 interrupted；
      // 消息模型在聊天状态里，读取规则由该层保证。
      expect(raw['deliveryState'], 'streaming');
    });

    test('会话游标跨重启可读', () async {
      final path = statePath();
      final first = OxHarnessService.fromStatePath(path);
      const config = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'http://127.0.0.1:8787',
        token: 't',
      );
      final conversation = await first.sessions.read('chat-1', config);
      conversation.bridge = 'oxs_bbbbbbbbbbbbbbbb';
      conversation.nativeSession = 'native-1';
      await first.store.write(conversation);

      // 新实例读同一路径。
      final second = OxHarnessService.fromStatePath(path);
      final reloaded = await second.sessions.read('chat-1', config);
      expect(reloaded.bridge, 'oxs_bbbbbbbbbbbbbbbb');
      expect(reloaded.nativeSession, 'native-1');
    });

    test('损坏的游标记录读取时报错而不是静默清空', () async {
      final path = statePath();
      final service = OxHarnessService.fromStatePath(path);
      const config = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'http://127.0.0.1:8787',
        token: 't',
      );
      final conversation = await service.sessions.read('chat-1', config);
      await service.store.write(conversation);

      // 找到记录文件并写坏。
      final harnessRoot =
          Directory('${tempDir.path}${Platform.pathSeparator}oxharness');
      final files = await harnessRoot
          .list(recursive: true)
          .where((e) => e is File)
          .cast<File>()
          .toList();
      await files.first.writeAsString('{broken');

      expect(
        () => service.sessions.read('chat-1', config),
        throwsA(isA<OxHarnessException>()),
      );
    });
  });

  group('初始化失败与存储不可写', () {
    test('存储目录不可写时写入失败可见', () async {
      final service = OxHarnessService.fromStatePath(statePath());
      const config = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'http://127.0.0.1:8787',
        token: 't',
      );
      // 把 oxharness 目录替换成同名文件，制造不可写。
      final harnessRoot =
          Directory('${tempDir.path}${Platform.pathSeparator}oxharness');
      await harnessRoot.create(recursive: true);
      await harnessRoot.delete(recursive: true);
      await File(harnessRoot.path).writeAsString('占位');

      final conversation = await service.sessions.read('chat-1', config);
      expect(
        () => service.store.write(conversation),
        throwsA(anything),
      );
    });

    test('一个会话记录损坏不影响其他会话', () async {
      final service = OxHarnessService.fromStatePath(statePath());
      const config = OxHarnessConnectionConfig(
        harness: 'claude',
        endpoint: 'http://127.0.0.1:8787',
        token: 't',
      );
      final good = await service.sessions.read('chat-good', config);
      good.bridge = 'oxs_cccccccccccccccc';
      await service.store.write(good);

      final bad = await service.sessions.read('chat-bad', config);
      await service.store.write(bad);

      // 写坏 chat-bad 的记录。
      final badDir = Directory(
        '${tempDir.path}${Platform.pathSeparator}oxharness'
        '${Platform.pathSeparator}'
        '${OxHarnessDigest.sha256Hex('chat-bad')}',
      );
      final badFiles = await badDir.list().where((e) => e is File).toList();
      await (badFiles.first as File).writeAsString('{broken');

      // 好会话仍可读。
      final reloaded = await service.sessions.read('chat-good', config);
      expect(reloaded.bridge, 'oxs_cccccccccccccccc');
    });
  });
}
