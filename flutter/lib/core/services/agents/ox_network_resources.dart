import 'package:orionekox/core/services/tools/ox_skill_store.dart';

/// 内置「网络资源」条目（1 个本地梗词库 + 8 个社区提示词组合包）。
///
/// 全部条目默认关闭，由用户在「提示词插件 -> 网络资源」中一键启用或停用；
/// 启用后按当前对话是否支持本地工具索引（`skill_read`）自适应注入：
/// 支持时仅注入简短索引与按需读取入口，不支持时直接注入完整提示词正文。
class OxNetworkResourceItem {
  const OxNetworkResourceItem({
    required this.id,
    required this.title,
    required this.summary,
    required this.category,
    required this.sourceName,
    required this.sourceRepo,
    required this.license,
    required this.indexHint,
    required this.promptBody,
    this.isCasualDictionary = false,
  });

  final String id;
  final String title;
  final String summary;
  final String category;
  final String sourceName;
  final String sourceRepo;
  final String license;
  final String indexHint;
  final String promptBody;
  final bool isCasualDictionary;

  String get moduleSkillName => 'net:$id';
}

abstract final class OxNetworkResources {
  static const casualSlangId = 'casual_slang';
  static const attributionNotice =
      '内置「网络资源」仅收录精选开源提示词索引与使用框架，版权与解释权归各自原作者及仓库所有；'
      '如原作者或权利方希望修改署名或下架对应条目，可通过项目 Issues 联系移除。';

  static const items = <OxNetworkResourceItem>[
    OxNetworkResourceItem(
      id: casualSlangId,
      title: '日常聊天与本地梗词库',
      summary: '顺着对方话头自然接梗，按对话语气匹配本地词库词例。',
      category: '表达与词库',
      sourceName: 'OrionekoX 内置词库',
      sourceRepo: 'builtin://ox-casual-dictionary',
      license: 'Builtin',
      indexHint: '日常闲聊、接梗、口语化回应；支持按用户输入匹配词库，或用 skill_read 读取 net:casual_slang。',
      promptBody: '顺着对方刚说的细节聊，用自己的口吻。轻松时偶尔接一个贴切的梗，也可以改成自己的说法。'
          '对方没接就让它过去。认真说事、倾诉或争执时，直接回应对方在意的事。'
          '玩笑的亲昵程度随彼此的关系调整；避免强行刷梗或生硬复读。',
      isCasualDictionary: true,
    ),
    OxNetworkResourceItem(
      id: 'nuwa-skill',
      title: '女娲 · 专家视角蒸馏 (nuwa-skill)',
      summary: '整理公开资料，提炼人物的心智模型、表达习惯与决策边界。',
      category: '人物与创作',
      sourceName: '花叔 (alchaincyf/nuwa-skill)',
      sourceRepo: 'https://github.com/alchaincyf/nuwa-skill',
      license: 'MIT',
      indexHint: '需要模仿特定领域专家思维框架、蒸馏人物方法论或构建深度顾问视角时使用。',
      promptBody: '''## 女娲 · 专家视角蒸馏框架
当你被要求以某位专家/创作者/思考者的视角分析问题或构建其思维框架时：
1. **核心原则提取**：先提炼 3–5 条对方反复坚持的第一性原理与取舍边界（而非泛泛生平）。
2. **判断 heuristic**：总结对方面对权衡时常用的启发式规则（例如“先看单位经济再谈规模”）。
3. **表达与反直觉视角**：保留其典型的论证结构、常见反驳对象与谨慎边界；不确定的史实明确标注推断。
4. **输出结构**：先给结论与关键分歧点，再展开推理链，最后给出可验证的行动建议。''',
    ),
    OxNetworkResourceItem(
      id: 'last30days-skill',
      title: '近 30 天动态调研 (last30days-skill)',
      summary: '汇总最近 30 天的公开讨论、版本变化与研究资料。',
      category: '调研与情报',
      sourceName: 'Matt Van Horn (mvanhorn/last30days-skill)',
      sourceRepo: 'https://github.com/mvanhorn/last30days-skill',
      license: 'MIT',
      indexHint: '需要追踪某个技术、产品或话题最近 30 天的变化、社区口碑与一手动态时使用。',
      promptBody: '''## 近 30 天动态调研工作流
开展近期动态调研时遵循以下流程：
1. **明确时间窗口与关键词**：锚定最近 30 天，区分官方公告、核心维护者发言、社区实测与二手转述。
2. **多源交叉验证**：至少对比 2 类独立信源（如发布日志 + 社区讨论/Issue），标注发布日期。
3. **区分事实与观点**：将已验证变更、仍存争议的路线问题、尚未证实的传闻分层呈现。
4. **结论格式**：按「关键变化 -> 影响评估 -> 后续观察点」输出，注明检索盲区或时间截止点。''',
    ),
    OxNetworkResourceItem(
      id: 'social-media-research-skills',
      title: '社媒热点与评论分析 (social-media-research-skills)',
      summary: '查找社媒热门帖子，分析评论反馈、视频转录与用户口碑。',
      category: '调研与情报',
      sourceName: 'ScrapeCreators (ScrapeCreators/social-media-research-skills)',
      sourceRepo: 'https://github.com/ScrapeCreators/social-media-research-skills',
      license: 'MIT',
      indexHint: '需要查找热门帖子、分析评论区情绪与视频转录内容或提炼用户口碑时使用。',
      promptBody: '''## 社媒热点、评论与转录分析框架
进行社媒帖子、评论区与视频内容分析时：
1. **热门样本筛选**：优先对比高互动原帖与典型长评，区分真实体验反馈与情绪化刷屏。
2. **评论与转录提炼**：从视频字幕/转录文本和评论区拆解核心观点、高频痛点、夸赞点与争议焦点。
3. **证据引用**：每条重要结论附上具体场景描述与典型原话特征，说明样本偏向与平台语境。
4. **可执行产出**：最后收敛为 3 条可直接落地的产品优化或内容选题建议。''',
    ),
    OxNetworkResourceItem(
      id: 'muse-grok-x-search',
      title: 'X 平台公开检索策略 (muse-grok-x-search)',
      summary: '搜索 X 上的公开帖子、回复与实时热点脉络。',
      category: '搜索与检索',
      sourceName: 'kgmkm (kgmkm/muse-grok-x-search)',
      sourceRepo: 'https://github.com/kgmkm/muse-grok-x-search',
      license: 'MIT',
      indexHint: '需要在 X 平台检索公开帖子、回复讨论或追踪关键人物发言脉络时使用。',
      promptBody: '''## X 平台高效检索策略
规划或执行 X 平台信息检索时：
1. **查询词拆分**：同时构造英文核心术语 + 中文常见译名 + 核心账号 handle（from: / since: / until: 思路）。
2. **信噪比过滤**：优先定位当事人、核心贡献者与原始长文 thread，剔除无信息量的转发复读。
3. **时间线还原**：按时间正序还原关键节点与反转，标出引用原帖的上下文。''',
    ),
    OxNetworkResourceItem(
      id: 'scrapling',
      title: '网页内容提取与抓取策略 (Scrapling)',
      summary: '面向动态页面与复杂 DOM 的分层抓取、解析与容错降级方案。',
      category: '工程与抓取',
      sourceName: 'Karim Shoair / D4Vinci (D4Vinci/Scrapling)',
      sourceRepo: 'https://github.com/D4Vinci/Scrapling',
      license: 'BSD-3-Clause',
      indexHint: '需要设计网页采集脚本、解析复杂 DOM 结构或处理动态加载与限流降级时使用。',
      promptBody: '''## 网页抓取与解析工程规范
编写或规划网页采集流程时：
1. **由轻到重选型**：先检查是否有公开 JSON 接口或静态 HTML，再考虑无头浏览器渲染，避免过度开销。
2. **稳健选择器**：优先语义属性、结构化数据（JSON-LD/Meta）与容错提取，不强依赖易变的随机 class。
3. **礼貌与合规边界**：控制并发与退避重试，遵守目标站点授权与访问控制，不绕过验证码或付费墙。''',
    ),
    OxNetworkResourceItem(
      id: 'concat',
      title: '视频剪辑与时间线编排 (Concat)',
      summary: '面向桌面视频剪辑的项目、素材与时间线编排工作流（可配合 MCP）。',
      category: '创作与剪辑',
      sourceName: 'jub0t (jub0t/Concat)',
      sourceRepo: 'https://github.com/jub0t/Concat',
      license: 'AGPL-3.0-or-later',
      indexHint: '需要规划视频剪辑项目结构、素材筛选、时间线轨道编排或通过 concat MCP 操作剪辑工程时使用。',
      promptBody: '''## Concat 视频剪辑与时间线编排规范
协助规划或通过 MCP 执行视频剪辑项目、素材与时间线操作时：
1. **工程与素材盘点**：先确认目标分辨率/帧率、素材清单、音视频轨道命名与时间码范围。
2. **粗剪到精剪**：按「开场钩子 -> 主叙事段 -> B-roll/字幕穿插 -> 转场与收尾」组织时间线，保留非破坏性编辑余地。
3. **原子化时间线操作**：批量调整片段裁切、音量包络或字幕对齐时，明确起止时间码与轨道索引并核对音画同步。''',
    ),
    OxNetworkResourceItem(
      id: 'muse-skills',
      title: 'Muse 中文工作与生活技能集 (muse-skills)',
      summary: '面向工作协作与日常效率的中文多步执行与提示词框架。',
      category: '效率与工作流',
      sourceName: 'jasonbitsmith (jasonbitsmith/muse-skills)',
      sourceRepo: 'https://github.com/jasonbitsmith/muse-skills',
      license: '上游仓库授权',
      indexHint: '需要执行复杂多步骤研究、长文写作规划或结构化任务拆解时使用。',
      promptBody: '''## Muse 通用多步工作流
处理跨阶段复杂任务时：
1. **先对齐目标与约束**：明确输入物、产出格式、验收标准与不确定假设。
2. **阶段化推进**：拆分为「信息收集 -> 方案对比 -> 执行产出 -> 自检核对」四个清晰阶段。
3. **自检清单**：交付前核对边界条件、数据引用一致性与遗漏项，不以模糊概括替代具体结果。''',
    ),
    OxNetworkResourceItem(
      id: 'museai-skills',
      title: 'MuseAI 工作流与创作协同 (MuseAI-Skills)',
      summary: '覆盖工作流编排、分镜脚本文案与多模态素材协同的实用规范。',
      category: '人物与创作',
      sourceName: 'win4r (win4r/MuseAI-Skills)',
      sourceRepo: 'https://github.com/win4r/MuseAI-Skills',
      license: '上游仓库授权',
      indexHint: '需要编写分镜脚本、图像/视频提示词工程或多模态内容策划时使用。',
      promptBody: '''## MuseAI 多模态创作协同规范
进行分镜、图文策划或视觉提示词编写时：
1. **画面可拍性**：把抽象情绪翻译成具体主体、景别、光线、构图、材质与动势。
2. **一致性锚点**：跨镜头保持主角外貌、服饰、色调与时代背景的固定描述词。
3. **双语/结构化输出**：同时提供可读中文说明与可直接复制的结构化生成提示词及负向约束。''',
    ),
  ];

  static OxNetworkResourceItem? byId(String id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  /// 支持 `skill_read(source: 'module', name: 'net:<id>')` 按需读取网络资源全文。
  static OxSkillEntry? readModuleEntry(String name) {
    if (!name.startsWith('net:')) return null;
    final item = byId(name.substring(4));
    if (item == null) return null;
    return OxSkillEntry(
      name: item.moduleSkillName,
      source: OxSkillSource.official,
      version: '1',
      description: '${item.title}（${item.sourceName}）',
      body: '${item.promptBody}\n\n---\n来源：${item.sourceName} (${item.sourceRepo}) · ${item.license}',
    );
  }

  /// 构造注入到系统提示词/回合上下文的「网络资源」片段。
  ///
  /// - [supportsIndex] 为 `true`（当前对话可使用 `skill_read`）时，仅注入轻量索引条目，
  ///   让模型按需调用 `skill_read(action: "read", source: "module", name: "net:<id>")` 读取；
  /// - [supportsIndex] 为 `false` 时，直接把已启用条目的完整 `promptBody` 注入提示词。
  static String buildPromptInjection(
    Set<String> enabledIds, {
    required bool supportsIndex,
    String? casualHints,
  }) {
    if (enabledIds.isEmpty) return '';
    final enabled = items.where((item) => enabledIds.contains(item.id)).toList();
    if (enabled.isEmpty) return '';

    final buf = StringBuffer();
    if (supportsIndex) {
      buf.writeln('## 已启用的网络资源（按需索引）');
      buf.writeln(
        '以下资源已启用；需要展开完整规范时，调用 skill_read(action: "read", source: "module", name: "net:<id>")。',
      );
      for (final item in enabled) {
        buf.writeln('- `${item.moduleSkillName}` · ${item.title}：${item.indexHint}');
        if (item.isCasualDictionary &&
            casualHints != null &&
            casualHints.trim().isNotEmpty) {
          buf.writeln('  本轮匹配词例：\n${casualHints.trim()}');
        }
      }
      return buf.toString().trimRight();
    }

    buf.writeln('## 已启用的网络资源（直接注入）');
    for (final item in enabled) {
      buf.writeln('### ${item.title}');
      buf.writeln(item.promptBody.trim());
      if (item.isCasualDictionary &&
          casualHints != null &&
          casualHints.trim().isNotEmpty) {
        buf.writeln('\n#### 日常聊天词例\n${casualHints.trim()}');
      }
      buf.writeln();
    }
    return buf.toString().trimRight();
  }
}
