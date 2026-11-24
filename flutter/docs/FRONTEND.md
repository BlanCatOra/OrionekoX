# OrionekoX 前端架构与维护说明

## 1. 目录结构与模块职责

```text
lib/
  app/
    ox_shell.dart             # 顶部导航（应用 / 对话 / 终端）、双栏侧滑抽屉与设置中心宿主
    ox_v4_drawer.dart         # Agent 切换、会话列表与快速检索抽屉
    ox_providers.dart         # 全局 Provider、Agent、人设模块、权限模式、外观与持久化状态
    ox_provider_models.dart   # 多协议 Provider、模型能力与终端快捷键数据模型
    ox_router.dart            # 主导航路由与 ox:// 深链解析
    ox_lifecycle.dart         # 冷启动恢复与前后台切换持久化协调
  core/
    design_tokens/
      ox_tokens.dart          # 语义颜色、排版比例 sp()、间距、圆角、材质与动效令牌
      ox_themes.dart          # 纸墨（日/夜）、深色玻璃、终端单色、星仪素纸四套主题
      ox_sun_schedule.dart    # 离线 NOAA 日出日落计算与定位通道封装
      ox_theme_scope.dart     # InheritedWidget 令牌分发、日夜切换与无障碍缩放宿主
    services/                 # JSON 持久化、SSE 流式响应、SQLite FTS5、MCP、原生相册/文件与凭据库
    widgets/                  # 共用控件、弹簧底栏抽屉 OxSheet、定宽滑块与全局壁纸容器
  features/                   # 对话、终端、应用桌面、Provider、Agent、记忆、工具、工作区、外观与安全
packages/
  ox_motion/                  # 动效规范（250ms 进场 / 200ms 退场 / 300ms 页内位移）与弹簧控件
  ox_glass/                   # 毛玻璃、圆角滑轨与光学容器组件
  ox_chat/                    # Markdown、代码语法高亮、Unified Diff 与消息组件
```

## 2. 设计令牌与主题约定

- 页面统一从 `OxThemeScope.of(context)` 与 `OxMotionScope.of(context)` 读取颜色、字号比例 `t.typography.sp()`、间距、圆角、材质与动效配置，避免硬编码字号与色值。
- 四套内置主题保持一致的页面边距、圆角与控件几何，仅体现色彩与材质差异；「纸墨」支持浅色与深色双变体，默认跟随系统外观，也可切换为离线日出日落自动切换。
- 全局壁纸启用时通过 `OxGlobalWallpaperScope` 向全站页面透显背景。

## 3. 共用组件与浮层

- 交互控件：`OxButton`、`OxCard`、`OxListTile`、`OxTextField`、`OxSegmentedControl`、`OxChoiceChipGroup`、`OxSwitch`、`OxParameterSlider`、`OxSpringStepper`、`OxBadge`、`OxAvatar`。
- 浮层与反馈：`OxDialog`（`confirm` / `alert` / `prompt` / `promptInt`）、`OxSheet`（物理弹簧驱动与背景缩放）、`OxToast`。
- 页面骨架：`OxPageScaffold` 统一顶栏安全区、返回手势、壁纸透明适配与滚动间距。

## 4. 状态持久化与数据模型

- `OxAppProviders` 统一持有用户配置并接入 `OxPersistenceService`，在 Provider、Agent、模块化人设、权限策略、终端快捷键、应用桌面、外观与语言变更时实时写盘。
- 敏感密钥通过原生凭据加密通道存储，导出快照与诊断报告前执行脱敏处理。

## 5. 测试与验证

```sh
flutter analyze packages/ox_motion packages/ox_glass packages/ox_chat lib test
(cd packages/ox_motion && flutter test)
(cd packages/ox_glass && flutter test)
(cd packages/ox_chat && flutter test)
flutter test
```
