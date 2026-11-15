# OrionekoX 前端架构与维护说明

## 1. 目录结构与模块职责

```text
lib/
  app/
    ox_router.dart          # 主导航枚举、每标签页独立二级栈、ox:// 深链解析
    ox_providers.dart       # 全局 Agent、会话、主题、字号、背景强度与草稿持久化状态
    ox_lifecycle.dart       # 冷启动位置恢复、前后台切换持久化协调
    ox_shell.dart           # 移动端底栏 (<840dp) / 桌面端侧栏 (>=840dp) 响应式外壳
  core/
    design_tokens/
      ox_tokens.dart        # 语义颜色、排版、间距、圆角、组件几何、材质与动效令牌
      ox_themes.dart        # paperInk、obsidianGlass、terminalMono 三套主题预设
      ox_theme_scope.dart   # InheritedWidget 令牌分发与无障碍缩放宿主
    services/
      ox_persistence_service.dart   # 本地 JSON 状态持久化
      ox_chat_stream_service.dart   # SSE 流式响应客户端与按会话归档
      ox_memory_fts_service.dart    # SQLite FTS5 可重建记忆索引引擎
      ox_mcp_process_service.dart   # MCP stdio 子进程与 JSON-RPC 2.0 管理
      ox_file_picker_service.dart   # 平台文件选择器桥接与 16 MB 上限校验
    widgets/                # 共用组件、浮层、九态视图与动效原语
  features/                 # 对话、记忆、上下文治理、工具链、Agent、生活、资料、外观、安全、跨端
```

## 2. 设计令牌消费约定

- 全部页面从 `OxThemeScope.of(context)` 读取颜色、排版、间距、圆角与材质参数，不直接硬编码色值或魔数。
- 首页与全应用冷启动默认使用深色 `OxThemeVariant.obsidianGlass`，并通过 `OxThemeHost` 响应字号倍率（`0.85–1.35`）与高对比度选项。
- 危险操作统一使用 `tokens.colors.danger`，语义化轻操作使用 `OxButtonTone.tintedCapsule`。

## 3. 共用组件库清单

- 交互控件：`OxButton`（含 `tintedCapsule` 胶囊态）、`OxCard`（玻璃档位自动切换）、`OxListTile`、`OxTextField`（内联校验与密钥显隐）、`OxBadge`。
- 浮层与反馈：`OxDialog`（`confirm` / `alert` / `prompt`）、`OxSheet`（键盘避让与大字滚动约束）、`OxToast`。
- 状态与动效：`OxEmptyState`、`OxErrorState`、`OxLoadingState`、`OxBoundaryStateView`、`OxCollapsible`、`OxFadeSlideIn`、`OxSavePulse`。

## 4. 路由与状态管理约定

- `OxRouter` 为 5 个主导航（对话、记忆、生活、工作区、设置）分别维护二级页面返回栈，并支持 `ox://chat/{id}`、`ox://memory/{id}`、`ox://settings/{section}` 深链直达。
- `OxAppProviders` 持有全局状态并接入 `OxPersistenceService`，在主题切换、Agent/会话变更、字号调整与终端草稿输入时同步落盘。

## 5. 测试组织与运行方式

- `test/design_specs_test.dart`：验证设计令牌、主题切换、排版层级、间距分层与组件语义。
- `test/backend_services_test.dart`：验证持久化恢复、SSE 增量解析、SQLite FTS5 索引查询与 MCP 管理页渲染。
- `test/theme_render_test.dart`、`test/performance_font_device_test.dart`：验证三套主题渲染与多屏幕尺寸、字号缩放组合。
- 执行静态检查与全量测试：

```bash
flutter analyze lib
flutter test
```
