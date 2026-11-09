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
        add(m, "selection_bloom", "选区花朵", "保留原生选区、复制与手柄", false, false);
        add(m, "floating_palette", "选区调色器", "范围锚点、撤销、存储一致", false, false);
        add(m, "scroll_indicator", "章节滚动指示", "真实章节、定位与无障碍焦点", false, false);
        add(m, "fan_preview", "扇形预览", "工作区/附件文件夹，真实文件", false, true);
        add(m, "edge_glow", "边缘跟随柔光", "光源随位置更新，正文不受染色", false, true);
        add(m, "inline_pill", "内联胶囊换形", "中文按完整字形布局", false, true);
        add(m, "thinking_shape", "思考强度图形", "档位由真实后端能力决定", false, true);
        add(m, "tool_particles", "工具阶段粒子", "只显示实际事件，不捏造思考", false, true);
        add(m, "depth_browse", "纵深浏览", "照片墙可选，手势与列表双入口", false, true);
        add(m, "meta_stack", "元数据叠放", "标签紧凑叠放，正文不跳位", false, false);
        add(m, "crop_handles", "裁切把手", "变形把手与实时尺寸提示", false, false);
        add(m, "wireless_pair", "无线调试配对", "展开输入与真实校验", false, false);
        add(m, "share_sheet", "分享面板收拢", "真实文件与复制结果", false, true);
        add(m, "permission_pill", "权限摘要胶囊", "ADB 与 Shizuku 并列，回读真实状态", false, false);
        add(m, "agent_cover", "Agent 大图封面", "真实头像与模型数据", false, false);
        add(m, "poster_zoom", "海报缓缩放", "自有素材，保留完整文字", false, true);
        add(m, "emoji_panel", "表情面板折边", "固定搜索，键盘与减动效适配", false, true);
        add(m, "chat_pill_expand", "聊天胶囊展开", "输入/附件/模型/权限，真实发送与草稿", false, true);
        add(m, "model_slider", "思考强度滑块", "真实档位，一次提交", false, false);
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
        if (org.telegram.ox.OxMode.isReducedMotion()) return false;
        return enabled(id);
    }

    /** 已开启的特效数量，供设置页显示。 */
    public static int enabledCount() {
        int n = 0;
        for (String id : SPECS.keySet()) if (enabled(id)) n++;
        return n;
    }
}
