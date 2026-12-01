part of 'skills_manage_page.dart';

typedef _SkillCatalogEntry = ({String name, String title, String description});

const _skillCatalog = <_SkillCatalogEntry>[
  (name: 'ox-document-review', title: '文档审阅', description: '检索工作区资料，汇总事实、差异和出处。'),
  (name: 'ox-reading-notes', title: '阅读笔记', description: '按篇章整理观点、摘录和待核实问题。'),
  (name: 'ox-day-plan', title: '行程与待办', description: '把约定整理成可执行的日程和待办。'),
];
