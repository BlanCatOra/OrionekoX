import 'package:flutter/widgets.dart';

/// 语法词元分类。
enum OxSyntaxTokenKind {
  plain,
  keyword,
  typeName,
  string,
  comment,
  number,
  annotation,
  property,
}

/// 单个语法词元片段。
@immutable
class OxSyntaxToken {
  const OxSyntaxToken({
    required this.text,
    required this.kind,
  });

  final String text;
  final OxSyntaxTokenKind kind;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OxSyntaxToken && text == other.text && kind == other.kind;

  @override
  int get hashCode => Object.hash(text, kind);
}

/// 代码语法配色板：为不同主题提供高对比、克制耐读的词元色彩。
@immutable
class OxSyntaxPalette {
  const OxSyntaxPalette({
    required this.plain,
    required this.keyword,
    required this.typeName,
    required this.string,
    required this.comment,
    required this.number,
    required this.annotation,
    required this.property,
  });

  final Color plain;
  final Color keyword;
  final Color typeName;
  final Color string;
  final Color comment;
  final Color number;
  final Color annotation;
  final Color property;

  /// 浅色纸墨（Paper Ink）配色板。
  static const OxSyntaxPalette paperInk = OxSyntaxPalette(
    plain: Color(0xFF1E1914),
    keyword: Color(0xFF932F1A),
    typeName: Color(0xFF21527A),
    string: Color(0xFF285F34),
    comment: Color(0xFF6B6256),
    number: Color(0xFF7D480B),
    annotation: Color(0xFF643B7C),
    property: Color(0xFF3E4E68),
  );

  /// 星仪素纸（Orrery Astral）美术馆单色系配色板。
  static const OxSyntaxPalette orreryAstral = OxSyntaxPalette(
    plain: Color(0xFF181816),
    keyword: Color(0xFF1D1D1A),
    typeName: Color(0xFF294A76),
    string: Color(0xFF24593C),
    comment: Color(0xFF68675F),
    number: Color(0xFF7E490D),
    annotation: Color(0xFF5A3D73),
    property: Color(0xFF3C4B5E),
  );

  /// 深色玻璃（Obsidian Glass）夜空配色板。
  static const OxSyntaxPalette obsidianGlass = OxSyntaxPalette(
    plain: Color(0xFFE6ECF7),
    keyword: Color(0xFF8AB8FF),
    typeName: Color(0xFFC4A7FF),
    string: Color(0xFF7CE5A5),
    comment: Color(0xFF8795B0),
    number: Color(0xFFF9C46B),
    annotation: Color(0xFFF699B8),
    property: Color(0xFF9ED5F8),
  );

  /// 深色终端（Terminal Mono）磷光配色板。
  static const OxSyntaxPalette terminalMono = OxSyntaxPalette(
    plain: Color(0xFFE2ECE2),
    keyword: Color(0xFFF59E0B),
    typeName: Color(0xFF6EE7B7),
    string: Color(0xFF4ADE80),
    comment: Color(0xFF789278),
    number: Color(0xFFFCD34D),
    annotation: Color(0xFFFBBF24),
    property: Color(0xFFA7F3D0),
  );

  /// 按亮度与主题标识选择匹配的默认语法配色板。
  static OxSyntaxPalette resolve({
    required Brightness brightness,
    String? themeId,
  }) {
    if (themeId == 'terminal_mono') return terminalMono;
    if (themeId == 'orrery_astral') return orreryAstral;
    if (themeId == 'obsidian_glass') return obsidianGlass;
    if (themeId == 'paper_ink') return paperInk;
    return brightness == Brightness.dark ? obsidianGlass : paperInk;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OxSyntaxPalette &&
          plain == other.plain &&
          keyword == other.keyword &&
          typeName == other.typeName &&
          string == other.string &&
          comment == other.comment &&
          number == other.number &&
          annotation == other.annotation &&
          property == other.property;

  @override
  int get hashCode => Object.hash(
    plain,
    keyword,
    typeName,
    string,
    comment,
    number,
    annotation,
    property,
  );

  Color colorFor(OxSyntaxTokenKind kind) {
    switch (kind) {
      case OxSyntaxTokenKind.plain:
        return plain;
      case OxSyntaxTokenKind.keyword:
        return keyword;
      case OxSyntaxTokenKind.typeName:
        return typeName;
      case OxSyntaxTokenKind.string:
        return string;
      case OxSyntaxTokenKind.comment:
        return comment;
      case OxSyntaxTokenKind.number:
        return number;
      case OxSyntaxTokenKind.annotation:
        return annotation;
      case OxSyntaxTokenKind.property:
        return property;
    }
  }
}

/// 零依赖多语言轻量词法高亮器。
///
/// 支持 Dart、Python、TypeScript/JavaScript、Bash/Shell、JSON、Rust、Go、SQL、YAML
/// 等常见开发语言，在保持 O(n) 单趟扫描速度的同时提供高可读性的语法着重。
abstract final class OxSyntaxHighlighter {
  static const Set<String> _dartKeywords = <String>{
    'abstract', 'as', 'assert', 'async', 'await', 'base', 'break', 'case',
    'catch', 'class', 'const', 'continue', 'covariant', 'default', 'deferred',
    'do', 'dynamic', 'else', 'enum', 'export', 'extends', 'extension',
    'external', 'factory', 'false', 'final', 'finally', 'for', 'Function',
    'get', 'hide', 'if', 'implements', 'import', 'in', 'interface', 'is',
    'late', 'library', 'mixin', 'new', 'null', 'on', 'operator', 'part',
    'required', 'rethrow', 'return', 'sealed', 'set', 'show', 'static',
    'super', 'switch', 'sync', 'this', 'throw', 'true', 'try', 'typedef',
    'var', 'void', 'when', 'while', 'with', 'yield',
  };

  static const Set<String> _pythonKeywords = <String>{
    'and', 'as', 'assert', 'async', 'await', 'break', 'class', 'continue',
    'def', 'del', 'elif', 'else', 'except', 'False', 'finally', 'for', 'from',
    'global', 'if', 'import', 'in', 'is', 'lambda', 'None', 'nonlocal', 'not',
    'or', 'pass', 'raise', 'return', 'True', 'try', 'while', 'with', 'yield',
    'match', 'case',
  };

  static const Set<String> _jsKeywords = <String>{
    'as', 'async', 'await', 'break', 'case', 'catch', 'class', 'const',
    'continue', 'debugger', 'default', 'delete', 'do', 'else', 'enum',
    'export', 'extends', 'false', 'finally', 'for', 'from', 'function', 'if',
    'implements', 'import', 'in', 'instanceof', 'interface', 'let', 'new',
    'null', 'of', 'package', 'private', 'protected', 'public', 'readonly',
    'return', 'static', 'super', 'switch', 'this', 'throw', 'true', 'try',
    'type', 'typeof', 'undefined', 'var', 'void', 'while', 'yield',
  };

  static const Set<String> _rustKeywords = <String>{
    'as', 'async', 'await', 'break', 'const', 'continue', 'crate', 'dyn',
    'else', 'enum', 'extern', 'false', 'fn', 'for', 'if', 'impl', 'in', 'let',
    'loop', 'match', 'mod', 'move', 'mut', 'pub', 'ref', 'return', 'self',
    'Self', 'static', 'struct', 'super', 'trait', 'true', 'type', 'unsafe',
    'use', 'where', 'while',
  };

  static const Set<String> _goKeywords = <String>{
    'break', 'case', 'chan', 'const', 'continue', 'default', 'defer', 'else',
    'fallthrough', 'false', 'for', 'func', 'go', 'goto', 'if', 'import',
    'interface', 'map', 'nil', 'package', 'range', 'return', 'select',
    'struct', 'switch', 'true', 'type', 'var',
  };

  static const Set<String> _bashKeywords = <String>{
    'case', 'do', 'done', 'elif', 'else', 'esac', 'export', 'fi', 'for',
    'function', 'if', 'in', 'local', 'readonly', 'return', 'select', 'set',
    'then', 'until', 'while', 'true', 'false', 'echo', 'cd', 'sudo', 'grep',
    'awk', 'sed', 'curl', 'git', 'flutter', 'dart', 'adb', 'python3', 'npm',
  };

  static const Set<String> _sqlKeywords = <String>{
    'SELECT', 'FROM', 'WHERE', 'INSERT', 'INTO', 'VALUES', 'UPDATE', 'SET',
    'DELETE', 'CREATE', 'TABLE', 'INDEX', 'ALTER', 'DROP', 'JOIN', 'LEFT',
    'RIGHT', 'INNER', 'OUTER', 'ON', 'AS', 'AND', 'OR', 'NOT', 'NULL', 'IN',
    'ORDER', 'BY', 'GROUP', 'HAVING', 'LIMIT', 'OFFSET', 'PRIMARY', 'KEY',
    'UNIQUE', 'DISTINCT', 'UNION', 'ALL', 'CASE', 'WHEN', 'THEN', 'ELSE',
    'END', 'ASC', 'DESC', 'PRAGMA', 'VIRTUAL', 'USING', 'FTS5',
  };

  /// 标准化语言标识。
  static String normalizeLanguage(String raw) {
    final lower = raw.trim().toLowerCase();
    switch (lower) {
      case 'py':
      case 'python3':
        return 'python';
      case 'js':
      case 'jsx':
      case 'mjs':
      case 'cjs':
        return 'javascript';
      case 'ts':
      case 'tsx':
        return 'typescript';
      case 'sh':
      case 'zsh':
      case 'shell':
      case 'console':
        return 'bash';
      case 'rs':
        return 'rust';
      case 'golang':
        return 'go';
      case 'yml':
        return 'yaml';
      case 'sqlite':
      case 'postgres':
      case 'mysql':
        return 'sql';
      case 'kt':
        return 'kotlin';
      default:
        return lower;
    }
  }

  /// 返回适合代码头显示的规范语言标签。
  static String displayLanguage(String raw) {
    final norm = normalizeLanguage(raw);
    if (norm.isEmpty) return 'code';
    switch (norm) {
      case 'dart':
        return 'Dart';
      case 'python':
        return 'Python';
      case 'typescript':
        return 'TypeScript';
      case 'javascript':
        return 'JavaScript';
      case 'bash':
        return 'Shell';
      case 'json':
        return 'JSON';
      case 'rust':
        return 'Rust';
      case 'go':
        return 'Go';
      case 'sql':
        return 'SQL';
      case 'yaml':
        return 'YAML';
      case 'kotlin':
        return 'Kotlin';
      default:
        return raw.trim();
    }
  }

  /// 将源码切分为带分类标签的语法词元列表。
  static List<OxSyntaxToken> tokenize(String code, {String language = ''}) {
    if (code.isEmpty) return const <OxSyntaxToken>[];
    final lang = normalizeLanguage(language);
    if (lang == 'json') return _tokenizeJson(code);
    if (lang == 'yaml') return _tokenizeYaml(code);

    final keywords = _keywordsFor(lang);
    final hashComment = lang == 'python' || lang == 'bash';
    final dashComment = lang == 'sql';
    final sqlCaseInsensitive = lang == 'sql';

    final tokens = <OxSyntaxToken>[];
    final plainBuf = StringBuffer();

    void flushPlain() {
      if (plainBuf.isNotEmpty) {
        tokens.add(
          OxSyntaxToken(text: plainBuf.toString(), kind: OxSyntaxTokenKind.plain),
        );
        plainBuf.clear();
      }
    }

    final n = code.length;
    var i = 0;

    while (i < n) {
      final ch = code[i];
      final next = i + 1 < n ? code[i + 1] : '';

      // 单行注释：//, #, --
      if ((!hashComment && !dashComment && ch == '/' && next == '/') ||
          (hashComment && ch == '#') ||
          (dashComment && ch == '-' && next == '-')) {
        flushPlain();
        final start = i;
        while (i < n && code[i] != '\n') {
          i++;
        }
        tokens.add(
          OxSyntaxToken(
            text: code.substring(start, i),
            kind: OxSyntaxTokenKind.comment,
          ),
        );
        continue;
      }

      // 块注释：/* ... */
      if (!hashComment && ch == '/' && next == '*') {
        flushPlain();
        final start = i;
        i += 2;
        while (i < n) {
          if (code[i] == '*' && i + 1 < n && code[i + 1] == '/') {
            i += 2;
            break;
          }
          i++;
        }
        tokens.add(
          OxSyntaxToken(
            text: code.substring(start, i),
            kind: OxSyntaxTokenKind.comment,
          ),
        );
        continue;
      }

      // 注解 / 装饰器：@override, @immutable, @dataclass
      if (ch == '@' && i + 1 < n && _isIdentStart(code.codeUnitAt(i + 1))) {
        flushPlain();
        final start = i;
        i++;
        while (i < n && _isIdentPart(code.codeUnitAt(i))) {
          i++;
        }
        tokens.add(
          OxSyntaxToken(
            text: code.substring(start, i),
            kind: OxSyntaxTokenKind.annotation,
          ),
        );
        continue;
      }

      // 字符串字面量（支持转义与三引号）
      if (ch == '"' || ch == "'" || ch == '`') {
        flushPlain();
        final start = i;
        final quote = ch;
        final isTriple =
            (quote == '"' || quote == "'") &&
            i + 2 < n &&
            code[i + 1] == quote &&
            code[i + 2] == quote;
        i += isTriple ? 3 : 1;
        while (i < n) {
          if (isTriple) {
            if (code[i] == quote &&
                i + 2 < n &&
                code[i + 1] == quote &&
                code[i + 2] == quote) {
              i += 3;
              break;
            }
            i++;
          } else {
            if (code[i] == r'\' && i + 1 < n) {
              i += 2;
              continue;
            }
            if (code[i] == quote) {
              i++;
              break;
            }
            if (code[i] == '\n' && quote != '`') {
              break;
            }
            i++;
          }
        }
        tokens.add(
          OxSyntaxToken(
            text: code.substring(start, i),
            kind: OxSyntaxTokenKind.string,
          ),
        );
        continue;
      }

      // Shell 变量：$VAR / ${VAR}
      if (lang == 'bash' && ch == r'$' && i + 1 < n) {
        flushPlain();
        final start = i;
        i++;
        if (code[i] == '{') {
          while (i < n && code[i] != '}' && code[i] != '\n') {
            i++;
          }
          if (i < n && code[i] == '}') i++;
        } else {
          while (i < n && _isIdentPart(code.codeUnitAt(i))) {
            i++;
          }
        }
        tokens.add(
          OxSyntaxToken(
            text: code.substring(start, i),
            kind: OxSyntaxTokenKind.property,
          ),
        );
        continue;
      }

      // 数字字面量（整数、浮点、十六进制 0xFF）
      if (_isDigit(code.codeUnitAt(i)) &&
          (i == 0 || !_isIdentPart(code.codeUnitAt(i - 1)))) {
        flushPlain();
        final start = i;
        if (ch == '0' && (next == 'x' || next == 'X')) {
          i += 2;
          while (i < n && _isHexDigit(code.codeUnitAt(i))) {
            i++;
          }
        } else {
          while (i < n &&
              (_isDigit(code.codeUnitAt(i)) ||
                  code[i] == '.' ||
                  code[i] == '_')) {
            i++;
          }
        }
        tokens.add(
          OxSyntaxToken(
            text: code.substring(start, i),
            kind: OxSyntaxTokenKind.number,
          ),
        );
        continue;
      }

      // 标识符、关键字与大驼峰类型名
      if (_isIdentStart(code.codeUnitAt(i))) {
        final start = i;
        while (i < n && _isIdentPart(code.codeUnitAt(i))) {
          i++;
        }
        final word = code.substring(start, i);
        final isKeyword = sqlCaseInsensitive
            ? keywords.contains(word.toUpperCase())
            : keywords.contains(word);
        if (isKeyword) {
          flushPlain();
          tokens.add(
            OxSyntaxToken(text: word, kind: OxSyntaxTokenKind.keyword),
          );
        } else if (!sqlCaseInsensitive &&
            word.length >= 2 &&
            _isUpperAscii(word.codeUnitAt(0)) &&
            word.codeUnits.any(_isLowerAscii)) {
          flushPlain();
          tokens.add(
            OxSyntaxToken(text: word, kind: OxSyntaxTokenKind.typeName),
          );
        } else {
          plainBuf.write(word);
        }
        continue;
      }

      plainBuf.write(ch);
      i++;
    }

    flushPlain();
    return tokens;
  }

  static List<OxSyntaxToken> _tokenizeJson(String code) {
    final tokens = <OxSyntaxToken>[];
    final plainBuf = StringBuffer();
    void flushPlain() {
      if (plainBuf.isNotEmpty) {
        tokens.add(
          OxSyntaxToken(text: plainBuf.toString(), kind: OxSyntaxTokenKind.plain),
        );
        plainBuf.clear();
      }
    }

    final n = code.length;
    var i = 0;
    while (i < n) {
      final ch = code[i];
      if (ch == '"') {
        flushPlain();
        final start = i;
        i++;
        while (i < n) {
          if (code[i] == r'\' && i + 1 < n) {
            i += 2;
            continue;
          }
          if (code[i] == '"') {
            i++;
            break;
          }
          i++;
        }
        var lookahead = i;
        while (lookahead < n &&
            (code[lookahead] == ' ' || code[lookahead] == '\t')) {
          lookahead++;
        }
        final isKey = lookahead < n && code[lookahead] == ':';
        tokens.add(
          OxSyntaxToken(
            text: code.substring(start, i),
            kind: isKey
                ? OxSyntaxTokenKind.property
                : OxSyntaxTokenKind.string,
          ),
        );
        continue;
      }
      if ((ch == '-' && i + 1 < n && _isDigit(code.codeUnitAt(i + 1))) ||
          _isDigit(code.codeUnitAt(i))) {
        flushPlain();
        final start = i;
        i++;
        while (i < n &&
            (_isDigit(code.codeUnitAt(i)) ||
                code[i] == '.' ||
                code[i] == 'e' ||
                code[i] == 'E' ||
                code[i] == '+' ||
                code[i] == '-')) {
          i++;
        }
        tokens.add(
          OxSyntaxToken(
            text: code.substring(start, i),
            kind: OxSyntaxTokenKind.number,
          ),
        );
        continue;
      }
      if (_isIdentStart(code.codeUnitAt(i))) {
        final start = i;
        while (i < n && _isIdentPart(code.codeUnitAt(i))) {
          i++;
        }
        final word = code.substring(start, i);
        if (word == 'true' || word == 'false' || word == 'null') {
          flushPlain();
          tokens.add(
            OxSyntaxToken(text: word, kind: OxSyntaxTokenKind.keyword),
          );
        } else {
          plainBuf.write(word);
        }
        continue;
      }
      plainBuf.write(ch);
      i++;
    }
    flushPlain();
    return tokens;
  }

  static List<OxSyntaxToken> _tokenizeYaml(String code) {
    final tokens = <OxSyntaxToken>[];
    final lines = code.split('\n');
    for (var idx = 0; idx < lines.length; idx++) {
      final line = lines[idx];
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('#')) {
        tokens.add(
          OxSyntaxToken(text: line, kind: OxSyntaxTokenKind.comment),
        );
      } else {
        final colon = line.indexOf(':');
        if (colon > 0 && !line.substring(0, colon).contains('"')) {
          tokens.add(
            OxSyntaxToken(
              text: line.substring(0, colon),
              kind: OxSyntaxTokenKind.property,
            ),
          );
          final rest = line.substring(colon);
          final restVal = rest.substring(1).trim();
          tokens.add(const OxSyntaxToken(text: ':', kind: OxSyntaxTokenKind.plain));
          if (rest.length > 1) {
            final valueTail = rest.substring(1);
            if (restVal == 'true' || restVal == 'false' || restVal == 'null') {
              tokens.add(
                OxSyntaxToken(text: valueTail, kind: OxSyntaxTokenKind.keyword),
              );
            } else if (RegExp(r'^-?\d+(\.\d+)?$').hasMatch(restVal)) {
              tokens.add(
                OxSyntaxToken(text: valueTail, kind: OxSyntaxTokenKind.number),
              );
            } else if (restVal.startsWith('"') || restVal.startsWith("'")) {
              tokens.add(
                OxSyntaxToken(text: valueTail, kind: OxSyntaxTokenKind.string),
              );
            } else {
              tokens.add(
                OxSyntaxToken(text: valueTail, kind: OxSyntaxTokenKind.plain),
              );
            }
          }
        } else {
          tokens.add(
            OxSyntaxToken(text: line, kind: OxSyntaxTokenKind.plain),
          );
        }
      }
      if (idx + 1 < lines.length) {
        tokens.add(const OxSyntaxToken(text: '\n', kind: OxSyntaxTokenKind.plain));
      }
    }
    return tokens;
  }

  /// 将源码高亮渲染为 [TextSpan]。
  static TextSpan highlight(
    String code, {
    String language = '',
    required TextStyle baseStyle,
    required OxSyntaxPalette palette,
  }) {
    final tokens = tokenize(code, language: language);
    return TextSpan(
      style: baseStyle.copyWith(color: palette.plain),
      children: <TextSpan>[
        for (final token in tokens)
          TextSpan(
            text: token.text,
            style: _styleForToken(token.kind, baseStyle, palette),
          ),
      ],
    );
  }

  static TextStyle? _styleForToken(
    OxSyntaxTokenKind kind,
    TextStyle baseStyle,
    OxSyntaxPalette palette,
  ) {
    if (kind == OxSyntaxTokenKind.plain) return null;
    final color = palette.colorFor(kind);
    switch (kind) {
      case OxSyntaxTokenKind.keyword:
        return baseStyle.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        );
      case OxSyntaxTokenKind.comment:
        return baseStyle.copyWith(
          color: color,
          fontStyle: FontStyle.italic,
        );
      default:
        return baseStyle.copyWith(color: color);
    }
  }

  static Set<String> _keywordsFor(String lang) {
    switch (lang) {
      case 'dart':
        return _dartKeywords;
      case 'python':
        return _pythonKeywords;
      case 'javascript':
      case 'typescript':
        return _jsKeywords;
      case 'rust':
        return _rustKeywords;
      case 'go':
        return _goKeywords;
      case 'bash':
        return _bashKeywords;
      case 'sql':
        return _sqlKeywords;
      default:
        return _dartKeywords;
    }
  }

  static bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
  static bool _isUpperAscii(int c) => c >= 0x41 && c <= 0x5A;
  static bool _isLowerAscii(int c) => c >= 0x61 && c <= 0x7A;
  static bool _isHexDigit(int c) =>
      _isDigit(c) || (c >= 0x41 && c <= 0x46) || (c >= 0x61 && c <= 0x66);
  static bool _isIdentStart(int c) =>
      _isUpperAscii(c) || _isLowerAscii(c) || c == 0x5F;
  static bool _isIdentPart(int c) => _isIdentStart(c) || _isDigit(c);
}
