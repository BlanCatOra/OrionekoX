package org.telegram.ox.ui.shell;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/**
 * P8-5：导航配置——maxItems=5 校验 + 三种形态 + 三段分区 + 面包屑。
 *
 * <p><b>形态</b>：
 * <ul>
 *   <li>{@code drawer} 抽屉</li>
 *   <li>{@code rail} 侧栏</li>
 *   <li>{@code tab_bar} 底部标签栏（P8-5 新增）</li>
 * </ul>
 *
 * <p><b>maxItems = 5</b>：底部标签栏超过 5 个就挤了，手指也点不准。
 * 超过时校验报错，提示改用抽屉。
 *
 * <p><b>三段分区</b>：
 * <ol>
 *   <li>顶部固定（不随滚动）</li>
 *   <li>中间滚动</li>
 *   <li>底部固定</li>
 * </ol>
 */
public final class OxNavConfig {

    /** 形态：抽屉。 */
    public static final String FORM_DRAWER = "drawer";
    /** 形态：侧栏。 */
    public static final String FORM_RAIL = "rail";
    /** 形态：底部标签栏。 */
    public static final String FORM_TAB_BAR = "tab_bar";

    /** 最大项数。 */
    public static final int MAX_ITEMS = 5;

    /** 分区：顶部固定。 */
    public static final int ZONE_TOP = 0;
    /** 分区：中间滚动。 */
    public static final int ZONE_MIDDLE = 1;
    /** 分区：底部固定。 */
    public static final int ZONE_BOTTOM = 2;

    /** 一个导航项。 */
    public static final class Item {
        @NonNull public final String id;
        @NonNull public final String label;
        /** 图标名。 */
        @NonNull public final String icon;
        /** 分区（0/1/2）。 */
        public final int zone;
        /** 徽标数（0 = 不显示）。 */
        public final int badge;

        public Item(@NonNull String id, @NonNull String label,
                    @NonNull String icon, int zone, int badge) {
            this.id = id;
            this.label = label;
            this.icon = icon;
            this.zone = Math.max(ZONE_TOP, Math.min(ZONE_BOTTOM, zone));
            this.badge = Math.max(0, badge);
        }

        public Item(@NonNull String id, @NonNull String label, @NonNull String icon) {
            this(id, label, icon, ZONE_MIDDLE, 0);
        }
    }

    @NonNull private final List<Item> items = new ArrayList<>();
    @NonNull private String form = FORM_DRAWER;

    public OxNavConfig() {}

    /** 设形态。 */
    public void setForm(@NonNull String f) {
        form = isValidForm(f) ? f : FORM_DRAWER;
    }

    /** 当前形态。 */
    @NonNull
    public String form() {
        return form;
    }

    /** 加一项。 */
    public void add(@NonNull Item item) {
        items.add(item);
    }

    /** 全部项。 */
    @NonNull
    public List<Item> items() {
        return Collections.unmodifiableList(items);
    }

    /** 项数。 */
    public int size() {
        return items.size();
    }

    /** 某分区的项。 */
    @NonNull
    public List<Item> byZone(int zone) {
        List<Item> out = new ArrayList<>();
        for (Item i : items) if (i.zone == zone) out.add(i);
        return out;
    }

    /**
     * 校验。
     *
     * @return 错误信息；null 表示通过
     */
    @Nullable
    public String validate() {
        if (!isValidForm(form)) return "形态非法：" + form;
        if (items.isEmpty()) return "至少要有 1 个导航项";
        // 底部标签栏最多 5 项
        if (FORM_TAB_BAR.equals(form) && items.size() > MAX_ITEMS) {
            return String.format(Locale.US,
                    "底部标签栏最多 %d 项，当前 %d 项。超过 %d 项请改用抽屉。",
                    MAX_ITEMS, items.size(), MAX_ITEMS);
        }
        // id 不能重复
        List<String> seen = new ArrayList<>();
        for (Item i : items) {
            if (seen.contains(i.id)) return "导航项 id 重复：" + i.id;
            seen.add(i.id);
        }
        return null;
    }

    /** 超过上限了吗。 */
    public boolean exceedsMax() {
        return FORM_TAB_BAR.equals(form) && items.size() > MAX_ITEMS;
    }

    /** 超出几项。 */
    public int overflowCount() {
        return Math.max(0, items.size() - MAX_ITEMS);
    }

    /** 形态合法吗。 */
    public static boolean isValidForm(@Nullable String f) {
        return FORM_DRAWER.equals(f) || FORM_RAIL.equals(f) || FORM_TAB_BAR.equals(f);
    }

    /** 全部形态。 */
    @NonNull
    public static List<String> forms() {
        return java.util.Arrays.asList(FORM_DRAWER, FORM_RAIL, FORM_TAB_BAR);
    }

    /** 形态中文名。 */
    @NonNull
    public static String formLabel(@Nullable String f) {
        if (f == null) return "";
        switch (f) {
            case FORM_DRAWER: return "抽屉";
            case FORM_RAIL: return "侧栏";
            case FORM_TAB_BAR: return "底部标签栏";
            default: return f;
        }
    }

    // ---------- 面包屑（P8-5）----------

    /**
     * 面包屑——深层页面的路径。
     *
     * <p>P8-5：深层页面加面包屑，让用户知道自己在哪。
     */
    public static final class Breadcrumb {
        @NonNull private final List<String> path = new ArrayList<>();

        public Breadcrumb() {}

        /** 压入一层。 */
        public void push(@NonNull String label) {
            path.add(label);
        }

        /** 弹出最后一层。 */
        @Nullable
        public String pop() {
            return path.isEmpty() ? null : path.remove(path.size() - 1);
        }

        /** 当前路径。 */
        @NonNull
        public List<String> path() {
            return Collections.unmodifiableList(path);
        }

        /** 深度。 */
        public int depth() {
            return path.size();
        }

        /** 该显示面包屑吗（深度 ≥ 2 才有意义）。 */
        public boolean shouldShow() {
            return path.size() >= 2;
        }

        /** 面包屑文本（用 › 分隔）。 */
        @NonNull
        public String text() {
            return String.join(" › ", path);
        }

        /** 清空。 */
        public void clear() {
            path.clear();
        }
    }

    /** 新建面包屑。 */
    @NonNull
    public static Breadcrumb newBreadcrumb() {
        return new Breadcrumb();
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "导航：maxItems=" + MAX_ITEMS + "，底部标签栏超过 " + MAX_ITEMS
                + " 项时提示改用抽屉。"
                + "NavBar 分三段：顶部固定 / 中间滚动 / 底部固定。"
                + "深层页面（深度 ≥ 2）显示面包屑。";
    }
}
