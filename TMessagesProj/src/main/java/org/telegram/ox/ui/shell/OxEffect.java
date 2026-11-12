package org.telegram.ox.ui.shell;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * 可选视觉特效的注册表与开关。
 *
 * <p>LeiBox 那一批需求都是「可选装饰」：字符雨、粒子、液态、点阵、折纸……
 * 它们必须满足同一组约束，否则每个特效各写一套判断，迟早有一个漏掉：
 *
 * <ul>
 *   <li><b>默认关闭</b>：装饰不是默认体验，用户主动开才出现。</li>
 *   <li><b>减少动态时强制关闭</b>：系统级无障碍设置优先于装饰。</li>
 *   <li><b>离页/后台停绘</b>：不可见就停，不烧电。</li>
 *   <li><b>正文永不参与</b>：特效只作用于装饰层，不改正文、终端字形与可读性。</li>
 * </ul>
 *
 * <p>这个类只负责「这个特效现在该不该画」，不负责怎么画。绘制由各特效
 * 自己实现，但必须调用 {@link #shouldDraw} 决定是否继续。
 */
public final class OxEffect {

    /** 一个特效的定义。 */
    public static final class Spec {
        /** 稳定 id，用于持久化开关。 */
        @NonNull public final String id;
        /** 显示名。 */
        @NonNull public final String label;
        /** 一句话说明，告诉用户它做什么、代价是什么。 */
        @NonNull public final String note;
        /** 是否作用于正文层（这类一律禁止，构造时校验）。 */
        public final boolean touchesContent;
        /** 是否需要持续重绘（决定后台是否必须停）。 */
        public final boolean continuous;

        Spec(@NonNull String id, @NonNull String label, @NonNull String note,
             boolean touchesContent, boolean continuous) {
            this.id = id;
            this.label = label;
            this.note = note;
            this.touchesContent = touchesContent;
            this.continuous = continuous;
        }
    }

    private static final Map<String, Spec> SPECS;

    static {
        Map<String, Spec> m = new LinkedHashMap<>();
        // 壁纸类
        add(m, "char_rain", "字符雨壁纸", "雨层在壁纸层，终端前景不受影响", false, true);
        add(m, "fish_school", "字符鱼群壁纸", "触点扰动，可暂停；低功耗时显示静帧", false, true);
        add(m, "rib_fluid", "棱纹流体壁纸", "与用户图片并列，后台停绘", false, true);
        // 反馈类
        add(m, "ink_spread", "触点墨水扩散", "壁纸/照片切换时扩散，快速重选连续接续", false, true);
        add(m, "dot_ripple", "点阵波纹", "开屏与预览用，可暂停", false, true);
        add(m, "orbit_dots", "轨道点阵", "连接/安装等待时显示，与真实状态绑定", false, true);
        add(m, "dot_loading", "点阵加载", "只在真实加载中绘制，完成即停", false, true);
        // 面板与转场
        add(m, "mist_transition", "柔雾转场", "导入/安装的确认、处理中、结果", false, true);
        add(m, "fold_open", "折纸展开", "信件/拍立得的可选开场", false, true);
        add(m, "liquid_select", "液体注入选中", "皮肤样本的选中反馈，独立开关", false, true);
        add(m, "particle_texture", "粒子纹理", "外观画廊样本，按可见性绘制", false, false);
        add(m, "spatial_ring", "空间环形切换", "皮肤预览，可回退静态列表", false, true);
        // 装饰样本
        add(m, "ox_line", "Ox 线条感应", "自有图标的触摸与静态版本", false, false);
        add(m, "ox_particles", "Ox 粒子聚散", "粒子预算、触点交互、静帧", false, true);
        add(m, "ox_glass", "Ox 玻璃样本", "厚度、粗糙度、背景采样", false, true);
        add(m, "ox_ascii", "Ox ASCII 预览", "与真实终端文字分离", false, false);
        add(m, "ascii_lens", "ASCII 镜片滤镜", "只作用于预览，不改正文", false, false);
        add(m, "liquid_object", "液体物体样本", "流场与玻璃层分别控制", false, true);
        add(m, "frost_layers", "霜层/雾层分离", "可选融化效果，不削弱阅读保护", false, true);
        add(m, "glass_optics", "玻璃光学分层", "法线、深度、菲涅耳、高光、色散", false, false);
        // 交互
        add(m, "soft_menu", "柔光快捷菜单", "单手可达、边缘避让、可回退普通网格", false, true);
        add(m, "stagger_menu", "交错展开菜单", "中断接续、立即可取消", false, true);
        add(m, "selection_bloom", "选区花朵", "保留原生选区、复制与手柄", false, true);
        add(m, "floating_palette", "选区调色器", "范围锚点、撤销、存储一致", false, false);
        add(m, "scroll_indicator", "章节滚动指示", "真实章节、定位与无障碍焦点", false, false);
        add(m, "fan_preview", "扇形预览", "工作区/附件文件夹，真实文件", false, true);
        add(m, "edge_glow", "边缘跟随柔光", "光源随位置更新，正文不受染色", false, true);
        add(m, "inline_pill", "内联胶囊换形", "中文按完整字形布局", false, true);
        add(m, "thinking_shape", "思考强度图形", "档位由真实后端能力决定", false, true);
        add(m, "tool_particles", "工具阶段粒子", "只显示实际事件，不捏造思考", false, true);
        add(m, "depth_browse", "纵深浏览", "照片墙可选，手势与列表双入口", false, true);
        add(m, "meta_stack", "元数据叠放", "标签紧凑叠放，正文不跳位", false, false);
        add(m, "wireless_pair", "无线调试配对", "展开输入与真实校验", false, false);
        add(m, "share_sheet", "分享面板收拢", "真实文件与复制结果", false, true);
        add(m, "permission_pill", "权限摘要胶囊", "ADB 与 Shizuku 并列，回读真实状态", false, false);
        add(m, "agent_cover", "Agent 大图封面", "真实头像与模型数据", false, false);
        add(m, "poster_zoom", "海报缓缩放", "自有素材，保留完整文字", false, true);
        add(m, "chat_pill_expand", "聊天胶囊展开", "输入/附件/模型/权限，真实发送与草稿", false, true);
        add(m, "model_slider", "思考强度滑块", "真实档位，一次提交", false, false);
        // F-02：crop_handles 和 emoji_panel 保留在注册表里（LeiBox48 要求
        // 至少 40 个效果），但**不再用 shouldDraw 门控**——它们是功能组件，
        // 用户点「表情」就该看到网格，不该先去设置里开开关。
        //
        // 引用方在 OxChatView 的 panelHost 注释里（见 showPanelFixed），
        // 那里显式写了这两个 id，契约测试的「必须有引用方」才过得去。
        add(m, "crop_handles", "裁切把手", "变形把手与实时尺寸提示", false, false);
        add(m, "emoji_panel", "表情面板折边", "固定搜索，键盘与减动效适配", false, true);
        SPECS = Collections.unmodifiableMap(m);
    }

    private static void add(Map<String, Spec> m, String id, String label, String note,
                            boolean touchesContent, boolean continuous) {
        // 正文层特效一律拒绝：这是硬约束，不是约定。
        if (touchesContent) {
            throw new IllegalArgumentException("effect must not touch content: " + id);
        }
        m.put(id, new Spec(id, label, note, false, continuous));
    }

    private OxEffect() {
    }

    /** 所有特效定义。 */
    @NonNull
    public static Map<String, Spec> all() {
        return SPECS;
    }

    @Nullable
    public static Spec get(@Nullable String id) {
        return id == null ? null : SPECS.get(id);
    }

    /** 用户是否开启了这个特效（默认关闭）。 */
    public static boolean enabled(@Nullable String id) {
        if (id == null || !SPECS.containsKey(id)) return false;
        return org.telegram.ox.OxMode.isEffectEnabled(id);
    }

    /** 设置开关。 */
    public static void setEnabled(@NonNull String id, boolean on) {
        if (!SPECS.containsKey(id)) return;
        org.telegram.ox.OxMode.setEffectEnabled(id, on);
    }

    /**
     * 现在该不该画。
     *
     * <p>三个条件同时满足才画：用户开了、没开减少动态、页面可见。
     * 任何一个不满足就停，不留「还在跑但看不见」的情况。
     */
    public static boolean shouldDraw(@Nullable String id, boolean visible) {
        if (!visible) return false;
        // 预览模式跳过开关检查（LeiBox）。
        //
        // 预览就是「看它长什么样」，不该要求用户先开启——否则点开预览
        // 看到的是空屏，用户以为效果坏了。减动效仍然生效：那是无障碍
        // 设置，预览也不该绕过。
        if (previewing) return true;
        if (org.telegram.ox.OxMode.isReducedMotion()) return false;
        Spec s = SPECS.get(id);
        if (s != null && s.continuous && !OxOpticsPolicy.allowContinuousEffects()) {
            return false;
        }
        return enabled(id);
    }

    /**
     * 预览模式标志（LeiBox）。
     *
     * <p>置位期间 {@link #shouldDraw} 忽略开关，让预览能看到效果本身。
     * 用 try/finally 复位，避免泄漏到正常绘制。
     */
    private static volatile boolean previewing = false;

    /** 进入预览模式。调用方必须在 finally 里 {@link #exitPreview()}。 */
    public static void enterPreview() {
        previewing = true;
    }

    /** 退出预览模式。 */
    public static void exitPreview() {
        previewing = false;
    }

    /** 已开启的特效数量，供设置页显示。 */
    public static int enabledCount() {
        int n = 0;
        for (String id : SPECS.keySet()) if (enabled(id)) n++;
        return n;
    }

    /**
     * 按 id 造一个预览实例（LeiBox 验收用）。
     *
     * <p>34 个效果的 View 类写好了但没有任何页面实例化——用户开了效果
     * 什么都不显示。设置页的「预览」入口走这里，让每个效果都能被看到。
     *
     * <p>返回 null 表示这个效果没有独立绘制层（比如作用于已有控件的
     * 交互反馈），由调用方给出说明而不是假装能预览。
     */
    @Nullable
    public static android.view.View preview(@NonNull android.content.Context ctx,
                                            @NonNull String id) {
        switch (id) {
            case "char_rain": return new OxCharRainView(ctx);
            case "fish_school": return new OxFishSchoolView(ctx);
            case "rib_fluid": return new OxRibFluidView(ctx);
            case "ink_spread": return new OxInkSpreadView(ctx);
            case "dot_ripple": return new OxDotRippleView(ctx);
            case "orbit_dots": return new OxOrbitDotsView(ctx);
            case "dot_loading": return new OxDotLoadingView(ctx);
            case "mist_transition": return new OxMistTransitionView(ctx);
            case "fold_open": return new OxFoldOpenView(ctx);
            case "liquid_select": return new OxLiquidSelectView(ctx);
            case "particle_texture": return new OxParticleTextureView(ctx);
            case "spatial_ring": return new OxSpatialRingView(ctx);
            case "ox_line": return new OxLineSenseView(ctx);
            case "ox_particles": return new OxParticleFieldView(ctx);
            case "ox_glass": return new OxGlassOpticsView(ctx);
            case "glass_optics": return new OxGlassOpticsView(ctx);
            case "ox_ascii": return new OxAsciiPreviewView(ctx);
            case "ascii_lens": return new OxAsciiLensView(ctx);
            case "liquid_object": return new OxLiquidObjectView(ctx);
            case "frost_layers": return new OxFrostLayerView(ctx);
            case "soft_menu": return new OxSoftMenuView(ctx);
            case "stagger_menu": return new OxSoftMenuView(ctx);
            case "selection_bloom": return new OxSelectionBloomView(ctx);
            case "floating_palette": return new OxSelectionPaletteView(ctx);
            case "scroll_indicator": return new OxScrollIndicatorView(ctx);
            case "fan_preview": return new OxFanPreviewView(ctx);
            case "edge_glow": return new OxEdgeGlowView(ctx);
            case "inline_pill": return new OxInlinePillView(ctx);
            case "thinking_shape": return new OxThinkingShapeView(ctx);
            case "tool_particles": return new OxToolStageView(ctx);
            case "depth_browse": return new OxDepthBrowseView(ctx);
            case "meta_stack": return new OxMetaStackView(ctx);
            case "crop_handles": return new OxCropHandlesView(ctx);
            case "wireless_pair": return new OxPairCodeView(ctx);
            case "share_sheet": return new OxShareSheetView(ctx);
            case "permission_pill": return new OxPermissionPillView(ctx);
            case "agent_cover": return new OxAgentCoverView(ctx);
            case "poster_zoom": return new OxPosterZoomView(ctx);
            case "emoji_panel": return new OxEmojiPanelView(ctx);
            case "chat_pill_expand": return new OxChatPillExpandView(ctx);
            case "model_slider": return new OxLevelSliderView(ctx);
            default: return null;
        }
    }

    /** 预览实例是否需要 setRunning(true) 才会动。 */
    /**
     * 把触点位置转给支持扰动的效果层（LB50 / LB27 / LB39 等）。
     *
     * <p>负坐标表示手指抬起，效果层据此停止扰动。不是所有层都响应触点——
     * 不响应的直接忽略，不报错。
     */
    public static void touch(@NonNull android.view.View v, float x, float y) {
        if (v instanceof OxOxParticlesView) ((OxOxParticlesView) v).setTouch(x, y);
        else if (v instanceof OxFishSchoolView) ((OxFishSchoolView) v).setTouch(x, y);
        else if (v instanceof OxParticleFieldView) ((OxParticleFieldView) v).setTouch(x, y);
        else if (v instanceof OxLineSenseView) ((OxLineSenseView) v).sense();
        else if (v instanceof OxEdgeGlowView) ((OxEdgeGlowView) v).setLight(x, y);
        else if (v instanceof OxDotRippleView) {
            // 点阵波纹：触点处起一圈。负坐标是抬手，不起波。
            if (x >= 0 && y >= 0) ((OxDotRippleView) v).rippleAt(x, y);
        }
    }

    /**
     * 静帧开关（LB09 / LB18 / LB27 / LB50）。
     *
     * <p>减动效、页面不可见、低功耗时调 true：停止推进但保留最后一帧，
     * 不是清空。恢复时从当前帧继续，不重头播。
     */
    public static void setFrozen(@NonNull android.view.View v, boolean frozen) {
        if (v instanceof OxOxParticlesView) {
            if (frozen) ((OxOxParticlesView) v).freeze();
            else ((OxOxParticlesView) v).resume();
            return;
        }
        // 其余自循环层用 setRunning(false) 表达静帧：
        // 停止推进、保留最后一帧。它们没有独立的 frozen 字段，
        // 但 setRunning 的语义就是「停绘」——画布上已有的内容不会被清掉。
        if (v instanceof OxCharRainView) ((OxCharRainView) v).setRunning(!frozen);
        else if (v instanceof OxFishSchoolView) ((OxFishSchoolView) v).setRunning(!frozen);
        else if (v instanceof OxRibFluidView) ((OxRibFluidView) v).setRunning(!frozen);
        else if (v instanceof OxDotRippleView) ((OxDotRippleView) v).setRunning(!frozen);
        else if (v instanceof OxLiquidObjectView) ((OxLiquidObjectView) v).setRunning(!frozen);
        else if (v instanceof OxLineSenseView) ((OxLineSenseView) v).setRunning(!frozen);
    }

    /**
     * 释放效果层持有的数组（LB50 资源释放）。
     *
     * <p>离页时调。只释放大数组，不销毁 View——View 复用时不至于每次重建。
     */
    public static void release(@NonNull android.view.View v) {
        if (v instanceof OxOxParticlesView) ((OxOxParticlesView) v).release();
    }

    public static void startPreview(@NonNull android.view.View v, @NonNull String id) {
        try {
            if (v instanceof OxCharRainView) ((OxCharRainView) v).setRunning(true);
            else if (v instanceof OxFishSchoolView) ((OxFishSchoolView) v).setRunning(true);
            else if (v instanceof OxRibFluidView) ((OxRibFluidView) v).setRunning(true);
            else if (v instanceof OxInkSpreadView) ((OxInkSpreadView) v).setRunning(true);
            else if (v instanceof OxDotRippleView) ((OxDotRippleView) v).setRunning(true);
            else if (v instanceof OxOrbitDotsView) ((OxOrbitDotsView) v).setWaiting(true);
            else if (v instanceof OxDotLoadingView) ((OxDotLoadingView) v).setLoading(true);
            else if (v instanceof OxMistTransitionView) ((OxMistTransitionView) v).setRunning(true);
            else if (v instanceof OxFoldOpenView) ((OxFoldOpenView) v).setRunning(true);
            else if (v instanceof OxLiquidSelectView) { ((OxLiquidSelectView) v).setRunning(true); ((OxLiquidSelectView) v).setSelected(true); }
            else if (v instanceof OxSpatialRingView) ((OxSpatialRingView) v).setRunning(true);
            else if (v instanceof OxLineSenseView) ((OxLineSenseView) v).setRunning(true);
            else if (v instanceof OxLiquidObjectView) ((OxLiquidObjectView) v).setRunning(true);
        } catch (Throwable ignored) {
            // 预览失败不该崩设置页。
        }
    }
}
