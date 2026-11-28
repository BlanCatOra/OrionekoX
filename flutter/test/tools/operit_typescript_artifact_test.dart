import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart' as zip;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';
import 'package:orionekox/core/services/tools/ox_operit_typescript.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _script = '''
/* METADATA
{"name":"units","tools":[{"name":"convert"}],"env":[{"name":"OFFSET","required":false}]}
*/
export function convert({value}: {value: number}): number {
  return value;
}
''';

const _compiled = 'exports.convert = ({value}) => value;';

class _Compiler {
  _Compiler(this.units);

  final Map<String, OxOperitTsUnit> units;
  final calls = <(String, bool)>[];

  Future<OxOperitTsUnit> call({
    required String fileName,
    required String source,
    bool inspectOnly = false,
    void Function()? checkCurrent,
  }) async {
    calls.add((fileName, inspectOnly));
    checkCurrent?.call();
    return units[fileName] ?? OxOperitTsUnit(output: source);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late _Compiler compiler;
  late OxOperitPackageStore store;

  OxOperitPackageStore open({String compilerKey = 'compiler-1'}) =>
      OxOperitPackageStore(
        statePath: '${root.path}/state.json',
        vault: SyntheticKeyedVault(),
        transpile: compiler.call,
        compilerKey: compilerKey,
      );

  Future<OxPickedFile> pick(String name, List<int> bytes) async {
    final file = File('${root.path}/$name');
    await file.writeAsBytes(bytes);
    return OxPickedFile(path: file.path, name: name, sizeBytes: bytes.length);
  }

  Uint8List archive(Map<String, String> files) {
    final output = zip.Archive();
    for (final entry in files.entries) {
      output.addFile(zip.ArchiveFile.string(entry.key, entry.value));
    }
    return zip.ZipEncoder().encodeBytes(output);
  }

  List<File> artifacts() =>
      Directory('${root.path}/operit-packages')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.bin'))
          .toList();

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    root = await Directory.systemTemp.createTemp('ox-ts-artifact-');
    compiler = _Compiler({'units.ts': const OxOperitTsUnit(output: _compiled)});
    store = open();
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await root.delete(recursive: true);
  });

  test('安装复用预览产物，冷启动和配置保存保留原件与产物引用', () async {
    final original = utf8.encode('\uFEFF$_script');
    final file = await pick('units.ts', original);
    final draft = await store.prepare(file);
    expect(draft.package.requiresTypeScript, isTrue);
    expect(draft.package.executionIssue, isNull);
    expect(draft.package.tools.single.name, 'convert');
    expect(compiler.calls, [('units.ts', false)]);
    await store.install(draft);
    await File(file.path).delete();

    final cold = open();
    final installed = cold.find(cold.keyFor(draft))!;
    final executable = await cold.readExecutable(installed);
    expect(utf8.decode(executable), contains(_compiled));
    expect(
      OxOperitToolPackageReader.parseScript(utf8.decode(executable)).id,
      'units',
    );
    expect(await cold.readSource(installed), original);
    expect(installed.filename, 'units.ts');
    expect(installed.sourceDigest, draft.sourceDigest);
    expect(installed.executionArtifact, isNotNull);
    expect(compiler.calls, [('units.ts', false)]);

    await cold.saveEnvironment(installed, {
      installed.package.environment.single.slot: '2',
    });
    final edited = cold.find(installed.key)!;
    expect(edited.executionArtifact, installed.executionArtifact);
    expect(edited.installation, installed.installation);
    expect(edited.environmentRevision, installed.environmentRevision + 1);
    await expectLater(cold.readExecutable(installed), throwsFormatException);
    expect(await cold.readExecutable(edited), executable);
    expect(compiler.calls, hasLength(1));
    await cold.remove(edited);
    expect(artifacts(), isEmpty);
  });

  test('从混合 JS 与 TS 入口解析相对依赖并保持工具和配置声明', () async {
    const main = 'exports.registerToolPkg = () => require("../lib/rules");';
    const shipped = 'exports.defaultScale = 2;';
    final original = archive({
      'manifest.hjson': '''
{
  toolpkg_id: units
  main: hooks/start.js
  subpackages: [{id: "scale", entry: "tool/calc.ts"}]
}
''',
      'hooks/start.js': main,
      'tool/calc.ts': _script,
      'lib/rules/index.ts': 'export const rule: number = 3;',
      'lib/rules/values.json': '{"scale":2}',
      'lib/preset.js': shipped,
      'lib/preset.ts': 'unused',
    });
    compiler.units.addAll({
      'hooks/start.js': const OxOperitTsUnit(
        output: main,
        imports: [OxOperitTsImport(specifier: '../lib/rules')],
      ),
      'tool/calc.ts': const OxOperitTsUnit(
        output:
            'exports.convert = () => require("../lib/rules/index.js").rule;',
        imports: [
          OxOperitTsImport(
            specifier: '../lib/rules/index.js',
            originalSpecifier: '../lib/rules/index.ts',
          ),
          OxOperitTsImport(specifier: '../lib/preset'),
        ],
      ),
      'lib/rules/index.ts': const OxOperitTsUnit(
        output: 'exports.rule = require("./values").scale;',
        imports: [OxOperitTsImport(specifier: './values')],
      ),
    });
    final draft = await store.prepare(await pick('units.toolpkg', original));
    expect(draft.package.executionIssue, isNull);
    expect(draft.package.tools.single.name, 'scale:convert');
    expect(compiler.calls, [
      ('hooks/start.js', true),
      ('tool/calc.ts', false),
      ('lib/rules/index.ts', false),
      ('lib/preset.js', true),
    ]);
    await store.install(draft);
    final saved = store.find(store.keyFor(draft))!;
    expect(await store.readSource(saved), original);
    final executable = await store.readExecutable(saved);
    final reader = OxOperitToolPackageReader();
    expect(await reader.readMainScript(executable), (
      entry: 'hooks/start.js',
      source: main,
    ));
    final sub = await reader.readSubpackageScript(executable, 'scale');
    expect(sub.entry, 'tool/calc.js');
    expect(sub.source, contains('../lib/rules/index.js'));
    expect(
      OxOperitToolPackageReader.parseScript(sub.source).environment.single.name,
      'OFFSET',
    );
    expect(
      await reader.readLinuxTrialModule(executable, 'lib/preset.js', 128),
      utf8.encode(shipped),
    );
  });

  test('使用已构建入口的工具包沿用原归档字节', () async {
    final bytes = archive({
      'manifest.json': '{"toolpkg_id":"prebuilt","main":"dist/main.js"}',
      'src/main.ts': 'unreferenced source',
      'dist/main.js': 'exports.registerToolPkg = () => {};',
    });
    final draft = await store.prepare(await pick('prebuilt.toolpkg', bytes));
    await store.install(draft);
    final installed = store.find(store.keyFor(draft))!;
    expect(await store.readExecutable(installed), bytes);
    expect(installed.requiresTypeScript, isFalse);
    expect(installed.executionArtifact, isNull);
    expect(compiler.calls, isEmpty);
  });

  test('校验旧记录、损坏产物和编译键变化时保留来源与安装身份', () async {
    final original = utf8.encode(_script);
    final draft = await store.prepare(await pick('units.ts', original));
    await store.install(draft);
    final key = store.keyFor(draft);
    final installed = store.find(key)!;
    final record = File('${root.path}/operit-packages/$key.oxpkg');
    final data = record.readAsBytesSync();
    final offset = 4 + ByteData.sublistView(data).getUint32(0);
    final header = jsonDecode(utf8.decode(data.sublist(4, offset))) as Map;
    header.remove('executionArtifact');
    final legacy = utf8.encode(jsonEncode(header));
    await record.writeAsBytes([
      ...(ByteData(4)..setUint32(0, legacy.length)).buffer.asUint8List(),
      ...legacy,
      ...original,
    ]);
    await artifacts().single.delete();
    compiler.calls.clear();
    final cold = open();
    final bytes = await cold.readExecutable(cold.find(key)!);
    expect(compiler.calls, hasLength(1));
    final output = artifacts().single;
    await output.writeAsBytes(bytes.toList()..[0] ^= 1);
    expect(await cold.readExecutable(cold.find(key)!), bytes);
    expect(compiler.calls, hasLength(2));

    final upgrade = open(compilerKey: 'compiler-2');
    final upgraded = await upgrade.readExecutable(upgrade.find(key)!);
    expect(upgraded, bytes);
    expect(compiler.calls, hasLength(3));
    expect(artifacts().single.path, isNot(output.path));
    final saved = upgrade.find(key)!;
    expect(saved.sourceDigest, installed.sourceDigest);
    expect(saved.installation, installed.installation);
    expect(saved.environmentRevision, installed.environmentRevision);
    expect(await upgrade.readSource(saved), original);
  });

  test('替换确认失败保留原件及产物，旧确认在配置修改后失效', () async {
    final first = await store.prepare(
      await pick('units.ts', utf8.encode(_script)),
    );
    await store.install(first);
    final saved = store.find(store.keyFor(first))!;
    final previousArtifact = artifacts().single.path;
    final replacement = await store.prepare(
      await pick('units.ts', utf8.encode('$_script\n// updated source')),
    );
    await expectLater(
      store.install(
        replacement,
        replaceDigest: saved.sourceDigest,
        replacingSnapshot: saved,
        confirmReplacement: (commit) async {
          throw const FormatException('确认保存失败');
        },
      ),
      throwsFormatException,
    );
    expect(artifacts().single.path, previousArtifact);
    expect(store.find(saved.key)!.sourceDigest, saved.sourceDigest);

    await store.saveEnvironment(saved, {
      saved.package.environment.single.slot: '3',
    });
    await expectLater(
      store.install(
        replacement,
        replaceDigest: saved.sourceDigest,
        replacingSnapshot: saved,
      ),
      throwsFormatException,
    );
    expect(artifacts().single.path, previousArtifact);
    expect(await store.readSource(saved), utf8.encode(_script));
  });

  test('显式 TS 依赖与已构建同名模块冲突时预览保留原始清单', () async {
    final bytes = archive({
      'manifest.json': '''
{"toolpkg_id":"collision","subpackages":[{"id":"scale","entry":"units.ts"}]}
''',
      'units.ts': _script,
      'math.ts': 'export const rate: number = 1;',
      'math.js': 'exports.rate = 1;',
    });
    compiler.units['units.ts'] = const OxOperitTsUnit(
      output: 'exports.convert = () => require("./math.js").rate;',
      imports: [
        OxOperitTsImport(
          specifier: './math.js',
          originalSpecifier: './math.ts',
        ),
      ],
    );
    final draft = await store.prepare(await pick('collision.toolpkg', bytes));
    expect(draft.package.executionIssue, contains('math.ts → math.js'));
    expect(draft.package.tools.single.name, 'scale:convert');
    await expectLater(store.install(draft), throwsFormatException);
    expect(await store.list(), isEmpty);
  });
}
