/// Agent 设定文件的中性模板。
///
/// 与原生 `OxFileTemplates` 语义一致：
/// - `AGENTS.md`：Agent 的系统提示词与规则，运行时注入；文件只是人类可读镜像。
/// - `memory.md`：记忆事实源，由程序以 ⟦oxmem⟧ 块追加写入，**不预置模板**
///   （塞模板会在下次重写时被丢弃并误导用户）。
/// - `core.md`：由 memory.md 的 L3 条目派生写回，程序维护，**不预置**。
/// - `waifu.md`：回复与切句风格配置，用户可编辑。
///
/// 模板只写中性占位说明，不含任何人设细节、私人设定或示例数据。
library;

/// 新 Agent 的中性 AGENTS.md 模板。
String agentsMdTemplate(String? agentName) {
  final name = (agentName == null || agentName.trim().isEmpty)
      ? '这个 Agent'
      : agentName.trim();
  return '# $name\n'
      '\n'
      '## 身份\n'
      '（在这里写它是谁、负责什么。留空也可以正常使用。）\n'
      '\n'
      '## 语气与表达\n'
      '（例：简洁直接；中文作答；不确定就说不确定。）\n'
      '\n'
      '## 边界\n'
      '（例：不编造未验证的信息；涉及删除/发送等动作前先确认。）\n'
      '\n'
      '## 禁止\n'
      '（例：不执行未授权的跨应用操作。）\n';
}

/// 中性 waifu.md 模板：回复与切句风格的空骨架。
String waifuMdTemplate() {
  return '# waifu\n'
      '\n'
      '# 这个文件控制回复语气与切句风格；字段留空即使用默认行为。\n'
      '\n'
      '称呼：\n'
      '语气：\n'
      '切句：\n';
}

/// 需要为新文件铺模板的文件名集合。
///
/// `memory.md` 与 `core.md` 由程序维护，不在此列——预置会误导用户。
const Set<String> seededFileNames = <String>{'AGENTS.md', 'waifu.md'};

/// 是否需要为新文件铺模板：只认「文件不存在」，存在即视为用户领地。
///
/// 已存在的文件哪怕被用户清空也一律不动，避免覆盖手写内容。
bool shouldSeedTemplate({required bool fileExists}) => !fileExists;

/// 按文件名取模板；不该预置的文件返回 null。
String? templateFor(String fileName, {String? agentName}) {
  switch (fileName) {
    case 'AGENTS.md':
      return agentsMdTemplate(agentName);
    case 'waifu.md':
      return waifuMdTemplate();
    default:
      return null;
  }
}
