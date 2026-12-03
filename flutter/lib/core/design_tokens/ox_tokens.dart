import 'package:material_ui/material_ui.dart';

import 'ox_palette.dart';

/// 语义化颜色令牌（Semantic Token Layer）。
///
/// 覆盖页面表面（surface）、文字层级（content）、品牌强调（brand）、
/// 状态反馈（status）、边线（border）、浮层玻璃与交互控件角色。
/// 组件层只引用本类的语义令牌，不直接硬编码原始色板值。
@immutable
class OxColorTokens {
  const OxColorTokens({
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceSubtle,
    required this.inkPrimary,
    this.canvasInk,
    required this.inkSecondary,
    required this.inkMuted,
    required this.accent,
    required this.accentOn,
    required this.accentSoft,
    required this.border,
    required this.borderStrong,
    required this.danger,
    required this.success,
    required this.warning,
    required this.glassTint,
    required this.glassFallback,
    required this.glassBorder,
    required this.glassHighlight,
    this.readingSurface = OxPalette.obsidianReadingSurface,
    this.actionSurface = OxPalette.obsidianActionSurface,
    this.focusRing = OxPalette.obsidianAccent,
    this.selectionBg = OxPalette.obsidianSelectionBg,
    this.disabledInk = OxPalette.obsidianDisabledInk,
    this.disabledBg = OxPalette.obsidianDisabledBg,
    this.info = OxPalette.obsidianAccent,
    this.surfaceOverlay = OxPalette.obsidianSurfaceOverlay,
    this.surfaceTinted = OxPalette.obsidianSurfaceTinted,
    this.surfaceMuted = OxPalette.obsidianSurfaceMuted,
    this.borderSubtle = OxPalette.obsidianBorderSubtle,
    this.accentInk = OxPalette.obsidianAccent,
    this.controlTrack = OxPalette.obsidianControlTrack,
    this.controlThumb = OxPalette.paperControlThumb,
    this.rimHighlight = OxPalette.obsidianRimHighlight,
    this.shadowColor = OxPalette.obsidianShadow,
    this.railSurface = OxPalette.obsidianRailSurface,
    this.railDivider = OxPalette.obsidianRailDivider,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceSubtle;
  final Color inkPrimary;
  final Color? canvasInk;
  final Color inkSecondary;
  final Color inkMuted;
  final Color accent;
  final Color accentOn;
  final Color accentSoft;
  final Color border;
  final Color borderStrong;
  final Color danger;
  final Color success;
  final Color warning;
  final Color glassTint;
  final Color glassFallback;
  final Color glassBorder;
  final Color glassHighlight;

  /// 长文阅读面底色，保证高对比与低眩光。
  final Color readingSurface;

  /// 悬浮胶囊与导航操作面底色。
  final Color actionSurface;

  /// 键盘与读屏焦点环颜色。
  final Color focusRing;

  /// 文本或列表选中背景。
  final Color selectionBg;

  /// 禁用态文字与图标颜色。
  final Color disabledInk;

  /// 禁用态容器底色。
  final Color disabledBg;

  /// 提示信息状态色。
  final Color info;

  /// 半透明遮罩层颜色（对应 color.surface.overlay）。
  final Color surfaceOverlay;

  /// 强调着色胶囊、选中面板与高亮卡片底色。
  final Color surfaceTinted;

  /// 次要控件底色（次级按钮、分段控件轨道、轻底色输入框）。
  final Color surfaceMuted;

  /// 极浅分隔线与低存在感边框（对应 color.border.subtle）。
  final Color borderSubtle;

  /// 着色浅底上的高对比强调文字颜色。
  final Color accentInk;

  /// 开关等控件未选中态轨道底色。
  final Color controlTrack;

  /// 开关等控件滑块颜色。
  final Color controlThumb;

  /// 卡片顶部细微光学高光线颜色。
  final Color rimHighlight;

  /// 卡片与弹层阴影基色。
  final Color shadowColor;

  /// 侧栏导航轨底色。
  final Color railSurface;

  /// 侧栏导航轨分组分隔线颜色。
  final Color railDivider;

  // ── 标准语义别名（对齐 color.surface / content / brand / status / border） ─
  Color get surfaceDefault => canvas;
  Color get contentPrimary => inkPrimary;
  Color get contentOnCanvas => canvasInk ?? inkPrimary;
  Color get contentSecondary => inkSecondary;
  Color get contentDisabled => disabledInk;
  Color get brandPrimary => accent;
  Color get brandSecondary => accentSoft;
  Color get statusSuccess => success;
  Color get statusWarning => warning;
  Color get statusError => danger;
  Color get statusInfo => info;
  Color get borderDefault => border;

  OxColorTokens copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceElevated,
    Color? surfaceSubtle,
    Color? inkPrimary,
    Color? canvasInk,
    Color? inkSecondary,
    Color? inkMuted,
    Color? accent,
    Color? accentOn,
    Color? accentSoft,
    Color? border,
    Color? borderStrong,
    Color? danger,
    Color? success,
    Color? warning,
    Color? glassTint,
    Color? glassFallback,
    Color? glassBorder,
    Color? glassHighlight,
    Color? readingSurface,
    Color? actionSurface,
    Color? focusRing,
    Color? selectionBg,
    Color? disabledInk,
    Color? disabledBg,
    Color? info,
    Color? surfaceOverlay,
    Color? surfaceTinted,
    Color? surfaceMuted,
    Color? borderSubtle,
    Color? accentInk,
    Color? controlTrack,
    Color? controlThumb,
    Color? rimHighlight,
    Color? shadowColor,
    Color? railSurface,
    Color? railDivider,
  }) {
    return OxColorTokens(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      canvasInk: canvasInk ?? this.canvasInk,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkMuted: inkMuted ?? this.inkMuted,
      accent: accent ?? this.accent,
      accentOn: accentOn ?? this.accentOn,
      accentSoft: accentSoft ?? this.accentSoft,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      danger: danger ?? this.danger,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      glassTint: glassTint ?? this.glassTint,
      glassFallback: glassFallback ?? this.glassFallback,
      glassBorder: glassBorder ?? this.glassBorder,
      glassHighlight: glassHighlight ?? this.glassHighlight,
      readingSurface: readingSurface ?? this.readingSurface,
      actionSurface: actionSurface ?? this.actionSurface,
      focusRing: focusRing ?? this.focusRing,
      selectionBg: selectionBg ?? this.selectionBg,
      disabledInk: disabledInk ?? this.disabledInk,
      disabledBg: disabledBg ?? this.disabledBg,
      info: info ?? this.info,
      surfaceOverlay: surfaceOverlay ?? this.surfaceOverlay,
      surfaceTinted: surfaceTinted ?? this.surfaceTinted,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      accentInk: accentInk ?? this.accentInk,
      controlTrack: controlTrack ?? this.controlTrack,
      controlThumb: controlThumb ?? this.controlThumb,
      rimHighlight: rimHighlight ?? this.rimHighlight,
      shadowColor: shadowColor ?? this.shadowColor,
      railSurface: railSurface ?? this.railSurface,
      railDivider: railDivider ?? this.railDivider,
    );
  }

  OxColorTokens lerp(OxColorTokens other, double t) {
    return OxColorTokens(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      canvasInk: canvasInk == null && other.canvasInk == null
          ? null
          : Color.lerp(contentOnCanvas, other.contentOnCanvas, t),
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentOn: Color.lerp(accentOn, other.accentOn, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      glassTint: Color.lerp(glassTint, other.glassTint, t)!,
      glassFallback: Color.lerp(glassFallback, other.glassFallback, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      glassHighlight: Color.lerp(glassHighlight, other.glassHighlight, t)!,
      readingSurface: Color.lerp(readingSurface, other.readingSurface, t)!,
      actionSurface: Color.lerp(actionSurface, other.actionSurface, t)!,
      focusRing: Color.lerp(focusRing, other.focusRing, t)!,
      selectionBg: Color.lerp(selectionBg, other.selectionBg, t)!,
      disabledInk: Color.lerp(disabledInk, other.disabledInk, t)!,
      disabledBg: Color.lerp(disabledBg, other.disabledBg, t)!,
      info: Color.lerp(info, other.info, t)!,
      surfaceOverlay: Color.lerp(surfaceOverlay, other.surfaceOverlay, t)!,
      surfaceTinted: Color.lerp(surfaceTinted, other.surfaceTinted, t)!,
      surfaceMuted: Color.lerp(surfaceMuted, other.surfaceMuted, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      accentInk: Color.lerp(accentInk, other.accentInk, t)!,
      controlTrack: Color.lerp(controlTrack, other.controlTrack, t)!,
      controlThumb: Color.lerp(controlThumb, other.controlThumb, t)!,
      rimHighlight: Color.lerp(rimHighlight, other.rimHighlight, t)!,
      shadowColor: Color.lerp(shadowColor, other.shadowColor, t)!,
      railSurface: Color.lerp(railSurface, other.railSurface, t)!,
      railDivider: Color.lerp(railDivider, other.railDivider, t)!,
    );
  }
}

/// 排版层级令牌：标题、正文、辅助、时间、标签、代码。
@immutable
class OxTypographyTokens {
  const OxTypographyTokens({
    required this.display,
    required this.sectionTitle,
    required this.topBarTitle,
    required this.topBarSubtitle,
    required this.cardTitle,
    required this.body,
    required this.bodyMuted,
    required this.label,
    required this.mono,
    this.pageTitle,
    this.bodyReading,
    this.timestamp,
  });

  final TextStyle display;
  final TextStyle sectionTitle;
  final TextStyle topBarTitle;
  final TextStyle topBarSubtitle;
  final TextStyle cardTitle;
  final TextStyle body;
  final TextStyle bodyMuted;
  final TextStyle label;
  final TextStyle mono;

  /// 长文阅读正文样式。为 null 时由 [resolvedBodyReading] 从 [body] 派生。
  final TextStyle? pageTitle;
  final TextStyle? bodyReading;

  TextStyle get resolvedPageTitle =>
      pageTitle ??
      sectionTitle.copyWith(
        fontSize: 22.0,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.22,
        height: 1.25,
      );

  /// 时间戳与元信息样式。为 null 时由 [resolvedTimestamp] 从 [topBarSubtitle] 派生。
  final TextStyle? timestamp;

  /// 长文阅读正文样式（15.5sp / 1.55 行高），适合中文连续阅读。
  TextStyle get resolvedBodyReading =>
      bodyReading ?? body.copyWith(fontSize: 15.5, height: 1.55);

  /// 时间戳与元信息样式，保持等宽对齐感。
  TextStyle get resolvedTimestamp =>
      timestamp ?? topBarSubtitle.copyWith(fontSize: 11.0, height: 1.2);

  /// 当前字号缩放相对基准（以 14.5sp 正文为参考），供局部自定义字号按全局比例换算。
  double get scaleFactor => ((body.fontSize ?? 14.5) / 14.5).clamp(0.8, 1.8);

  /// 将基准字号按当前全局字号比例缩放并限制在合理区间，杜绝写死字号忽略全局设置。
  double sp(double base, {double min = 10.0, double max = 60.0}) =>
      (base * scaleFactor).clamp(min, max).toDouble();

  /// 应用独立正文行高，保留主题标题、辅助信息和等宽字体的排版。
  OxTypographyTokens withBodyLineHeight(double height) => OxTypographyTokens(
    display: display,
    sectionTitle: sectionTitle,
    topBarTitle: topBarTitle,
    topBarSubtitle: topBarSubtitle,
    cardTitle: cardTitle,
    body: body.copyWith(height: height),
    bodyMuted: bodyMuted,
    label: label,
    mono: mono,
    pageTitle: pageTitle,
    bodyReading: resolvedBodyReading.copyWith(height: height),
    timestamp: timestamp,
  );

  OxTypographyTokens scaled(double factor) {
    if ((factor - 1.0).abs() < 0.01) return this;
    TextStyle scaleStyle(TextStyle s, {double? overrideFactor}) {
      final base = s.fontSize ?? 14.0;
      return s.copyWith(fontSize: base * (overrideFactor ?? factor));
    }

    final barFactor = factor.clamp(0.9, 1.25);
    return OxTypographyTokens(
      display: scaleStyle(display),
      sectionTitle: scaleStyle(sectionTitle),
      topBarTitle: topBarTitle,
      topBarSubtitle: topBarSubtitle,
      cardTitle: scaleStyle(cardTitle),
      body: scaleStyle(body),
      bodyMuted: scaleStyle(bodyMuted),
      label: scaleStyle(label),
      mono: scaleStyle(mono),
      pageTitle: scaleStyle(resolvedPageTitle),
      bodyReading: scaleStyle(resolvedBodyReading),
      timestamp: scaleStyle(resolvedTimestamp, overrideFactor: barFactor),
    );
  }

  /// 按外观配置应用字体族、字号缩放、行高、字重与文字颜色投影。
  OxTypographyTokens withAppearance({
    String? uiFamily,
    List<String>? uiFallback,
    String? monoFamily,
    List<String>? monoFallback,
    double fontScale = 1.0,
    double? bodyLineHeight,
    FontWeight? bodyFontWeight,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? inkMuted,
    Color? monoColor,
  }) {
    final factor = fontScale.clamp(0.75, 1.6);

    FontWeight? shiftWeight(FontWeight? baseWeight) {
      if (bodyFontWeight == null) return baseWeight;
      final delta = bodyFontWeight.value - FontWeight.w400.value;
      if (delta == 0) return baseWeight;
      final baseVal = (baseWeight ?? FontWeight.w400).value;
      final target = (baseVal + delta).clamp(300, 800);
      if (target >= 800) return FontWeight.w800;
      if (target >= 700) return FontWeight.w700;
      if (target >= 600) return FontWeight.w600;
      if (target >= 500) return FontWeight.w500;
      if (target >= 400) return FontWeight.w400;
      return FontWeight.w300;
    }

    double? scaleHeight(double? baseHeight) {
      if (bodyLineHeight == null) return baseHeight;
      final ratio = (bodyLineHeight / 1.6).clamp(0.75, 1.5);
      return ((baseHeight ?? 1.45) * ratio).clamp(1.05, 2.2);
    }

    TextStyle applyUi(
      TextStyle s, {
      required bool scaleSize,
      Color? colorOverride,
      double? heightOverride,
      FontWeight? weightOverride,
    }) {
      final baseSize = s.fontSize ?? 14.0;
      return s.copyWith(
        fontFamily: uiFamily ?? s.fontFamily,
        fontFamilyFallback: uiFallback ?? s.fontFamilyFallback,
        fontSize: scaleSize ? baseSize * factor : baseSize,
        height: heightOverride ?? scaleHeight(s.height),
        fontWeight: weightOverride ?? shiftWeight(s.fontWeight),
        color: colorOverride ?? s.color,
      );
    }

    TextStyle applyMono(
      TextStyle s, {
      required bool scaleSize,
      Color? colorOverride,
    }) {
      final baseSize = s.fontSize ?? 12.5;
      return s.copyWith(
        fontFamily: monoFamily ?? s.fontFamily,
        fontFamilyFallback: monoFallback ?? s.fontFamilyFallback,
        fontSize: scaleSize ? baseSize * factor : baseSize,
        height: scaleHeight(s.height),
        fontWeight: shiftWeight(s.fontWeight),
        color: colorOverride ?? s.color,
      );
    }

    final barFactor = factor.clamp(0.9, 1.2);
    return OxTypographyTokens(
      display: applyUi(display, scaleSize: true, colorOverride: inkPrimary),
      pageTitle: applyUi(
        resolvedPageTitle,
        scaleSize: true,
        colorOverride: inkPrimary,
      ),
      sectionTitle: applyUi(
        sectionTitle,
        scaleSize: true,
        colorOverride: inkPrimary,
      ),
      topBarTitle: applyUi(
        topBarTitle,
        scaleSize: false,
        colorOverride: inkPrimary,
      ).copyWith(fontSize: (topBarTitle.fontSize ?? 18.0) * barFactor),
      topBarSubtitle: applyUi(
        topBarSubtitle,
        scaleSize: false,
        colorOverride: inkMuted,
      ).copyWith(fontSize: (topBarSubtitle.fontSize ?? 12.0) * barFactor),
      cardTitle: applyUi(cardTitle, scaleSize: true, colorOverride: inkPrimary),
      body: applyUi(
        body,
        scaleSize: true,
        colorOverride: inkPrimary,
        heightOverride: bodyLineHeight,
        weightOverride: bodyFontWeight,
      ),
      bodyMuted: applyUi(
        bodyMuted,
        scaleSize: true,
        colorOverride: inkSecondary,
        heightOverride: bodyLineHeight == null
            ? null
            : (bodyLineHeight * 0.95).clamp(1.1, 2.0),
      ),
      label: applyUi(label, scaleSize: true, colorOverride: inkMuted),
      mono: applyMono(
        mono,
        scaleSize: true,
        colorOverride: monoColor ?? inkPrimary,
      ),
      bodyReading: applyUi(
        resolvedBodyReading,
        scaleSize: true,
        colorOverride: inkPrimary,
        heightOverride: bodyLineHeight == null
            ? null
            : (bodyLineHeight + 0.05).clamp(1.15, 2.2),
        weightOverride: bodyFontWeight,
      ),
      timestamp: applyMono(
        resolvedTimestamp,
        scaleSize: false,
        colorOverride: inkMuted,
      ),
    );
  }

  OxTypographyTokens lerp(OxTypographyTokens other, double t) {
    return OxTypographyTokens(
      display: TextStyle.lerp(display, other.display, t)!,
      sectionTitle: TextStyle.lerp(sectionTitle, other.sectionTitle, t)!,
      topBarTitle: TextStyle.lerp(topBarTitle, other.topBarTitle, t)!,
      topBarSubtitle: TextStyle.lerp(topBarSubtitle, other.topBarSubtitle, t)!,
      cardTitle: TextStyle.lerp(cardTitle, other.cardTitle, t)!,
      body: TextStyle.lerp(body, other.body, t)!,
      bodyMuted: TextStyle.lerp(bodyMuted, other.bodyMuted, t)!,
      label: TextStyle.lerp(label, other.label, t)!,
      mono: TextStyle.lerp(mono, other.mono, t)!,
      bodyReading: TextStyle.lerp(
        resolvedBodyReading,
        other.resolvedBodyReading,
        t,
      )!,
      timestamp: TextStyle.lerp(resolvedTimestamp, other.resolvedTimestamp, t)!,
    );
  }
}

/// 间距分层令牌：控件内、同组字段、不同分组、页面边缘与悬浮安全区。
@immutable
class OxSpacingTokens {
  const OxSpacingTokens({
    this.xxs = 2.0,
    this.xs = 4.0,
    this.sm = 8.0,
    this.md = 12.0,
    this.lg = 16.0,
    this.xl = 24.0,
    this.xxl = 32.0,
    this.xxxl = 48.0,
    this.pageHorizontal = 20.0,
    this.cardPadding = 16.0,
    this.sectionGap = 24.0,
    this.listItemGap = 12.0,
    this.topBarHeight = 56.0,
    this.inline = 4.0,
    this.controlInner = 10.0,
    this.fieldGroup = 12.0,
    this.floatingInset = 12.0,
    this.safeBottomBuffer = 24.0,
  });

  final double xxs;
  final double xs;
  final double sm;
  final double md;
  final double lg;
  final double xl;
  final double xxl;
  final double xxxl;
  final double pageHorizontal;
  final double cardPadding;
  final double sectionGap;
  final double listItemGap;
  final double topBarHeight;
  final double inline;
  final double controlInner;
  final double fieldGroup;
  final double floatingInset;
  final double safeBottomBuffer;

  /// 按间距倍率缩放分层间距令牌。
  OxSpacingTokens scaled(double factor) {
    final k = factor.clamp(0.7, 1.5);
    if ((k - 1.0).abs() < 0.005) return this;
    return OxSpacingTokens(
      xxs: xxs * k,
      xs: xs * k,
      sm: sm * k,
      md: md * k,
      lg: lg * k,
      xl: xl * k,
      xxl: xxl * k,
      xxxl: xxxl * k,
      pageHorizontal: pageHorizontal * k,
      cardPadding: cardPadding * k,
      sectionGap: sectionGap * k,
      listItemGap: listItemGap * k,
      topBarHeight: topBarHeight,
      inline: inline * k,
      controlInner: controlInner * k,
      fieldGroup: fieldGroup * k,
      floatingInset: floatingInset * k,
      safeBottomBuffer: safeBottomBuffer * k,
    );
  }
}

@immutable
class OxRadiusTokens {
  const OxRadiusTokens({
    this.xs = 4.0,
    this.sm = 9.0,
    this.md = 11.0,
    this.lg = 14.0,
    this.xl = 16.0,
    this.xxl = 18.0,
    this.capsule = 24.0,
    this.pill = 20.0,
    this.panel = 24.0,
    this.sheet = 32.0,
  });

  final double xs;
  final double sm;
  final double md;
  final double lg;
  final double xl;
  final double xxl;
  final double capsule;
  final double pill;
  final double panel;
  final double sheet;

  BorderRadius get cardBorderRadius => BorderRadius.all(Radius.circular(lg));
  BorderRadius get controlBorderRadius => BorderRadius.all(Radius.circular(md));
  BorderRadius get chipBorderRadius => BorderRadius.all(Radius.circular(sm));
  BorderRadius get capsuleBorderRadius =>
      BorderRadius.all(Radius.circular(capsule));

  /// 按自定义卡片圆角派生各层级圆角，保留胶囊控件圆角语义。
  OxRadiusTokens withCardRadius(double cardRadius) {
    final r = cardRadius.clamp(0.0, 32.0);
    final base = lg > 0 ? lg : 14.0;
    final ratio = r / base;
    return OxRadiusTokens(
      xs: (xs * ratio).clamp(0.0, 16.0),
      sm: (sm * ratio).clamp(0.0, 20.0),
      md: (md * ratio).clamp(0.0, 24.0),
      lg: r,
      xl: (xl * ratio).clamp(r, 32.0),
      xxl: (xxl * ratio).clamp(r, 36.0),
      capsule: capsule < r ? r : capsule,
      pill: pill < r ? r : pill,
      panel: (panel * ratio).clamp(r, 40.0),
      sheet: (sheet * ratio).clamp(r, 44.0),
    );
  }
}

/// 组件几何令牌：触控高度、图标尺寸、描边宽度与悬浮抬升。
@immutable
class OxComponentTokens {
  const OxComponentTokens({
    this.buttonMinHeight = 48.0,
    this.rowMinHeight = 48.0,
    this.iconSm = 16.0,
    this.iconMd = 20.0,
    this.iconLg = 24.0,
    this.borderThin = 1.0,
    this.borderFocus = 1.5,
    this.floatingElevation = 8.0,
  });

  final double buttonMinHeight;
  final double rowMinHeight;
  final double iconSm;
  final double iconMd;
  final double iconLg;
  final double borderThin;
  final double borderFocus;
  final double floatingElevation;

  OxComponentTokens copyWith({
    double? buttonMinHeight,
    double? rowMinHeight,
    double? iconSm,
    double? iconMd,
    double? iconLg,
    double? borderThin,
    double? borderFocus,
    double? floatingElevation,
  }) {
    return OxComponentTokens(
      buttonMinHeight: buttonMinHeight ?? this.buttonMinHeight,
      rowMinHeight: rowMinHeight ?? this.rowMinHeight,
      iconSm: iconSm ?? this.iconSm,
      iconMd: iconMd ?? this.iconMd,
      iconLg: iconLg ?? this.iconLg,
      borderThin: borderThin ?? this.borderThin,
      borderFocus: borderFocus ?? this.borderFocus,
      floatingElevation: floatingElevation ?? this.floatingElevation,
    );
  }
}

/// 材质与光学规则令牌。
@immutable
class OxGlassTokens {
  const OxGlassTokens({
    required this.blurSigma,
    required this.saturation,
    required this.borderWidth,
    this.defaultBackgroundIntensity = 1.0,
    this.overlayScrimOpacity = 0.56,
  });

  final double blurSigma;
  final double saturation;
  final double borderWidth;
  final double defaultBackgroundIntensity;
  final double overlayScrimOpacity;

  OxGlassTokens copyWith({
    double? blurSigma,
    double? saturation,
    double? borderWidth,
    double? defaultBackgroundIntensity,
    double? overlayScrimOpacity,
  }) {
    return OxGlassTokens(
      blurSigma: blurSigma ?? this.blurSigma,
      saturation: saturation ?? this.saturation,
      borderWidth: borderWidth ?? this.borderWidth,
      defaultBackgroundIntensity:
          defaultBackgroundIntensity ?? this.defaultBackgroundIntensity,
      overlayScrimOpacity: overlayScrimOpacity ?? this.overlayScrimOpacity,
    );
  }
}

/// 动效时序令牌（毫秒）：对齐微交互 150ms、展开收起 220ms、页面转场 280ms、加载 800ms。
@immutable
class OxMotionTokens {
  const OxMotionTokens({
    this.stateMs = 150,
    this.selectionMs = 150,
    this.pageEntranceMs = 280,
    this.saveFeedbackMs = 150,
    this.errorMs = 220,
    this.dismissMs = 220,
    this.loadingCycleMs = 800,
    this.liquidIndicatorMs = 320,
  });

  final int stateMs;
  final int selectionMs;
  final int pageEntranceMs;
  final int saveFeedbackMs;
  final int errorMs;
  final int dismissMs;
  final int loadingCycleMs;
  final int liquidIndicatorMs;

  OxMotionTokens withMotionOverrides({
    required bool enabled,
    required bool reduceMotion,
    double durationScale = 1.0,
    int? baseDurationMs,
  }) {
    if (!enabled) {
      return const OxMotionTokens(
        stateMs: 0,
        selectionMs: 0,
        pageEntranceMs: 0,
        saveFeedbackMs: 0,
        errorMs: 0,
        dismissMs: 0,
        loadingCycleMs: 0,
        liquidIndicatorMs: 0,
      );
    }
    if (reduceMotion) {
      return const OxMotionTokens(
        stateMs: 75,
        selectionMs: 75,
        pageEntranceMs: 100,
        saveFeedbackMs: 75,
        errorMs: 0,
        dismissMs: 0,
        loadingCycleMs: 800,
        liquidIndicatorMs: 0,
      );
    }
    final baseFactor = baseDurationMs == null
        ? 1.0
        : (baseDurationMs.clamp(0, 1200) / 180.0);
    final k = (durationScale.clamp(0.25, 3.0) * baseFactor).clamp(0.0, 4.0);
    if ((k - 1.0).abs() < 0.01) return this;
    return OxMotionTokens(
      stateMs: (stateMs * k).round(),
      selectionMs: (selectionMs * k).round(),
      pageEntranceMs: (pageEntranceMs * k).round(),
      saveFeedbackMs: (saveFeedbackMs * k).round(),
      errorMs: (errorMs * k).round(),
      dismissMs: (dismissMs * k).round(),
      loadingCycleMs: (loadingCycleMs * k).round(),
      liquidIndicatorMs: (liquidIndicatorMs * k).round(),
    );
  }
}

@immutable
class OxThemeTokens extends ThemeExtension<OxThemeTokens> {
  const OxThemeTokens({
    required this.id,
    required this.brightness,
    required this.colors,
    required this.typography,
    required this.spacing,
    required this.radius,
    required this.glass,
    this.components = const OxComponentTokens(),
    this.motion = const OxMotionTokens(),
    this.canvasGradient,
    this.cardShadows,
  });

  final String id;
  final Brightness brightness;
  final OxColorTokens colors;
  final OxTypographyTokens typography;
  final OxSpacingTokens spacing;
  final OxRadiusTokens radius;
  final OxGlassTokens glass;
  final OxComponentTokens components;
  final OxMotionTokens motion;
  final LinearGradient? canvasGradient;
  final List<BoxShadow>? cardShadows;

  LinearGradient get resolvedCanvasGradient =>
      canvasGradient ??
      LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [colors.canvas, colors.canvas],
      );

  List<BoxShadow> get resolvedCardShadows =>
      cardShadows ??
      [
        BoxShadow(
          color: colors.shadowColor,
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ];

  /// 按字号倍率与高对比度选项生成适配后的令牌快照。
  OxThemeTokens withAccessibility({
    double fontScale = 1.0,
    bool highContrast = false,
  }) {
    final scaledType = typography.scaled(fontScale);
    if (!highContrast) {
      return copyWith(typography: scaledType);
    }
    return copyWith(
      typography: scaledType,
      colors: colors.copyWith(
        inkSecondary: colors.inkPrimary,
        inkMuted: colors.inkSecondary,
        border: colors.borderStrong,
        borderSubtle: colors.borderStrong,
        borderStrong: colors.inkSecondary,
        glassBorder: colors.borderStrong,
      ),
    );
  }

  @override
  OxThemeTokens copyWith({
    String? id,
    Brightness? brightness,
    OxColorTokens? colors,
    OxTypographyTokens? typography,
    OxSpacingTokens? spacing,
    OxRadiusTokens? radius,
    OxGlassTokens? glass,
    OxComponentTokens? components,
    OxMotionTokens? motion,
    LinearGradient? canvasGradient,
    List<BoxShadow>? cardShadows,
  }) {
    return OxThemeTokens(
      id: id ?? this.id,
      brightness: brightness ?? this.brightness,
      colors: colors ?? this.colors,
      typography: typography ?? this.typography,
      spacing: spacing ?? this.spacing,
      radius: radius ?? this.radius,
      glass: glass ?? this.glass,
      components: components ?? this.components,
      motion: motion ?? this.motion,
      canvasGradient: canvasGradient ?? this.canvasGradient,
      cardShadows: cardShadows ?? this.cardShadows,
    );
  }

  @override
  OxThemeTokens lerp(ThemeExtension<OxThemeTokens>? other, double t) {
    if (other is! OxThemeTokens) return this;
    return OxThemeTokens(
      id: t < 0.5 ? id : other.id,
      brightness: t < 0.5 ? brightness : other.brightness,
      colors: colors.lerp(other.colors, t),
      typography: typography.lerp(other.typography, t),
      spacing: t < 0.5 ? spacing : other.spacing,
      radius: t < 0.5 ? radius : other.radius,
      glass: t < 0.5 ? glass : other.glass,
      components: t < 0.5 ? components : other.components,
      motion: t < 0.5 ? motion : other.motion,
      canvasGradient: LinearGradient.lerp(
        canvasGradient,
        other.canvasGradient,
        t,
      ),
      cardShadows: BoxShadow.lerpList(cardShadows, other.cardShadows, t),
    );
  }
}
