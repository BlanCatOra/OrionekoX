import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

const teal =
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAIElEQVR4nGN0KW9kwAaYsIoSIXFwQhd2CfuCMmrZgQkAPbQETBr7MykAAAAASUVORK5CYII=';
const sand =
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAHklEQVR4nGP8f3EmAzbAhFWUCAk2syI0CUaq24EJACAfBY+fqI4YAAAAAElFTkSuQmCC';
const red =
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAIUlEQVR4nGNcZmXAgA0wYRUlQiL+7G3sEguNVallByYAACCrBCDDswHKAAAAAElFTkSuQmCC';

class _PausedStorage extends OxPersistenceService {
  _PausedStorage(String path) : super(filePath: path);
  final entered = Completer<void>();
  final resume = Completer<void>();
  bool fail = false;

  @override
  Future<OxVaultImportResult> importMergedState(
    Map<String, dynamic> state, {
    void Function()? reviewAtCommit,
    OxBackupPreferenceMerge? reconcilePreferences,
  }) async {
    if (!entered.isCompleted) {
      entered.complete();
      await resume.future;
    }
    if (fail) throw const FileSystemException('资料目录暂不可写');
    return super.importMergedState(
      state, reviewAtCommit: reviewAtCommit, reconcilePreferences: reconcilePreferences,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('avatar-archive-');
    addTearDown(() => root.deleteSync(recursive: true));
  });

  OxAppProviders app(String name, {OxPersistenceService? storage}) {
    final store =
        storage ??
        OxPersistenceService(filePath: '${root.path}/$name/state.json');
    if (!File(store.filePath).existsSync()) {
      store.saveSync({
        'onboardingCompleted': true,
        'agentId': 'ink',
        'userAvatar': 'emoji:🌱',
        'agents': [
          for (final id in ['ink', 'tea'])
            {'id': id, 'name': id, 'avatar': 'emoji:🍁'},
        ],
      });
    }
    final provider = OxAppProviders(persistence: store)..restoreFromDisk();
    addTearDown(provider.dispose);
    return provider;
  }

  Future<void> choose(OxAppProviders owner, String? agent, String png) async {
    final choice = OxAvatarChoice.photo(base64Decode(png));
    expect(
      await choice.commit(owner.persistence!.filePath, (value) {
        if (agent == null) return owner.saveUserProfile(avatar: value);
        final original = owner.resolveAgent(agent);
        return owner.saveAgentProfile(
          original,
          original.copyWith(avatar: value),
        );
      }),
      isTrue,
    );
  }

  File image(String spec) {
    expect(spec, startsWith('image:'));
    return File(spec.substring('image:'.length));
  }

  List<String> files(OxAppProviders owner) {
    final dir = Directory('${owner.persistence!.filePath}.avatars');
    if (!dir.existsSync()) return [];
    return dir
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => f.path)
        .toList()
      ..sort();
  }

  testWidgets('在备份页选择另一位 Agent，导出的档案与当前聊天各自保留归属', (tester) async {
    final owner = app('target');
    expect(owner.currentAgentId, 'ink');
    String? copied;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(MaterialApp(home: OxThemeHost(
      controller: owner.themeController, child: BackupPage(providers: owner),
    )));
    await tester.tap(find.text('指定 Agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ink'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('tea'));
    await tester.pumpAndSettle();
    expect(owner.currentAgentId, 'ink');
    expect(find.text('tea'), findsOneWidget);
    await tester.tap(find.text('导出为 .oxbak'));
    await tester.pumpAndSettle();
    final copy = find.byIcon(Icons.copy_rounded);
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pump();
    final document = jsonDecode(copied!);
    expect(document['agentId'], 'tea');
    expect((document['data']['agents'] as List).single['id'], 'tea');
    await tester.ensureVisible(find.text('tea'));
    await tester.tap(find.text('tea'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ink'));
    await tester.pumpAndSettle();
    expect(find.text('保存 .oxbak 文件'), findsNothing);
    expect(owner.currentAgentId, 'ink');
  });

  testWidgets('复制完整的小快照，直接粘贴大备份会显示报告并可清除', (tester) async {
    final owner = app('page');
    final note = '记录一段历史消息。' * 160;
    owner.persistence!.saveSync({
      ...owner.persistence!.loadSync(),
      'chatMessages': {
        's': [
          {'id': 'm', 'text': note},
        ],
      },
    });
    final clipboard = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: owner.themeController,
          child: BackupPage(providers: owner),
        ),
      ),
    );
    await tester.tap(find.text('导出为 .oxbak'));
    await tester.pumpAndSettle();
    final copy = find.byIcon(Icons.copy_rounded);
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pump();
    expect(clipboard, hasLength(1));
    final exported = jsonDecode(clipboard.single);
    expect(exported['format'], 'orionekox.backup');
    expect(exported['data']['agents'], isNotEmpty);
    expect(exported['data']['chatMessages']['s'][0]['text'], note);
    await tester.ensureVisible(find.text('指定 Agent'));
    await tester.tap(find.text('指定 Agent'));
    await tester.pumpAndSettle();
    expect(find.text('保存 .oxbak 文件'), findsNothing);

    final document = jsonEncode({
      'format': 'orionekox.backup',
      'data': {
        'userAvatar': 'data:image/png;base64,$teal',
        'userNickname': 'a' * 35000,
      },
    });
    final field = find.byType(EditableText);
    await tester.ensureVisible(field);
    await tester.enterText(field, document);
    for (var attempt = 0; attempt < 100; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
      if (find.text('照片头像 1 张').evaluate().isNotEmpty) break;
    }
    expect(find.text('已粘贴快照'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('照片头像 1 张'), findsOneWidget);
    await tester.ensureVisible(find.text('清除'));
    await tester.tap(find.text('清除'));
    await tester.pump();
    expect(find.byType(EditableText), findsOneWidget);
    expect(files(owner), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  test('全量与指定 Agent 备份在原图片目录移除后恢复相同像素', () async {
    final source = app('source');
    await choose(source, null, teal);
    await choose(source, 'ink', sand);
    await choose(source, 'tea', red);
    final all = source.backupService.exportJson(OxBackupScope.all);
    final scoped = source.backupService.exportJson(
      OxBackupScope.selectedAgent,
      agentId: 'ink',
    );
    final settings = source.backupService.exportJson(
      OxBackupScope.settingsOnly,
    );
    for (final backup in [all, scoped, settings]) {
      expect(backup, isNot(contains(image(source.userAvatar).path)));
      expect(
        backup,
        isNot(contains(image(source.resolveAgent('ink').avatar).path)),
      );
    }
    expect(scoped, isNot(contains(teal)));
    expect(scoped, isNot(contains(red)));
    expect(settings, isNot(contains(sand)));
    await Directory('${source.persistence!.filePath}.avatars')
        .rename('${root.path}/offline');
    final dest = app('dest');
    expect(dest.backupService.preflight(scoped).ok, isTrue);
    expect(files(dest), isEmpty);
    await dest.importBackupJson(scoped);
    expect(dest.userAvatar, 'emoji:🌱');
    expect(dest.resolveAgent('tea').avatar, 'emoji:🍁');
    expect(
      image(dest.resolveAgent('ink').avatar).readAsBytesSync(),
      base64Decode(sand),
    );
    await dest.importBackupJson(all);
    expect(image(dest.userAvatar).readAsBytesSync(), base64Decode(teal));
    expect(
      image(dest.resolveAgent('tea').avatar).readAsBytesSync(),
      base64Decode(red),
    );
    final first = files(dest);
    await dest.importBackupJson(all);
    expect(files(dest), first);
    final cold = app('dest');
    expect(image(cold.userAvatar).readAsBytesSync(), base64Decode(teal));
    expect(
      image(cold.resolveAgent('ink').avatar).readAsBytesSync(),
      base64Decode(sand),
    );
  });

  test('旧照片路径只匹配本机同一所有者，缺图保留当前头像，文本规格可覆盖', () async {
    final dest = app('legacy');
    await choose(dest, 'ink', sand);
    await choose(dest, 'tea', red);
    final old = dest.resolveAgent('ink').avatar;
    final other = dest.resolveAgent('tea').avatar;
    String original(Object? spec) => jsonEncode({
      'format': 'orionekox.backup',
      'version': 1,
      'data': {
        'agents': [
          {'id': 'ink', 'name': '移入资料', 'avatar': spec},
        ],
      },
    });
    expect(dest.backupService.preflight(original(old)).missingSources, 0);
    for (final incoming in [
      other,
      'image:${root.path}/private.png',
      '  image:${root.path}/local.png  ',
      'image:',
    ]) {
      final archive = original(incoming);
      expect(dest.backupService.preflight(archive).missingSources, 1);
      await dest.importBackupJson(archive);
      expect(dest.resolveAgent('ink').avatar, old);
      expect(dest.resolveAgent('ink').name, '移入资料');
    }
    final oldText = jsonDecode(original(null)) as Map<String, dynamic>;
    (oldText['data']['agents'] as List).first.remove('avatar');
    await dest.importBackupJson(jsonEncode(oldText));
    expect(dest.resolveAgent('ink').avatar, old);
    await dest.importBackupJson(original(null));
    expect(dest.resolveAgent('ink').avatar, isEmpty);
    await dest.importBackupJson(original('color:#ffffff'));
    expect(dest.resolveAgent('ink').avatar, 'color:#ffffff');
    await dest.importBackupJson(original(''));
    expect(dest.resolveAgent('ink').avatar, isEmpty);
    expect(dest.resolveAgent('tea').avatar, other);
  });

  test('导出只读取当前资料目录内直接保存的裁剪图，不跟随链接或原始相册路径', () async {
    final source = app('owned');
    final reference = File('${root.path}/local.png')
      ..writeAsBytesSync(base64Decode(red));
    final area = Directory('${source.persistence!.filePath}.avatars')
      ..createSync(recursive: true);
    final folder = Directory('${area.path}/avatar-probe')..createSync();
    final link = Link('${folder.path}/photo.png')..createSync(reference.path);
    final indirect = Link('${area.path}/avatar-outside')..createSync(root.path);
    for (final path in [
      reference.path,
      link.path,
      '${indirect.path}/photo.png',
      '${area.path}/avatar-deleted/photo.png',
    ]) {
      await source.saveUserProfile(avatar: 'image:$path');
      final json = source.backupService.exportJson(OxBackupScope.all);
      expect(json, isNot(contains(path)));
      expect(json, isNot(contains(red)));
      expect(jsonDecode(json)['missingAvatars'], 1);
      final target = app('empty');
      expect(target.backupService.preflight(json).missingSources, 1);
      await target.importBackupJson(json);
      expect(target.userAvatar, 'emoji:🌱');
      expect(files(target), isEmpty);
    }
  });

  test('照片转移只携带像素与颜色，图片附注在导出和导入时剥离', () async {
    const withCaption =
        'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAGXRFWHRDb21tZW50AHN5bnRoZXRpYyBjYXB0aW9uLDIxjgAAACBJREFUeJxjdClvZMAGmLCKEiFxcEIXdgn7gjJq2YEJAD20BEwa+zMpAAAAAElFTkSuQmCC';
    final source = app('annotated');
    await choose(source, 'ink', withCaption);
    final json = source.backupService.exportJson(
      OxBackupScope.selectedAgent,
      agentId: 'ink',
    );
    expect(json, contains(teal));
    expect(json, isNot(contains(withCaption)));
    final target = app('clean');
    await target.importBackupJson(json.replaceFirst(teal, withCaption));
    expect(
      image(target.resolveAgent('ink').avatar).readAsBytesSync(),
      base64Decode(teal),
    );
  });

  test('预检和实际导入均拒绝损坏照片与伪造范围，预检无写入', () async {
    final dest = app('invalid');
    String archive(Map details, {String scope = 'all'}) => jsonEncode({
      'format': 'orionekox.backup',
      'scope': scope,
      'agentId': 'ink',
      'data': details,
    });
    for (final raw in [
      archive({'userAvatar': 'data:image/png;base64,${teal.substring(0, 48)}'}),
      archive({'userAvatar': 'data:image/png;base64,broken'}),
      archive({
        'memoryStore': {
          'dreaming': {'tea': []},
        },
      }, scope: 'selectedAgent'),
      archive({
        'agents': [
          {'id': 'ink'},
        ],
      }, scope: 'settingsOnly'),
      archive({
        'userAvatar': 'data:image/png;base64,$teal',
      }, scope: 'selectedAgent'),
      archive({
        'agents': [
          {'id': 'tea', 'avatar': 'data:image/png;base64,$teal'},
        ],
      }, scope: 'selectedAgent'),
      archive({
        'userAvatar': 'data:image/png;base64,$teal',
      }, scope: 'settingsOnly'),
    ]) {
      expect(dest.backupService.preflight(raw).ok, isFalse);
      await expectLater(dest.importBackupJson(raw), throwsFormatException);
      expect(dest.userAvatar, 'emoji:🌱');
      expect(files(dest), isEmpty);
    }
  });

  test('并行导入不同 Agent 与修改个人资料各自落盘，失败只清理本次准备的像素', () async {
    final source = app('source');
    await choose(source, 'ink', teal);
    await choose(source, 'tea', red);
    String part(String agent) => source.backupService.exportJson(
      OxBackupScope.selectedAgent,
      agentId: agent,
    );
    final store = _PausedStorage('${root.path}/concurrent/state.json');
    final dest = app('concurrent', storage: store);
    final first = dest.importBackupJson(part('ink'));
    await store.entered.future;
    final second = dest.importBackupJson(part('tea'));
    final profile = choose(dest, null, sand);
    store.resume.complete();
    await Future.wait([first, second, profile]);
    final cold = app('concurrent');
    expect(
      image(cold.resolveAgent('ink').avatar).readAsBytesSync(),
      base64Decode(teal),
    );
    expect(
      image(cold.resolveAgent('tea').avatar).readAsBytesSync(),
      base64Decode(red),
    );
    expect(image(cold.userAvatar).readAsBytesSync(), base64Decode(sand));
    final firstFiles = files(dest);
    final before = File(store.filePath).readAsBytesSync();
    await choose(source, 'ink', red);
    store.fail = true;
    await expectLater(
      dest.importBackupJson(part('ink')),
      throwsA(isA<FileSystemException>()),
    );
    expect(files(dest), firstFiles);
    expect(File(store.filePath).readAsBytesSync(), before);
    expect(
      image(dest.resolveAgent('ink').avatar).readAsBytesSync(),
      base64Decode(teal),
    );
    store.fail = false;
    await dest.importBackupJson(part('ink'));
    expect(
      image(dest.resolveAgent('ink').avatar).readAsBytesSync(),
      base64Decode(red),
    );
  });
}
