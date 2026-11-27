import 'dart:convert';

import 'package:yaml/yaml.dart';

import '../attachments/ox_workspace_documents.dart';
import '../attachments/ox_workspace_store.dart';
import 'ox_skill_store.dart';

/// 用户在系统选择器中打开的单个 Agent Skills 文档。
abstract final class OxSkillDocument {
  static final _fence = RegExp(r'^---[ \t]*(?:\r\n|\n|\r|$)', multiLine: true);
  static final _name = RegExp(
    r'^[\p{L}\p{N}]+(?:-[\p{L}\p{N}]+)*$',
    unicode: true,
  );

  static OxSkillEntry parse(OxWorkspaceFile file) {
    if (file.name.toLowerCase() != 'skill.md') {
      throw const FormatException('请选择名为 SKILL.md 的技能文件');
    }
    final text = file.content;
    OxWorkspaceDocuments.validateVersion(file.name, text, bom: file.utf8Bom);
    final fences = _fence.allMatches(text).iterator;
    if (!fences.moveNext() || fences.current.start != 0) {
      throw const FormatException(
        '请在 SKILL.md 开头用 --- 包围 YAML，并填写 name 和 description',
      );
    }
    final start = fences.current.end;
    if (!fences.moveNext()) {
      throw const FormatException('YAML 文件头缺少单独一行的结束标记 ---');
    }
    final header = text.substring(start, fences.current.start);
    // 正文按普通文本文件的上限处理，单独约束需要解析的 YAML 结构。
    if (header.length > 65536 || utf8.encode(header).length > 65536) {
      throw const FormatException('技能文件的 YAML 文件头不能超过 64 KiB');
    }
    final Object? fields;
    try {
      fields = loadYaml(header);
    } on FormatException {
      throw const FormatException('技能文件头的 YAML 格式无效，请检查缩进、引号和重复字段');
    } on StackOverflowError {
      throw const FormatException('技能文件头的 YAML 嵌套过深');
    }
    if (fields is! YamlMap) {
      throw const FormatException('技能文件头须包含 name 和 description');
    }
    final nameNode = fields.nodes['name'];
    final name = switch (nameNode?.value) {
      String value => value.trim(),
      num _ || bool _ => nameNode!.span.text.trim(),
      _ => '',
    };
    if (name.runes.length > 64 ||
        !_name.hasMatch(name) ||
        name.toLowerCase() != name) {
      throw const FormatException('name 须为 1–64 个小写字母、数字或中文，可用单个连字符分隔');
    }
    final rawDescription = fields['description'];
    final description = rawDescription is String ? rawDescription.trim() : '';
    if (description.isEmpty ||
        description.runes.length > 1024 ||
        !OxWorkspaceDocuments.isTextContent(description)) {
      throw const FormatException('description 须为 1–1024 个字符的文字说明');
    }
    final metadata = fields['metadata'];
    final version = metadata is YamlMap ? metadata.nodes['version'] : null;
    final versionText = switch (version?.value) {
      String value => value.trim(),
      num _ => version!.span.text.trim(),
      _ => '',
    };
    final entry = OxSkillEntry(
      name: name,
      source: OxSkillSource.user,
      description: description,
      version: OxWorkspaceDocuments.isTextContent(versionText)
          ? versionText
          : '',
      frontmatter: text.substring(0, fences.current.end),
      utf8Bom: file.utf8Bom,
      body: text.substring(fences.current.end),
    );
    if (!entry.hasBody) throw const FormatException('请在 YAML 文件头之后填写技能正文');
    return entry;
  }

  static String exportText(OxSkillEntry skill) {
    if (!skill.hasBody) throw const FormatException('此技能记录没有可导出的正文');
    if (skill.frontmatter.isNotEmpty) return skill.frontmatter + skill.body;
    // 早期版本只保存了解析后的字段。JSON 字符串也是合法的 YAML 双引号标量。
    return [
      '---',
      'name: ${jsonEncode(skill.name)}',
      'description: ${jsonEncode(skill.description)}',
      if (skill.version.isNotEmpty) ...[
        'metadata:',
        '  version: ${jsonEncode(skill.version)}',
      ],
      '---',
      skill.body,
    ].join('\n');
  }
}
