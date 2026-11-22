# ox_motion (`v0.9.0`)

OrionekoX 物理动效与触感微交互 Flutter 组件库。全部原语统一遵循 `OxMotionScope`（支持全局开关、时长倍率与无障碍「减弱动态」自动降级）。

## 八大物理交互原语

| 原语 | 组件 | 物理规律与说明 |
| --- | --- | --- |
| 磁吸吸附 | `OxMagneticSnap` | 拖出范围 1:1 跟手，进入半径 `R` 后按滞回阈值以弹簧吸入锚点 |
| 速度形变 | `OxVelocityDeform` | 随拖拽瞬时速度沿运动轴拉伸（上限 20%），松手过阻尼弹回 |
| 分层视差 | `OxLayeredParallax` | 后层 `0.3x` / 中层 `0.6x` / 前层 `1.0x` 三层位移差，停稳回位 |
| 滚动聚焦 | `OxScrollFocusStrip` | 靠近视口中心的条目放大聚焦、离轴缩小，适合卡片轮播与预设标本 |
| 液态指示 | `OxLiquidIndicator` / `OxLiquidTabBar` | 选中滑块先沿方向拉伸再收缩并轻回弹，严控边界不越槽 |
| 原位展开 | `OxInPlaceExpandable` / `OxInPlaceExpandRoute` | 自原坐标向四周铺满全屏，关闭精确缩回原位 |
| 跟手转场 | `OxSwipeBackRoute` / `OxSwipeBackGestureDetector` | 边缘右滑 1:1 跟手，过半或甩动速度达标提交返回，否则弹回 |
| 碰撞推挤 | `OxCollisionCanvas` / `OxCollisionPhysicsEngine` | 2D 弹性碰撞与质量比动量传递，禁止穿透，停稳后保持新位置 |

## 扩展微交互与安全容器

- `OxSpringReveal`：单次过阻尼弹簧入场容器，支持阶梯延时且在减弱动效下零计时器直落位。
- `OxSpringStepper`：精密弹簧步进器（`− / 数值 / +`），支持等宽表格数字、边界自动柔化禁用、触觉反馈与阻尼弹簧脉冲。
- `OxTactileDetentBar`：精密刻度棘轮调节条，支持跟手滑动、离散刻度弹簧吸附与跨档触觉点击。
- `OxElasticAccordion`：物理弹性折叠容器，结合旋转箭头与 `OxAnimatedSize` 安全高度过渡。
- `OxSpringSwitch`：物理弹簧胶囊开关，支持按压横向拉伸、1:1 手指拖拽拨动、甩速提交与无障碍语义。
- `OxSpringBadge`：显隐弹性弹出、文案或数值变化触发阻尼脉冲的状态与计数徽章。
- `OxAnimatedSize`：遵循 `OxMotionScope` 的安全尺寸过渡容器，减弱动效归零时自动旁路原生 `AnimatedSize`，避免 `RenderAnimatedSize` 布局期异常。
- `OxDragDismissSheet`：底部弹层物理下拉关闭包装，向下 1:1 跟手、向上 0.18x 橡皮筋阻尼，超阈值或甩速关闭。
- `OxParallaxHeader`：滚动偏移驱动的顶栏视差头图容器。
- `OxInteractivePhysicsCard`：克制三维倾角（默认最大 3.2°）与弹簧按压回弹卡片。
- `OxSkeletonShimmer`：低饱和斜向扫光骨架容器，减弱动效自动静默。
- `OxSpringCounter` / `OxRollingCounter`：等宽数字（`tabularFigures`）弹簧滚动计数器。
- `OxSpringProgressBar`：支持离散刻度分隔的弹簧进度条。
- `OxWaveformScrubBar`：支持轮次分簇（`groupCount`）与实时拖拽寻址的声学波形条。
- `OxFillProgressCard`、`OxExpandableTrayCard`、`OxMagnifyDock`、`OxScrollCollapseFab`、`OxCopyFeedbackButton`、`OxErrorShake`、`OxRadialThemeReveal`、`OxSpringPress`。

## 测试

```bash
cd packages/ox_motion && flutter test
```
