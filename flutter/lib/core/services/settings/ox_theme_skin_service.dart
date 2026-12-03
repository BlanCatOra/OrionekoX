import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_chat_style_settings.dart';
import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/services/settings/ox_legacy_skin_presets.dart';
import 'package:orionekox/core/services/settings/ox_legacy_theme_archive.dart';
import 'package:orionekox/core/services/settings/ox_skin_documents.dart';
import 'package:orionekox/core/services/settings/ox_skin_fonts.dart';
import 'package:orionekox/core/services/settings/ox_skin_transfer.dart';
import 'package:ox_motion/ox_motion.dart' show OxMotionConfig;

enum OxSkinLoadStatus { found, missing, corrupted }

@immutable
class OxSkinLoadRecord {
  const OxSkinLoadRecord({required this.status, this.data, this.error});

  final OxSkinLoadStatus status;
  final Map<String, dynamic>? data;
  final String? error;
}

/// 皮肤持久化存储接口。
abstract class OxSkinStore {
  void discardInterruptedWrites();

  OxSkinLoadRecord loadCurrent();

  bool saveCurrent(Map<String, dynamic> payload);

  bool clearCurrent();

  List<Map<String, dynamic>> loadAllPresets();

  bool savePreset(String id, Map<String, dynamic> payload);

  bool deletePreset(String id);

  String? saveBackup(String id, int timestampMs, Map<String, dynamic> payload);

  List<String> listBackups();

  OxSkinLoadRecord loadBackup(String backupKey);
}

/// 内存皮肤存储（供未配置磁盘目录的场景或纯内存单测使用）。
class OxMemorySkinStore implements OxSkinStore {
  Map<String, dynamic>? _current;
  final Map<String, Map<String, dynamic>> _presets =
      <String, Map<String, dynamic>>{};
  final Map<String, Map<String, dynamic>> _backups =
      <String, Map<String, dynamic>>{};
  final List<String> _backupOrder = <String>[];

  /// 测试辅助：模拟写入失败以验证持久化屏障。
  bool failWrites = false;

  @override
  void discardInterruptedWrites() {}

  @override
  OxSkinLoadRecord loadCurrent() {
    if (_current == null) {
      return const OxSkinLoadRecord(status: OxSkinLoadStatus.missing);
    }
    return OxSkinLoadRecord(
      status: OxSkinLoadStatus.found,
      data: OxSkinMerger.deepCopyMap(_current!),
    );
  }

  @override
  bool saveCurrent(Map<String, dynamic> payload) {
    if (failWrites) return false;
    _current = OxSkinMerger.deepCopyMap(payload);
    return true;
  }

  @override
  bool clearCurrent() {
    if (failWrites) return false;
    _current = null;
    return true;
  }

  @override
  List<Map<String, dynamic>> loadAllPresets() {
    return _presets.values
        .map(OxSkinMerger.deepCopyMap)
        .toList(growable: false);
  }

  @override
  bool savePreset(String id, Map<String, dynamic> payload) {
    if (failWrites || id.trim().isEmpty) return false;
    _presets[id] = OxSkinMerger.deepCopyMap(payload);
    return true;
  }

  @override
  bool deletePreset(String id) {
    if (failWrites) return false;
    return _presets.remove(id) != null;
  }

  @override
  String? saveBackup(String id, int timestampMs, Map<String, dynamic> payload) {
    if (failWrites) return null;
    final key = '${id.isEmpty ? "skin" : id}-$timestampMs.json';
    _backups[key] = OxSkinMerger.deepCopyMap(payload);
    _backupOrder
      ..remove(key)
      ..insert(0, key);
    return key;
  }

  @override
  List<String> listBackups() => List<String>.unmodifiable(_backupOrder);

  @override
  OxSkinLoadRecord loadBackup(String backupKey) {
    final hit = _backups[backupKey];
    if (hit == null) {
      return const OxSkinLoadRecord(status: OxSkinLoadStatus.missing);
    }
    return OxSkinLoadRecord(
      status: OxSkinLoadStatus.found,
      data: OxSkinMerger.deepCopyMap(hit),
    );
  }
}

/// 基于本地目录 `oxskin/` 的原子文件存储（兼容原 `SkinStore` 目录布局）。
class OxFileSkinStore implements OxSkinStore {
  OxFileSkinStore(this.rootDir);

  static const String _tmpSuffix = '.tmp';

  final Directory rootDir;

  File get _currentFile =>
      File('${rootDir.path}${Platform.pathSeparator}oxui.json');

  Directory get presetsDir =>
      Directory('${rootDir.path}${Platform.pathSeparator}presets');

  Directory get backupsDir =>
      Directory('${rootDir.path}${Platform.pathSeparator}backups');

  @override
  void discardInterruptedWrites() {
    for (final dir in <Directory>[rootDir, presetsDir, backupsDir]) {
      try {
        if (!dir.existsSync()) continue;
        for (final entity in dir.listSync()) {
          if (entity is File && entity.path.endsWith(_tmpSuffix)) {
            entity.deleteSync();
          }
        }
      } catch (_) {}
    }
  }

  @override
  OxSkinLoadRecord loadCurrent() => _readJsonFile(_currentFile);

  @override
  bool saveCurrent(Map<String, dynamic> payload) =>
      _writeAtomic(_currentFile, payload);

  @override
  bool clearCurrent() {
    try {
      if (_currentFile.existsSync()) {
        _currentFile.deleteSync();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  List<Map<String, dynamic>> loadAllPresets() {
    final out = <Map<String, dynamic>>[];
    try {
      if (!presetsDir.existsSync()) return out;
      final files =
          presetsDir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.json'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      for (final file in files) {
        final rec = _readJsonFile(file);
        if (rec.status == OxSkinLoadStatus.found && rec.data != null) {
          out.add(rec.data!);
        }
      }
    } catch (_) {}
    return out;
  }

  @override
  bool savePreset(String id, Map<String, dynamic> payload) {
    final safe = _safeFileName(id);
    if (safe.isEmpty) return false;
    final file = File('${presetsDir.path}${Platform.pathSeparator}$safe.json');
    return _writeAtomic(file, payload);
  }

  @override
  bool deletePreset(String id) {
    final safe = _safeFileName(id);
    if (safe.isEmpty) return false;
    final file = File('${presetsDir.path}${Platform.pathSeparator}$safe.json');
    try {
      if (!file.existsSync()) return false;
      file.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  String? saveBackup(String id, int timestampMs, Map<String, dynamic> payload) {
    final safe = _safeFileName(id.isEmpty ? 'skin' : id);
    final fileName = '$safe-$timestampMs.json';
    final file = File('${backupsDir.path}${Platform.pathSeparator}$fileName');
    return _writeAtomic(file, payload) ? file.path : null;
  }

  @override
  List<String> listBackups() {
    try {
      if (!backupsDir.existsSync()) return const <String>[];
      final files =
          backupsDir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.json'))
              .toList()
            ..sort((a, b) => b.path.compareTo(a.path));
      return files.map((f) => f.path).toList(growable: false);
    } catch (_) {
      return const <String>[];
    }
  }

  @override
  OxSkinLoadRecord loadBackup(String backupKey) =>
      _readJsonFile(File(backupKey));

  OxSkinLoadRecord _readJsonFile(File file) {
    try {
      if (!file.existsSync()) {
        return const OxSkinLoadRecord(status: OxSkinLoadStatus.missing);
      }
      final raw = file.readAsStringSync();
      if (raw.trim().isEmpty) {
        return const OxSkinLoadRecord(
          status: OxSkinLoadStatus.corrupted,
          error: '文件内容为空',
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return const OxSkinLoadRecord(
          status: OxSkinLoadStatus.corrupted,
          error: '顶层结构不是 JSON 对象',
        );
      }
      return OxSkinLoadRecord(
        status: OxSkinLoadStatus.found,
        data: <String, dynamic>{
          for (final e in decoded.entries) e.key.toString(): e.value,
        },
      );
    } catch (e) {
      return OxSkinLoadRecord(
        status: OxSkinLoadStatus.corrupted,
        error: e.toString(),
      );
    }
  }

  bool _writeAtomic(File target, Map<String, dynamic> payload) {
    final tmp = File('${target.path}$_tmpSuffix');
    try {
      target.parent.createSync(recursive: true);
      final encoded = const JsonEncoder.withIndent('  ').convert(payload);
      tmp.writeAsStringSync(encoded, flush: true);
      tmp.renameSync(target.path);
      return true;
    } catch (_) {
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } catch (_) {}
      return false;
    }
  }

  static String _safeFileName(String raw) {
    final sb = StringBuffer();
    for (final code in raw.trim().runes) {
      final ch = String.fromCharCode(code);
      final ok =
          (code >= 0x30 && code <= 0x39) ||
          (code >= 0x41 && code <= 0x5A) ||
          (code >= 0x61 && code <= 0x7A) ||
          ch == '-' ||
          ch == '_' ||
          ch == '.' ||
          (code >= 0x4E00 && code <= 0x9FA5);
      sb.write(ok ? ch : '_');
    }
    return sb.toString();
  }
}

@immutable
class OxSkinSavedSnapshot {
  const OxSkinSavedSnapshot({
    required this.baseVariant,
    required this.config,
    required this.document,
    this.revision = 0,
    this.isCustomized = false,
    this.chatStyle,
  });

  final OxThemeVariant baseVariant;
  final OxAppearanceConfig config;
  final OxSkinDocument document;
  final int revision;
  final bool isCustomized;
  final ({String commit, OxChatStyleSettings settings})? chatStyle;
}

@immutable
class OxSkinPreviewDraft {
  const OxSkinPreviewDraft({
    required this.baseVariant,
    required this.config,
    required this.document,
    required this.previewTokens,
    this.importResult,
    this.wallpaper,
    this.fonts,
  });

  final OxThemeVariant baseVariant;
  final OxAppearanceConfig config;
  final OxSkinDocument document;
  final OxThemeTokens previewTokens;
  final OxSkinImportResult? importResult;
  final OxWallpaperPhoto? wallpaper;
  final OxSkinFonts? fonts;
}

@immutable
class OxSkinSaveResult {
  const OxSkinSaveResult({required this.ok, this.snapshot, this.error});

  final bool ok;
  final OxSkinSavedSnapshot? snapshot;
  final String? error;
}

/// 主题与皮肤编排服务：负责导入解析、草稿预览投影、改版预设保存、持久化屏障与重启恢复。
class OxThemeSkinService extends ChangeNotifier {
  OxThemeSkinService({OxSkinStore? store, this.statePath})
    : _store = store ?? OxMemorySkinStore();

  factory OxThemeSkinService.withRoot(Directory root) {
    final skinRoot = Directory('${root.path}${Platform.pathSeparator}oxskin');
    return OxThemeSkinService(
      store: OxFileSkinStore(skinRoot),
      statePath: '${root.path}${Platform.pathSeparator}orionekox_state.json',
    );
  }

  factory OxThemeSkinService.fromStatePath(String stateFilePath) {
    final trimmed = stateFilePath.trim();
    if (trimmed.isEmpty) {
      return OxThemeSkinService();
    }
    final parent = File(trimmed).parent;
    final skinRoot = Directory('${parent.path}${Platform.pathSeparator}oxskin');
    return OxThemeSkinService(
      store: OxFileSkinStore(skinRoot),
      statePath: trimmed,
    );
  }

  static final Expando<OxThemeSkinService> _controllerBindings =
      Expando<OxThemeSkinService>('OxThemeSkinService');

  static OxThemeSkinService? ofController(OxThemeController controller) =>
      _controllerBindings[controller];

  final OxSkinStore _store;
  final String? statePath;
  OxThemeController? _boundController;
  bool _disposed = false;

  OxSkinSavedSnapshot? _savedSnapshot;
  String? _savedFingerprint;
  bool _savedSkinActive = true;
  final List<OxAppearancePreset> _presets = <OxAppearancePreset>[];
  final _legacyPresetIds = <String>{};
  static const _deletedLegacyPreset = 'deletedLegacyPreset';
  String? _lastRestoreWarning;
  List<OxSkinAssetNotice> _lastRestoreAssetNotices =
      const <OxSkinAssetNotice>[];
  int _revision = 0;

  OxSkinStore get store => _store;

  OxSkinSavedSnapshot? get savedSnapshot => _savedSnapshot;

  String? get savedFingerprint => _savedFingerprint;

  bool get hasSavedCustomSkin => _savedSnapshot?.isCustomized ?? false;

  List<OxAppearancePreset> get presets =>
      List<OxAppearancePreset>.unmodifiable(_presets);

  String? get lastRestoreWarning => _lastRestoreWarning;

  List<OxSkinAssetNotice> get lastRestoreAssetNotices =>
      _lastRestoreAssetNotices;

  int get revision => _revision;

  void bindController(OxThemeController controller) {
    _boundController = controller;
    _controllerBindings[controller] = this;
    final snap = _savedSnapshot;
    if (_savedSkinActive && snap != null && snap.isCustomized) {
      _applySavedSkin(snap);
    }
  }

  void activateBuiltInPreset(
    OxThemeVariant variant, {
    required OxThemeController controller,
  }) {
    _savedSkinActive = false;
    bindController(controller);
    controller.select(variant);
    notifyListeners();
  }

  void activateSavedCustomSkin({required OxThemeController controller}) {
    _savedSkinActive = true;
    bindController(controller);
    notifyListeners();
  }

  void _applySavedSkin(OxSkinSavedSnapshot snapshot) {
    _boundController?.applyCommittedSkin(
      variant: snapshot.baseVariant,
      config: snapshot.config,
      document: snapshot.document,
    );
    _activateCommittedFonts(snapshot);
  }

  OxSkinSavedSnapshot effectiveSaved({
    OxThemeVariant fallbackVariant = OxThemeVariant.paperInk,
    double fallbackFontScale = 1.0,
    OxMotionConfig fallbackMotion = const OxMotionConfig(),
  }) {
    final snap = _savedSnapshot;
    if (_savedSkinActive && snap != null) return snap;
    final variant = _savedSkinActive
        ? fallbackVariant
        : _boundController?.value ?? fallbackVariant;
    final cfg = OxAppearanceConfig.forVariant(
      variant,
      fontScale: fallbackFontScale,
    ).withMotion(fallbackMotion);
    final doc = OxSkinProjection.syncConfigToDocument(
      cfg,
      baseVariant: variant,
    );
    return OxSkinSavedSnapshot(
      baseVariant: variant,
      config: cfg,
      document: doc,
      revision: _revision,
      isCustomized: false,
    );
  }

  /// 从持久化存储恢复已保存的当前皮肤与自定义改版预设。
  void restore({
    OxThemeController? controller,
    Object? legacyPresets,
    String? parkedSkinFingerprint,
  }) {
    if (controller != null) {
      _boundController = controller;
      _controllerBindings[controller] = this;
    }
    _store.discardInterruptedWrites();
    _lastRestoreWarning = null;
    _lastRestoreAssetNotices = const <OxSkinAssetNotice>[];
    _savedFingerprint = null;
    _savedSkinActive = true;

    // 恢复预设列表
    _presets.clear();
    _legacyPresetIds.clear();
    final hidden = <String>{};
    for (final rawPreset in _store.loadAllPresets()) {
      final id = rawPreset['id'];
      if (rawPreset[_deletedLegacyPreset] == true &&
          OxLegacySkinPresets.isLegacyId(id)) {
        hidden.add(id as String);
        continue;
      }
      try {
        _presets.add(_parsePresetPayload(rawPreset));
      } catch (_) {}
    }
    final visible = _presets.map((preset) => preset.id).toSet();
    for (final preset in OxLegacySkinPresets.stored(
      legacyPresets,
      statePath: statePath,
    )) {
      _legacyPresetIds.add(preset.id);
      if (!hidden.contains(preset.id) && visible.add(preset.id)) {
        _presets.add(preset);
      }
    }

    // 恢复当前生效皮肤
    final currentRec = _store.loadCurrent();
    switch (currentRec.status) {
      case OxSkinLoadStatus.missing:
        _savedSnapshot = null;
      case OxSkinLoadStatus.corrupted:
        _savedSnapshot = null;
        _lastRestoreWarning = '已保存的皮肤文件损坏，已安全回退至默认主题';
        _boundController?.clearCommittedSkin();
      case OxSkinLoadStatus.found:
        try {
          final envelope = currentRec.data!;
          final (snap, notices) = _parseSavedEnvelope(envelope);
          _revision = snap.revision > _revision ? snap.revision : _revision + 1;
          _savedSnapshot = snap;
          _savedFingerprint = _fingerprint(envelope);
          // 停用标记仅匹配当时保留的方案。之后保存的新版本仍按原流程启用。
          _savedSkinActive = _savedFingerprint != parkedSkinFingerprint;
          _lastRestoreAssetNotices = List<OxSkinAssetNotice>.unmodifiable(
            notices,
          );
          if (notices.any((n) => !n.available)) {
            _lastRestoreWarning = notices
                .where((n) => !n.available)
                .map((n) => n.message)
                .join('；');
          }
          if (_savedSkinActive) {
            _applySavedSkin(snap);
          } else {
            _boundController?.clearCommittedSkin();
          }
        } catch (_) {
          _savedSnapshot = null;
          _lastRestoreWarning = '皮肤数据格式异常，已安全回退至默认主题';
          _boundController?.clearCommittedSkin();
        }
    }
    notifyListeners();
  }

  static String _fingerprint(Map<String, dynamic> data) =>
      sha256.convert(utf8.encode(jsonEncode(data))).toString();

  Future<String?> pickImportJson([OxFilePickerService? picker]) =>
      OxSkinDocuments.open(picker);

  Future<OxSkinImportFile?> pickImportFile([OxFilePickerService? picker]) =>
      OxSkinDocuments.openFile(picker);

  /// 只读导入并构建预览草稿：不修改已保存皮肤，也不写入磁盘。
  Future<OxSkinPreviewDraft> importForPreview(
    String rawJson, {
    OxThemeVariant fallbackVariant = OxThemeVariant.paperInk,
    OxSkinDocument? baseDocument,
    OxLegacyThemeArchive? package,
  }) async {
    final portable = await OxSkinTransfer.prepareImport(
      package?.json ?? rawJson,
    );
    final brightness = switch (baseDocument?.meta['mode']) {
      'dark' => Brightness.dark,
      'light' => Brightness.light,
      _ => OxThemes.of(fallbackVariant).brightness,
    };
    final requested = <String>{};
    final available = <String>{};
    OxSkinAssetNotice checkWallpaper(String path) {
      requested.add(path);
      return available.contains(path)
          ? OxSkinAssetAuditor.checkWallpaperFile(path)
          : OxSkinAssetNotice(
              kind: OxSkinAssetKind.wallpaper,
              requested: path,
              available: false,
              fallbackUsed: '纯色无图',
              message: '请在此设备上重新选择原主题的壁纸。',
            );
    }

    OxSkinImportResult parse() => OxSkinImporter.importJson(
      portable.json,
      brightness: brightness,
      checkWallpaper: checkWallpaper,
    );
    var importResult = parse();
    for (final path in requested) {
      try {
        if (await OxWallpaperPhoto.readManaged(statePath, path) != null) {
          available.add(path);
        }
      } on FormatException {
        continue;
      } on FileSystemException {
        continue;
      }
    }
    if (available.isNotEmpty) importResult = parse();
    final importedDoc =
        baseDocument != null &&
            importResult.sourceFormat != OxSkinDocument.schemaVersion
        ? OxSkinImporter.applyPatch(baseDocument, importResult.patch)
        : importResult.patch;
    final mergedDoc = package == null
        ? importedDoc
        : importedDoc.copyWith(
            meta: {...importedDoc.meta, 'sourceFormat': 'oxtheme'},
          );

    final resolvedVariant = OxSkinProjection.variantFromDocument(
      mergedDoc,
      fallback: fallbackVariant,
    );
    final resolvedConfig = OxSkinProjection.configFromDocument(
      mergedDoc,
      fallbackVariant: resolvedVariant,
    );
    final syncedDoc = OxSkinProjection.syncConfigToDocument(
      resolvedConfig,
      baseVariant: resolvedVariant,
      baseDocument: mergedDoc,
    );
    OxWallpaperPhoto? wallpaper = portable.photo;
    OxSkinFonts? fonts;
    if (package != null) {
      try {
        if (package.wallpaper case final bytes?) {
          wallpaper = await OxWallpaperPhoto.fromTheme(bytes);
        }
        final chat = package.chatFont;
        final code = package.codeFont;
        if (chat != null || code != null) {
          fonts = (
            chat: chat == null ? null : await OxSkinFont.preview(chat),
            code: code == null ? null : await OxSkinFont.preview(code),
          );
        }
      } on FormatException catch (error) {
        throw OxSkinImportException(error.message);
      }
    }
    final tokens = previewTokens(
      resolvedConfig,
      baseVariant: resolvedVariant,
      draftDocument: syncedDoc,
      fonts: fonts,
    );

    return OxSkinPreviewDraft(
      baseVariant: resolvedVariant,
      config: resolvedConfig,
      document: syncedDoc,
      previewTokens: tokens,
      importResult: importResult,
      wallpaper: wallpaper,
      fonts: fonts,
    );
  }

  /// 生成任意草稿配置的实时预览渲染令牌（纯计算，不触发持久化）。
  OxThemeTokens previewTokens(
    OxAppearanceConfig draftConfig, {
    required OxThemeVariant baseVariant,
    OxSkinDocument? draftDocument,
    OxSkinScopeKey? scope,
    bool highContrast = false,
    OxSkinFonts? fonts,
    bool? dark,
  }) {
    return OxSkinProjection.project(
      draftConfig,
      baseVariant: baseVariant,
      document: draftDocument,
      scope: scope,
      highContrast: highContrast,
      previewFonts: (chat: fonts?.chat?.family, code: fonts?.code?.family),
      dark: dark,
    );
  }

  /// 在确认时暂存主题原件，由设置保存结果决定保留或回收。
  Future<void> publishDraftAssets(
    OxAppearanceConfig draft, {
    OxSkinFonts? fonts,
    OxWallpaperPhoto? wallpaper,
    required bool Function() current,
    required bool Function(OxAppearanceConfig) publish,
  }) async {
    if (!current()) return;
    final staged = fonts == null
        ? null
        : await OxStagedSkinFonts.write(statePath, fonts);
    var accepted = false;
    try {
      var config = draft.copyWith(
        customFontPath: staged?.chatPath,
        customCodeFontPath: staged?.codePath,
      );
      bool saveNow([String? path]) {
        if (!current()) return false;
        if (path != null) config = config.copyWith(customWallpaperPath: path);
        accepted = publish(config);
        return accepted;
      }

      if (wallpaper == null) {
        saveNow();
      } else {
        await wallpaper.apply(statePath, current, saveNow);
      }
    } finally {
      if (!accepted) await staged?.rollback();
    }
  }

  Future<bool> activateFonts(OxAppearanceConfig config) async {
    final changed = await Future.wait([
      OxSkinFont.restoreManaged(statePath, config.customFontPath),
      OxSkinFont.restoreManaged(statePath, config.customCodeFontPath),
    ]);
    return changed.any((value) => value);
  }

  void _activateCommittedFonts(OxSkinSavedSnapshot snapshot) {
    unawaited(
      activateFonts(snapshot.config).then((changed) {
        final controller = _boundController;
        if (!changed ||
            _disposed ||
            !_savedSkinActive ||
            !identical(_savedSnapshot, snapshot) ||
            (controller != null &&
                !identical(controller.committedConfig, snapshot.config))) {
          return;
        }
        controller?.applyCommittedSkin(
          variant: snapshot.baseVariant,
          config: snapshot.config,
          document: snapshot.document,
        );
        notifyListeners();
      }),
    );
  }

  /// 确认保存当前皮肤：通过原子写入持久化屏障后，再更新已保存快照与全局控制器。
  OxSkinSaveResult saveCommitted({
    required OxThemeVariant variant,
    required OxAppearanceConfig config,
    OxSkinDocument? document,
    OxThemeController? controller,
    OxChatStyleSettings? chatStyle,
  }) {
    final fontScale = OxAppearanceConfig.normalizeFontScale(config.fontScale);
    final storedConfig = config.fontScale == fontScale
        ? config
        : config.copyWith(fontScale: fontScale);
    final syncedDoc = OxSkinProjection.syncConfigToDocument(
      storedConfig,
      baseVariant: variant,
      baseDocument: document,
    );
    final nextRev = _revision + 1;
    final selectedStyle = chatStyle == null
        ? _savedSnapshot?.chatStyle
        : (commit: '${DateTime.now().microsecondsSinceEpoch}-$nextRev', settings: chatStyle);
    final envelope = <String, dynamic>{
      'format': 'oxskin.envelope/1',
      'revision': nextRev,
      'baseVariant': variant.name,
      'config': storedConfig.toJson(),
      'document': syncedDoc.toJson(),
      if (selectedStyle != null)
        'chatStyle': {
          'commit': selectedStyle.commit,
          'settings': selectedStyle.settings.toPreferences(),
        },
    };

    if (!_store.saveCurrent(envelope)) {
      return const OxSkinSaveResult(ok: false, error: '皮肤写入本地存储失败，未覆盖已保存方案');
    }

    _revision = nextRev;
    final snap = OxSkinSavedSnapshot(
      baseVariant: variant,
      config: storedConfig,
      document: syncedDoc,
      revision: nextRev,
      isCustomized: true,
      chatStyle: selectedStyle,
    );
    _savedSnapshot = snap;
    _savedFingerprint = _fingerprint(envelope);
    _savedSkinActive = true;
    if (controller != null) {
      bindController(controller);
    } else {
      _applySavedSkin(snap);
    }

    notifyListeners();
    return OxSkinSaveResult(ok: true, snapshot: snap);
  }

  /// 将微调或导入改版后的方案另存为用户预设（落盘至 `presets/`，不提前改动当前已生效皮肤）。
  OxAppearancePreset? saveRevisionAsPreset({
    required String name,
    required OxThemeVariant variant,
    required OxAppearanceConfig config,
    OxSkinDocument? document,
    String? presetId,
  }) {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) return null;

    final id = (presetId != null && presetId.trim().isNotEmpty)
        ? presetId.trim()
        : 'preset_${DateTime.now().microsecondsSinceEpoch}';

    final syncedDoc = OxSkinProjection.syncConfigToDocument(
      config,
      baseVariant: variant,
      baseDocument: document,
      id: id,
      name: trimmedName,
    );
    final preset = OxAppearancePreset(
      id: id,
      name: trimmedName,
      isBuiltin: false,
      baseVariant: variant,
      config: config,
      document: syncedDoc,
    );

    if (!_store.savePreset(id, preset.toJson())) {
      return null;
    }

    final existingIdx = _presets.indexWhere((p) => p.id == id);
    if (existingIdx >= 0) {
      _presets[existingIdx] = preset;
    } else {
      _presets.add(preset);
    }
    notifyListeners();
    return preset;
  }

  bool deletePreset(String id) {
    final legacy = _legacyPresetIds.contains(id);
    final ok = legacy
        ? _store.savePreset(id, {'id': id, _deletedLegacyPreset: true})
        : _store.deletePreset(id);
    if (legacy && !ok) return false;
    final before = _presets.length;
    _presets.removeWhere((p) => p.id == id);
    if (ok || _presets.length != before) {
      notifyListeners();
      return true;
    }
    return false;
  }

  /// 仅快照当前可见的已保存旧预设，原件由备份序列化阶段读取。
  List<Map<String, dynamic>> snapshotLegacyPresets() => [
    for (final preset in _presets)
      if (_legacyPresetIds.contains(preset.id)) preset.toJson(),
  ];

  /// 备份当前已生效皮肤至独立 `backups/` 目录（不污染 `presets/`）。
  String? backupCurrent({int? timestampMs}) {
    final snap = effectiveSaved(
      fallbackVariant: _boundController?.value ?? OxThemeVariant.paperInk,
    );
    final ts = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
    final envelope = <String, dynamic>{
      'format': 'oxskin.envelope/1',
      'revision': snap.revision,
      'baseVariant': snap.baseVariant.name,
      'config': snap.config.toJson(),
      'document': snap.document.toJson(),
    };
    return _store.saveBackup(snap.document.id, ts, envelope);
  }

  /// 从最新备份还原并落盘。
  OxSkinSaveResult restoreLatestBackup({OxThemeController? controller}) {
    final backups = _store.listBackups();
    if (backups.isEmpty) {
      return const OxSkinSaveResult(ok: false, error: '当前没有可还原的皮肤备份');
    }
    final rec = _store.loadBackup(backups.first);
    if (rec.status != OxSkinLoadStatus.found || rec.data == null) {
      return const OxSkinSaveResult(ok: false, error: '皮肤备份文件损坏，无法还原');
    }
    try {
      final (snap, _) = _parseSavedEnvelope(rec.data!);
      return saveCommitted(
        variant: snap.baseVariant,
        config: snap.config,
        document: snap.document,
        controller: controller,
      );
    } catch (_) {
      return const OxSkinSaveResult(ok: false, error: '皮肤备份解析失败');
    }
  }

  /// 恢复为基础主题默认继承，清除自定义覆盖并持久化。
  bool resetToInherited({
    OxThemeVariant? variant,
    OxThemeController? controller,
  }) {
    if (!_store.clearCurrent()) return false;
    final targetCtrl = controller ?? _boundController;
    final resolvedVariant =
        variant ?? targetCtrl?.value ?? OxThemeVariant.paperInk;
    _savedSnapshot = null;
    _savedFingerprint = null;
    _savedSkinActive = true;
    _revision++;
    targetCtrl?.clearCommittedSkin(variant: resolvedVariant);
    notifyListeners();
    return true;
  }

  /// 导出完整的 `oxskin/1` JSON（包含全部定制令牌与保留的未知 `extensions`）。
  Future<String> exportSkinJson({
    OxThemeVariant? variant,
    OxAppearanceConfig? config,
    OxSkinDocument? document,
    bool pretty = true,
  }) async => (await exportTheme(
    variant: variant,
    config: config,
    document: document,
    pretty: pretty,
  )).json;

  Future<OxSkinExport> exportTheme({
    OxThemeVariant? variant,
    OxAppearanceConfig? config,
    OxSkinDocument? document,
    OxWallpaperPhoto? wallpaper,
    bool pretty = true,
  }) {
    final fallbackSnap = effectiveSaved(
      fallbackVariant:
          variant ?? _boundController?.value ?? OxThemeVariant.paperInk,
    );
    final resolvedVariant = variant ?? fallbackSnap.baseVariant;
    final resolvedConfig = config ?? fallbackSnap.config;
    final resolvedBaseDoc = document ?? fallbackSnap.document;

    final exportedDoc = OxSkinProjection.syncConfigToDocument(
      resolvedConfig,
      baseVariant: resolvedVariant,
      baseDocument: resolvedBaseDoc,
    );
    return OxSkinTransfer.export(
      exportedDoc,
      statePath: statePath,
      photo: wallpaper,
      pretty: pretty,
    );
  }

  /// 序列化为可嵌入全局状态 JSON 的快照字典（供共享持久化接线使用）。
  Map<String, dynamic> toJson() {
    final snap = _savedSnapshot;
    return <String, dynamic>{
      'revision': _revision,
      if (!_savedSkinActive) 'customSkinActive': false,
      if (snap != null && snap.isCustomized)
        'current': <String, dynamic>{
          'format': 'oxskin.envelope/1',
          'revision': snap.revision,
          'baseVariant': snap.baseVariant.name,
          'config': snap.config.toJson(),
          'document': snap.document.toJson(),
        },
      'presets': _presets.map((p) => p.toJson()).toList(),
    };
  }

  /// 从全局状态 JSON 恢复（与 `oxskin/` 文件存储双向兼容）。
  void restoreFromJson(
    Map<String, dynamic> json, {
    OxThemeController? controller,
  }) {
    if (controller != null) {
      _boundController = controller;
      _controllerBindings[controller] = this;
    }
    final rawPresets = json['presets'];
    if (rawPresets is List) {
      _presets.clear();
      for (final item in rawPresets) {
        if (item is Map) {
          try {
            _presets.add(
              _parsePresetPayload(<String, dynamic>{
                for (final e in item.entries) e.key.toString(): e.value,
              }),
            );
          } catch (_) {}
        }
      }
    }
    final rawCurrent = json['current'];
    if (rawCurrent is Map) {
      try {
        final map = <String, dynamic>{
          for (final e in rawCurrent.entries) e.key.toString(): e.value,
        };
        final (snap, notices) = _parseSavedEnvelope(map);
        _savedSnapshot = snap;
        _savedFingerprint = _fingerprint(map);
        _savedSkinActive = json['customSkinActive'] != false;
        _revision = snap.revision;
        _lastRestoreAssetNotices = List<OxSkinAssetNotice>.unmodifiable(
          notices,
        );
        if (_savedSkinActive) {
          _applySavedSkin(snap);
        } else {
          _boundController?.clearCommittedSkin();
        }
      } catch (_) {}
    }
    notifyListeners();
  }

  static OxAppearancePreset _parsePresetPayload(Map<String, dynamic> raw) {
    if (raw.containsKey('config')) {
      return OxAppearancePreset.fromJson(raw);
    }
    // 兼容直接存储在 presets/ 下的裸 `oxskin/1` 皮肤文档
    final doc = OxSkinDocument.fromJson(raw);
    final variant = OxSkinProjection.variantFromDocument(doc);
    final cfg = OxSkinProjection.configFromDocument(
      doc,
      fallbackVariant: variant,
    );
    return OxAppearancePreset(
      id: doc.id.isEmpty ? 'preset_imported' : doc.id,
      name: doc.name.isEmpty ? '导入预设' : doc.name,
      isBuiltin: false,
      baseVariant: variant,
      config: cfg,
      document: doc,
    );
  }

  static (OxSkinSavedSnapshot, List<OxSkinAssetNotice>) _parseSavedEnvelope(
    Map<String, dynamic> data,
  ) {
    final notices = <OxSkinAssetNotice>[];
    if (data['format'] == 'oxskin.envelope/1' || data.containsKey('document')) {
      final variantName = data['baseVariant']?.toString() ?? '';
      final rawDoc = data['document'];
      final doc = rawDoc is Map
          ? OxSkinDocument.fromJson(<String, dynamic>{
              for (final e in rawDoc.entries) e.key.toString(): e.value,
            })
          : OxSkinDocument();
      final variant = OxThemeVariant.values.firstWhere(
        (v) => v.name == variantName,
        orElse: () => OxSkinProjection.variantFromDocument(doc),
      );
      final rawCfg = data['config'];
      var cfg = rawCfg is Map
          ? OxAppearanceConfig.fromJson(<String, dynamic>{
              for (final e in rawCfg.entries) e.key.toString(): e.value,
            })
          : OxSkinProjection.configFromDocument(doc, fallbackVariant: variant);

      cfg = _verifyRestoredAssetPaths(cfg, notices);
      final syncedDoc = OxSkinProjection.syncConfigToDocument(
        cfg,
        baseVariant: variant,
        baseDocument: doc,
      );
      final rev = (data['revision'] as num?)?.toInt() ?? 1;
      final chatStyle = switch (data['chatStyle']) {
        {'commit': final String commit, 'settings': final Map settings}
            when commit.isNotEmpty => (
              commit: commit,
              settings: const OxChatStyleSettings().readPreferences(settings),
            ),
        _ => null,
      };
      return (
        OxSkinSavedSnapshot(
          baseVariant: variant,
          config: cfg,
          document: syncedDoc,
          revision: rev,
          isCustomized: true,
          chatStyle: chatStyle,
        ),
        notices,
      );
    }

    // 兼容直接作为 `oxskin/1` 落盘的 `oxui.json`
    final importRes = OxSkinImporter.importJson(jsonEncode(data));
    notices.addAll(importRes.assetNotices);
    final variant = OxSkinProjection.variantFromDocument(importRes.patch);
    final cfg = OxSkinProjection.configFromDocument(
      importRes.patch,
      fallbackVariant: variant,
    );
    return (
      OxSkinSavedSnapshot(
        baseVariant: variant,
        config: cfg,
        document: importRes.patch,
        revision: 1,
        isCustomized: true,
      ),
      notices,
    );
  }

  static OxAppearanceConfig _verifyRestoredAssetPaths(
    OxAppearanceConfig cfg,
    List<OxSkinAssetNotice> notices,
  ) {
    var out = cfg;
    if (cfg.customWallpaperPath != null &&
        cfg.customWallpaperPath!.isNotEmpty) {
      final n = OxSkinAssetAuditor.checkWallpaperFile(cfg.customWallpaperPath!);
      notices.add(n);
      if (!n.available) {
        out = out.copyWith(
          clearCustomWallpaperPath: true,
          wallpaperPreset: '纯色无图',
        );
      }
    }
    if (cfg.customFontPath != null && cfg.customFontPath!.isNotEmpty) {
      final n = OxSkinAssetAuditor.checkFontFile(
        cfg.customFontPath!,
        isCodeFont: false,
      );
      notices.add(n);
      if (!n.available) {
        out = out.copyWith(clearCustomFontPath: true);
      }
    }
    if (cfg.customCodeFontPath != null && cfg.customCodeFontPath!.isNotEmpty) {
      final n = OxSkinAssetAuditor.checkFontFile(
        cfg.customCodeFontPath!,
        isCodeFont: true,
      );
      notices.add(n);
      if (!n.available) {
        out = out.copyWith(clearCustomCodeFontPath: true);
      }
    }
    return out;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
