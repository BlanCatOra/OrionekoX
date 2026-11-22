# ox_chat (`v0.9.0`)

OrionekoX 对话阅读排版、语法高亮、GFM 提示框、内联代码差异、思考轨迹与消息微交互 Flutter 组件库。

## 导出组件

- `OxQuoteBanner`：书刊级消息引用与回复条，采用圆角裁剪 + 内置 3dp 强调色竖轨，支持作者署名、时间标签、点击定位与一键清除回调。
- `OxCodeBlockCard`：独立可复用的书刊级语法高亮代码/日志卡片，内置语言徽章、行数统计、一键复制反馈、可选等宽行号边栏与窄屏横向安全滚动。
- `OxEditorialMarkdown` & `OxEditorialMarkdownTheme`：书刊级 Markdown 渲染引擎，支持多级标题、引用块、GFM 提示框（`> [!NOTE|TIP|IMPORTANT|WARNING|CAUTION]`）、任务列表、全宽自适应管道表、双栏摘要表、未闭合流式代码围栏、行号代码块、`diff` 围栏自动切换 `OxCodeDiffView` 以及 `onTapLink` 链接回调。
- `OxSyntaxHighlighter` & `OxSyntaxPalette`：零外部依赖词法语法高亮器，支持 Dart / JSON / Python / TypeScript / JavaScript / Shell / SQL / YAML 等语言，内置四套 WCAG AA 主题配色板（`paperInk` / `obsidianGlass` / `terminalMono` / `orreryAstral`）。
- `OxCodeDiffView` & `OxCodeDiffPalette`：标准 Unified Diff 解析与双列行号差异视图，提供 `+N / -M` 变更统计胶囊、全宽整行背景填充与一键复制。
- `OxThinkingAccordion`：可折叠深度思考轨迹手风琴，带竖向时间轨、流式呼吸灯与 `reduceMotion` 安全切换。
- `OxToolCallBadge` & `OxToolCallState`：紧凑工具调用状态胶囊，支持运行态脉动、完成态图标与等宽耗时。
- `OxCitationStrip` & `OxCitationChip`：编号记忆/事实来源溯源条，支持置信度百分比、过时删除线态与点击回调。
- `OxMessageActionBar` & `OxMessageQuickAction`：助手消息底部微交互栏，集成弹簧复制反馈、快捷动作与等宽时间戳。
- `OxPromptSuggestionBar` & `OxPromptSuggestion`：开场快捷指令栏，支持等宽平铺或带右侧柔化边缘的横向滚动。
- `OxComposerCapsule`：悬浮毛玻璃输入胶囊容器，统一前置动作、模式槽、垂线分隔与尾部操作位。
- `OxToolTimeline` & `OxToolTimelineStep`：纵向多步工具执行链时间轴，集成状态节点、耗时统计与可展开参数输出明细。
- `OxStreamingStatusPill`：克制静谧的流式生成状态胶囊，支持低幅呼吸圆点（减弱动效静默）、等宽数字遥测与停止按钮。
- `OxStreamingCaret`：流式输出等宽光标。

## 测试

```bash
cd packages/ox_chat && flutter test
```
