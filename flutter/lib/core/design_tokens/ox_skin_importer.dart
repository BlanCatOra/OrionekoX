import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'ox_skin_document.dart';

enum OxSkinMappingKind { exact, approx, unmapped }

@immutable
class OxSkinFieldMapping {
  const OxSkinFieldMapping({
    required this.source,
    required this.kind,
    this.target,
    this.note,
  });

  final String source;
  final String? target;
  final OxSkinMappingKind kind;
  final String? note;
}

enum OxSkinAssetKind { font, codeFont, wallpaper }

@immutable
class OxSkinAssetNotice {
  const OxSkinAssetNotice({
    required this.kind,
    required this.requested,
    required this.available,
    required this.fallbackUsed,
    required this.message,
  });

  final OxSkinAssetKind kind;
  final String requested;
  final bool available;
  final String fallbackUsed;
  final String message;
}

class OxSkinImportException implements Exception {
  const OxSkinImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

@immutable
class OxSkinImportResult {
  const OxSkinImportResult({
    required this.patch,
    required this.mappings,
    required this.assetNotices,
    required this.sourceFormat,
  });

  final OxSkinDocument patch;
  final List<OxSkinFieldMapping> mappings;
  final List<OxSkinAssetNotice> assetNotices;
  final String sourceFormat;

  int get exactCount =>
      mappings.where((m) => m.kind == OxSkinMappingKind.exact).length;

  int get approxCount =>
      mappings.where((m) => m.kind == OxSkinMappingKind.approx).length;

  int get unmappedCount =>
      mappings.where((m) => m.kind == OxSkinMappingKind.unmapped).length;

  List<OxSkinAssetNotice> get unavailableAssets =>
      assetNotices.where((a) => !a.available).toList(growable: false);

  bool get hasEffectiveStyleChanges =>
      patch.tokens.isNotEmpty ||
      patch.components.isNotEmpty ||
      patch.shell.isNotEmpty ||
      patch.terminal.isNotEmpty ||
      patch.scopes.isNotEmpty ||
      patch.instances.isNotEmpty;

  String get summaryMessage {
    final parts = <String>[];
    if (exactCount == 0 && approxCount == 0) {
      parts.add('未识别到可渲染的外观字段，原视觉保持不变');
    } else {
      parts.add('已映射 $exactCount 项');
      if (approxCount > 0) {
        parts.add('近似转换 $approxCount 项');
      }
    }
    if (unmappedCount > 0) {
      parts.add('保留未知扩展 $unmappedCount 项');
    }
    for (final notice in unavailableAssets) {
      parts.add(notice.message);
    }
    return parts.join('；');
  }
}

/// 字体与壁纸资源可用性校验工具。
abstract final class OxSkinAssetAuditor {
  static const int maxFontBytes = 8 * 1024 * 1024;
  static const int maxWallpaperBytes = 16 * 1024 * 1024;

  static const Set<String> bundledOrKnownUiFamilies = <String>{
    'System',
    'sans',
    'serif',
    'mono',
    'monospace',
    'IBM Plex Sans',
    'Cormorant Garamond',
    'Noto Sans SC',
    'Noto Serif SC',
  };

  static const Set<String> bundledOrKnownMonoFamilies = <String>{
    'IBM Plex Mono',
    'JetBrains Mono',
    'Fira Code',
    'monospace',
    'mono',
  };

  static const Set<String> builtinWallpaperPresets = <String>{
    '纸张纹理',
    '深色渐变',
    '浅灰纹理',
    '蓝色棱纹',
    '宣纸纹理',
    '深空极光',
    '墨韵云雾',
    '纯色无图',
    '纯色无背景',
    'warmPaper',
  };

  static OxSkinAssetNotice? checkUiFontFamily(String? family) {
    if (family == null || family.trim().isEmpty) return null;
    final trimmed = family.trim();
    if (bundledOrKnownUiFamilies.contains(trimmed)) return null;
    return OxSkinAssetNotice(
      kind: OxSkinAssetKind.font,
      requested: trimmed,
      available: false,
      fallbackUsed: 'IBM Plex Sans',
      message: '未内置界面字体「$trimmed」，回退至 IBM Plex Sans',
    );
  }

  static OxSkinAssetNotice? checkMonoFontFamily(String? family) {
    if (family == null || family.trim().isEmpty) return null;
    final trimmed = family.trim();
    if (bundledOrKnownMonoFamilies.contains(trimmed)) return null;
    return OxSkinAssetNotice(
      kind: OxSkinAssetKind.codeFont,
      requested: trimmed,
      available: false,
      fallbackUsed: 'IBM Plex Mono',
      message: '未内置代码字体「$trimmed」，回退至等宽回退链',
    );
  }

  static OxSkinAssetNotice checkFontFile(
    String rawPath, {
    bool isCodeFont = false,
  }) {
    final path = rawPath.trim();
    final kind = isCodeFont ? OxSkinAssetKind.codeFont : OxSkinAssetKind.font;
    final fallback = isCodeFont ? 'IBM Plex Mono' : 'IBM Plex Sans';
    final label = isCodeFont ? '代码字体文件' : '界面字体文件';
    if (path.isEmpty) {
      return OxSkinAssetNotice(
        kind: kind,
        requested: rawPath,
        available: false,
        fallbackUsed: fallback,
        message: '$label路径为空，回退至 $fallback',
      );
    }
    try {
      final file = File(path);
      if (!file.existsSync() ||
          file.statSync().type != FileSystemEntityType.file) {
        return OxSkinAssetNotice(
          kind: kind,
          requested: path,
          available: false,
          fallbackUsed: fallback,
          message: '$label不存在（$path），回退至 $fallback',
        );
      }
      final length = file.lengthSync();
      if (length < 12 || length > maxFontBytes) {
        return OxSkinAssetNotice(
          kind: kind,
          requested: path,
          available: false,
          fallbackUsed: fallback,
          message: '$label大小异常（$path），回退至 $fallback',
        );
      }
      final header = _readHeader(file, 12);
      if (!_looksLikeFont(header)) {
        return OxSkinAssetNotice(
          kind: kind,
          requested: path,
          available: false,
          fallbackUsed: fallback,
          message: '$label格式损坏或不受支持（$path），回退至 $fallback',
        );
      }
      return OxSkinAssetNotice(
        kind: kind,
        requested: path,
        available: true,
        fallbackUsed: fallback,
        message: '$label可用（$path）',
      );
    } catch (_) {
      return OxSkinAssetNotice(
        kind: kind,
        requested: path,
        available: false,
        fallbackUsed: fallback,
        message: '$label无法读取（$path），回退至 $fallback',
      );
    }
  }

  static OxSkinAssetNotice checkWallpaperFile(String rawPath) {
    final path = rawPath.trim();
    const fallback = '纯色无图';
    if (path.isEmpty) {
      return OxSkinAssetNotice(
        kind: OxSkinAssetKind.wallpaper,
        requested: rawPath,
        available: false,
        fallbackUsed: fallback,
        message: '壁纸路径为空，回退至纯色底色',
      );
    }
    try {
      final file = File(path);
      if (!file.existsSync() ||
          file.statSync().type != FileSystemEntityType.file) {
        return OxSkinAssetNotice(
          kind: OxSkinAssetKind.wallpaper,
          requested: path,
          available: false,
          fallbackUsed: fallback,
          message: '壁纸文件不存在（$path），回退至纯色底色',
        );
      }
      final length = file.lengthSync();
      if (length < 8 || length > maxWallpaperBytes) {
        return OxSkinAssetNotice(
          kind: OxSkinAssetKind.wallpaper,
          requested: path,
          available: false,
          fallbackUsed: fallback,
          message: '壁纸文件大小异常（$path），回退至纯色底色',
        );
      }
      final header = _readHeader(file, 12);
      if (!looksLikeWallpaper(header)) {
        return OxSkinAssetNotice(
          kind: OxSkinAssetKind.wallpaper,
          requested: path,
          available: false,
          fallbackUsed: fallback,
          message: '壁纸文件格式损坏或不受支持（$path），回退至纯色底色',
        );
      }
      return OxSkinAssetNotice(
        kind: OxSkinAssetKind.wallpaper,
        requested: path,
        available: true,
        fallbackUsed: fallback,
        message: '壁纸文件可用（$path）',
      );
    } catch (_) {
      return OxSkinAssetNotice(
        kind: OxSkinAssetKind.wallpaper,
        requested: path,
        available: false,
        fallbackUsed: fallback,
        message: '壁纸文件无法读取（$path），回退至纯色底色',
      );
    }
  }

  static OxSkinAssetNotice? checkWallpaperPreset(String? preset) {
    if (preset == null || preset.trim().isEmpty) return null;
    final trimmed = preset.trim();
    if (builtinWallpaperPresets.contains(trimmed) || trimmed == '相册自选') {
      return null;
    }
    return OxSkinAssetNotice(
      kind: OxSkinAssetKind.wallpaper,
      requested: trimmed,
      available: false,
      fallbackUsed: '纸张纹理',
      message: '未内置壁纸预设「$trimmed」，回退至纸张纹理',
    );
  }

  static List<int> _readHeader(File file, int count) {
    final raf = file.openSync(mode: FileMode.read);
    try {
      return raf.readSync(count);
    } finally {
      raf.closeSync();
    }
  }

  static bool _looksLikeFont(List<int> b) {
    if (b.length < 4) return false;
    // TrueType 0x00010000
    if (b[0] == 0x00 && b[1] == 0x01 && b[2] == 0x00 && b[3] == 0x00) {
      return true;
    }
    // OpenType CFF 'OTTO'
    if (b[0] == 0x4F && b[1] == 0x54 && b[2] == 0x54 && b[3] == 0x4F) {
      return true;
    }
    // Apple TrueType 'true'
    if (b[0] == 0x74 && b[1] == 0x72 && b[2] == 0x75 && b[3] == 0x65) {
      return true;
    }
    // TrueType Collection 'ttcf'
    if (b[0] == 0x74 && b[1] == 0x74 && b[2] == 0x63 && b[3] == 0x66) {
      return true;
    }
    return false;
  }

  static bool looksLikeWallpaper(List<int> bytes) =>
      wallpaperMime(bytes) != null;

  static String? wallpaperMime(List<int> b) {
    if (b.length < 4) return null;
    // PNG
    if (b.length >= 8 &&
        b[0] == 0x89 &&
        b[1] == 0x50 &&
        b[2] == 0x4E &&
        b[3] == 0x47) {
      return 'image/png';
    }
    // JPEG
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return 'image/jpeg';
    }
    // GIF
    if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x38) {
      return 'image/gif';
    }
    // WEBP: RIFF....WEBP
    if (b.length >= 12 &&
        b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x57 &&
        b[9] == 0x45 &&
        b[10] == 0x42 &&
        b[11] == 0x50) {
      return 'image/webp';
    }
    // BMP
    if (b[0] == 0x42 && b[1] == 0x4D) {
      return 'image/bmp';
    }
    return null;
  }
}

/// 皮肤导入解析器：支持 `oxskin/1`、原有个性化皮肤快照与扁平/点号外部主题配置。
abstract final class OxSkinImporter {
  static const _operit2PaletteRoles = <String, String>{
    'primary': 'accent',
    'surface': 'bg',
    'surfaceContainer': 'surface',
    'onSurface': 'text',
    'outline': 'border',
    'error': 'error',
  };
  static final _operit2Rgba = RegExp(r'^#[0-9a-fA-F]{8}$');

  static const Map<String, String> _legacyWallpaperPresetMap = <String, String>{
    'rain': '浅灰纹理',
    'snow_night': '深色渐变',
    'snow_light': '纸张纹理',
    'snow_crystal': '纸张纹理',
    'snow_drift': '纸张纹理',
  };

  /// 解析一段 JSON 文本，返回只读皮肤补丁、字段映射记录与资源可用性说明。
  /// 输入为空或非合法 JSON 对象时抛出 [OxSkinImportException]。
  static OxSkinImportResult importJson(
    String rawJson, {
    Brightness brightness = Brightness.light,
    OxSkinAssetNotice Function(String) checkWallpaper =
        OxSkinAssetAuditor.checkWallpaperFile,
  }) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      throw const OxSkinImportException('导入内容为空，未修改当前方案');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      throw const OxSkinImportException('JSON 语法损坏，无法解析主题配置');
    }

    if (decoded is! Map) {
      throw const OxSkinImportException('主题顶层结构必须是 JSON 对象');
    }

    final root = <String, dynamic>{
      for (final e in decoded.entries) e.key.toString(): e.value,
    };

    final schema = root['schema']?.toString() ?? '';
    if (schema.isNotEmpty) {
      if (schema == OxSkinDocument.schemaVersion) {
        return _importOxSkinV1(root, checkWallpaper);
      }
      if (schema.startsWith('oxskin/')) {
        throw OxSkinImportException('不支持的皮肤协议版本：$schema');
      }
    }

    final palette = root['palette'];
    if (schema.isEmpty &&
        palette is Map<String, dynamic> &&
        palette['light'] is Map<String, dynamic> &&
        palette['dark'] is Map<String, dynamic> &&
        const [
          'background',
          'surfaces',
          'chat',
          'input',
          'typography',
        ].every((key) => root[key] is Map<String, dynamic>)) {
      return _importOperit2Visual(root, palette, brightness, rawJson);
    }
    return _importExternalOrLegacy(root, checkWallpaper);
  }

  static OxSkinImportResult _importOperit2Visual(
    Map<String, dynamic> root,
    Map<String, dynamic> palette,
    Brightness brightness,
    String rawJson,
  ) {
    final mode = brightness.name;
    final selected = palette[mode] as Map<String, dynamic>;
    final background = root['background'] as Map<String, dynamic>;
    final wallpaper = background['asset'];
    final colors = <String, dynamic>{};
    final mappings = <OxSkinFieldMapping>[
      for (final key in root.keys.where((key) => key != 'palette'))
        OxSkinFieldMapping(source: key, kind: OxSkinMappingKind.unmapped),
      for (final key in palette.keys.where((key) => key != mode))
        OxSkinFieldMapping(
          source: 'palette.$key',
          kind: OxSkinMappingKind.unmapped,
        ),
    ];
    for (final entry in selected.entries) {
      final source = 'palette.$mode.${entry.key}';
      final target = _operit2PaletteRoles[entry.key];
      final rgba = entry.value;
      if (target == null || rgba is! String || !_operit2Rgba.hasMatch(rgba)) {
        mappings.add(
          OxSkinFieldMapping(source: source, kind: OxSkinMappingKind.unmapped),
        );
        continue;
      }
      colors[target] = '#${rgba.substring(7)}${rgba.substring(1, 7)}'
          .toUpperCase();
      mappings.add(
        OxSkinFieldMapping(
          source: source,
          target: 'tokens.color.$target',
          kind: OxSkinMappingKind.exact,
        ),
      );
    }
    return OxSkinImportResult(
      patch: OxSkinDocument(
        tokens: {if (colors.isNotEmpty) 'color': colors},
        // 原文保留另一模式、包内资源引用和显式 null，供导出后读取。
        extensions: {'operit2VisualJson': rawJson},
      ),
      mappings: List.unmodifiable(mappings),
      assetNotices: [
        if (wallpaper is String && wallpaper.trim().isNotEmpty)
          OxSkinAssetNotice(
            kind: OxSkinAssetKind.wallpaper,
            requested: wallpaper,
            available: false,
            fallbackUsed: '当前壁纸',
            message: '已保留壁纸文件名，可在壁纸设置中选择图片',
          ),
      ],
      sourceFormat: 'operit2_visual_v1',
    );
  }

  /// 将导入补丁深合并到基准皮肤文档上，生成新的完整文档。
  static OxSkinDocument applyPatch(OxSkinDocument base, OxSkinDocument patch) {
    final merged = OxSkinMerger.merge(base.toJson(), patch.toJson());
    return OxSkinDocument.fromJson(merged);
  }

  static OxSkinImportResult _importOxSkinV1(
    Map<String, dynamic> root,
    OxSkinAssetNotice Function(String) checkWallpaper,
  ) {
    final mappings = <OxSkinFieldMapping>[];
    final extraExtensions = <String, dynamic>{};

    for (final key in root.keys) {
      if (OxSkinDocument.canonicalTopKeys.contains(key)) {
        mappings.add(
          OxSkinFieldMapping(
            source: key,
            target: key,
            kind: OxSkinMappingKind.exact,
          ),
        );
      } else {
        extraExtensions[key] = root[key];
        mappings.add(
          OxSkinFieldMapping(
            source: key,
            kind: OxSkinMappingKind.unmapped,
            note: '非标准顶层字段，已存入 extensions',
          ),
        );
      }
    }

    var doc = OxSkinDocument.fromJson(root);
    if (extraExtensions.isNotEmpty) {
      doc = doc.copyWith(
        extensions: OxSkinMerger.merge(doc.extensions, extraExtensions),
      );
    }

    final notices = _auditDocumentAssets(doc, checkWallpaper);
    doc = _sanitizeUnavailableAssetsInDocument(doc, notices);

    return OxSkinImportResult(
      patch: doc,
      mappings: List<OxSkinFieldMapping>.unmodifiable(mappings),
      assetNotices: List<OxSkinAssetNotice>.unmodifiable(notices),
      sourceFormat: OxSkinDocument.schemaVersion,
    );
  }

  static OxSkinImportResult _importExternalOrLegacy(
    Map<String, dynamic> rawRoot,
    OxSkinAssetNotice Function(String) checkWallpaper,
  ) {
    final outerExtensions = <String, dynamic>{};
    var source = Map<String, dynamic>.from(rawRoot);
    var sourceFormat = 'competitor';

    // 识别原有导出的包装结构（values / orionekoGlobalTheme / orionekoTheme）。
    for (final wrapperKey in const <String>[
      'orionekoGlobalTheme',
      'orionekoTheme',
      'values',
    ]) {
      final wrapped = rawRoot[wrapperKey];
      if (wrapped is Map) {
        final inner = <String, dynamic>{
          for (final e in wrapped.entries) e.key.toString(): e.value,
        };
        if (rawRoot['name'] is String && !inner.containsKey('name')) {
          inner['name'] = rawRoot['name'];
        }
        for (final entry in rawRoot.entries) {
          if (entry.key != wrapperKey &&
              !(wrapperKey == 'values' && entry.key == 'name')) {
            outerExtensions[entry.key] = entry.value;
          }
        }
        source = inner;
        sourceFormat = 'ox_legacy';
        break;
      }
    }

    if (sourceFormat == 'competitor') {
      if (_hasAnyKey(source, const <String>[
        'accentHex',
        'surfaceHex',
        'spacingScale',
        'customSpacingScale',
        'uiFont',
        'monoFont',
        'wallpaperPageOverride',
        'glassTier',
        'shader',
      ])) {
        sourceFormat = 'ox_appearance';
      } else if (_hasAnyKey(source, const <String>[
        'backgroundArgb',
        'inBubbleArgb',
        'outBubbleArgb',
        'cornerRadius',
        'bone',
        'paper',
        'signal',
        'primaryColorArgb',
      ])) {
        sourceFormat = 'ox_legacy';
      }
    }

    final consumed = <String>{};
    final mappings = <OxSkinFieldMapping>[];
    final extensions = <String, dynamic>{...outerExtensions};
    for (final entry in outerExtensions.entries) {
      mappings.add(
        OxSkinFieldMapping(
          source: entry.key,
          kind: OxSkinMappingKind.unmapped,
          note: '外层扩展字段，已保留至 extensions',
        ),
      );
    }

    final meta = <String, dynamic>{
      'id': 'imported',
      'name': '导入的外观方案',
      'author': 'import',
    };
    final colors = <String, dynamic>{};
    final typeBody = <String, dynamic>{};
    final typeCode = <String, dynamic>{};
    final space = <String, dynamic>{};
    final radius = <String, dynamic>{};
    final motion = <String, dynamic>{};
    final material = <String, dynamic>{};
    final components = <String, dynamic>{};
    final shell = <String, dynamic>{};
    final shellBg = <String, dynamic>{};
    final shellNav = <String, dynamic>{};
    final terminal = <String, dynamic>{};
    final notices = <OxSkinAssetNotice>[];

    // 1. 元信息与基础变体
    _consumeString(source, consumed, mappings, const <String>['id'], (k, v) {
      meta['id'] = v;
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'meta.id',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>['name', 'title'],
      (k, v) {
        meta['name'] = v;
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'meta.name',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeString(source, consumed, mappings, const <String>['baseVariant'], (
      k,
      v,
    ) {
      meta['baseVariant'] = v;
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'meta.baseVariant',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>['mode', 'theme_mode'],
      (k, v) {
        final lower = v.toLowerCase();
        if (lower == 'dark' || lower == 'light') {
          meta['mode'] = lower;
          if (k == 'theme_mode') {
            colors.putIfAbsent(
              'bg',
              () => lower == 'dark' ? '#FF101114' : '#FFF3F1F7',
            );
          }
        } else {
          meta['legacyMode'] = v;
        }
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'meta.mode',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );

    _consumeBool(
      source,
      consumed,
      const <String>['amoled', 'amoledMode', 'amoled_mode'],
      (k, v) {
        shellBg['amoled'] = v;
        if (v) {
          meta['mode'] = 'dark';
          colors['bg'] = '#FF000000';
        }
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'shell.background.amoled',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );

    // 2. 颜色映射（原有个性化配置 + 外部扁平/点号/快照键）
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>[
        'canvasHex',
        'backgroundArgb',
        'backgroundColorArgb',
        'background',
        'bg',
        'theme.background',
        'background_color',
        'chat_background',
        'chatBackground',
        'backgroundColor',
        'bone',
      ],
      'bg',
      '背景色',
    );
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>[
        'canvasSecondaryHex',
        'background2Argb',
        'backgroundGradientArgb',
        'background_gradient',
        'gradient_color',
      ],
      'bgSecondary',
      '渐变次色',
    );
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>['surfaceHex', 'surface', 'theme.surface', 'paper'],
      'surface',
      '表面底色',
    );
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>['menuPaper'],
      'surfaceRaised',
      '抬升表面色',
    );
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>[
        'inkHex',
        'textArgb',
        'textColorArgb',
        'text_color',
        'textColor',
        'textArgbLight',
        'textArgbDark',
        'onSurface',
        'ink',
        'bubble_ai_text_color',
        'bubble_user_text_color',
      ],
      'text',
      '正文色',
    );
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>['muted'],
      'textSecondary',
      '次级文字色',
    );
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>[
        'accentHex',
        'accent',
        'primary',
        'theme.primary',
        'primaryColorArgb',
        'primary_color_argb',
        'primaryColor',
        'signal',
        'custom_primary_color',
      ],
      'accent',
      '强调色',
    );
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>[
        'tertiaryColorArgb',
        'tertiary_color_argb',
        'tertiaryColor',
      ],
      'accentSoft',
      '辅助强调色',
    );
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>[
        'bubbleInHex',
        'inBubbleArgb',
        'incomingBubbleArgb',
        'inBubbleColorArgb',
        'bubbleInArgb',
        'in_bubble',
        'incoming_bubble',
        'incomingBubble',
        'inBubbleColor',
        'bubble_in',
        'bubble_ai',
        'bubble_ai_bubble_color',
        'bubble_ai_color',
        'secondaryColorArgb',
        'secondary_color_argb',
      ],
      'bubbleIn',
      '入向气泡与阅读面色',
    );
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>[
        'bubbleOutHex',
        'outBubbleArgb',
        'outgoingBubbleArgb',
        'outBubbleColorArgb',
        'bubbleOutArgb',
        'out_bubble',
        'outgoing_bubble',
        'outgoingBubble',
        'outBubbleColor',
        'bubble_out',
        'bubble_user',
        'bubble_user_bubble_color',
        'bubble_user_color',
      ],
      'bubbleOut',
      '出向气泡色',
    );
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>[
        'borderHex',
        'borderArgb',
        'borderColorArgb',
        'border_color',
        'borderColor',
        'borderArgbLight',
        'borderArgbDark',
        'custom_secondary_color',
      ],
      'border',
      '描边色',
    );
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>['clay'],
      'warning',
      '警告色',
    );
    _mapColorGroup(
      source,
      consumed,
      colors,
      extensions,
      mappings,
      const <String>['coral'],
      'error',
      '错误色',
    );

    // 3. 排版与字体
    _consumeDouble(
      source,
      consumed,
      const <String>[
        'fontScale',
        'font_scale',
        'fontSizeScale',
        'font_size',
        'message_font_scale',
      ],
      (k, v) {
        final scale = v > 4.0 ? (v / 15.0).clamp(0.8, 1.5) : v.clamp(0.8, 1.5);
        typeBody['scale'] = scale;
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'tokens.type.body.scale',
            kind: v > 4.0 ? OxSkinMappingKind.approx : OxSkinMappingKind.exact,
            note: v > 4.0 ? '字号绝对值已折算为缩放倍率' : null,
          ),
        );
      },
    );
    _consumeDouble(source, consumed, const <String>['bodySize'], (k, v) {
      final clamped = v.clamp(11.0, 24.0);
      typeBody['size'] = clamped;
      typeBody['scale'] = (clamped / 15.0).clamp(0.8, 1.5);
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'tokens.type.body.size',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeDouble(
      source,
      consumed,
      const <String>[
        'lineHeight',
        'line_height',
        'lineSpacing',
        'line_spacing',
      ],
      (k, v) {
        typeBody['lineHeight'] = v.clamp(0.8, 2.2);
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'tokens.type.body.lineHeight',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeDouble(
      source,
      consumed,
      const <String>['fontWeight', 'fontWeightValue'],
      (k, v) {
        typeBody['weight'] = v.round().clamp(300, 700);
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'tokens.type.body.weight',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>['uiFont', 'uiFontFamily'],
      (k, v) {
        final notice = OxSkinAssetAuditor.checkUiFontFamily(v);
        if (notice != null) {
          notices.add(notice);
          extensions[k] = v;
          extensions['unavailableUiFont'] = v;
          typeBody['family'] = notice.fallbackUsed;
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'tokens.type.body.family',
              kind: OxSkinMappingKind.approx,
              note: notice.message,
            ),
          );
        } else {
          typeBody['family'] = v;
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'tokens.type.body.family',
              kind: OxSkinMappingKind.exact,
            ),
          );
        }
      },
    );
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>['monoFont', 'monoFontFamily'],
      (k, v) {
        final notice = OxSkinAssetAuditor.checkMonoFontFamily(v);
        if (notice != null) {
          notices.add(notice);
          extensions[k] = v;
          extensions['unavailableMonoFont'] = v;
          typeCode['family'] = notice.fallbackUsed;
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'tokens.type.code.family',
              kind: OxSkinMappingKind.approx,
              note: notice.message,
            ),
          );
        } else {
          typeCode['family'] = v;
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'tokens.type.code.family',
              kind: OxSkinMappingKind.exact,
            ),
          );
        }
      },
    );
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>['fontPath', 'font_path', 'customFontPath'],
      (k, v) {
        final notice = OxSkinAssetAuditor.checkFontFile(v, isCodeFont: false);
        notices.add(notice);
        if (notice.available) {
          shell['fontPath'] = v;
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'shell.fontPath',
              kind: OxSkinMappingKind.exact,
            ),
          );
        } else {
          extensions[k] = v;
          extensions['unavailableFontPath'] = v;
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'shell.fontPath',
              kind: OxSkinMappingKind.approx,
              note: notice.message,
            ),
          );
        }
      },
    );
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>['codeFontPath', 'code_font_path', 'customCodeFontPath'],
      (k, v) {
        final notice = OxSkinAssetAuditor.checkFontFile(v, isCodeFont: true);
        notices.add(notice);
        if (notice.available) {
          shell['codeFontPath'] = v;
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'shell.codeFontPath',
              kind: OxSkinMappingKind.exact,
            ),
          );
        } else {
          extensions[k] = v;
          extensions['unavailableCodeFontPath'] = v;
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'shell.codeFontPath',
              kind: OxSkinMappingKind.approx,
              note: notice.message,
            ),
          );
        }
      },
    );

    // 4. 圆角、间距与边框几何
    _consumeDouble(
      source,
      consumed,
      const <String>[
        'radius',
        'customRadius',
        'cornerRadius',
        'bubbleCornerRadius',
        'corner_radius',
        'bubble_radius',
      ],
      (k, v) {
        final r = v.clamp(0.0, 32.0);
        radius['lg'] = <String, dynamic>{'value': r, 'unit': 'dp'};
        radius['md'] = <String, dynamic>{
          'value': (r * 0.78).clamp(0.0, 24.0),
          'unit': 'dp',
        };
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'tokens.radius.lg',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeDouble(source, consumed, const <String>['radiusScale'], (k, v) {
      final r = (12.0 * v).clamp(0.0, 32.0);
      radius.putIfAbsent(
        'lg',
        () => <String, dynamic>{'value': r, 'unit': 'dp'},
      );
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'tokens.radius.lg',
          kind: OxSkinMappingKind.approx,
          note: '圆角缩放比例已换算为 dp',
        ),
      );
    });
    _consumeDouble(
      source,
      consumed,
      const <String>['spacingScale', 'customSpacingScale'],
      (k, v) {
        space['scale'] = v.clamp(0.7, 1.5);
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'tokens.space.scale',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeString(source, consumed, mappings, const <String>['density'], (
      k,
      v,
    ) {
      shell['density'] = v;
      final mappedScale = switch (v.toLowerCase()) {
        'compact' => 0.88,
        'comfortable' || 'spacious' => 1.15,
        _ => 1.0,
      };
      space.putIfAbsent('scale', () => mappedScale);
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'shell.density',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeDouble(
      source,
      consumed,
      const <String>['borderWidth', 'border_width'],
      (k, v) {
        final bw = v.clamp(0.0, 4.0);
        components['card'] = <String, dynamic>{
          ...(components['card'] as Map<String, dynamic>? ??
              const <String, dynamic>{}),
          'borderWidth': bw,
        };
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'components.card.borderWidth',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );

    // 5. 壁纸、遮罩、模糊与背景强度
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>['wallpaper', 'wallpaperPreset'],
      (k, v) {
        final legacyMapped = _legacyWallpaperPresetMap[v];
        if (legacyMapped != null) {
          shellBg['preset'] = legacyMapped;
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'shell.background.preset',
              kind: OxSkinMappingKind.approx,
              note: '旧版壁纸标识已映射为 $legacyMapped',
            ),
          );
          return;
        }
        final notice = OxSkinAssetAuditor.checkWallpaperPreset(v);
        if (notice != null) {
          notices.add(notice);
          extensions[k] = v;
          shellBg['preset'] = notice.fallbackUsed;
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'shell.background.preset',
              kind: OxSkinMappingKind.approx,
              note: notice.message,
            ),
          );
        } else {
          shellBg['preset'] = v;
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'shell.background.preset',
              kind: OxSkinMappingKind.exact,
            ),
          );
        }
      },
    );
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>[
        'customWallpaperPath',
        'backgroundImage',
        'background_image',
      ],
      (k, v) {
        final notice = checkWallpaper(v);
        notices.add(notice);
        if (notice.available) {
          shellBg['image'] = v;
          shellBg['mode'] = 'image';
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'shell.background.image',
              kind: OxSkinMappingKind.exact,
            ),
          );
        } else {
          extensions[k] = v;
          extensions['unavailableWallpaperImage'] = v;
          shellBg.putIfAbsent('preset', () => notice.fallbackUsed);
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'shell.background.image',
              kind: OxSkinMappingKind.approx,
              note: notice.message,
            ),
          );
        }
      },
    );
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>['backgroundMode', 'background_mode'],
      (k, v) {
        shellBg['mode'] = v;
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'shell.background.mode',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeDouble(
      source,
      consumed,
      const <String>['gradientIndex', 'gradient_index'],
      (k, v) {
        shellBg['gradientIndex'] = v.round().clamp(0, 2);
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'shell.background.gradientIndex',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>['crop', 'wallpaperCrop'],
      (k, v) {
        shellBg['crop'] = v;
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'shell.background.crop',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>['wallpaperPageOverride'],
      (k, v) {
        shellBg['pageOverride'] = v;
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'shell.background.pageOverride',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeDouble(
      source,
      consumed,
      const <String>[
        'wallpaperBlur',
        'blur',
        'blurSigma',
        'blur_sigma',
        'background_blur_radius',
      ],
      (k, v) {
        shellBg['blur'] = v.clamp(0.0, 40.0);
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'shell.background.blur',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeDouble(
      source,
      consumed,
      const <String>['backgroundBlur', 'background_blur'],
      (k, v) {
        if (v <= 3.0 && v == v.roundToDouble()) {
          final px = switch (v.round()) {
            0 => 0.0,
            1 => 8.0,
            2 => 16.0,
            _ => 28.0,
          };
          shellBg.putIfAbsent('blur', () => px);
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'shell.background.blur',
              kind: OxSkinMappingKind.approx,
              note: '旧版三级模糊档位已映射为模糊半径',
            ),
          );
        } else {
          shellBg.putIfAbsent('blur', () => v.clamp(0.0, 40.0));
          mappings.add(
            OxSkinFieldMapping(
              source: k,
              target: 'shell.background.blur',
              kind: OxSkinMappingKind.exact,
            ),
          );
        }
      },
    );
    _consumeBool(source, consumed, const <String>['use_background_blur'], (
      k,
      v,
    ) {
      if (v) {
        shellBg.putIfAbsent('blur', () => 12.0);
      }
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'shell.background.blur',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeDouble(source, consumed, const <String>['wallpaperDim'], (k, v) {
      shellBg['dim'] = v.clamp(0.0, 1.0);
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'shell.background.dim',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeDouble(
      source,
      consumed,
      const <String>['backgroundDim', 'background_dim', 'dim'],
      (k, v) {
        final rawObj = source[k];
        final isNormalized = v <= 1.0 && rawObj is double;
        final dim = isNormalized
            ? v.clamp(0.0, 1.0)
            : (v / 255.0).clamp(0.0, 0.9);
        shellBg.putIfAbsent('dim', () => dim);
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'shell.background.dim',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeDouble(
      source,
      consumed,
      const <String>['backgroundIntensity', 'background_image_opacity'],
      (k, v) {
        shellBg['intensity'] = v.clamp(0.0, 1.0);
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'shell.background.intensity',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeDouble(
      source,
      consumed,
      const <String>['backgroundAlpha', 'background_alpha'],
      (k, v) {
        final intensity = v <= 1.0 && source[k] is double
            ? v.clamp(0.0, 1.0)
            : (v / 255.0).clamp(0.0, 1.0);
        shellBg.putIfAbsent('intensity', () => intensity);
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'shell.background.intensity',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );

    // 6. 气泡透明度、材质与着色器配置
    _consumeDouble(
      source,
      consumed,
      const <String>[
        'bubbleAlpha',
        'bubble_alpha',
        'bubble_opacity',
        'bubbleOpacity',
        'opacity',
      ],
      (k, v) {
        final alpha = v <= 1.0
            ? v.clamp(0.15, 1.0)
            : (v / 255.0).clamp(0.15, 1.0);
        components['bubble'] = <String, dynamic>{
          ...(components['bubble'] as Map<String, dynamic>? ??
              const <String, dynamic>{}),
          'alpha': alpha,
        };
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'components.bubble.alpha',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>['bubbleStyle', 'bubble_style'],
      (k, v) {
        components['bubble'] = <String, dynamic>{
          ...(components['bubble'] as Map<String, dynamic>? ??
              const <String, dynamic>{}),
          'style': v,
        };
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'components.bubble.style',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    for (final glassKey in const <String>[
      'bubble_ai_bubble_liquid_glass',
      'bubble_ai_bubble_water_glass',
      'bubble_user_bubble_liquid_glass',
      'bubble_user_bubble_water_glass',
    ]) {
      if (source.containsKey(glassKey) && source[glassKey] is bool) {
        consumed.add(glassKey);
        if (source[glassKey] == true) {
          components['bubble'] = <String, dynamic>{
            ...(components['bubble'] as Map<String, dynamic>? ??
                const <String, dynamic>{}),
            'style': 'frosted',
          };
          material['frosted'] = true;
        }
        mappings.add(
          OxSkinFieldMapping(
            source: glassKey,
            target: 'components.bubble.style',
            kind: OxSkinMappingKind.approx,
            note: '外部气泡玻璃标记映射为半透明表面偏好',
          ),
        );
      }
    }
    _consumeString(source, consumed, mappings, const <String>['glassTier'], (
      k,
      v,
    ) {
      material['glassTier'] = v;
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'tokens.material.glassTier',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeDouble(source, consumed, const <String>['glassStrength'], (k, v) {
      material['glassStrength'] = v.clamp(0.0, 1.0);
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'tokens.material.glassStrength',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeString(
      source,
      consumed,
      mappings,
      const <String>['shader', 'shaderMaterial'],
      (k, v) {
        material['shader'] = v;
        mappings.add(
          OxSkinFieldMapping(
            source: k,
            target: 'tokens.material.shader',
            kind: OxSkinMappingKind.exact,
          ),
        );
      },
    );
    _consumeDouble(source, consumed, const <String>['shaderLoopSpeed'], (k, v) {
      material['shaderLoopSpeed'] = v.clamp(0.0, 4.0);
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'tokens.material.shaderLoopSpeed',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });

    // 7. 动效、外壳导航与终端配置
    _consumeBool(source, consumed, const <String>['motionEnabled'], (k, v) {
      motion['enabled'] = v;
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'tokens.motion.enabled',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeBool(source, consumed, const <String>['reduceMotion'], (k, v) {
      motion['reduceMotion'] = v;
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'tokens.motion.reduceMotion',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeDouble(source, consumed, const <String>['motionScale'], (k, v) {
      motion['scale'] = v.clamp(0.5, 2.0);
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'tokens.motion.scale',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeDouble(source, consumed, const <String>['duration'], (k, v) {
      motion['duration'] = <String, dynamic>{
        'base': <String, dynamic>{'ms': v.round().clamp(0, 1200)},
      };
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'tokens.motion.duration.base.ms',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeDouble(source, consumed, const <String>['easing'], (k, v) {
      motion['easing'] = v.clamp(0.0, 1.0);
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'tokens.motion.easing',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeString(source, consumed, mappings, const <String>['navStyle'], (
      k,
      v,
    ) {
      shellNav['form'] = v;
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'shell.nav.form',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeString(source, consumed, mappings, const <String>['navMaterial'], (
      k,
      v,
    ) {
      shellNav['material'] = v;
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'shell.nav.material',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeString(source, consumed, mappings, const <String>['dockPosition'], (
      k,
      v,
    ) {
      shellNav['position'] = v;
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'shell.nav.position',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeBool(source, consumed, const <String>['showRail'], (k, v) {
      shellNav['visible'] = v;
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'shell.nav.visible',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeString(source, consumed, mappings, const <String>['termTheme'], (
      k,
      v,
    ) {
      terminal['palette'] = v;
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'terminal.palette',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeDouble(source, consumed, const <String>['termScale'], (k, v) {
      terminal['fontSize'] = (14.0 * v).round().clamp(10, 24);
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'terminal.fontSize',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });
    _consumeBool(source, consumed, const <String>['termQuickKeys'], (k, v) {
      terminal['quickKeys'] = <String, dynamic>{'visible': v};
      mappings.add(
        OxSkinFieldMapping(
          source: k,
          target: 'terminal.quickKeys.visible',
          kind: OxSkinMappingKind.exact,
        ),
      );
    });

    // 8. 已带有的 extensions 字典直接合并保留
    if (source['extensions'] is Map) {
      consumed.add('extensions');
      final rawExt = source['extensions'] as Map;
      for (final e in rawExt.entries) {
        extensions[e.key.toString()] = e.value;
      }
      mappings.add(
        const OxSkinFieldMapping(
          source: 'extensions',
          target: 'extensions',
          kind: OxSkinMappingKind.exact,
        ),
      );
    }

    // 9. 其余未知字段与不支持的嵌套对象全部保留进 extensions
    for (final entry in source.entries) {
      if (consumed.contains(entry.key)) continue;
      extensions[entry.key] = entry.value;
      mappings.add(
        OxSkinFieldMapping(
          source: entry.key,
          kind: OxSkinMappingKind.unmapped,
          note: entry.value is Map
              ? '嵌套未知对象未参与渲染，已原样保留在 extensions'
              : '未映射扩展字段，已原样保留在 extensions',
        ),
      );
    }

    final tokens = <String, dynamic>{
      if (colors.isNotEmpty) 'color': colors,
      if (typeBody.isNotEmpty || typeCode.isNotEmpty)
        'type': <String, dynamic>{
          if (typeBody.isNotEmpty) 'body': typeBody,
          if (typeCode.isNotEmpty) 'code': typeCode,
        },
      if (space.isNotEmpty) 'space': space,
      if (radius.isNotEmpty) 'radius': radius,
      if (motion.isNotEmpty) 'motion': motion,
      if (material.isNotEmpty) 'material': material,
    };
    if (shellBg.isNotEmpty) shell['background'] = shellBg;
    if (shellNav.isNotEmpty) shell['nav'] = shellNav;

    final doc = OxSkinDocument(
      schema: OxSkinDocument.schemaVersion,
      target: OxSkinDocument.targetOxui,
      meta: meta,
      tokens: tokens,
      components: components,
      shell: shell,
      terminal: terminal,
      extensions: extensions,
    );

    return OxSkinImportResult(
      patch: doc,
      mappings: List<OxSkinFieldMapping>.unmodifiable(mappings),
      assetNotices: List<OxSkinAssetNotice>.unmodifiable(notices),
      sourceFormat: sourceFormat,
    );
  }

  static List<OxSkinAssetNotice> _auditDocumentAssets(
    OxSkinDocument doc,
    OxSkinAssetNotice Function(String) checkWallpaper,
  ) {
    final notices = <OxSkinAssetNotice>[];
    final typeMap = doc.tokens['type'];
    if (typeMap is Map) {
      final body = typeMap['body'];
      if (body is Map && body['family'] is String) {
        final n = OxSkinAssetAuditor.checkUiFontFamily(
          body['family'] as String,
        );
        if (n != null) notices.add(n);
      }
      final code = typeMap['code'];
      if (code is Map && code['family'] is String) {
        final n = OxSkinAssetAuditor.checkMonoFontFamily(
          code['family'] as String,
        );
        if (n != null) notices.add(n);
      }
    }
    final fontPath = doc.shell['fontPath'];
    if (fontPath is String && fontPath.trim().isNotEmpty) {
      notices.add(
        OxSkinAssetAuditor.checkFontFile(fontPath, isCodeFont: false),
      );
    }
    final codeFontPath = doc.shell['codeFontPath'];
    if (codeFontPath is String && codeFontPath.trim().isNotEmpty) {
      notices.add(
        OxSkinAssetAuditor.checkFontFile(codeFontPath, isCodeFont: true),
      );
    }
    final bg = doc.shell['background'];
    if (bg is Map) {
      final img = bg['image'];
      if (img is String && img.trim().isNotEmpty) {
        notices.add(checkWallpaper(img));
      }
      final preset = bg['preset'];
      if (preset is String && preset.trim().isNotEmpty) {
        final mapped = _legacyWallpaperPresetMap[preset.trim()];
        if (mapped == null) {
          final n = OxSkinAssetAuditor.checkWallpaperPreset(preset);
          if (n != null) notices.add(n);
        }
      }
    }
    return notices;
  }

  static OxSkinDocument _sanitizeUnavailableAssetsInDocument(
    OxSkinDocument doc,
    List<OxSkinAssetNotice> notices,
  ) {
    if (notices.every((n) => n.available)) return doc;
    final tokens = OxSkinMerger.deepCopyMap(doc.tokens);
    final shell = OxSkinMerger.deepCopyMap(doc.shell);
    final ext = OxSkinMerger.deepCopyMap(doc.extensions);

    for (final notice in notices) {
      if (notice.available) continue;
      switch (notice.kind) {
        case OxSkinAssetKind.font:
          if (shell['fontPath']?.toString() == notice.requested) {
            ext.putIfAbsent('unavailableFontPath', () => notice.requested);
            shell.remove('fontPath');
          } else {
            final typeMap = tokens['type'];
            if (typeMap is Map && typeMap['body'] is Map) {
              ext.putIfAbsent('unavailableUiFont', () => notice.requested);
              (typeMap['body'] as Map)['family'] = notice.fallbackUsed;
            }
          }
        case OxSkinAssetKind.codeFont:
          if (shell['codeFontPath']?.toString() == notice.requested) {
            ext.putIfAbsent('unavailableCodeFontPath', () => notice.requested);
            shell.remove('codeFontPath');
          } else {
            final typeMap = tokens['type'];
            if (typeMap is Map && typeMap['code'] is Map) {
              ext.putIfAbsent('unavailableMonoFont', () => notice.requested);
              (typeMap['code'] as Map)['family'] = notice.fallbackUsed;
            }
          }
        case OxSkinAssetKind.wallpaper:
          final bg = shell['background'];
          if (bg is Map) {
            if (bg['image']?.toString() == notice.requested) {
              ext.putIfAbsent(
                'unavailableWallpaperImage',
                () => notice.requested,
              );
              bg.remove('image');
              if (bg['mode'] == 'image') bg['mode'] = 'solid';
              bg.putIfAbsent('preset', () => notice.fallbackUsed);
            } else if (bg['preset']?.toString() == notice.requested) {
              ext.putIfAbsent(
                'unavailableWallpaperPreset',
                () => notice.requested,
              );
              bg['preset'] = notice.fallbackUsed;
            }
          }
      }
    }

    return doc.copyWith(tokens: tokens, shell: shell, extensions: ext);
  }

  static bool _hasAnyKey(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      if (map.containsKey(k)) return true;
    }
    return false;
  }

  static void _mapColorGroup(
    Map<String, dynamic> source,
    Set<String> consumed,
    Map<String, dynamic> colors,
    Map<String, dynamic> extensions,
    List<OxSkinFieldMapping> mappings,
    List<String> candidateKeys,
    String dstKey,
    String label,
  ) {
    for (final key in candidateKeys) {
      if (!source.containsKey(key)) continue;
      final raw = source[key];
      if (raw == null) continue;
      consumed.add(key);

      // 整型颜色值为 0 在旧版快照中代表「未设置，走自动对比度或默认」，跳过覆盖。
      if (raw is num && raw.toInt() == 0) {
        mappings.add(
          OxSkinFieldMapping(
            source: key,
            target: 'tokens.color.$dstKey',
            kind: OxSkinMappingKind.exact,
            note: '$label未设置（0），保持继承',
          ),
        );
        continue;
      }

      final parsed = OxColorParser.tryParse(raw);
      if (parsed != null) {
        colors.putIfAbsent(
          dstKey,
          () => OxColorParser.toHexArgb(parsed.toARGB32()),
        );
        mappings.add(
          OxSkinFieldMapping(
            source: key,
            target: 'tokens.color.$dstKey',
            kind: OxSkinMappingKind.exact,
            note: label,
          ),
        );
      } else {
        extensions[key] = raw;
        mappings.add(
          OxSkinFieldMapping(
            source: key,
            target: 'tokens.color.$dstKey',
            kind: OxSkinMappingKind.approx,
            note: '$label格式非标准颜色字面量，已保留原始值至 extensions',
          ),
        );
      }
    }
  }

  static void _consumeString(
    Map<String, dynamic> source,
    Set<String> consumed,
    List<OxSkinFieldMapping> mappings,
    List<String> keys,
    void Function(String key, String value) onMatched,
  ) {
    var applied = false;
    for (final key in keys) {
      if (!source.containsKey(key)) continue;
      final raw = source[key];
      if (raw is! String) continue;
      consumed.add(key);
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      if (!applied) {
        applied = true;
        onMatched(key, trimmed);
      } else {
        mappings.add(
          OxSkinFieldMapping(
            source: key,
            kind: OxSkinMappingKind.exact,
            note: '同名候选键已合并',
          ),
        );
      }
    }
  }

  static void _consumeDouble(
    Map<String, dynamic> source,
    Set<String> consumed,
    List<String> keys,
    void Function(String key, double value) onMatched,
  ) {
    var applied = false;
    for (final key in keys) {
      if (!source.containsKey(key)) continue;
      final raw = source[key];
      double? parsed;
      if (raw is num) {
        parsed = raw.toDouble();
      } else if (raw is String) {
        parsed = double.tryParse(raw.trim());
      }
      if (parsed == null || parsed.isNaN || parsed.isInfinite) continue;
      consumed.add(key);
      if (!applied) {
        applied = true;
        onMatched(key, parsed);
      }
    }
  }

  static void _consumeBool(
    Map<String, dynamic> source,
    Set<String> consumed,
    List<String> keys,
    void Function(String key, bool value) onMatched,
  ) {
    var applied = false;
    for (final key in keys) {
      if (!source.containsKey(key)) continue;
      final raw = source[key];
      bool? parsed;
      if (raw is bool) {
        parsed = raw;
      } else if (raw is num) {
        parsed = raw != 0;
      }
      if (parsed == null) continue;
      consumed.add(key);
      if (!applied) {
        applied = true;
        onMatched(key, parsed);
      }
    }
  }
}
