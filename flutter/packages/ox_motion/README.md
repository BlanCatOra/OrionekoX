# ox_motion

应用的转场、手势与触控反馈。组件通过 OxMotionScope 读取全局动效和减弱动效设置。

## 手势与转场

| 原语 | 组件 | 物理规律与说明 |
| --- | --- | --- |
| 磁吸吸附 | `OxMagneticSnap` | 拖出范围 1:1 跟手，进入半径 `R` 后按滞回阈值以弹簧吸入锚点 |
| 速度形变 | `OxVelocityDeform` | 随拖拽瞬时速度沿运动轴拉伸（上限 20%），松手过阻尼弹回 |
| 分层视差 | `OxLayeredParallax` | 后层 `0.3x` / 中层 `0.6x` / 前层 `1.0x` 三层位移差，停稳回位 |
| 滚动聚焦 | `OxScrollFocusStrip` | 靠近视口中心的条目放大聚焦、离轴缩小，适合卡片轮播与预设标本 |
| 液态指示 | `OxLiquidIndicator` / `OxLiquidTabBar` | 选中滑块先沿方向拉伸再收缩并轻回弹，严控边界不越槽 |
| 原位展开 | `OxInPlaceExpandable` / `OxInPlaceExpandRoute` | 自原坐标向四周铺满全屏，关闭精确缩回原位 |
| 面板展开 | `OxAnchoredReveal` | 轮廓从触发位置向外展开，子节点保持原布局 |
| 内容对比 | `OxImageCompare` | 同一画幅裁切两层内容，支持拖动分隔线和键盘调节 |
| 跟手转场 | `OxSwipeBackRoute` / `OxSwipeBackGestureDetector` | 边缘右滑 1:1 跟手，过半或甩动速度达标提交返回，否则弹回 |
| 碰撞推挤 | `OxCollisionCanvas` / `OxCollisionPhysicsEngine` | 2D 弹性碰撞与质量比动量传递，禁止穿透，停稳后保持新位置 |

## 反馈与控件

- `OxSpringReveal`：单次过阻尼弹簧入场容器，支持阶梯延时且在减弱动效下零计时器直落位。
- `OxSpringStepper`：弹簧步进器（`− / 数值 / +`），支持等宽表格数字、边界自动柔化禁用、触觉反馈与阻尼弹簧脉冲。
- `OxTactileDetentBar`：支持刻度吸附、跨档触觉、方向键和读屏调节。配置 `commitOnRelease` 时，拖动预览档位，松手提交。
- `OxElasticAccordion`：物理弹性折叠容器，结合旋转箭头与 `OxAnimatedSize` 安全高度过渡。
- `OxSpringSwitch`：物理弹簧胶囊开关，支持按压横向拉伸、1:1 手指拖拽拨动、甩速提交与无障碍语义。
- `OxSpringBadge`：显隐弹性弹出、文案或数值变化触发阻尼脉冲的状态与计数徽章。
- `OxAnimatedSize`：遵循 `OxMotionScope` 的安全尺寸过渡容器，减弱动效归零时自动旁路原生 `AnimatedSize`，避免 `RenderAnimatedSize` 布局期异常。
- `OxDragDismissSheet`：底部弹层物理下拉关闭包装，向下 1:1 跟手、向上 0.18x 橡皮筋阻尼，超阈值或甩速关闭。
- `OxParallaxHeader`：滚动偏移驱动的顶栏视差头图容器。
- `OxInteractivePhysicsCard`：三维倾角（默认最大 3.2°）与弹簧按压回弹卡片。
- `OxSkeletonShimmer` 的扫光与可选的沿边流光共用时间轴。离开视口、切到后台或减弱动效时保留静态占位。
- `OxDotGrid` 提供适配容器大小的静态点阵，可作为图片生成占位的底纹。
- `OxImageReveal` 接收图片首帧事件，在原画幅内以软边揭开画面。缓存命中和减弱动效时即时呈现。
- `OxFlutedTexture` 以材质颜色绘制静态竖纹，可与扫光组合用于等待反馈。
- `OxInlineTextMorph` 在同一位置交接状态文案，读屏保留当前状态。
- `OxStatusMorph` 依照调用方提供的状态更新符号，状态变化时播放一次粒子形变。
- `OxLevelGlow` 用归一化输入电平调整局部光晕亮度，适用于语音输入反馈。
- `OxSpringCounter` / `OxRollingCounter`：等宽数字（`tabularFigures`）弹簧滚动计数器。
- `OxSpringProgressBar`：支持离散刻度分隔的弹簧进度条。
- `OxWaveformScrubBar`：支持轮次分簇（`groupCount`）与实时拖拽寻址的声学波形条。
- `OxFillProgressCard`、`OxExpandableTrayCard`、`OxMagnifyDock`、`OxScrollCollapseFab`、`OxCopyFeedbackButton`、`OxErrorShake`、`OxRadialThemeReveal`、`OxSpringPress`。

## 测试

在该组件目录运行：

```bash
flutter test
```
