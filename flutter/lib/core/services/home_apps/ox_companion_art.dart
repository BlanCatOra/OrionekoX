import 'dart:convert';

import 'package:xml/xml.dart';

/// 坐标以画面自身为基准，原点在左上角。
class OxCompanionRegion {
  const OxCompanionRegion(this.name, this.x, this.y, this.width, this.height);

  final String name;
  final double x, y, width, height;

  bool contains(double px, double py) =>
      px >= x && px <= x + width && py >= y && py <= y + height;

  Map<String, dynamic> toJson() => {
    'name': name,
    'x': x,
    'y': y,
    'width': width,
    'height': height,
  };

  static List<OxCompanionRegion> parse(Object? value) {
    if (value == null) return const [];
    if (value is! List || value.length > 24) {
      throw const FormatException('每个形象最多可设 24 个互动区域。');
    }
    final names = <String>{};
    final regions = <OxCompanionRegion>[];
    for (final row in value) {
      if (row is! Map || row['name'] is! String) {
        throw const FormatException('请填写互动区域名称。');
      }
      final name = (row['name'] as String).trim();
      if (name.isEmpty || name.length > 48 || !names.add(name)) {
        throw const FormatException('互动区域名称需清晰、唯一，最多 48 个字符。');
      }
      double coordinate(String key) {
        final n = row[key];
        if (n is! num || !n.isFinite || n < 0 || n > 1) {
          throw const FormatException('互动区域的坐标与尺寸应在 0 到 1 之间。');
        }
        return n.toDouble();
      }

      final x = coordinate('x'), y = coordinate('y');
      final w = coordinate('width'), h = coordinate('height');
      if (w <= 0 || h <= 0 || x + w > 1.0000001 || y + h > 1.0000001) {
        throw const FormatException('请把互动区域放在画面内。');
      }
      regions.add(OxCompanionRegion(name, x, y, w, h));
    }
    return List.unmodifiable(regions);
  }

  static List<OxCompanionRegion> restore(Object? value) {
    try {
      return parse(value);
    } on FormatException {
      return const [];
    }
  }
}

abstract final class OxCompanionArt {
  // Coordinates use the bundled illustrations' 144 × 144 view box.
  static const _templateRegions = {
    '橘猫': [
      ('鼻尖', 65, 69, 79, 80),
      ('脸颊', 35, 69, 53, 81),
      ('脸颊', 89, 69, 107, 81),
      ('耳朵', 25, 16, 54, 49),
      ('耳朵', 92, 15, 119, 49),
      ('脸', 20, 31, 121, 97),
      ('爪子', 40, 104, 67, 127),
      ('爪子', 81, 104, 106, 127),
      ('尾巴', 106, 76, 132, 114),
    ],
    '松树': [
      ('树梢', 60, 13, 86, 42),
      ('树干', 56, 115, 90, 132),
      ('松枝', 20, 41, 125, 115),
    ],
    '月亮': [
      ('星星', 79, 47, 113, 82),
      ('星星', 110, 35, 120, 45),
      ('星星', 121, 71, 129, 79),
      ('小星星', 102, 27, 108, 33),
      ('月牙', 15, 15, 125, 133),
    ],
  };

  static String templateRegionAt(String content, double x, double y) {
    final name = templates.entries
        .where((entry) => entry.value == content)
        .firstOrNull
        ?.key;
    final regions = _templateRegions[name];
    if (regions == null) return '';
    final px = x * 144, py = y * 144;
    for (final (label, left, top, right, bottom) in regions) {
      if (px >= left && px <= right && py >= top && py <= bottom) return label;
    }
    return '';
  }

  static const templates = <String, String>{
    '橘猫': '''<svg viewBox="0 0 144 144" xmlns="http://www.w3.org/2000/svg">
<g stroke-linecap="round" stroke-linejoin="round">
  <path d="M96 114 C116 117 132 102 129 86 C128 80 124 77 120 79 C115 81 115 86 116 91 C117 100 107 105 98 101 Z" fill="#DF7B50" stroke="#673C35" stroke-width="2.8"/>
  <path d="M126 83 Q129 91 124 97 M116 101 Q120 103 120 107" fill="none" stroke="#BA5D3F" stroke-width="2.6"/>
  <path d="M49 75 C43 84 37 96 40 109 C42 122 56 127 74 126 C93 125 105 119 105 108 C106 94 99 82 91 74 Z" fill="#EB8C5B" stroke="#673C35" stroke-width="2.8"/>
  <path d="M54 87 C44 99 47 115 60 119 C74 125 92 119 94 109 C96 99 88 90 80 85 Z" fill="#FFF1D6"/>
  <path d="M51 104 C46 105 41 110 42 116 C42 123 51 126 60 123 Q65 122 65 118 L64 109 M91 104 C98 104 105 110 104 116 C103 122 94 126 86 123 Q82 121 82 118 L83 109" fill="#F6A36F" stroke="#673C35" stroke-width="2.5"/>
  <path d="M52 116 Q53 119 53 122 M57 116 Q58 119 58 122 M90 116 Q89 119 89 122 M96 114 Q95 118 95 120" fill="none" stroke="#B85D45" stroke-width="1.5"/>
  <path d="M30 52 C28 44 26 28 29 20 Q30 16 34 18 C42 21 50 27 55 34 C66 30 79 31 90 34 C95 26 103 19 110 16 Q114 15 115 19 C119 27 117 43 115 51 C120 59 120 69 116 77 C109 90 91 96 73 97 C52 98 33 93 25 81 C18 70 22 60 30 52 Z" fill="#F7A06B" stroke="#673C35" stroke-width="2.8"/>
  <path d="M34 28 Q45 32 49 40 Q41 43 36 48 Q33 37 34 28 Z M109 26 Q100 31 96 40 Q104 43 110 47 Q112 34 109 26 Z" fill="#E88077"/>
  <path d="M54 39 Q70 31 87 39 M34 53 Q38 47 46 45" fill="none" stroke="#FFD1A2" stroke-width="2.8" opacity=".85"/>
  <path d="M59 36 Q59 47 67 50 M73 35 Q71 44 74 49 M85 37 Q84 44 81 47 M25 59 Q31 61 35 65 M23 69 Q28 68 35 71 M118 58 Q111 61 107 64 M119 68 Q112 68 108 71" fill="none" stroke="#CF734C" stroke-width="3"/>
  <path d="M45 77 C48 69 58 68 65 70 Q72 73 78 70 C90 65 101 72 101 81 C94 89 82 91 70 91 C59 91 50 87 45 83 Z" fill="#FFF0D6"/>
  <ellipse cx="44" cy="74" rx="7" ry="3.5" fill="#E67E7F" opacity=".84"/>
  <ellipse cx="98" cy="74" rx="7" ry="3.5" fill="#E67E7F" opacity=".84"/>
  <path d="M47 58 Q52 54 57 57 M86 57 Q91 54 96 58" stroke="#895545" stroke-width="1.6" fill="none"/>
  <ellipse cx="53" cy="64" rx="3.9" ry="5.3" fill="#4D3836"/>
  <ellipse cx="90" cy="64" rx="3.9" ry="5.3" fill="#4D3836"/>
  <circle cx="54" cy="62" r="1.2" fill="#FFF6DE"/>
  <circle cx="91" cy="62" r="1.2" fill="#FFF6DE"/>
  <path d="M66 73 Q71 70 76 73 Q77 75 72 78 Q71 79 69 77 Q65 75 66 73 Z" fill="#A84F57"/>
  <path d="M71 77 C69 83 63 84 60 80 M71 77 C73 83 79 84 82 80" fill="none" stroke="#794740" stroke-width="2.1"/>
  <path d="M38 79 L32 78 M39 83 L34 85 M105 79 L112 78 M104 83 L110 85" fill="none" stroke="#895545" stroke-width="1.3"/>
</g>
</svg>''',
    '月亮': '''<svg viewBox="0 0 144 144" xmlns="http://www.w3.org/2000/svg">
<g stroke-linecap="round" stroke-linejoin="round">
  <path d="M89 20 C60 15 31 31 21 57 C10 84 24 116 52 125 C78 134 107 123 122 101 Q125 96 121 95 C101 103 78 95 66 81 C52 65 57 38 79 27 Q84 24 92 23 Q96 22 89 20 Z" fill="#F7C76D" stroke="#8D5A39" stroke-width="2.8"/>
  <path d="M26 61 C34 42 53 29 71 27 C54 41 50 62 59 80 C69 100 90 109 110 106 C95 122 73 127 53 120 C30 113 17 85 26 61 Z" fill="#FFDC8E"/>
  <path d="M26 67 Q33 45 53 35 M29 89 Q30 96 34 100 M81 122 Q94 119 101 113" fill="none" stroke="#FFEDD0" stroke-width="2.7"/>
  <path d="M36 74 C38 71 43 71 46 74 Q49 76 46 79 Q40 83 36 79 Q34 77 36 74 Z M66 109 C69 105 75 106 78 109 Q79 112 76 114 Q71 116 67 113 Q65 112 66 109 Z" fill="#EFB663"/>
  <path d="M37 78 Q40 80 44 78 M68 112 Q72 114 76 112" fill="none" stroke="#FFE6B1" stroke-width="1.5"/>
  <circle cx="33" cy="84" r="1.6" fill="#E1A45E"/>
  <circle cx="80" cy="115" r="1.7" fill="#E1A45E"/>
  <path d="M38 92 Q42 98 47 93 M53 96 Q58 102 63 98" fill="none" stroke="#704A42" stroke-width="2.4"/>
  <ellipse cx="36" cy="97" rx="4" ry="2.4" fill="#E8847D" opacity=".85"/>
  <ellipse cx="65" cy="104" rx="4.6" ry="2.6" fill="#E8847D" opacity=".85"/>
  <path d="M47 100 Q50 103 53 101" fill="none" stroke="#A25453" stroke-width="1.8"/>
  <path d="M94 48 Q96 47 97 50 L100 57 Q101 59 103 59 L110 60 Q113 60 111 63 L105 68 Q104 69 105 71 L106 78 Q107 81 104 80 L97 76 Q96 75 94 76 L88 80 Q85 81 86 78 L87 71 Q88 69 86 68 L81 63 Q79 60 82 60 L89 59 Q91 59 91 57 Z" fill="#F9D281" stroke="#9B673D" stroke-width="2.2"/>
  <path d="M95 54 L93 61 L85 62 M96 74 L102 77" fill="none" stroke="#FFF1D0" stroke-width="1.9"/>
  <path d="M115 36 V44 M111 40 H119 M125 72 V78 M122 75 H128" stroke="#C38C50" stroke-width="1.8"/>
  <circle cx="105" cy="30" r="2" fill="#DEAA63"/>
</g>
</svg>''',
    '松树': '''<svg viewBox="0 0 144 144" xmlns="http://www.w3.org/2000/svg">
<g stroke-linecap="round" stroke-linejoin="round">
  <path d="M61 101 C62 110 62 116 58 121 Q55 126 60 128 C66 130 80 130 86 127 Q90 124 86 120 C82 115 81 108 82 101 Z" fill="#AB7156" stroke="#4E4438" stroke-width="2.7"/>
  <path d="M68 111 Q70 120 65 125 M76 112 Q75 121 79 126" fill="none" stroke="#D89B72" stroke-width="2"/>
  <path d="M49 85 C43 93 34 100 26 104 Q21 107 27 112 C33 117 44 115 53 114 C64 120 80 120 92 115 C101 117 111 116 117 112 Q124 108 118 104 C109 100 101 94 96 85 Z" fill="#4B8469" stroke="#315545" stroke-width="2.7"/>
  <path d="M32 106 Q42 103 48 98 M96 99 Q101 104 110 107 M52 111 Q71 116 87 111" fill="none" stroke="#80AA80" stroke-width="2.5"/>
  <path d="M54 59 C48 71 40 78 31 83 Q27 87 32 91 C39 97 51 95 57 94 C68 99 81 99 91 94 C100 96 109 94 114 90 Q119 86 114 83 C103 77 95 68 89 59 Z" fill="#73A27D" stroke="#315545" stroke-width="2.7"/>
  <path d="M72 16 Q75 13 78 18 C85 32 94 44 104 50 Q109 53 105 58 C100 63 91 62 87 62 C80 68 69 68 61 64 C54 66 44 64 39 60 Q34 56 39 52 C51 43 62 30 68 20 Q70 17 72 16 Z" fill="#90B58A" stroke="#315545" stroke-width="2.7"/>
  <path d="M72 23 C65 36 55 46 46 52 M72 48 Q74 51 78 51 M41 85 Q48 81 53 76 M94 78 L100 83" fill="none" stroke="#BFD19D" stroke-width="2.5"/>
  <path d="M74 37 Q71 41 66 43 M83 43 Q86 47 91 49 M62 58 Q67 61 74 60" fill="none" stroke="#638E6D" stroke-width="1.9"/>
  <ellipse cx="61" cy="79" rx="3" ry="4.1" fill="#374A3A"/>
  <ellipse cx="84" cy="79" rx="3" ry="4.1" fill="#374A3A"/>
  <circle cx="61.7" cy="77.4" r=".85" fill="#E5EAC4"/>
  <circle cx="84.7" cy="77.4" r=".85" fill="#E5EAC4"/>
  <path d="M68 84 Q72 90 77 84" fill="none" stroke="#374A3A" stroke-width="2.1"/>
  <ellipse cx="54" cy="85" rx="4.6" ry="2.3" fill="#E3A28B" opacity=".85"/>
  <ellipse cx="92" cy="85" rx="4.6" ry="2.3" fill="#E3A28B" opacity=".85"/>
  <path d="M53 102 Q54 98 58 100 Q61 102 59 105 Q57 108 54 107 Q51 106 53 102 Z M93 105 Q95 101 98 103 Q102 105 99 109 Q96 111 93 109 Q91 108 93 105 Z" fill="#D8B679" stroke="#587054" stroke-width="1.3"/>
  <path d="M54 102 L57 105 M94 105 L97 108" fill="none" stroke="#AE875C" stroke-width="1.1"/>
</g>
</svg>''',
  };

  static const shapes = {
    'path',
    'circle',
    'ellipse',
    'rect',
    'polygon',
    'polyline',
    'line',
  };
  static final _viewBox = RegExp(r'''\bviewBox\s*=\s*["']([^"']+)["']''');
  static double aspect(String svg) {
    final parts = _viewBox
        .firstMatch(svg)
        ?.group(1)
        ?.trim()
        .split(RegExp(r'[,\s]+'));
    if (parts == null || parts.length != 4) return 1;
    final w = double.tryParse(parts[2]), h = double.tryParse(parts[3]);
    return w != null && h != null && w > 0 && h > 0 && (w / h).isFinite
        ? w / h
        : 1;
  }

  static void validate(String svg) {
    parseSvg(svg);
  }

  static XmlElement parseSvg(String svg) {
    if (svg.isEmpty ||
        svg.length > 65536 ||
        utf8.encode(svg).length > 65536 ||
        RegExp(
          r'<!\s*(?:DOCTYPE|ENTITY)\b',
          caseSensitive: false,
        ).hasMatch(svg)) {
      throw const FormatException('请输入 64 KiB 以内的静态 SVG 图形。');
    }
    try {
      final document = XmlDocument.parse(svg);
      final root = document.childElements.singleOrNull;
      if (root == null ||
          root.name.qualified != 'svg' ||
          document.descendants.any((node) => node is XmlProcessing)) {
        throw const FormatException('根元素应为 svg。');
      }
      var elements = 0;
      var count = 0;
      final resource = RegExp(r'url\s*\(', caseSensitive: false);
      for (final element in [root].followedBy(root.descendantElements)) {
        if (++elements > 512 || element.ancestors.length > 32) {
          throw const FormatException('图形分组过多，请简化 SVG。');
        }
        final tag = element.name.qualified;
        if (shapes.contains(tag)) {
          count++;
        } else if (!const {'svg', 'g', 'title', 'desc'}.contains(tag)) {
          throw FormatException('当前形象不支持 <$tag>，请使用静态几何图形。');
        }
        for (final attr in element.attributes) {
          final key = attr.name.local.toLowerCase();
          if (key.startsWith('on') ||
              key == 'href' ||
              resource.hasMatch(attr.value)) {
            throw const FormatException('形象只接受内嵌静态图形。');
          }
        }
      }
      if (count == 0 || count > 256) {
        throw const FormatException('形象应包含 1 到 256 个几何图元。');
      }
      final viewBox = root.getAttribute('viewBox');
      if (viewBox != null) {
        final numbers = viewBox
            .trim()
            .split(RegExp(r'[,\s]+'))
            .map(double.tryParse)
            .toList();
        if (numbers.length != 4 ||
            numbers.any((n) => n == null || !n.isFinite) ||
            numbers[2]! <= 0 ||
            numbers[3]! <= 0) {
          throw const FormatException('SVG 的 viewBox 需要有效的坐标和正数尺寸。');
        }
        root.setAttribute('viewBox', numbers.join(' '));
      } else {
        // 早期形象省略尺寸时使用 100 × 100 画布。
        root.setAttribute('width', root.getAttribute('width') ?? '100');
        root.setAttribute('height', root.getAttribute('height') ?? '100');
      }
      return root;
    } on XmlException {
      throw const FormatException('SVG 格式有误，请核对标签。');
    }
  }
}
