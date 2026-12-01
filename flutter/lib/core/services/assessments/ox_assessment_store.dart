import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import 'ox_assessment_catalog.dart';

enum OxAssessmentError {
  unknownInstrument,
  invalidAnswer,
  incomplete,
  conflict,
  incompatibleVersion,
  invalidRecord,
  unavailable,
}

class OxAssessmentException implements Exception {
  const OxAssessmentException(this.code, this.message);

  final OxAssessmentError code;
  final String message;

  @override
  String toString() => message;
}

/// 每个量表保存一次本机作答。写入校验同一答卷和修订号，再原子替换文件。
class OxAssessmentStore {
  OxAssessmentStore(this._statePath) : _scope = '';

  OxAssessmentStore._scoped(this._statePath, this._scope);

  static const _storage = MethodChannel('orionekox/storage');
  static const _conflict = OxAssessmentException(
    OxAssessmentError.conflict,
    '作答记录已更新，请重新打开题目。',
  );
  static const _incomplete = OxAssessmentException(
    OxAssessmentError.incomplete,
    '请完成全部题目后再查看结果。',
  );
  static const _invalidRecord = OxAssessmentException(
    OxAssessmentError.invalidRecord,
    '本机作答记录无法读取。',
  );
  static final _pendingWrites = <String, Future<void>>{};

  final String? _statePath;
  final String _scope;
  final _scopedStores = <String, OxAssessmentStore>{};
  Directory? _androidDirectory;
  final _memory = <String, OxAssessmentRun>{};
  Future<void> _memoryWrites = Future<void>.value();

  OxAssessmentStore forPerspective(
    OxAssessmentPerspective perspective, {
    String agentId = '',
  }) {
    if (perspective == OxAssessmentPerspective.self) return this;
    if (perspective == OxAssessmentPerspective.agent && agentId.isEmpty) {
      throw ArgumentError.value(agentId, 'agentId', '请选择作答的 Agent。');
    }
    final key = perspective == OxAssessmentPerspective.ideal
        ? 'ideal'
        : 'agent-${sha256.convert(utf8.encode(agentId))}';
    return _scopedStores.putIfAbsent(
      key,
      () => OxAssessmentStore._scoped(_statePath, key),
    );
  }

  Future<OxAssessmentRun?> load(String instrumentId) async {
    final definition = _definition(instrumentId);
    final file = await _file(definition);
    return _read(definition, file);
  }

  Future<OxAssessmentRun> start(String instrumentId) => _change(instrumentId, (
    definition,
    current,
  ) {
    if (current != null) return current;
    final now = DateTime.now().toUtc();
    final random = Random.secure();
    return OxAssessmentRun(
      runId: base64Url.encode(List.generate(18, (_) => random.nextInt(256))),
      definition: definition,
      revision: 0,
      answers: const {},
      createdAt: now,
      updatedAt: now,
      completedAt: null,
      summaryShared: false,
    );
  });

  Future<OxAssessmentRun> answer(
    String instrumentId, {
    required String runId,
    required int expectedRevision,
    required int itemId,
    required int value,
    void Function()? checkCurrent,
  }) => _change(instrumentId, (definition, current) {
    checkCurrent?.call();
    final run = _expect(current, runId, expectedRevision);
    if (definition.findItem(itemId) == null || !definition.allowsValue(value)) {
      throw const OxAssessmentException(
        OxAssessmentError.invalidAnswer,
        '请选择量表提供的题目和选项。',
      );
    }
    if (!run.answers.containsKey(itemId) && run.nextUnanswered?.id != itemId) {
      throw const OxAssessmentException(
        OxAssessmentError.invalidAnswer,
        '请按量表顺序完成尚未回答的题目。',
      );
    }
    if (run.answers[itemId] == value) return run;
    return _update(
      run,
      answers: {...run.answers, itemId: value},
      summaryShared: false,
      editedAfterModel: run.modelLabel.isNotEmpty,
    );
  });

  Future<OxAssessmentRun> completeFromModel(
    OxAssessmentRun original, {
    required String modelLabel,
    required Map<int, int> answers,
    required void Function() checkCurrent,
  }) => _change(original.definition.id, (definition, current) {
    checkCurrent();
    final run = _expect(current, original.runId, original.revision);
    definition.score(answers);
    return _update(
      run,
      answers: answers,
      completedAt: DateTime.now().toUtc(),
      summaryShared: false,
      modelLabel: modelLabel,
      editedAfterModel: false,
    );
  });

  Future<OxAssessmentRun> finish(
    String instrumentId, {
    required String runId,
    required int expectedRevision,
    void Function()? checkCurrent,
  }) => _change(instrumentId, (_, current) {
    checkCurrent?.call();
    final run = _expect(current, runId, expectedRevision);
    if (run.nextUnanswered != null) throw _incomplete;
    if (run.completedAt != null) return run;
    return _update(run, completedAt: DateTime.now().toUtc());
  });

  Future<OxAssessmentRun> setSummarySharing(
    String instrumentId, {
    required String runId,
    required int expectedRevision,
    required bool enabled,
  }) => _change(instrumentId, (_, current) {
    final run = _expect(current, runId, expectedRevision);
    if (run.completedAt == null) throw _incomplete;
    if (run.summaryShared == enabled) return run;
    return _update(run, summaryShared: enabled);
  });

  /// 只返回经用户授权的五维摘要，不向调用方提供本次答案或作答进度。
  Future<OxAssessmentSummary?> sharedSummary(String instrumentId) async {
    final run = await load(instrumentId);
    if (run == null || !run.summaryShared) return null;
    final result = run.result;
    if (result == null) return null;
    return OxAssessmentSummary(
      instrumentId: instrumentId,
      version: run.definition.version,
      name: run.definition.name,
      domains: result.domains,
    );
  }

  /// 指定当前答卷和修订号可防止删除已在另一处更新的记录。
  Future<void> delete(
    String instrumentId, {
    String? runId,
    int? expectedRevision,
  }) async {
    final definition = _definition(instrumentId);
    final file = await _file(definition);
    await _locked(file, () async {
      if (runId != null || expectedRevision != null) {
        _expect(await _read(definition, file), runId, expectedRevision);
      }
      if (file == null) {
        _memory.remove(instrumentId);
      } else {
        await _deleteIfPresent(File('${file.path}.new'));
        await _deleteIfPresent(file);
      }
    });
  }

  Future<OxAssessmentRun> _change(
    String instrumentId,
    OxAssessmentRun Function(
      OxAssessmentDefinition definition,
      OxAssessmentRun? current,
    )
    change,
  ) async {
    final definition = _definition(instrumentId);
    final file = await _file(definition);
    return _locked(file, () async {
      final current = await _read(definition, file);
      final next = change(definition, current);
      if (!identical(next, current)) await _write(next, file);
      return next;
    });
  }

  static OxAssessmentDefinition _definition(String id) =>
      OxAssessmentCatalog.find(id) ??
      (throw const OxAssessmentException(
        OxAssessmentError.unknownInstrument,
        '未找到此量表。',
      ));

  static OxAssessmentRun _expect(
    OxAssessmentRun? current,
    String? runId,
    int? revision,
  ) {
    if (current == null ||
        current.runId != runId ||
        current.revision != revision) {
      throw _conflict;
    }
    return current;
  }

  static OxAssessmentRun _update(
    OxAssessmentRun run, {
    Map<int, int>? answers,
    DateTime? completedAt,
    bool? summaryShared,
    String? modelLabel,
    bool? editedAfterModel,
  }) => OxAssessmentRun(
    runId: run.runId,
    definition: run.definition,
    revision: run.revision + 1,
    answers: answers ?? run.answers,
    createdAt: run.createdAt,
    updatedAt: DateTime.now().toUtc(),
    completedAt: completedAt ?? run.completedAt,
    summaryShared: summaryShared ?? run.summaryShared,
    modelLabel: modelLabel ?? run.modelLabel,
    editedAfterModel: editedAfterModel ?? run.editedAfterModel,
  );

  Future<File?> _file(OxAssessmentDefinition definition) async {
    final path = _statePath;
    if (path == null || path.isEmpty) return null;
    final directory = Platform.isAndroid
        ? (_androidDirectory ??= await _getAndroidDirectory())
        : Directory('$path.assessments');
    final name = _scope.isEmpty
        ? '${definition.id}.json'
        : '$_scope/${definition.id}.json';
    return File.fromUri(directory.uri.resolve(name));
  }

  static Future<Directory> _getAndroidDirectory() async {
    try {
      final path = await _storage.invokeMethod<String>(
        'getAssessmentDirectory',
      );
      if (path != null && path.isNotEmpty) return Directory(path);
    } on MissingPluginException {
      // 旧的宿主通道不提供量表专用目录。
    } on PlatformException {
      // 由调用方展示存储不可用提示。
    }
    throw const OxAssessmentException(
      OxAssessmentError.unavailable,
      '本机作答存储暂不可用。',
    );
  }

  Future<T> _locked<T>(File? file, Future<T> Function() action) async {
    final key = file?.absolute.path;
    final previous = key == null
        ? _memoryWrites
        : _pendingWrites[key] ?? Future<void>.value();
    final result = previous.then((_) async {
      if (file == null) return action();
      await _ensureDirectory(file.parent);
      final lock = await File('${file.path}.lock').open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.exclusive);
        return await action();
      } finally {
        await lock.close();
      }
    });
    final tail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    if (key == null) {
      _memoryWrites = tail;
    } else {
      _pendingWrites[key] = tail;
    }
    try {
      return await result;
    } finally {
      if (key != null && identical(_pendingWrites[key], tail)) {
        _pendingWrites.remove(key);
      }
    }
  }

  static Future<void> _ensureDirectory(Directory directory) async {
    if (await directory.exists()) return;
    final parent = await directory.parent.create(recursive: true);
    // 以系统为当前用户创建的临时目录权限建立数据目录。
    final staging = await parent.createTemp('.assessments-');
    try {
      await staging.rename(directory.path);
    } on FileSystemException {
      if (!await directory.exists()) rethrow;
    } finally {
      if (await staging.exists()) await staging.delete();
    }
  }

  Future<OxAssessmentRun?> _read(
    OxAssessmentDefinition definition,
    File? file,
  ) async {
    if (file == null) return _memory[definition.id];
    try {
      final json = jsonDecode(await file.readAsString());
      return _decode(definition, json);
    } on PathNotFoundException {
      return null;
    } on FormatException {
      throw _invalidRecord;
    }
  }

  static OxAssessmentRun _decode(
    OxAssessmentDefinition definition,
    Object? json,
  ) {
    if (json is! Map || json['instrumentId'] != definition.id) {
      throw _invalidRecord;
    }
    if (json['schema'] != 1 || json['version'] != definition.version) {
      throw const OxAssessmentException(
        OxAssessmentError.incompatibleVersion,
        '此记录使用了其他版本的量表。',
      );
    }
    if (json case {
      'runId': final String runId,
      'revision': final int revision,
      'createdAt': final String created,
      'updatedAt': final String updated,
      'completedAt': final Object? completed,
      'summaryShared': final bool summaryShared,
      'answers': final List rows,
    }) {
      final createdAt = DateTime.tryParse(created);
      final updatedAt = DateTime.tryParse(updated);
      final completedAt = completed is String
          ? DateTime.tryParse(completed)
          : null;
      if (runId.isEmpty ||
          revision < 0 ||
          createdAt == null ||
          updatedAt == null ||
          (completed != null && completedAt == null) ||
          (completedAt == null && summaryShared)) {
        throw _invalidRecord;
      }
      if (rows.length > definition.items.length ||
          (completedAt != null && rows.length != definition.items.length)) {
        throw _invalidRecord;
      }
      final answers = <int, int>{};
      for (final (index, row) in rows.indexed) {
        if (row case {'itemId': final int id, 'value': final int value}
            when id == definition.items[index].id &&
                definition.allowsValue(value)) {
          answers[id] = value;
        } else {
          throw _invalidRecord;
        }
      }
      return OxAssessmentRun(
        runId: runId,
        definition: definition,
        revision: revision,
        answers: answers,
        createdAt: createdAt,
        updatedAt: updatedAt,
        completedAt: completedAt,
        summaryShared: summaryShared,
        modelLabel: json['modelLabel'] is String
            ? json['modelLabel'] as String
            : '',
        editedAfterModel: json['editedAfterModel'] == true,
      );
    }
    throw _invalidRecord;
  }

  Future<void> _write(OxAssessmentRun run, File? file) async {
    final definition = run.definition;
    if (file == null) {
      _memory[definition.id] = run;
      return;
    }
    final temp = File('${file.path}.new');
    try {
      await temp.writeAsString(
        jsonEncode({
          'schema': 1,
          'instrumentId': definition.id,
          'version': definition.version,
          'runId': run.runId,
          'revision': run.revision,
          'createdAt': run.createdAt.toIso8601String(),
          'updatedAt': run.updatedAt.toIso8601String(),
          'completedAt': run.completedAt?.toIso8601String(),
          'summaryShared': run.summaryShared,
          if (run.modelLabel.isNotEmpty) 'modelLabel': run.modelLabel,
          if (run.editedAfterModel) 'editedAfterModel': true,
          'answers': [
            for (final entry in run.answers.entries)
              {'itemId': entry.key, 'value': entry.value},
          ],
        }),
        flush: true,
      );
      await temp.rename(file.path);
    } finally {
      await _deleteIfPresent(temp);
    }
  }

  static Future<void> _deleteIfPresent(File file) async {
    try {
      await file.delete();
    } on PathNotFoundException {
      // 文件已经移走或删除。
    }
  }
}
