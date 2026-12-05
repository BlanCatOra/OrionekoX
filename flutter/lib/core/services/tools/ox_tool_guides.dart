import 'package:flutter/services.dart';

import 'ox_skill_store.dart';

/// 随应用提供的操作说明。正文在读取时从资源加载。
abstract final class OxToolGuides {
  static const app = 'ox-app.md';
  static const tools = 'ox-tools.md';
  static const memory = 'ox-memory.md';
  static const _effectSection = '<!-- chat_effect -->';

  static const catalog = <String, ({String description, String version})>{
    tools: (description: '工具目录、主动联系、确认与回执', version: '5'),
    memory: (description: '记忆分层、检索、写入与来源', version: '2'),
    app: (description: '应用工作区、作品与桌面卡片', version: '2'),
    'ox-container.md': (description: '本机 Ubuntu 容器与 CLI', version: '1'),
    'ox-devices.md': (description: '已配对电脑、Android 系统操作、手机副屏与共享文件', version: '5'),
    'netease-cloud-music.md': (description: '网易云音乐播放进度、歌词与队列', version: '2'),
  };

  /// 随包内置的 6 份工具指南显示标题（按界面展示顺序）。
  static const titles = <String, String>{
    tools: '工具指南',
    memory: '记忆指南',
    app: '应用与作品指南',
    'ox-container.md': '本机容器指南',
    'ox-devices.md': '设备与副屏指南',
    'netease-cloud-music.md': '网易云音乐指南',
  };

  static final _loaded = <(String, bool), OxSkillEntry>{};

  static Future<OxSkillEntry?> read(
    String name, {
    required bool includeChatEffect,
  }) async {
    final document = catalog[name];
    if (document == null) return null;
    final showEffect = name == app && includeChatEffect;
    final key = (name, showEffect);
    if (_loaded[key] case final cached?) return cached;

    final markdown = await rootBundle.loadString('assets/ox-guides/$name');
    final effectAt = name == app ? markdown.indexOf(_effectSection) : -1;
    final body = effectAt < 0
        ? markdown
        : showEffect
        ? markdown.replaceFirst(_effectSection, '')
        : '${markdown.substring(0, effectAt).trimRight()}\n';
    return _loaded.putIfAbsent(
      key,
      () => OxSkillEntry(
        name: name,
        source: OxSkillSource.official,
        version: document.version,
        description: document.description,
        body: body,
      ),
    );
  }

  static bool isCurrent(
    OxSkillEntry document, {
    required bool includeChatEffect,
  }) =>
      identical(_loaded[(document.name, false)], document) ||
      (includeChatEffect &&
          identical(_loaded[(document.name, true)], document));
}
