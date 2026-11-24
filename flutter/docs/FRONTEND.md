# Flutter 前端架构

## 页面与路由

- `lib/app/ox_shell.dart` 组装顶栏、主页面和设置入口。侧栏由 `ox_v4_drawer.dart` 提供。
- `lib/app/ox_router.dart` 管理页面路径与 `ox://` 深链。`lib/features/` 按对话、终端、应用桌面、记忆、设备等功能组织页面。
- `OxPageScaffold` 提供下级页顶栏、安全区与滚动布局。弹窗和底部面板共用 `OxDialog`、`OxSheet`。

## 主题与动效

颜色、字号、圆角与间距来自 `OxThemeScope`，转场和控件动效来自 `OxMotionScope`。新增页面应验证深浅主题、系统字号和软键盘下的布局。全局壁纸通过 `OxGlobalWallpaperScope` 提供。

`packages/ox_motion` 放共用转场和触控反馈，`packages/ox_glass` 放材质，`packages/ox_chat` 放 Markdown 和代码等消息组件。应用通过 `material_ui` 和 `cupertino_ui` 使用 Flutter 控件。

## 数据与平台

`OxAppProviders` 管理 Provider、Agent、主题与权限设置。`OxPersistenceService` 负责读写。模型协议、工具、会话和原生桥接位于 `lib/core/services/`。切换页面或会话时保留响应、工具调用和终端会话各自的归属。

记忆的源文件为 Markdown，SQLite FTS5 索引可以从源文件重建。Android 通道用于本地 PTY、文件与图片选择、凭据保护等系统能力。

[构建与测试](../../docs/DEVELOPMENT.md) · [发布 APK](../../docs/RELEASING.md)
