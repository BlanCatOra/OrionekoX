package org.telegram.ox.ui.shell;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 导航配置：从 {@code SkinDocument.shell.nav} 读出来的一份快照。
 *
 * <p>架构决策 D13 定的默认值：
 * <ul>
 *   <li>不用底栏（Z1345「我觉得底栏tab不需要」）</li>
 *   <li>不放输入框上方（Z1350「tab放在输入框上面很别扭」）</li>
 * </ul>
 *
 * <p>所以默认是 {@link Form#FLOATING} + {@link Position#BOTTOM}。
 */
public final class NavConfig {

    /** 形态。 */
    public enum Form {
        /** 侧轨，竖排。 */
        RAIL,
        /** 底栏，贴屏幕底。 */
        BOTTOM,
        /** 悬浮胶囊。 */
        FLOATING,
        /** 无导航。 */
        NONE
    }

    /** 位置。 */
    public enum Position {
        TOP,
        ABOVE_INPUT,
        BELOW_INPUT,
        BOTTOM,
        FLOATING
    }

    /** 材质。 */
    /**
     * 导航材质。
     *
     * <p>跟 {@link OxMaterial.Kind} 对应，但只保留导航用得上的几种。
     * 导航是控件层，所以只有实色和玻璃两种选择。
     */
    public enum Material {
        /** 实色。 */
        SOLID,
        /** Liquid Glass · Regular。 */
        GLASS,
        /** Liquid Glass · Clear。 */
        CLEAR_GLASS,
        /** 透明。 */
        NONE
    }

    public final boolean visible;
    @NonNull public final Form form;
    @NonNull public final Position position;
    @NonNull public final Material material;
    @NonNull public final String density;

    private NavConfig(boolean visible, @NonNull Form form, @NonNull Position position,
                      @NonNull Material material, @NonNull String density) {
        this.visible = visible;
        this.form = form;
        this.position = position;
        this.material = material;
        this.density = density;
    }

    /** D13 默认：悬浮 + 底部 + 实色。 */
    @NonNull
    public static final NavConfig DEFAULT =
            new NavConfig(true, Form.FLOATING, Position.BOTTOM, Material.SOLID, "cozy");

    /**
     * 从当前皮肤读导航配置。
     *
     * <p>读不到就用 {@link #DEFAULT}。任何字段缺失都退回默认，不崩。
     */
    @NonNull
    public static NavConfig current() {
        try {
            ResolvedStyle s = SkinEngine.resolve("nav", null, SkinEngine.STATE_DEFAULT, null);
            boolean visible = s.bool("visible", DEFAULT.visible);
            Form form = parseForm(s.string("form", "floating"));
            Position pos = parsePosition(s.string("position", "bottom"));
            Material mat = parseMaterial(s.string("material", "solid"));
            String density = s.string("density", "cozy");
            return new NavConfig(visible, form, pos, mat, density);
        } catch (Throwable t) {
            return DEFAULT;
        }
    }

    /**
     * 从一份文档直接读，不走引擎。给还没装载引擎的场景用。
     */
    @NonNull
    public static NavConfig fromDocument(@Nullable JSONObject doc) {
        if (doc == null) return DEFAULT;
        JSONObject shell = doc.optJSONObject("shell");
        if (shell == null) return DEFAULT;
        JSONObject nav = shell.optJSONObject("nav");
        if (nav == null) return DEFAULT;

        boolean visible = nav.optBoolean("visible", DEFAULT.visible);
        Form form = parseForm(nav.optString("form", "floating"));
        Position pos = parsePosition(nav.optString("position", "bottom"));
        Material mat = parseMaterial(nav.optString("material", "solid"));
        String density = shell.optString("density", "cozy");
        return new NavConfig(visible, form, pos, mat, density);
    }

    // ---------- 解析 ----------

    @NonNull
    private static Form parseForm(@Nullable String s) {
        if (s == null) return Form.FLOATING;
        switch (s) {
            case "rail": return Form.RAIL;
            case "bottom": return Form.BOTTOM;
            case "none": return Form.NONE;
            case "floating":
            default: return Form.FLOATING;
        }
    }

    @NonNull
    private static Position parsePosition(@Nullable String s) {
        if (s == null) return Position.BOTTOM;
        switch (s) {
            case "top": return Position.TOP;
            case "aboveInput": return Position.ABOVE_INPUT;
            case "belowInput": return Position.BELOW_INPUT;
            case "floating": return Position.FLOATING;
            case "bottom":
            default: return Position.BOTTOM;
        }
    }

    /**
     * 解析材质名。
     *
     * <p>兼容旧皮肤里的 {@code acrylic} / {@code mica}：都映射到 GLASS。
     * 旧皮肤不用改，读出来就是玻璃。
     */
    @NonNull
    private static Material parseMaterial(@Nullable String s) {
        if (s == null) return Material.SOLID;
        switch (s) {
            case "glass":
            case "acrylic":
            case "mica":
                return Material.GLASS;
            case "clear":
            case "clearGlass":
                return Material.CLEAR_GLASS;
            case "none":
            case "transparent":
                return Material.NONE;
            case "solid":
            default:
                return Material.SOLID;
        }
    }

    // ---------- 组合 ----------

    /** 导航是否应该显示。{@link Form#NONE} 或 {@code visible=false} 都不显示。 */
    public boolean shouldShow() {
        return visible && form != Form.NONE;
    }

    /** 是否是竖排形态（侧轨）。 */
    public boolean isVertical() {
        return form == Form.RAIL;
    }

    /** 是否贴边（不悬浮）。 */
    public boolean isDocked() {
        return form == Form.BOTTOM || form == Form.RAIL;
    }

    /** 调试用。 */
    @NonNull
    public String describe() {
        return "NavConfig{visible=" + visible + ", form=" + form + ", position=" + position
                + ", material=" + material + ", density=" + density + '}';
    }
}
