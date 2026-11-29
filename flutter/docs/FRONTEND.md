# Flutter 前端架构

## 页面与路由

- `lib/app/ox_shell.dart` 组装顶栏、主页面和设置入口。侧栏由 `ox_v4_drawer.dart` 提供。
- `lib/app/ox_router.dart` 管理页面路径与 `ox://` 深链。`lib/features/` 按对话、终端、应用桌面、记忆、设备等功能组织页面。
- `OxPageScaffold` 提供下级页顶栏、安全区与滚动布局。弹窗和底部面板共用 `OxDialog`、`OxSheet`。

## 主题与动效

颜色、字号、圆角与间距来自 `OxThemeScope`，转场和控件动效来自 `OxMotionScope`。新增页面应验证深浅主题、系统字号和软键盘下的布局。全局壁纸通过 `OxGlobalWallpaperScope` 提供。

`packages/ox_motion` 放共用转场和触控反馈，`packages/ox_glass` 放材质，`packages/ox_chat` 放 Markdown 和代码等消息组件。应用通过 `material_ui` 和 `cupertino_ui` 使用 Flutter 控件。

`OxPageRoute` 与 `OxSwipeBackRoute` 共用下级页面转场。应用内可从左侧边缘拖动返回，Android 的系统返回手势也可驱动这些页面。取消时页面从当前位置复位。表单套用 `OxUnsavedChangesGuard` 后，系统手势提交时先询问是否放弃编辑。减弱动态效果使用淡入淡出。

## 数据与平台

`OxAppProviders` 管理 Provider、Agent、主题与权限设置。`OxPersistenceService` 负责读写。模型协议、工具、会话和原生桥接位于 `lib/core/services/`。切换页面或会话时保留响应、工具调用和终端会话各自的归属。

记忆原文保存在应用状态文件旁的 `<状态文件名>.memory/memory.md`。每条记录包含归属 Agent。打开应用时从 Markdown 恢复记录并重建 SQLite FTS5 索引。修改先原子保存 Markdown，全文索引随后更新。

首次打开旧版数据时，应用将 JSON 内的记忆迁移到 Markdown。迁移成功后，下次保存应用状态时清理已迁移的字段。备份仍以原有 JSON 格式导出，导入中断时可在后续启动恢复。

会话设置中的「记忆范围」默认为关闭。配置 Harness 后可选择「仅本会话」或「当前 Agent」。每轮由应用从获准的 L0、L1、L2 中选取相关记录，发送给已确认支持该能力的桥接。授权绑定当前会话和连接。关闭授权、改绑 Agent 或删改已共享记录后，应用重新创建桥接会话。

Android 通道用于本地 PTY、文件与图片选择、凭据保护等系统能力。

[构建与测试](../../docs/DEVELOPMENT.md) · [发布 APK](../../docs/RELEASING.md)
