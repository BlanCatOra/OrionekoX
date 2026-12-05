import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';

/// 设置搜索只匹配入口名称及常用术语。
enum OxSearchSetting {
  appearance('外观与主题', '偏好', OxSubRouteId.appearanceHub, 'theme 皮肤 深色模式 配色'),
  wallpaper('壁纸与背景', '偏好', OxSubRouteId.appearanceWallpaper, 'wallpaper 背景图'),
  font('字体设置', '外观与主题', OxSubRouteId.appearanceFont, 'font 字号 字体大小'),
  motion('减弱动效', '偏好', OxSubRouteId.appearanceMotion, 'motion 动画 减少动态效果'),
  startup('默认起始页', '偏好', null, '启动页 首页 startup'),
  doubleBackToExit('返回两次回到桌面', '偏好', null, '返回 退出 桌面 防误触 back exit double'),
  providers('Provider', '模型与 Agent', OxSubRouteId.providers, '服务商 模型 API Key base URL'),
  agents('Agent', '模型与 Agent', OxSubRouteId.agentWorkspace, '智能体 角色'),
  persona(
    '提示词插件',
    '模型与 Agent',
    OxSubRouteId.agentPersona,
    '人设与资料 共享资料 角色设定 写作风格 日常聊天 词库 模块 persona prompt',
  ),
  tools('工具与 MCP', '模型与 Agent', OxSubRouteId.toolChain, '工具链 tool'),
  mcp('MCP 服务器管理', '工具与 MCP', OxSubRouteId.mcpServers, 'mcp server stdio 提示词模板'),
  skills('Skills 管理', '工具与 MCP', OxSubRouteId.skillsManage, '技能 skill'),
  context('上下文压缩', '模型与 Agent', OxSubRouteId.contextGovernance, 'context compact token 预算'),
  memory('记忆系统', '工作空间与数据', OxSubRouteId.memoryWorkbench, 'memory BGE 全文检索 记忆整理'),
  workspace('工作区', '工作空间与数据', OxSubRouteId.workspaceFiles, 'workspace 文件工作区'),
  terminal('终端设置', '工作空间与数据', OxSubRouteId.terminalSettings, 'terminal Ubuntu 容器 键盘 IME'),
  automation('自动化规则', '工作空间与数据', OxSubRouteId.automationRules, 'workflow 工作流 定时任务'),
  permissions('权限', '工作空间与数据', OxSubRouteId.permissions, 'permission Shizuku 无线调试'),
  phoneDisplay('手机副屏', '工作空间与数据', OxSubRouteId.phoneDisplay, '虚拟屏 后台屏 独立屏 手机操控 Shizuku display'),
  networkProxy('网络', '系统', OxSubRouteId.networkProxy, 'proxy mihomo clash flclash vless tailscale exit node vpn 代理 节点 订阅 tailnet 网络'),
  data('数据、备份与隐私', '工作空间与数据', OxSubRouteId.dataSecurityHub, '数据安全 privacy'),
  backup('备份与导入导出', '数据、备份与隐私', OxSubRouteId.backup, 'backup 恢复 oxbak 迁移'),
  credentials('凭据保险箱', '数据、备份与隐私', OxSubRouteId.credentials, 'credentials 凭证 密钥'),
  notifications('通知与语言', '系统', OxSubRouteId.notifications, 'notifications language 语言'),
  assessments('心理测评', '系统', OxSubRouteId.assessments, '量表 人格 自测 大五 IPIP'),
  systemAssistant(
    'Android 助手',
    '系统',
    OxSubRouteId.systemAssistant,
    '默认数字助理 语音助手 assistant 快捷设置 磁贴 系统操作审批 预设审批 自动执行',
  ),
  assistantSession(
    '绑定会话',
    'Android 助手',
    OxSubRouteId.systemAssistant,
    '固定会话 会话绑定 绑定 Agent 跟随当前聊天',
  ),
  assistantVolume(
    '音量键快捷方式',
    'Android 助手',
    OxSubRouteId.systemAssistant,
    '音量键 音量加键 音量减键',
  ),
  assistantWake(
    '呼名唤醒',
    'Android 助手',
    OxSubRouteId.systemAssistant,
    '唤醒词 唤醒称呼',
  ),
  accessibility('无障碍', '系统', OxSubRouteId.accessibility, 'accessibility 辅助功能'),
  diagnostics('开发者诊断', '系统', OxSubRouteId.diagnostics, 'diagnostics 调试 日志'),
  guide('使用教程', '系统', OxSubRouteId.guide, '入门 帮助 首次配置 guide tutorial'),
  about('关于 OrionekoX', '系统', OxSubRouteId.about, 'about 版本号');

  const OxSearchSetting(this.title, this.group, this.route, this.aliases);

  final String title;
  final String group;
  final OxSubRouteId? route;
  final String aliases;

  static const _assistantSectionParam = 'assistantSection';

  bool get isAssistantSection =>
      route == OxSubRouteId.systemAssistant && this != systemAssistant;

  Map<String, String> get routeParams =>
      isAssistantSection ? {_assistantSectionParam: name} : const {};

  static OxSearchSetting? assistantSectionOf(Map<String, String> params) {
    final name = params[_assistantSectionParam];
    return values
        .where((setting) => setting.isAssistantSection && setting.name == name)
        .firstOrNull;
  }

  double score(String term) {
    final android = OxSystemAssistant.isAndroid;
    if ((route == OxSubRouteId.systemAssistant ||
            this == phoneDisplay ||
            this == doubleBackToExit) &&
        !android) {
      return 0;
    }
    final name = title.toLowerCase();
    if (name == term) return 1;
    if (name.contains(term)) return 0.91;
    final keywords = this == permissions && !android
        ? 'permission 工具权限'
        : aliases.toLowerCase();
    return keywords.contains(term) ? 0.75 : 0;
  }
}
