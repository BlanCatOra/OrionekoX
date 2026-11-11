package org.telegram.ox.ui.component;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/**
 * P8-4：下拉阈值策略——按项数决定用什么形态。
 *
 * <p><b>三档</b>（P8-4 明确）：
 * <ol>
 *   <li><b>&le; 2 项</b> → {@code confirm} / {@code switch}（不用下拉）</li>
 *   <li><b>&lt; 5 项</b> → 降级 {@code list}（普通列表弹窗）</li>
 *   <li><b>&ge; 5 项</b> → {@code dropdown}（下拉菜单）</li>
 * </ol>
 *
 * <p><b>为什么 &le; 2 项不用下拉</b>：两个选项弹个下拉菜单，点开再点一次，
 * 比直接两个按钮多一步。三个选项开始下拉才划算。
 *
 * <p><b>高度上限 256dp</b>：超过就滚动。256dp 大约能放 6 项，
 * 再多就要滚——这是「一屏能看全」的实用上限。
 *
 * <p><b>搜索框 &gt; 8 项时出现</b>：8 项以内扫一眼就能找到，
 * 超过 8 项加搜索才帮得上忙。
 */
public final class OxDropdownPolicy {

    private OxDropdownPolicy() {}

    /** 形态：确认框（2 项以内）。 */
    public static final String FORM_CONFIRM = "confirm";
    /** 形态：开关（2 项且是开/关）。 */
    public static final String FORM_SWITCH = "switch";
    /** 形态：普通列表。 */
    public static final String FORM_LIST = "list";
    /** 形态：下拉菜单。 */
    public static final String FORM_DROPDOWN = "dropdown";

    /** 用 confirm/switch 的项数上限。 */
    public static final int CONFIRM_MAX_ITEMS = 2;

    /** 降级成 list 的项数上限（不含）。 */
    public static final int LIST_MAX_ITEMS = 5;

    /** 下拉高度上限（dp）。 */
    public static final float MAX_HEIGHT_DP = 256f;

    /** 出现搜索框的项数阈值（不含）。 */
    public static final int SEARCH_MIN_ITEMS = 8;

    /**
     * 按项数选形态。
     *
     * @param itemCount 选项数
     * @return 形态名
     */
    @NonNull
    public static String formFor(int itemCount) {
        if (itemCount <= 0) return FORM_LIST;
        if (itemCount <= CONFIRM_MAX_ITEMS) return FORM_CONFIRM;
        if (itemCount < LIST_MAX_ITEMS) return FORM_LIST;
        return FORM_DROPDOWN;
    }

    /**
     * 2 项时该用 switch 吗。
     *
     * <p>只有两个选项且语义是「开/关」时才用 switch。
     *
     * @param items 选项文本
     * @return 用 switch 吗
     */
    public static boolean shouldUseSwitch(@Nullable List<String> items) {
        if (items == null || items.size() != 2) return false;
        String a = items.get(0).trim().toLowerCase(Locale.US);
        String b = items.get(1).trim().toLowerCase(Locale.US);
        return (isOnWord(a) && isOffWord(b)) || (isOffWord(a) && isOnWord(b));
    }

    /** 是「开」类词吗。 */
    private static boolean isOnWord(@NonNull String s) {
        return s.equals("开") || s.equals("开启") || s.equals("启用")
                || s.equals("是") || s.equals("on") || s.equals("enable")
                || s.equals("enabled") || s.equals("true");
    }

    /** 是「关」类词吗。 */
    private static boolean isOffWord(@NonNull String s) {
        return s.equals("关") || s.equals("关闭") || s.equals("禁用")
                || s.equals("否") || s.equals("off") || s.equals("disable")
                || s.equals("disabled") || s.equals("false");
    }

    /** 该出现搜索框吗。 */
    public static boolean needsSearch(int itemCount) {
        return itemCount > SEARCH_MIN_ITEMS;
    }

    /** 该滚动吗（超过高度上限）。 */
    public static boolean needsScroll(int itemCount, float itemHeightDp) {
        if (itemHeightDp <= 0) return false;
        return itemCount * itemHeightDp > MAX_HEIGHT_DP;
    }

    /** 实际高度（dp）——超过上限就夹到上限。 */
    public static float heightFor(int itemCount, float itemHeightDp) {
        if (itemHeightDp <= 0) return MAX_HEIGHT_DP;
        return Math.min(MAX_HEIGHT_DP, itemCount * itemHeightDp);
    }

    /** 一次决策的结果。 */
    public static final class Decision {
        @NonNull public final String form;
        public final int itemCount;
        public final boolean showSearch;
        public final boolean scrollable;
        public final float heightDp;
        @NonNull public final String reason;

        Decision(@NonNull String form, int itemCount, boolean showSearch,
                 boolean scrollable, float heightDp, @NonNull String reason) {
            this.form = form;
            this.itemCount = itemCount;
            this.showSearch = showSearch;
            this.scrollable = scrollable;
            this.heightDp = heightDp;
            this.reason = reason;
        }

        @NonNull
        @Override
        public String toString() {
            return form + "（" + itemCount + " 项"
                    + (showSearch ? " +搜索" : "")
                    + (scrollable ? " +滚动" : "")
                    + " / " + String.format(Locale.US, "%.0f", heightDp) + "dp）";
        }
    }

    /**
     * 完整决策。
     *
     * @param items        选项文本
     * @param itemHeightDp 每项高度（dp）
     * @return 决策
     */
    @NonNull
    public static Decision decide(@Nullable List<String> items, float itemHeightDp) {
        List<String> list = items == null ? Collections.emptyList() : items;
        int n = list.size();

        String form = formFor(n);
        String reason;
        if (n <= CONFIRM_MAX_ITEMS) {
            if (shouldUseSwitch(list)) {
                form = FORM_SWITCH;
                reason = n + " 项且是开/关语义 → switch";
            } else {
                form = FORM_CONFIRM;
                reason = n + " 项 ≤ " + CONFIRM_MAX_ITEMS + " → confirm";
            }
        } else if (n < LIST_MAX_ITEMS) {
            reason = n + " 项 < " + LIST_MAX_ITEMS + " → 降级 list";
        } else {
            reason = n + " 项 ≥ " + LIST_MAX_ITEMS + " → dropdown";
        }

        boolean search = needsSearch(n);
        boolean scroll = needsScroll(n, itemHeightDp);
        float h = heightFor(n, itemHeightDp);
        return new Decision(form, n, search, scroll, h, reason);
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "下拉阈值：≤ " + CONFIRM_MAX_ITEMS + " 项用 confirm/switch，< "
                + LIST_MAX_ITEMS + " 项降级 list，≥ " + LIST_MAX_ITEMS
                + " 项用 dropdown。高度上限 " + String.format(Locale.US, "%.0f", MAX_HEIGHT_DP)
                + "dp，超过 " + SEARCH_MIN_ITEMS + " 项加搜索框。";
    }

    /** 空列表（测试辅助）。 */
    @NonNull
    static List<String> emptyList() {
        return new ArrayList<>();
    }
}
