import 'dart:convert';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

import 'ox_operit_linux_trial.dart';

class OxOperitTsImport {
  const OxOperitTsImport({
    required this.specifier,
    this.originalSpecifier,
    this.line,
    this.column,
  });

  final String specifier;
  final String? originalSpecifier;
  final int? line, column;
}

class OxOperitTsUnit {
  const OxOperitTsUnit({required this.output, this.imports = const []});

  final String output;
  final List<OxOperitTsImport> imports;
}

class OxOperitTypeScript {
  const OxOperitTypeScript({this._newLinuxTrial = OxOperitLinuxTrial.new});

  final OxOperitLinuxTrial Function() _newLinuxTrial;

  static const _version = '5.9.3';
  // SHA-256 of the compiler, a NUL, the adapter, and the NUL-delimited operit-cjs-1 format.
  static const compilerKey =
      'c78bc3a69ad1b07d79f199fa0dc01a9f1cb0ba1dd9576b5cdb9859f4387223fc';
  static const maxModuleBytes = 96 * 1024;
  static const _maxResultBytes = 1024 * 1024;
  static const _channel = MethodChannel('orionekox/operit_script');
  static final _invalidPath = RegExp(r'[:\\\x00-\x1f\x7f]');
  static const _invalidResult = FormatException('TypeScript 编译器返回了无效结果');

  Future<OxOperitTsUnit> transpile({
    required String fileName,
    required String source,
    bool inspectOnly = false,
    void Function()? checkCurrent,
  }) async {
    final lower = fileName.toLowerCase();
    if (utf8.encode(fileName).length > 1024 ||
        _invalidPath.hasMatch(fileName) ||
        fileName
            .split('/')
            .any((part) => part.isEmpty || part == '.' || part == '..') ||
        (inspectOnly
            ? !lower.endsWith('.js')
            : !lower.endsWith('.ts') || lower.endsWith('.d.ts'))) {
      throw FormatException('脚本文件名无效：$fileName');
    }
    if (utf8.encode(source).length > maxModuleBytes) {
      throw FormatException('$fileName 超过 96 KiB 脚本上限');
    }
    checkCurrent?.call();
    final raw = switch (defaultTargetPlatform) {
      TargetPlatform.linux => await _newLinuxTrial().transpile(
        fileName: fileName,
        source: source,
        inspectOnly: inspectOnly,
        checkCurrent: checkCurrent,
      ),
      TargetPlatform.android => await _compileOnAndroid(
        fileName,
        source,
        inspectOnly,
      ),
      _ => throw const FormatException('当前平台没有可用的 TypeScript 编译器'),
    };
    checkCurrent?.call();
    if (utf8.encode(raw).length > _maxResultBytes) throw _invalidResult;
    final result = jsonDecode(raw);
    if (result
        case {
          'version': _version,
          'fileName': final String name,
          'output': final String? output,
          'diagnostics': final List diagnostics,
          'imports': final List imports,
        }
        when name == fileName) {
      if (diagnostics.isNotEmpty) {
        if (diagnostics.first case {
          'message': final String message,
          'code': final Object code,
        }) {
          final diagnostic = diagnostics.first as Map;
          final (line, column) = _position(diagnostic);
          final location = line == null
              ? fileName
              : '$fileName:$line:${column ?? 1}';
          final label = code is int ? 'TS$code' : code;
          throw FormatException('$location $label $message');
        }
        throw _invalidResult;
      }
      if (output == null) throw _invalidResult;
      if (utf8.encode(output).length > maxModuleBytes) {
        throw FormatException('$fileName 的编译结果超过 96 KiB 脚本上限');
      }
      return OxOperitTsUnit(
        output: output,
        imports: List.unmodifiable(imports.map(_readImport)),
      );
    }
    throw _invalidResult;
  }

  static Future<String> _compileOnAndroid(
    String fileName,
    String source,
    bool inspectOnly,
  ) async {
    try {
      return await _channel.invokeMethod<String>('compileTypeScript', {
            'fileName': fileName,
            'source': source,
            'inspectOnly': inspectOnly,
          }) ??
          (throw _invalidResult);
    } on MissingPluginException {
      throw const FormatException('当前版本没有可用的 TypeScript 编译器');
    } on PlatformException catch (error) {
      throw FormatException(error.message ?? 'TypeScript 编译失败');
    }
  }

  static OxOperitTsImport _readImport(Object? entry) {
    if (entry case {'specifier': final String specifier}
        when specifier.isNotEmpty) {
      final row = entry as Map;
      final (line, column) = _position(row);
      return OxOperitTsImport(
        specifier: specifier,
        originalSpecifier: row['originalSpecifier'] as String?,
        line: line,
        column: column,
      );
    }
    throw _invalidResult;
  }

  static (int?, int?) _position(Map row) => (
    row['line'] is int ? row['line'] as int : null,
    row['column'] is int ? row['column'] as int : null,
  );
}
