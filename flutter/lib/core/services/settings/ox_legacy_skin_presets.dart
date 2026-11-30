import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../design_tokens/ox_appearance_types.dart';
import '../../design_tokens/ox_skin_document.dart';
import '../../design_tokens/ox_skin_importer.dart';
import '../../design_tokens/ox_skin_projection.dart';
import '../attachments/ox_attachment_bytes.dart';
import '../migration/ox_legacy_conversations.dart' show oxLegacyRegularFile;
import '../ox_wallpaper_photo.dart';
import 'ox_skin_fonts.dart';

const _maxPresets = 128;
const _maxConfigBytes = 512 * 1024;
const _maxLegacyResourceBytes = 8 * 1024 * 1024;
const _assetNames = ['wallpaper', 'font', 'codeFont'];
const _missingKey = 'legacyUnavailableAssets';
const _originKey = 'legacyAppearanceSource';
final _hex = RegExp(r'^[0-9a-f]{64}$');
final _presetId = RegExp(r'^preset_legacy_[0-9a-f]{64}$');
final _dialogName = RegExp(r'^dialog_(-?[1-9][0-9]{0,18})\.json$');
final _agentId = RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]{0,127}$');
final _controls = RegExp(r'[\x00-\x1f\x7f]');
final _androidFiles = RegExp(
  r'^/data/(?:user/\d+|data)/io\.github\.blancatora\.orionekox(?:\.debug|\.web)?/files/',
);
final _agentWallpaper = RegExp(
  r'^oxagents/([A-Za-z0-9_-][A-Za-z0-9._-]{0,127})/background\.(png|jpg|gif|webp)$',
);
final _globalWallpaper = RegExp(
  r'^ox_chat_bg(?:_(?:imported|preset)_[0-9_]+\.img)?$',
);
final _fontFile = RegExp(
  r'^oxfonts/[A-Za-z0-9_-][A-Za-z0-9._-]{0,237}\.(?:ttf|otf|ttc)$',
);

typedef _Json = Map<String, dynamic>;
typedef _Asset = ({String digest, Uint8List bytes});
typedef _Candidate = ({
  OxAppearancePreset preset,
  Map<String, _Asset> assets,
  Set<String> missing,
});

/// 旧外观仅作为可选预设，随应用状态原子保存。
final class OxLegacySkinPresets {
  const OxLegacySkinPresets._(this._items, [this._extraUnavailable = 0]);

  static const stateKey = 'legacySkinPresets';
  static const backupKey = 'legacySkinPresetBackup';
  static const maxAssetBytes = 16 * 1024 * 1024;
  final List<_Candidate> _items;
  final int _extraUnavailable;

  int get count => _items.length;
  int get unavailableAssets => _items.fold(
    _extraUnavailable,
    (total, item) => total + item.missing.length,
  );

  static bool isLegacyId(Object? value) =>
      value is String && _presetId.hasMatch(value);

  static Future<OxLegacySkinPresets> read({
    required Directory files,
    required Map<String, Object?> globalPreferences,
  }) async {
    final String root;
    try {
      root = await files.resolveSymbolicLinks();
    } on FileSystemException {
      return const OxLegacySkinPresets._([]);
    }
    final source = _LegacyFiles(root);
    final items = <_Candidate>[];
    var unavailable = 0;
    final global = _snapshot(globalPreferences, preferences: true);
    if (global.isNotEmpty) {
      final item = await source.preset('global', '', '旧版全局外观', global);
      if (item != null) items.add(item);
    }
    for (final name in await source.children('ox_chat_dialogs')) {
      if (items.length >= _maxPresets) break;
      final id = _dialogName.firstMatch(name)?.group(1);
      if (id == null || int.tryParse(id) == null) continue;
      final raw = await source.document('ox_chat_dialogs/$name');
      final style = _snapshot(raw);
      if (style.isEmpty) continue;
      final item = await source.preset('dialog', id, '旧版对话 $id', style);
      if (item != null) items.add(item);
    }
    for (final id in await source.children('oxagents')) {
      if (items.length >= _maxPresets) break;
      if (!_agentId.hasMatch(id)) continue;
      final directory = 'oxagents/$id';
      final names = (await source.children(directory))
          .where((name) => _agentWallpaper.hasMatch('$directory/$name'));
      if (names.isEmpty) continue;
      final owner = await source.document('$directory/agent.json');
      final ownerName = owner['id'] == id ? _label(owner['name'], id) : id;
      for (final name in names) {
        if (items.length >= _maxPresets) break;
        final location = '$directory/$name';
        final asset = await source.resource(location, 'wallpaper');
        if (asset == null) {
          unavailable++;
          continue;
        }
        final item = await source.preset(
          'agent',
          id,
          '旧版 Agent 壁纸 · $ownerName',
          {'backgroundImage': location},
        );
        if (item != null) items.add(item);
      }
    }
    return OxLegacySkinPresets._(List.unmodifiable(items), unavailable);
  }

  /// 从普通备份同步预检，图片解码和字体注册延迟到确认阶段。
  static OxLegacySkinPresets fromBackup(Object? payload) {
    if (payload == null) return const OxLegacySkinPresets._([]);
    final data = _map(payload);
    final rawItems = data['items'];
    final rawAssets = data['files'];
    if (data['version'] != 1 ||
        rawItems is! List ||
        rawItems.length > _maxPresets ||
        rawAssets is! Map) {
      throw const FormatException('旧版外观预设备份格式无效。');
    }
    final pool = <String, _Asset?>{};
    var remaining = maxAssetBytes;
    _Asset? asset(Object? token) {
      if (token is! String || !_hex.hasMatch(token)) return null;
      return pool.putIfAbsent(token, () {
        final value = rawAssets[token];
        if (value is! String || value.length > ((remaining + 2) ~/ 3) * 4) {
          return null;
        }
        try {
          final bytes = base64Decode(value);
          if (bytes.isEmpty ||
              bytes.length > remaining ||
              sha256.convert(bytes).toString() != token) {
            return null;
          }
          remaining -= bytes.length;
          return (digest: token, bytes: bytes.asUnmodifiableView());
        } on FormatException {
          return null;
        }
      });
    }

    final items = <_Candidate>[];
    final seen = <String>{};
    var configBytes = 0;
    for (final raw in rawItems) {
      final source = _map(raw);
      final preset = _loadPreset(source['preset']);
      if (preset == null || !seen.add(preset.id)) continue;
      final portable = _cleanPreset(preset);
      configBytes += utf8.encode(jsonEncode(portable.toJson())).length;
      if (configBytes > _maxConfigBytes) {
        throw const FormatException('旧版外观预设超过配置大小上限。');
      }
      final missing = _missing(preset);
      final assets = <String, _Asset>{};
      for (final slot in _assetNames) {
        if (!source.containsKey(slot)) continue;
        final original = asset(source[slot]);
        if (original != null && _validResource(slot, original.bytes)) {
          assets[slot] = original;
          missing.remove(slot);
        } else {
          missing.add(slot);
        }
      }
      items.add((preset: portable, assets: assets, missing: missing));
    }
    return OxLegacySkinPresets._(List.unmodifiable(items));
  }

  /// 从本机已显示的预设生成便携副本。该入口可在 isolate 中运行。
  static Map<String, dynamic>? exportForBackup(
    List<Map<String, dynamic>> snapshot, {
    required String? statePath,
    int maxAssetBytes = OxLegacySkinPresets.maxAssetBytes,
  }) {
    if (snapshot.isEmpty) return null;
    var remaining = maxAssetBytes.clamp(0, OxLegacySkinPresets.maxAssetBytes);
    var configBytes = 0;
    final items = <_Json>[];
    final files = <String, String>{};
    final digests = <(bool, String), String?>{};
    for (final json in snapshot.take(_maxPresets)) {
      final preset = _loadPreset(json);
      if (preset == null) continue;
      final portable = _cleanPreset(preset);
      configBytes += utf8.encode(jsonEncode(portable.toJson())).length;
      if (configBytes > _maxConfigBytes) break;
      final missing = _missing(preset);
      final paths = {
        'wallpaper': preset.config.customWallpaperPath,
        'font': preset.config.customFontPath,
        'codeFont': preset.config.customCodeFontPath,
      };
      final refs = <String, String>{};
      for (final entry in paths.entries) {
        final path = entry.value;
        if (path == null || path.isEmpty) continue;
        final wallpaper = entry.key == 'wallpaper';
        final digest = digests.putIfAbsent((wallpaper, path), () {
          if (remaining == 0 && files.isEmpty) return null;
          final original = wallpaper
              ? OxWallpaperPhoto.readManagedForBackup(statePath, path)
              : OxSkinFont.readManagedForBackup(statePath, path);
          if (original == null) return null;
          if (!files.containsKey(original.digest)) {
            if (original.bytes.length > remaining) return null;
            files[original.digest] = base64Encode(original.bytes);
            remaining -= original.bytes.length;
          }
          return original.digest;
        });
        if (digest == null) {
          missing.add(entry.key);
          continue;
        }
        missing.remove(entry.key);
        refs[entry.key] = digest;
      }
      items.add({'preset': _withMissing(portable, missing).toJson(), ...refs});
    }
    return items.isEmpty
        ? null
        : {'version': 1, 'items': items, 'files': files};
  }

  /// 将本次原件写到独立目录，预设和其他导入数据由调用方一并提交。
  Future<OxLegacySkinPresetStage> stage({
    required String? statePath,
    required Map<String, dynamic> merged,
  }) async {
    final stage = OxLegacySkinPresetStage._()
      .._unavailableAssets = _extraUnavailable;
    final local = _map(merged[stateKey]);
    final items = local['version'] == 1 && local['items'] is List
        ? List.of(local['items'] as List)
        : <dynamic>[];
    final known = items.whereType<Map>().map((row) => row['id']).toSet();
    try {
      for (final item in _items) {
        final preset = item.preset;
        if (!known.add(preset.id)) continue;
        final missing = {...item.missing};
        final paths = <String, String>{};
        for (final entry in item.assets.entries) {
          final path = await stage._write(statePath, entry.key, entry.value);
          if (path == null) {
            missing.add(entry.key);
          } else {
            paths[entry.key] = path;
          }
        }
        final config = preset.config.copyWith(
          customWallpaperPath: paths['wallpaper'],
          wallpaperPreset: paths.containsKey('wallpaper') ? '相册自选' : null,
          customFontPath: paths['font'],
          customCodeFontPath: paths['codeFont'],
        );
        final doc = OxSkinProjection.syncConfigToDocument(
          config,
          baseVariant: preset.baseVariant,
          baseDocument: preset.document,
        );
        items.add(
          _withMissing(
            preset.copyWith(config: config, document: doc),
            missing,
          ).toJson(),
        );
        stage._added++;
        stage._unavailableAssets += missing.length;
      }
      if (stage.added > 0) {
        stage._putState(merged, {'version': 1, 'items': items});
      }
      return stage;
    } catch (_) {
      await stage.rollback();
      rethrow;
    }
  }

  static Iterable<OxAppearancePreset> stored(
    Object? payload, {
    required String? statePath,
  }) sync* {
    final data = _map(payload);
    final items = data['items'];
    if (data['version'] != 1 || items is! List) return;
    for (final value in items) {
      final preset = _loadPreset(value);
      if (preset == null) continue;
      final config = preset.config;
      final wallpaper = config.customWallpaperPath;
      final chatFont = config.customFontPath;
      final codeFont = config.customCodeFontPath;
      final clearWallpaper =
          wallpaper != null &&
          OxWallpaperPhoto.managedLocation(statePath, wallpaper) == null;
      final clearFont =
          chatFont != null && !OxSkinFont.isManagedPath(statePath, chatFont);
      final clearCode =
          codeFont != null && !OxSkinFont.isManagedPath(statePath, codeFont);
      if (!clearWallpaper && !clearFont && !clearCode) {
        yield preset;
        continue;
      }
      final next = config.copyWith(
        clearCustomWallpaperPath: clearWallpaper,
        clearCustomFontPath: clearFont,
        clearCustomCodeFontPath: clearCode,
        wallpaperPreset: clearWallpaper ? '纯色无图' : null,
      );
      final doc = OxSkinProjection.syncConfigToDocument(
        next,
        baseVariant: preset.baseVariant,
        baseDocument: preset.document,
      );
      yield _withMissing(preset.copyWith(config: next, document: doc), {
        ..._missing(preset),
        if (clearWallpaper) 'wallpaper',
        if (clearFont) 'font',
        if (clearCode) 'codeFont',
      });
    }
  }
}

final class OxLegacySkinPresetStage {
  OxLegacySkinPresetStage._();

  final _fonts = <OxStagedSkinFonts>[];
  final _files = <(bool, String), String?>{};
  Directory? _wallpaperDirectory;
  Map<String, dynamic>? _state;
  _Json? _stagedState;
  Object? _previousState;
  bool _hadState = false;
  int _added = 0;
  int _unavailableAssets = 0;

  int get added => _added;
  int get unavailableAssets => _unavailableAssets;

  void _putState(_Json state, _Json value) {
    const key = OxLegacySkinPresets.stateKey;
    _state = state;
    _stagedState = value;
    _hadState = state.containsKey(key);
    _previousState = state[key];
    state[key] = value;
  }

  Future<String?> _write(String? statePath, String slot, _Asset asset) async {
    final wallpaper = slot == 'wallpaper';
    final cacheKey = (wallpaper, asset.digest);
    if (_files.containsKey(cacheKey)) return _files[cacheKey];
    if (statePath == null || statePath.isEmpty) {
      throw const FileSystemException('无法打开本机外观资料目录。');
    }
    if (wallpaper) {
      try {
        await OxWallpaperPhoto.validate(asset.bytes);
      } on FormatException {
        return _files[cacheKey] = null;
      }
      final root = Directory('$statePath.wallpapers').absolute;
      if (_wallpaperDirectory == null) {
        await root.create(recursive: true);
        if (await FileSystemEntity.type(root.path, followLinks: false) !=
            FileSystemEntityType.directory) {
          throw const FileSystemException('无法打开本机壁纸目录。');
        }
        _wallpaperDirectory = await root.createTemp(
          OxWallpaperPhoto.presetDirectoryPrefix,
        );
      }
      final output = File(
        '${_wallpaperDirectory!.path}${Platform.pathSeparator}${asset.digest}.img',
      );
      await output.writeAsBytes(asset.bytes, flush: true);
      return _files[cacheKey] = output.path;
    }
    final OxSkinFont font;
    try {
      font = await OxSkinFont.preview(asset.bytes);
    } on OxSkinImportException {
      return _files[cacheKey] = null;
    }
    final stage = await OxStagedSkinFonts.write(statePath, (
      chat: font,
      code: null,
    ));
    _fonts.add(stage);
    return _files[cacheKey] = stage.chatPath;
  }

  Future<void> rollback() async {
    const key = OxLegacySkinPresets.stateKey;
    final state = _state;
    if (state != null && identical(state[key], _stagedState)) {
      if (_hadState) {
        state[key] = _previousState;
      } else {
        state.remove(key);
      }
    }
    _state = null;
    final wallpaper = _wallpaperDirectory;
    _wallpaperDirectory = null;
    Object? failure;
    for (final stage in _fonts) {
      try {
        await stage.rollback();
      } on FileSystemException catch (error) {
        failure ??= error;
      }
    }
    _fonts.clear();
    _files.clear();
    if (wallpaper != null && await wallpaper.exists()) {
      await wallpaper.delete(recursive: true);
    }
    if (failure != null) throw failure;
  }
}

class _LegacyFiles {
  _LegacyFiles(this._root);

  final String _root;
  final _assets = <String, _Asset?>{};
  var _remaining = OxLegacySkinPresets.maxAssetBytes;

  String _path(String name) =>
      '$_root${Platform.pathSeparator}${name.replaceAll('/', Platform.pathSeparator)}';

  Future<List<String>> children(String relative) async {
    final directory = Directory(_path(relative));
    try {
      if (await FileSystemEntity.type(directory.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          await directory.resolveSymbolicLinks() != directory.path) {
        return const [];
      }
      return (await directory
            .list(followLinks: false)
            .map((file) => file.path.split(Platform.pathSeparator).last)
            .toList())
        ..sort();
    } on FileSystemException {
      return const [];
    }
  }

  Future<_Json> document(String relative) async {
    final bytes = await _read(relative, _maxConfigBytes);
    if (bytes == null) return const {};
    try {
      return _map(jsonDecode(utf8.decode(bytes)));
    } on FormatException {
      return const {};
    }
  }

  Future<_Asset?> resource(String relative, String slot) async {
    if (_assets.containsKey(relative)) return _assets[relative];
    final bytes = await _read(
      relative,
      _remaining.clamp(0, _maxLegacyResourceBytes),
    );
    if (bytes == null || !_validResource(slot, bytes)) {
      return _assets[relative] = null;
    }
    _remaining -= bytes.length;
    return _assets[relative] = (
      digest: sha256.convert(bytes).toString(),
      bytes: bytes.asUnmodifiableView(),
    );
  }

  Future<Uint8List?> _read(String relative, int limit) async {
    if (limit == 0) return null;
    final file = File(_path(relative));
    try {
      final stat = await oxLegacyRegularFile(file.path);
      if (stat == null ||
          stat.size <= 0 ||
          stat.size > limit ||
          await file.resolveSymbolicLinks() != file.path) {
        return null;
      }
      final data = BytesBuilder(copy: false);
      await readAttachmentDigest(
        path: file.path,
        expectedBytes: stat.size,
        checkSize: (bytes) {
          if (bytes > limit) throw const FormatException('旧版外观原件超过读取上限。');
        },
        onChunk: data.add,
      );
      if (await file.resolveSymbolicLinks() != file.path) return null;
      return data.takeBytes();
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<_Candidate?> preset(
    String scope,
    String owner,
    String name,
    _Json fields,
  ) async {
    final style = {...fields};
    final originals = <String, _Asset>{};
    final missing = <String>{};
    final requested = {
      'wallpaper': style.remove('backgroundImage'),
      'font': style.remove('fontPath'),
      'codeFont': style.remove('codeFontPath'),
    };
    for (final entry in requested.entries) {
      final value = entry.value;
      if (value is! String || value.isEmpty) continue;
      final path = _resourcePath(entry.key, value);
      final asset = path == null ? null : await resource(path, entry.key);
      if (asset == null) {
        missing.add(entry.key);
      } else {
        originals[entry.key] = asset;
      }
    }
    if (style['backgroundMode'] == 'image') {
      style['backgroundMode'] = 'solid';
      if (!originals.containsKey('wallpaper')) missing.add('wallpaper');
    }
    for (final key in ['textArgb', 'borderArgb']) {
      if (style[key] == 0) style.remove(key);
    }
    if (style.keys.every((key) => key == 'mode') && originals.isEmpty) {
      return null;
    }
    final patch = OxSkinImporter.importJson(jsonEncode(style)).patch;
    final variant = OxSkinProjection.variantFromDocument(patch);
    final cfg = OxSkinProjection.configFromDocument(
      patch,
      fallbackVariant: variant,
    );
    final digest = sha256.convert(
      utf8.encode(
        jsonEncode([
          scope,
          owner,
          style,
          {
            for (final slot in _assetNames)
              if (originals.containsKey(slot)) slot: originals[slot]!.digest,
          },
          missing.toList()..sort(),
        ]),
      ),
    );
    final id = 'preset_legacy_$digest';
    final doc = OxSkinProjection.syncConfigToDocument(
      cfg,
      baseVariant: variant,
      id: id,
      name: name,
      baseDocument: patch.copyWith(
        extensions: {
          ...patch.extensions,
          _originKey: {'scope': scope, if (owner.isNotEmpty) 'id': owner},
        },
      ),
    );
    return (
      preset: OxAppearancePreset(
        id: id,
        name: name,
        isBuiltin: false,
        config: cfg,
        baseVariant: variant,
        document: doc,
      ),
      assets: originals,
      missing: missing,
    );
  }
}

String? _resourcePath(String slot, String raw) {
  if (raw.length > 4096 || _controls.hasMatch(raw)) return null;
  final path = raw.startsWith('files/')
      ? raw.substring('files/'.length)
      : raw.replaceFirst(_androidFiles, '');
  final legal = slot == 'wallpaper'
      ? _agentWallpaper.hasMatch(path) || _globalWallpaper.hasMatch(path)
      : _fontFile.hasMatch(path);
  return legal ? path : null;
}

bool _validResource(String slot, Uint8List bytes) => slot == 'wallpaper'
    ? bytes.length <= OxWallpaperPhoto.maxBytes &&
          OxSkinAssetAuditor.looksLikeWallpaper(bytes)
    : OxSkinFont.validBytes(bytes);

_Json _map(Object? value) => value is Map
    ? {
        for (final entry in value.entries)
          if (entry.key is String) entry.key as String: entry.value,
      }
    : <String, dynamic>{};

String _label(Object? value, String fallback) =>
    value is String &&
        value.trim().isNotEmpty &&
        value.length <= 100 &&
        !_controls.hasMatch(value)
    ? value.trim()
    : fallback;

OxAppearancePreset? _loadPreset(Object? value) {
  final json = _map(value);
  if (!OxLegacySkinPresets.isLegacyId(json['id']) || json['config'] is! Map) {
    return null;
  }
  try {
    final preset = OxAppearancePreset.fromJson(json);
    return preset.copyWith(name: _label(preset.name, '旧版外观'), isBuiltin: false);
  } on FormatException {
    return null;
  } on TypeError {
    return null;
  }
}

Set<String> _missing(OxAppearancePreset preset) => {
  if (preset.document?.extensions[_missingKey] case final List values)
    ...values.whereType<String>().where(_assetNames.contains),
};

OxAppearancePreset _withMissing(
  OxAppearancePreset preset,
  Set<String> missing,
) {
  final doc = preset.document ?? OxSkinDocument();
  final extensions = {...doc.extensions}..remove(_missingKey);
  if (missing.isNotEmpty) extensions[_missingKey] = missing.toList()..sort();
  return preset.copyWith(document: doc.copyWith(extensions: extensions));
}

OxAppearancePreset _cleanPreset(OxAppearancePreset preset) {
  final document = preset.document ?? OxSkinDocument();
  final source = _map(document.extensions[_originKey]);
  final scope = source['scope'];
  final owner = _label(source['id'], '');
  final config = preset.config.copyWith(
    clearCustomWallpaperPath: true,
    wallpaperPreset: preset.config.wallpaperPreset == '相册自选' ? '纯色无图' : null,
    clearCustomFontPath: true,
    clearCustomCodeFontPath: true,
    extensions: const {},
  );
  final background = _map(document.shell['background'])..remove('image');
  if (background['mode'] == 'image') background['mode'] = 'solid';
  final shell = {...document.shell, 'background': background}
    ..remove('fontPath')
    ..remove('codeFontPath');
  final doc = OxSkinProjection.syncConfigToDocument(
    config,
    baseVariant: preset.baseVariant,
    id: preset.id,
    name: preset.name,
    baseDocument: document.copyWith(
      shell: shell,
      scopes: const {},
      instances: const {},
      terminal: const {},
      extensions: {
        if (const {'global', 'agent', 'dialog'}.contains(scope))
          _originKey: {'scope': scope, if (owner.isNotEmpty) 'id': owner},
        if (_missing(preset).isNotEmpty) _missingKey: _missing(preset).toList(),
      },
    ),
  );
  return preset.copyWith(config: config, document: doc);
}

const _preferenceKeys = {
  'mode': 'mode',
  'backgroundMode': 'background_mode',
  'backgroundArgb': 'background',
  'background2Argb': 'background2',
  'backgroundAlpha': 'background_alpha',
  'backgroundDim': 'background_dim',
  'backgroundBlur': 'background_blur',
  'amoled': 'amoled',
  'gradientIndex': 'gradient_index',
  'backgroundImage': 'background_image',
  'inBubbleArgb': 'in_bubble',
  'outBubbleArgb': 'out_bubble',
  'bubbleAlpha': 'bubble_alpha',
  'cornerRadius': 'corner_radius',
  'bubbleStyle': 'bubble_style',
  'borderArgb': 'border_color',
  'borderWidth': 'border_width',
  'textArgb': 'text_color',
  'fontScale': 'font_scale',
  'lineHeight': 'line_height',
  'fontPath': 'font_path',
  'codeFontPath': 'code_font_path',
};

_Json _snapshot(Map<String, Object?> raw, {bool preferences = false}) {
  final style = <String, dynamic>{};
  for (final entry in _preferenceKeys.entries) {
    final value = raw[preferences ? entry.value : entry.key];
    final accepted = switch (entry.key) {
      'amoled' => value is bool,
      'mode' => const {'native', 'custom'}.contains(value),
      'backgroundMode' => const {'solid', 'gradient', 'image'}.contains(value),
      'bubbleStyle' => const {'solid', 'frosted'}.contains(value),
      'backgroundImage' ||
      'fontPath' ||
      'codeFontPath' => value is String && value.isNotEmpty,
      'fontScale' || 'lineHeight' => value is num && value.isFinite,
      _ => value is int && value >= -0x80000000 && value <= 0xffffffff,
    };
    if (accepted) style[entry.key] = value;
  }
  return style;
}
