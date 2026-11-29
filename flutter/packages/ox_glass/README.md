# ox_glass

应用的玻璃表面、纸张纹理和浮层组件。

## 导出组件

- `OxGlassMetricTile`：倒角指标卡，结合 1px 双色倒角光沿与等宽数字排版，承载遥测与统计指标。
- `OxMaterialBevelFrame`：双色 1px 倒角光学外框，单层绘制顶部受光沿与底部接触影沿，适配深浅仪器面板。
- `OxAmbientHaloBackdrop`：三段指数衰减 `RadialGradient` 氛围光晕层，自动隔离重绘边界且不拦截手势。
- `OxGlassBottomBar`：底部光学毛玻璃操作栏，内置安全区留白、顶部细描边与安全回退渲染。
- `OxGlassSegmentedTrack` & `OxGlassSegmentOption`：光学毛玻璃同心分段滑轨，基于 `OxConcentricRadius.compute` 自动推导内胶囊圆角并平滑滑移。
- `OxAdaptiveBackdropScrim`：主题自适应径向暗角背景遮罩，支持受 `oxGlassEnabled` 门控的轻量背景模糊与点击关闭回调。
- `OxGlassSurface` & `OxGlassBlurTier`（`none` / `staticBlur` / `live`）：分级毛玻璃表面，支持饱和度补偿、顶部高光与桌面/低性能回退色（受全局开关 `oxGlassEnabled` 控制）。
- `OxGlassPill`：统一状态胶囊与操作胶囊，支持状态圆点、前后置图标、分级模糊与无障碍语义标签。
- `OxGlassHeaderBar`：半透明毛玻璃顶栏容器，内置顶部安全区留白与底部细描边分隔线。
- `OxFrostedSheetSurface`：底部弹层与悬浮对话框专用毛玻璃外壳，带可选拖拽指示条与底部安全区适配。
- `OxRefractiveBackdrop`：对屏幕上的当前背景取样，在圆角边缘按各边法线折射。`OxGlassReveal` 让弹层淡入时的玻璃继续采样原页面。支持的 Impeller 后端使用折射，其余后端沿用高斯模糊。
- `OxAdaptiveCardShell`：统一纸墨、深色玻璃、深色终端与星仪素纸四套主题的卡片边界外壳，提供顶部高光檐线、可选棉纸噪点层与 `innerRadiusFor(inset)` 同心内圆角推导。
- `OxSpotlightSurface`：指针跟随径向柔光表面，在按压或划过时投射光学高光并在松手后平稳淡出。
- `OxFloatingDock`：悬浮扩展键停靠坞容器。
- `OxConcentricRadius`、`OxPaperNoiseOverlay`、`OxLuminousDivider`、`OxDashedBorderBox`、`OxTiltSpecularCard`。

## 测试

在该组件目录运行：

```bash
flutter test
```
