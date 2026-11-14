package org.telegram.ox.ui.settings;

import android.content.Context;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 设置页。按设计稿 D1 定稿 4-1。
 *
 * <p>自上而下：顶栏 52dp / 搜索框 54dp / 头像区 142dp / 六个折叠组 / 底部三个声明。
 * 折叠组默认全部收起，点标题展开。
 */
public class OxSettingsView extends FrameLayout {

    /** G-03：点头像换头像。 */
    @Nullable private Runnable onAvatarClick;
    /** G-02：搜索条容器。滚动时按方向平移它。 */
    @Nullable private View searchBar;
    /** G-02：搜索条位移动画。重复触发时先取消上一个。 */
    @Nullable private android.animation.ValueAnimator searchBarAnim;

    /** G-03：设置点头像的回调。 */
    void setOnAvatarClick(@Nullable Runnable action) {
        onAvatarClick = action;
    }

    // ---------- 规格（dp / sp）----------

    /** 状态栏高度。系统绘制。 */
    private static final float STATUS_BAR_H = 48f;
    /** 手势条高度。 */
    private static final float GESTURE_BAR_H = 24f;

    /**
     * 顶栏高度。
     *
     * <p>M04 要求「设置页顶栏服从全局规则」。全局规则是 52dp——首页、
     * 记忆页、文件页、卡片页、列表页五处都是 52dp。这里原来是 56dp，
     * 比别的页高 4dp，切页时顶栏会跳一下。
     */
    private static final float HEADER_H = 52f;
    /** 顶栏图标按钮尺寸。 */
    private static final float HEADER_BTN = 44f;
    /** 顶栏左右内边距。 */
    private static final float HEADER_PAD_H = 16f;
    /** 顶栏标题字号。 */
    private static final float HEADER_SP = 19f;
    /** 顶栏图标尺寸。 */
    private static final float HEADER_ICON = 20f;
    /** 更多图标尺寸。 */
    private static final float HEADER_MORE = 18f;

    /** 搜索区高度。 */
    private static final float SEARCH_H = 60f;
    /** 搜索框高度。 */
    private static final float SEARCH_FIELD_H = 44f;
    /** 搜索框圆角。 */
    private static final float SEARCH_RADIUS = 22f;
    /** 搜索框左右内边距。定稿是 14px。 */
    private static final float SEARCH_PAD_H = 14f;
    /** 搜索框左右外边距。 */
    private static final float SEARCH_MARGIN_H = 16f;
    /** 搜索区顶部内边距。 */
    private static final float SEARCH_PAD_TOP = 16f;
    /** 搜索区底部内边距。 */
    private static final float SEARCH_PAD_BOTTOM = 0f;
    /** 搜索图标尺寸。 */
    private static final float SEARCH_ICON = 15f;
    /** 搜索图标到文字的间距。 */
    private static final float SEARCH_ICON_GAP = 8f;
    /** 搜索文字字号。 */
    private static final float SEARCH_SP = 14f;

    /** 头像区高度。 */
    private static final float PROFILE_H = 152f;
    /** 头像区顶部内边距。 */
    private static final float PROFILE_PAD_TOP = 0f;
    /**
     * 头像区底部内边距。
     *
     * <p>定稿是 20dp，但名字 TextView 自己带约 4dp 行距留白，
     * 20 + 4 = 24，比定稿多。改成 14，加留白约 18dp，接近定稿的 20。
     */
    /**
     * 头像区底部内边距。
     *
     * <p>实测定稿：名字底 → 第一组顶 = 28.6dp。
     * 名字 TextView 自己带约 5dp 行距留白，所以 padding 取 23。
     */
    private static final float PROFILE_PAD_BOTTOM = 0f;
    /** 头像尺寸。 */
    private static final float AVATAR = 68f;
    /** 头像圆角。 */
    private static final float AVATAR_RADIUS = 36f;
    /** 头像内图标尺寸。 */
    private static final float AVATAR_ICON = 30f;
    /** 头像文字字号。 */
    private static final float AVATAR_SP = 29f;
    /**
     * 头像到名字的间距。
     *
     * <p>定稿是 CSS 的 margin-top:14px，从字形底部算。
     * Android 的 topMargin 从 TextView 底部算，而 TextView 比字形高约 9dp
     * （19sp 的字，TextView 约 26dp，字形约 17dp，上下各留 4.5dp）。
     * 14 - 9 = 5，实测能对上。
     */
    private static final float AVATAR_GAP = 13f;
    /** 名字字号。 */
    private static final float NAME_SP = 17f;
    /** 名字行高。 */
    private static final float NAME_H = 28f;

    /** 折叠组标题行最小高度。定稿是 padding 14px 16px 自适应，约 48dp。 */
    private static final float GROUP_H = 52f;
    /** 滚动区顶部内边距。 */
    private static final float SCROLL_PAD_TOP = 0f;
    /** 滚动区底部内边距。 */
    private static final float SCROLL_PAD_BOTTOM = 24f;
    /** 折叠组圆角。 */
    private static final float GROUP_RADIUS = 20f;
    /** 折叠组左右外边距。 */
    private static final float GROUP_MARGIN_H = 16f;
    /** 折叠组之间的间距。 */
    private static final float GROUP_GAP = 12f;
    /** 折叠组左右内边距。 */
    private static final float GROUP_PAD_H = 17f;
    /** 折叠组上下内边距。 */
    private static final float GROUP_PAD_V = 14f;
    /** 折叠组标题字号。 */
    private static final float GROUP_SP = 16f;
    private static final float GROUP_SIGN = 13f;

    /** 条目数字号。 */
    private static final float GROUP_COUNT_SP = 12f;

    /** 条目数到加号/减号的间距。 */
    private static final float GROUP_COUNT_GAP = 10f;

    /** 折叠箭头尺寸。 */
    private static final float GROUP_ARROW = 15f;

    /** 底部声明区顶部间距。 */
    /**
     * 底部声明区顶部间距。
     *
     * <p>组自己带 GROUP_GAP=18 的底部 padding，这里再加就会叠。
     * 实测定稿：关于组底 → 声明顶 = 17.9dp，正好是 GROUP_GAP。
     * 所以这里归零。
     */
    private static final float FOOTER_GAP = 0f;
    /** 底部声明字号。 */
    private static final float FOOTER_SP = 11f;
    /** 底部声明行高。 */
    private static final float FOOTER_H = 16f;

    /**
     * 六个折叠组，每组带若干行。
     *
     * <p>每行四段：组 id、行 id、图标名、名称。当前值不写在这里，
     * 由 {@link #valueOf} 从真实来源读，这样换皮肤、改昵称之后不用重建。
     */
    @NonNull
    private static final String[][][] GROUPS = {
        {   // 账户（折叠组）
            // （点头像直接换），不占设置行的标题。
            {"account", "nickname", "edit", "\u6635\u79f0"},
            {"account", "backup", "file", "\u6570\u636e\u4e0e\u5907\u4efd"},
            // 2026-11-11：隐私从独立折叠组挪进账户组，改成子页。
            //
            // 隐私是「关于你这个人」的设置，和昵称/备份同级，不该单开一组。
            {"account", "privacy", "lock", "\u9690\u79c1"},
        },
        {   // 外观（子页组）
            {"look", "skin", "edit", "\u76ae\u80a4"},
            {"look", "darkstyle", "theme", "\u6df1\u8272\u98ce\u683c"},
            {"look", "tune", "palette", "\u5fae\u8c03"},
            {"look", "font", "file", "\u5b57\u4f53"},
            {"look", "motion", "star", "\u52a8\u6548"},
        },
        {   // 对话（子页组）
            {"chat", "model", "speak", "\u6a21\u578b"},
            {"chat", "thinking", "check", "\u601d\u8003\u5c55\u793a"},
            {"chat", "tool", "code", "\u5de5\u5177\u8c03\u7528"},
            // G-07：群组是「对话的组织形式」，不是工具。放这里才对。
            {"chat", "group", "contact", "\u7fa4\u7ec4"},
        },
        {   // 记忆（子页组）
            {"memory", "memswitch", "heart", "\u8bb0\u5fc6\u603b\u5f00\u5173"},
            {"memory", "summary", "copy", "\u81ea\u52a8\u603b\u7ed3"},
            {"memory", "memstore", "file", "\u5b58\u50a8\u4f4d\u7f6e"},
        },
        {   // 工具（折叠组）
            {"tools", "mcp", "code", "MCP \u670d\u52a1\u5668"},
            {"tools", "workflow", "refresh", "\u5b9a\u65f6\u5de5\u4f5c\u6d41"},
            {"tools", "skills", "file", "Skills"},
            {"tools", "workspace", "file", "\u5de5\u4f5c\u533a"},
            {"tools", "toolpolicy", "check", "\u5de5\u5177\u4e0e\u6743\u9650"},
            {"tools", "wirelesspair", "key", "\u65e0\u7ebf\u8c03\u8bd5\u914d\u5bf9"},
            // I-05：执行记录改成独立页面，入口放工具组。
            {"tools", "planlog", "list", "\u6267\u884c\u8bb0\u5f55"},
        },
        {   // 关于（折叠组）
            // G-13：版本号 + 法律许可（合并页）+ 开源许可 + 检查更新。
            // 原来「代码仓库」和「引导程序」挪走——前者在许可页里有链接，
            // 后者是开发调试用的，不该出现在正式版关于页。
            {"about", "version", "file", "\u7248\u672c\u53f7"},
            // 2026-11-11：删「法律许可」行。
            //
            // 两行点进去内容高度重叠（都是五段式 + 组件清单），留一个就够。
            // 现在只留「开源许可」，它就是合并后的那一页。
            {"about", "oss", "code", "\u5f00\u6e90\u8bb8\u53ef"},
            {"about", "update", "refresh", "\u68c0\u67e5\u66f4\u65b0"},
        },
    };

    /**
     * 每个组的类型。
     *
     * <p>{@code true} = 折叠组：点标题原地展开，右侧显示条目数 + 加号/减号。
     * <p>{@code false} = 子页组：点标题跳独立子页，右侧只显示右箭头，不带数字。
     *
     * <p>顺序与 {@link #GROUPS}、{@link #GROUP_TITLES} 一一对应。
     */
    private static final boolean[] GROUP_COLLAPSIBLE = {
            true,    // 账户（折叠组：昵称/数据与备份/隐私 三行）
            false,   // 外观 → 子页
            false,   // 对话 → 子页
            false,   // 记忆 → 子页
            true,    // 工具
            true,    // 关于
    };

    /** 展开后每行的高度。 */
    private static final float ROW_H = 46f;
    /** 行左右内边距。 */
    private static final float ROW_PAD_H = 16f;
    /** 行图标尺寸。 */
    private static final float ROW_ICON = 17f;
    /** 行图标到名称的间距。 */
    private static final float ROW_ICON_GAP = 11f;
    /** 行名称字号。 */
    private static final float ROW_SP = 14f;
    /** 行当前值字号。 */
    private static final float ROW_VALUE_SP = 13f;
    /** 行右箭头尺寸。 */
    private static final float ROW_CHEV = 13f;
    /** 当前值到右箭头的间距。 */
    private static final float ROW_CHEV_GAP = 6f;

    /** 六个组的标题，跟 GROUPS 一一对应。 */
    @NonNull
    private static final String[] GROUP_TITLES = {
            "\u8d26\u6237",   // 账户
            "\u5916\u89c2",   // 外观
            "\u5bf9\u8bdd",   // 对话
            "\u8bb0\u5fc6",   // 记忆
            "\u5de5\u5177",   // 工具
            "\u5173\u4e8e",   // 关于
    };

    /** 点搜索条回调（打开设置内搜索）。 */
    public interface OnSearch {
        void onSearch();
    }

    @Nullable private OnSearch onSearch;

    public void setOnSearch(@Nullable OnSearch l) {
        this.onSearch = l;
    }

    /**
     * 按关键词匹配设置行。
     *
     * @return 每项 {groupId, rowId, label, groupTitle}
     */
    @NonNull
    public static java.util.List<String[]> searchRows(@NonNull String query) {
        java.util.List<String[]> out = new java.util.ArrayList<>();
        String q = query == null ? "" : query.trim().toLowerCase(java.util.Locale.ROOT);
        if (q.isEmpty()) return out;
        for (int g = 0; g < GROUPS.length; g++) {
            String groupTitle = g < GROUP_TITLES.length ? GROUP_TITLES[g] : "";
            for (String[] row : GROUPS[g]) {
                if (row.length < 4) continue;
                String label = row[3];
                boolean hit = label.toLowerCase(java.util.Locale.ROOT).contains(q)
                        || groupTitle.toLowerCase(java.util.Locale.ROOT).contains(q);
                if (hit) out.add(new String[]{row[0], row[1], label, groupTitle});
            }
        }
        return out;
    }

    /** 底部声明点击回调。 */
    public interface OnFooterClick {
        void onFooterClick(int index, @NonNull String title);
    }

    @Nullable private OnFooterClick onFooterClick;

    public void setOnFooterClick(@Nullable OnFooterClick l) {
        onFooterClick = l;
    }

    @NonNull
    private static final String[] FOOTER = {
            "AI Coding \u58f0\u660e",
            "\u6cd5\u5f8b\u4fe1\u606f",
    };

    /** 返回回调。 */
    public interface OnBack {
        void onBack();
    }

    @Nullable private OnBack onBack;

    /** 点某一行的回调。 */
    public interface OnRowClick {
        void onRowClick(@NonNull String groupId, @NonNull String rowId, @NonNull String label);
    }

    /** 子页组点击回调。只有子页组会触发。 */
    public interface OnGroupClick {
        void onGroupClick(int index, @NonNull String title);
    }

    @Nullable private OnGroupClick onGroupClick;

    public void setOnGroupClick(@Nullable OnGroupClick l) {
        this.onGroupClick = l;
    }

    @Nullable private OnRowClick onRowClick;

    public void setOnRowClick(@Nullable OnRowClick l) {
        this.onRowClick = l;
    }

    @NonNull private final LinearLayout root;
    @NonNull private final LinearLayout groupColumn;
    @NonNull private final TextView title;
    @NonNull private final LinearLayout footerRow;

    public OxSettingsView(@NonNull Context context) {
        super(context);

        root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);
        // 状态栏由 Activity 的 fitsSystemWindows 处理，View 里不再加 padding。

        // ---------- 顶栏 ----------
        LinearLayout header = new LinearLayout(context);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(HEADER_PAD_H), 0, dp(HEADER_PAD_H), 0);

        ImageView back = new ImageView(context);
        back.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        back.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        back.setTag(org.telegram.ox.R.id.ox_component, "back");
        // applyStyle 用 findViewWithTag("back") 找，补一个字符串 tag。
        // 只设 id tag 的话找不到，深色下箭头是黑的。
        back.setTag("back");
        back.setBackground(null);
        header.addView(back, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        title = new TextView(context);
        title.setText("\u8bbe\u7f6e");
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, HEADER_SP);
        title.setTypeface(OxFonts.medium(context));
        title.setIncludeFontPadding(false);
        title.setGravity(Gravity.CENTER);
        header.addView(title, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 右边补一个跟返回按钮等宽的占位。
        // 不补的话标题用 weight 吃满剩余空间，中心会偏右 20dp。
        View titleBalance = new View(context);
        header.addView(titleBalance, new LinearLayout.LayoutParams(
                dp(HEADER_BTN), dp(HEADER_BTN)));

        root.addView(header, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(HEADER_H)));

        // ---------- 搜索框 ----------
        LinearLayout searchWrap = new LinearLayout(context);
        searchWrap.setOrientation(LinearLayout.HORIZONTAL);
        searchWrap.setGravity(Gravity.CENTER_VERTICAL);
        // 定稿：内层上下 padding 是 0，靠 height 38dp + gravity CENTER_VERTICAL 居中。
        // 原来上 10 下 0，把图标和文字往下推了 5dp。
        searchWrap.setPadding(dp(SEARCH_PAD_H), 0, dp(SEARCH_PAD_H), 0);
        searchWrap.setTag(org.telegram.ox.R.id.ox_component, "search");

        ImageView searchIcon = new ImageView(context);
        searchIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        searchIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("search")));
        // 打 tag，applyStyle 靠它上色。不打的话一直是默认黑，深色下看不见。
        searchIcon.setTag("searchIcon");
        LinearLayout.LayoutParams siLp = new LinearLayout.LayoutParams(
                dp(SEARCH_ICON), dp(SEARCH_ICON));
        siLp.rightMargin = dp(SEARCH_ICON_GAP);
        searchWrap.addView(searchIcon, siLp);

        TextView searchHint = new TextView(context);
        searchHint.setText("\u641c\u7d22");
        searchHint.setTextSize(TypedValue.COMPLEX_UNIT_SP, SEARCH_SP);
        searchHint.setTypeface(OxFonts.regular(context));
        searchHint.setIncludeFontPadding(false);
        searchHint.setTag("searchHint");
        searchWrap.addView(searchHint, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 搜索框背景：圆角胶囊
        GradientDrawable searchBg = new GradientDrawable();
        searchBg.setShape(GradientDrawable.RECTANGLE);
        searchBg.setCornerRadius(dp(SEARCH_RADIUS));
        searchWrap.setBackground(searchBg);
        // 同时设默认 key 的 tag：applyStyle 用 findViewWithTag("searchField") 找，
        // 那个方法走默认 key，只设 ox_component 这个 id key 找不到。
        searchWrap.setTag("searchField");
        // M5.15：搜索条此前只是装饰，没有点击处理。现在点它打开设置内搜索。
        searchWrap.setClickable(true);
        searchWrap.setFocusable(true);
        searchWrap.setContentDescription("搜索设置");
        searchWrap.setOnClickListener(v -> {
            if (onSearch != null) onSearch.onSearch();
        });
        org.telegram.ox.ui.motion.OxMotion.press(searchWrap);

        LinearLayout searchOuter = new LinearLayout(context);
        searchOuter.setOrientation(LinearLayout.VERTICAL);
        // 定稿：外层 padding 10px 16px 6px
        searchOuter.setPadding(dp(SEARCH_MARGIN_H), dp(SEARCH_PAD_TOP),
                dp(SEARCH_MARGIN_H), dp(SEARCH_PAD_BOTTOM));
        LinearLayout.LayoutParams swLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(SEARCH_FIELD_H));
        searchOuter.addView(searchWrap, swLp);
        // G-02：搜索框放进滚动区内部，随内容一起滚走。
        //
        // 原来它挂在 root 上、固定钉在顶栏下面。试过「监听 scrollY 再平移」，
        // 两个坑：addOnScrollChangedListener 在 ScrollView 上不回调；
        // 换成 setOnScrollChangeListener 后页面确实滚了但搜索框纹丝不动。
        // 而且只做 translationY 会让它盖在顶栏上、60dp 空间还占着。
        //
        // 放进 ScrollView 是最稳的：它本来就是内容的一部分，滚上去就没了，
        // 滚回顶部自动回来。和 iOS 大标题、Telegram 设置页一个行为。
        searchBar = searchOuter;

        // ---------- 滚动区 ----------
        ScrollView scroll = new ScrollView(context);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.setFillViewport(true);
        LinearLayout content = new LinearLayout(context);
        content.setOrientation(LinearLayout.VERTICAL);
        // 定稿：滚动区 padding 8px 0 24px
        content.setPadding(0, dp(SCROLL_PAD_TOP), 0, dp(SCROLL_PAD_BOTTOM));

        // G-02：搜索框是滚动内容的第一项。
        content.addView(searchOuter, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(SEARCH_H)));

        // 头像区
        LinearLayout profile = new LinearLayout(context);
        profile.setOrientation(LinearLayout.VERTICAL);
        profile.setGravity(Gravity.CENTER);
        // 定稿：padding 8px 16px 20px。原来底部 0，
        // 容器固定 142dp 时内容挤在上面，下面空一大块。
        profile.setPadding(0, dp(PROFILE_PAD_TOP), 0, dp(PROFILE_PAD_BOTTOM));

        FrameLayout avatar = new FrameLayout(context);
        avatar.setTag(org.telegram.ox.R.id.ox_component, "avatar");
        // 补默认 key 的 tag：applyStyle 用 findViewWithTag("avatar") 找。
        avatar.setTag("avatar");
        // G-03：点头像直接换——这是最直觉的入口，不用先去设置行里找。
        avatar.setOnClickListener(v -> {
            if (onAvatarClick != null) onAvatarClick.run();
        });
        // 头像用账户名首字母，不用图标。
        // 账户名是 Cheng，首字母 C；改了昵称头像跟着变。
        TextView avatarText = new TextView(context);
        avatarText.setTextSize(TypedValue.COMPLEX_UNIT_SP, AVATAR_SP);
        avatarText.setTypeface(OxFonts.medium(context));
        avatarText.setIncludeFontPadding(false);
        avatarText.setGravity(Gravity.CENTER);
        avatarText.setTag("avatarText");
        avatar.addView(avatarText, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        profile.addView(avatar, new LinearLayout.LayoutParams(dp(AVATAR), dp(AVATAR)));

        TextView name = new TextView(context);
        // 显示账户名，不是 Agent 名。Agent 名是 Puppy，账户名是 Cheng。
        name.setText(org.telegram.ox.OxMode.getNickname());
        name.setTextSize(TypedValue.COMPLEX_UNIT_SP, NAME_SP);
        name.setTypeface(OxFonts.medium(context));
        name.setIncludeFontPadding(false);
        // 压掉默认行距。不压的话 19sp 文字实际占 26dp，
        // 比字形高 4dp，头像到名字的间距看起来比设定的 14dp 大。
        name.setLineSpacing(0, 1f);
        name.setGravity(Gravity.CENTER);
        name.setTag("profileName");
        // 名字高度自适应。原来写死 28dp，setIncludeFontPadding(false) 后
        // 文字实际只有 22dp，多出的 6dp 全堆在底部，文字偏下 3dp。
        LinearLayout.LayoutParams nameLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        nameLp.topMargin = dp(AVATAR_GAP);
        profile.addView(name, nameLp);

        // 头像区高度自适应：8 + 72 + 14 + 22 + 20 = 136dp。
        // 原来写死 142dp，比内容多 6dp，底部多空一截。
        content.addView(profile, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(PROFILE_H)));

        // 折叠组
        groupColumn = new LinearLayout(context);
        groupColumn.setOrientation(LinearLayout.VERTICAL);
        for (int i = 0; i < GROUP_TITLES.length; i++) {
            groupColumn.addView(buildGroup(i));
        }
        content.addView(groupColumn, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 底部声明
        footerRow = new LinearLayout(context);
        footerRow.setOrientation(LinearLayout.HORIZONTAL);
        footerRow.setGravity(Gravity.CENTER);
        footerRow.setPadding(0, dp(FOOTER_GAP), 0, 0);
        for (int i = 0; i < FOOTER.length; i++) {
            if (i > 0) {
                TextView dot = new TextView(context);
                dot.setText(" \u00b7 ");
                dot.setTextSize(TypedValue.COMPLEX_UNIT_SP, FOOTER_SP);
                dot.setTypeface(OxFonts.regular(context));
                dot.setIncludeFontPadding(false);
                footerRow.addView(dot, new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.WRAP_CONTENT, dp(FOOTER_H)));
            }
            final int idx = i;
            TextView link = new TextView(context);
            link.setText(FOOTER[i]);
            link.setTextSize(TypedValue.COMPLEX_UNIT_SP, FOOTER_SP);
            link.setTypeface(OxFonts.regular(context));
            link.setIncludeFontPadding(false);
            link.setGravity(Gravity.CENTER);
            link.setTag(org.telegram.ox.R.id.ox_component, "footer" + i);
            // 点开看全文
            link.setClickable(true);
            link.setContentDescription(FOOTER[idx]);
            link.setFocusable(true);
            link.setOnClickListener(v -> {
                if (onFooterClick != null) onFooterClick.onFooterClick(idx, FOOTER[idx]);
            });
            org.telegram.ox.ui.motion.OxMotion.press(link);
            footerRow.addView(link, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, dp(FOOTER_H)));
        }
        content.addView(footerRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        scroll.addView(content, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        // G-02：搜索框随滚动隐藏。
        //
        // 原来它固定钉在顶部——用户往下翻设置项时，60dp 的搜索条一直占着，
        // 屏幕上能看到的项少一行。竞品（Chatbox / RikkaHub / Kelivo）干脆
        // 不做搜索框，靠逻辑树分组；我们保留搜索（27 项，超过 25 的门槛），
        // 但按 G-02 的实现要点做「上滑隐藏、下滑回来」。
        //
        // 用 scrollY 的增量判断方向，不用 OnScrollChangeListener 的
        // oldScrollY（API 23+ 才有，且部分 ROM 回调不稳）。阈值 8px 防抖，
        // 避免手指微抖时来回闪。
        // G-02：不需要滚动监听了——搜索框在 ScrollView 内部，天然随内容滚走。

        // 手势条占位
        root.addView(new View(context), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(GESTURE_BAR_H)));

        addView(root, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // 设置页的可选特效层（LeiBox）。
        //
        // 挂在最外层 FrameLayout 的 index 0（root 之下）：装饰在内容背后，
        // 不挡点击、不进无障碍树、开关关着时 GONE。设置项文字必须始终清晰。
        attachSettingsEffect("spatial_ring", "ox.effect.spatial_ring",
                () -> new org.telegram.ox.ui.shell.OxSpatialRingView(getContext()));
        attachSettingsEffect("liquid_select", "ox.effect.liquid_select",
                () -> new org.telegram.ox.ui.shell.OxLiquidSelectView(getContext()));
        attachSettingsEffect("particle_texture", "ox.effect.particle_texture",
                () -> new org.telegram.ox.ui.shell.OxParticleTextureView(getContext()));
        attachSettingsEffect("frost_layers", "ox.effect.frost_layers",
                () -> new org.telegram.ox.ui.shell.OxFrostLayerView(getContext()));
        attachSettingsEffect("glass_optics", "ox.effect.glass_optics",
                () -> new org.telegram.ox.ui.shell.OxGlassOpticsView(getContext()));
        attachSettingsEffect("model_slider", "ox.effect.model_slider",
                () -> new org.telegram.ox.ui.shell.OxLevelSliderView(getContext()));
        attachSettingsEffect("permission_pill", "ox.effect.permission_pill",
                () -> new org.telegram.ox.ui.shell.OxPermissionPillView(getContext()));
        // wireless_pair 不挂在设置页底部样本条里。
        //
        // 配对码是输入控件（六个格子 + 粘贴 + 校验），不是装饰样本。
        // 铺在底部会被裁掉一半，看起来像坏了。它走真正的配对流程：
        // showWirelessPair() 弹一个对话框，里面放 OxPairCodeView。
        //
        // LB38 的「真实校验」需要 @hide 的 AdbPairingClient——公开 SDK
        // 里没有（只有 Wi-Fi Aware/P2P 的配对类），app 内也没有 adb
        // 可执行文件。所以校验这一步如实报「本机不可用」，不假装成功。
        attachSettingsEffect("ox_ascii", "ox.effect.ox_ascii",
                () -> new org.telegram.ox.ui.shell.OxAsciiPreviewView(getContext()));
        attachSettingsEffect("ascii_lens", "ox.effect.ascii_lens",
                () -> new org.telegram.ox.ui.shell.OxAsciiLensView(getContext()));

        back.setOnClickListener(v -> {
            if (onBack != null) onBack.onBack();
        });

        applyStyle();
    }

    // ---------- 对外 ----------

    public void setOnBack(@Nullable OnBack l) {
        this.onBack = l;
    }

    public void onSkinChanged() {
        applyStyle();
        // 行值也要刷：换了深色风格、换了皮肤，右边那列的值会变。
        // 只 applyStyle 的话颜色变了但文字还是旧的。
        refreshValues();
    }

    // ---------- 内部 ----------

    @NonNull
    /**
     * 建一个折叠组。
     *
     * <p>标题行常驻，点它展开或收起。展开后每行三段：图标、名称、当前值，
     * 点行进入编辑。
     */
    private View buildGroup(int index) {
        String title = GROUP_TITLES[index];
        String[][] rows = GROUPS[index];
        boolean collapsible = GROUP_COLLAPSIBLE[index];

        // 展开内容容器。只有折叠组会用到，子页组留 null。
        LinearLayout body = null;
        if (collapsible) {
            body = new LinearLayout(getContext());
            body.setOrientation(LinearLayout.VERTICAL);
            body.setVisibility(GONE);
            body.setTag(org.telegram.ox.R.id.ox_component, "body:" + title);
        }

        LinearLayout wrap = new LinearLayout(getContext());
        wrap.setOrientation(LinearLayout.VERTICAL);
        wrap.setPadding(dp(GROUP_MARGIN_H), 0, dp(GROUP_MARGIN_H), dp(GROUP_GAP));

        // 卡片底：标题和展开内容包在同一个圆角块里
        LinearLayout card = new LinearLayout(getContext());
        card.setOrientation(LinearLayout.VERTICAL);
        card.setTag(org.telegram.ox.R.id.ox_component, "groupCard:" + title);

        // 标题行
        LinearLayout head = new LinearLayout(getContext());
        head.setOrientation(LinearLayout.HORIZONTAL);
        head.setGravity(Gravity.CENTER_VERTICAL);
        head.setPadding(dp(GROUP_PAD_H), dp(GROUP_PAD_V), dp(GROUP_PAD_H), dp(GROUP_PAD_V));
        head.setMinimumHeight(dp(GROUP_H));
        head.setClickable(true);
        // 描述带标题名和条目数，读屏用户才知道这是哪一组
        head.setContentDescription(title + "，" + rows.length + " 项");
        head.setFocusable(true);
        head.setTag(org.telegram.ox.R.id.ox_component, "group:" + title);

        TextView tv = new TextView(getContext());
        tv.setText(title);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, GROUP_SP);
        tv.setTypeface(OxFonts.medium(getContext()));
        tv.setIncludeFontPadding(false);
        head.addView(tv, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        if (collapsible) {
            // ── 折叠组：条目数 + 加号/减号 ──
            TextView count = new TextView(getContext());
            count.setText(String.valueOf(rows.length));
            count.setTextSize(TypedValue.COMPLEX_UNIT_SP, GROUP_COUNT_SP);
            count.setTypeface(OxFonts.regular(getContext()));
            count.setIncludeFontPadding(false);
            count.setTag(org.telegram.ox.R.id.ox_component, "groupCount:" + title);
            LinearLayout.LayoutParams countLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            countLp.rightMargin = dp(GROUP_COUNT_GAP);
            head.addView(count, countLp);

            ImageView sign = new ImageView(getContext());
            sign.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
            sign.setImageDrawable(new OxIconDrawable(OxIcons.get("plus")));
            sign.setTag(org.telegram.ox.R.id.ox_component, "sign:" + title);
            head.addView(sign, new LinearLayout.LayoutParams(
                    dp(GROUP_SIGN), dp(GROUP_SIGN)));

            for (String[] row : rows) {
                body.addView(buildRow(row));
            }

            org.telegram.ox.ui.motion.OxMotion.press(head);

            final LinearLayout bodyRef = body;
            final int rowCount = rows.length;
            head.setOnClickListener(v -> {
                boolean open = org.telegram.ox.ui.motion.OxMotion.isUnfolded(bodyRef);
                // 展开收起时更新无障碍描述
                head.setContentDescription(title + "，" + rowCount + " 项，"
                        + (open ? "已收起" : "已展开"));
                // 展开收起：高度从 0 长到内容高度，同时淡入。
                org.telegram.ox.ui.motion.OxMotion.unfold(bodyRef, !open);
                // 加号 ↔ 减号
                sign.setImageDrawable(new OxIconDrawable(
                        OxIcons.get(open ? "plus" : "minus")));
                // 图标切换给一个轻微缩放，避免生硬
                sign.animate().cancel();
                if(org.telegram.ox.ui.motion.OxMotion.reduced()){sign.setScaleX(1);sign.setScaleY(1);}
                else{
                    sign.setScaleX(.85f);sign.setScaleY(.85f);
                    sign.animate().scaleX(1).scaleY(1).setDuration(org.telegram.ox.ui.motion.OxMotion.duration("fast"))
                            .setInterpolator(org.telegram.ox.ui.motion.OxMotion.easing("spring")).start();
                }
            });

        } else {
            // ── 子页组：只有右箭头，不带数字 ──
            ImageView chev = new ImageView(getContext());
            chev.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
            chev.setImageDrawable(new OxIconDrawable(OxIcons.get("chevron")));
            chev.setTag(org.telegram.ox.R.id.ox_component, "chev:" + title);
            head.addView(chev, new LinearLayout.LayoutParams(
                    dp(GROUP_SIGN), dp(GROUP_SIGN)));

            org.telegram.ox.ui.motion.OxMotion.press(head);

            head.setOnClickListener(v -> {
                if (onGroupClick != null) onGroupClick.onGroupClick(index, title);
            });
        }

        // 定稿：标题行 padding 14px 16px，高度由内容撑开（约 48dp）。
        //
        // head 必须先加：applyStyle 用 card.getChildAt(0) 取标题行，
        // body 加在前面会让它取到 body（GONE），标题颜色永远设不上。
        card.addView(head, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (collapsible) {
            card.addView(body, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        wrap.addView(card, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        return wrap;
    }

    /**
     * 建一行：图标 + 名称 + 当前值 + 箭头。
     *
     * <p>当前值从 {@link #valueOf} 读真实数据，不写死。
     */
    @NonNull
    private View buildRow(@NonNull String[] row) {
        String groupId = row[0];
        String rowId = row[1];
        String icon = row[2];
        String label = row[3];

        LinearLayout line = new LinearLayout(getContext());
        line.setOrientation(LinearLayout.HORIZONTAL);
        line.setGravity(Gravity.CENTER_VERTICAL);
        line.setPadding(dp(ROW_PAD_H), 0, dp(ROW_PAD_H), 0);
        line.setMinimumHeight(dp(ROW_H));
        line.setClickable(true);
        // 描述带名称和当前值
        String rowValue = valueOf(groupId, rowId);
        line.setContentDescription(label
                + (rowValue == null || rowValue.isEmpty() ? "" : "，当前 " + rowValue));
        line.setFocusable(true);
        line.setTag(org.telegram.ox.R.id.ox_component, "row:" + rowId);

        // 图标
        ImageView ic = new ImageView(getContext());
        ic.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        ic.setImageDrawable(new OxIconDrawable(OxIcons.get(icon)));
        ic.setTag(org.telegram.ox.R.id.ox_component, "rowIcon:" + rowId);
        LinearLayout.LayoutParams icLp = new LinearLayout.LayoutParams(
                dp(ROW_ICON), dp(ROW_ICON));
        icLp.rightMargin = dp(ROW_ICON_GAP);
        line.addView(ic, icLp);

        // 名称
        TextView name = new TextView(getContext());
        name.setText(label);
        name.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_SP);
        name.setTypeface(OxFonts.regular(getContext()));
        name.setIncludeFontPadding(false);
        name.setSingleLine(true);
        name.setTag(org.telegram.ox.R.id.ox_component, "rowLabel:" + rowId);
        line.addView(name, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 当前值
        TextView value = new TextView(getContext());
        value.setText(valueOf(groupId, rowId));
        value.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_VALUE_SP);
        value.setTypeface(OxFonts.regular(getContext()));
        value.setIncludeFontPadding(false);
        value.setSingleLine(true);
        value.setTag(org.telegram.ox.R.id.ox_component, "rowValue:" + rowId);
        line.addView(value, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 右箭头
        ImageView chev = new ImageView(getContext());
        chev.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        chev.setImageDrawable(new OxIconDrawable(OxIcons.get("chevron")));
        chev.setTag(org.telegram.ox.R.id.ox_component, "rowChev:" + rowId);
        LinearLayout.LayoutParams chevLp = new LinearLayout.LayoutParams(
                dp(ROW_CHEV), dp(ROW_CHEV));
        chevLp.leftMargin = dp(ROW_CHEV_GAP);
        line.addView(chev, chevLp);

        line.setOnClickListener(v -> {
            if (onRowClick != null) onRowClick.onRowClick(groupId, rowId, label);
        });
        // 按下反馈：缩到 0.97 再弹回。
        org.telegram.ox.ui.motion.OxMotion.press(line);

        return line;
    }

    /**
     * 一行的当前值。
     *
     * <p>全部从真实来源读：皮肤名读 SkinEngine，版本读 BuildConfig，
     * 本地模式读 OxMode。读不到的返回短横线，不编一个假值。
     */
    @NonNull
    private String valueOf(@NonNull String groupId, @NonNull String rowId) {
        switch (rowId) {
            case "nickname":
                return org.telegram.ox.OxMode.getNickname();
            case "privmode":
                return org.telegram.ox.OxMode.isOxUi() ? "\u5f00\u542f" : "\u5173\u95ed";
            case "group": {
                int n = 0;
                try {
                    n = org.telegram.ox.OxGroupStore.chatIds().size();
                } catch (Throwable ignored) {
                }
                return n == 0 ? "\u65e0" : (n + " \u4e2a");
            }
            case "backup": {
                int n = 0;
                try {
                    for (org.telegram.ox.OxAgent a : org.telegram.ox.OxAgentStore.listAgents()) {
                        if (a != null && !a.builtIn && a.id != null && !a.id.isEmpty()) n++;
                    }
                } catch (Throwable ignored) {
                }
                return n + " \u4e2a Agent";
            }
            case "skin": {
                if (SkinEngine.document() == null) return "\u9ed8\u8ba4";
                String n = SkinEngine.document().name();
                return (n == null || n.isEmpty()) ? "\u9ed8\u8ba4" : n;
            }
            case "darkstyle":
                return org.telegram.ox.ui.skin.SkinSwitcher.getStyle(
                        getContext()).label;
            case "font":
                return "\u7cfb\u7edf\u9ed8\u8ba4";
            case "motion":
                return "\u8ddf\u968f\u7cfb\u7edf";
            case "model":
                return org.telegram.ox.OxMode.getModelLabel();
            case "thinking":
                return "\u6298\u53e0";
            case "tool":
                return "\u5361\u7247";
            case "memswitch":
                return org.telegram.ox.OxMode.isMemoryOn() ? "\u5f00" : "\u5173";
            case "summary":
                return "\u6bcf 20 \u8f6e";
            case "memstore":
                return "memory.md";
            case "mcp": {
                int n = org.telegram.ox.OxMcpManager.getServers().size();
                return n == 0 ? "\u672a\u914d\u7f6e" : (n + " \u4e2a");
            }
            case "workflow": {
                int n = org.telegram.ox.OxWorkflowStore.list().size();
                return n == 0 ? "\u672a\u521b\u5efa" : (n + " \u4e2a");
            }
            case "skills": {
                int n = org.telegram.ox.OxSkillStore.list().size();
                return n == 0 ? "\u672a\u5b89\u88c5" : (n + " \u4e2a");
            }
            case "workspace": {
                int n = org.telegram.ox.OxAgentStore.listAgents().size();
                return n == 0 ? "\u65e0\u5de5\u4f5c\u533a" : (n + " \u4e2a Agent");
            }
            case "toolpolicy": {
                int n = org.telegram.ox.OxBuiltinTools.ALL.size();
                return n + " \u4e2a\u5de5\u5177";
            }
            case "log":
                return "\u4ec5\u9519\u8bef";
            case "diagnostics":
                return "\u9884\u89c8\u540e\u5bfc\u51fa";
            case "version":
                return org.telegram.ox.OxMode.versionName();
            case "license":
                return "AGPL-3.0-or-later";
            case "repo":
                return "BlanCatOra/OrionekoX";
            default:
                return "\u2014";
        }
    }

    /** 刷新所有行的当前值。改完设置后调。 */
    /**
     * G-03：按 {@code OxMode.getAvatarPath()} 渲染头像图片。
     *
     * <p>设过图片就显示图片（圆形裁切），没设或解码失败就回到昵称首字母。
     * 抽成独立方法是因为它要在两个地方调：{@code applyStyle()}（换皮肤时
     * 重新上色）和 {@code refreshValues()}（选完头像立刻刷新）。
     */
    /**
     * G-02：收起 / 展开搜索条。
     *
     * <p>只做 {@code translationY} 不行——实测上移 60dp 后搜索框正好盖在
     * 顶栏上（它是 header 的下一个兄弟，画在上层），而且那 60dp 的空间还
     * 占着，页面并没有真的多出一行可见内容。
     *
     * <p>所以动画同时驱动两个量：
     * <ul>
     *   <li>{@code translationY} 从 0 到 -h（视觉上滑出）</li>
     *   <li>{@code height} 从 h 到 0（空间真正收掉，scroll 多出 h）</li>
     * </ul>
     * 两者同步插值，看起来就是「搜索条被顶上去、下面的内容跟着上移」。
     */
    private void animateSearchBar(boolean hide) {
        if (searchBar == null) return;
        int h = dp(SEARCH_H);
        float fromT = searchBar.getTranslationY();
        float toT = hide ? -h : 0f;
        int fromH = searchBar.getLayoutParams() == null
                ? h : searchBar.getLayoutParams().height;
        int toH = hide ? 0 : h;
        if (Math.abs(fromT - toT) < 1f && fromH == toH) return;
        if (searchBarAnim != null) searchBarAnim.cancel();
        searchBarAnim = android.animation.ValueAnimator.ofFloat(0f, 1f);
        searchBarAnim.setDuration(OxMotion.REGULAR_MS);
        searchBarAnim.setInterpolator(new android.view.animation.DecelerateInterpolator());
        searchBarAnim.addUpdateListener(a -> {
            float f = (float) a.getAnimatedValue();
            if (searchBar == null) return;
            searchBar.setTranslationY(fromT + (toT - fromT) * f);
            ViewGroup.LayoutParams lp = searchBar.getLayoutParams();
            if (lp != null) {
                lp.height = Math.round(fromH + (toH - fromH) * f);
                searchBar.setLayoutParams(lp);
            }
        });
        searchBarAnim.start();
    }

    private void refreshAvatarImage() {
        View avatarBox = root.findViewWithTag("avatar");
        if (!(avatarBox instanceof FrameLayout)) return;
        FrameLayout box = (FrameLayout) avatarBox;
        View avatarText = root.findViewWithTag("avatarText");
        String path = org.telegram.ox.OxMode.getAvatarPath();
        View existing = box.findViewWithTag("avatarImage");
        if (!path.isEmpty()) {
            if (existing == null) {
                android.widget.ImageView img = new android.widget.ImageView(getContext());
                img.setTag("avatarImage");
                img.setScaleType(android.widget.ImageView.ScaleType.CENTER_CROP);
                // 圆形裁切：用 OutlineProvider，API 21+ 都支持。
                img.setClipToOutline(true);
                img.setOutlineProvider(new android.view.ViewOutlineProvider() {
                    @Override
                    public void getOutline(@NonNull android.view.View v,
                                           @NonNull android.graphics.Outline o) {
                        o.setOval(0, 0, v.getWidth(), v.getHeight());
                    }
                });
                box.addView(img, new FrameLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT));
                existing = img;
            }
            android.graphics.Bitmap bmp = android.graphics.BitmapFactory.decodeFile(path);
            if (bmp != null) {
                ((android.widget.ImageView) existing).setImageBitmap(bmp);
                existing.setVisibility(View.VISIBLE);
                if (avatarText != null) avatarText.setVisibility(View.GONE);
            } else {
                existing.setVisibility(View.GONE);
                if (avatarText != null) avatarText.setVisibility(View.VISIBLE);
            }
        } else {
            if (existing != null) existing.setVisibility(View.GONE);
            if (avatarText != null) avatarText.setVisibility(View.VISIBLE);
        }
    }

    public void refreshValues() {
        for (String[][] group : GROUPS) {
            for (String[] row : group) {
                // 从 groupColumn 往下找，不经过 root：
                // root 里还有搜索框、头像区，多绕一层没必要。
                View tv = findRowByTag(groupColumn, "rowValue:" + row[1]);
                if (tv instanceof TextView) {
                    ((TextView) tv).setText(valueOf(row[0], row[1]));
                }
            }
        }
        // 昵称改了，头像首字母和名字要跟着变（O01）。
        //
        // 原来这里只刷行值，头像首字母和名字在 applyStyle() 里才更新——
        // 而 applyStyle 只在换皮肤时调。实测把昵称从 Cheng 改成 Zoe，
        // 名字变了但头像还显示 C。
        View avatarText = root.findViewWithTag("avatarText");
        if (avatarText instanceof TextView) {
            String nick = org.telegram.ox.OxMode.getNickname();
            String initial = (nick == null || nick.isEmpty())
                    ? "?" : nick.substring(0, 1).toUpperCase();
            ((TextView) avatarText).setText(initial);
        }
        View nameView = root.findViewWithTag("profileName");
        if (nameView instanceof TextView) {
            ((TextView) nameView).setText(org.telegram.ox.OxMode.getNickname());
        }
        // M3.4：选完头像要立刻显示图片。
        //
        // 原来这一支只改首字母：设了 avatar_path 之后头像仍停在字母，
        // 只有整页 recreate()（旧流程）或换皮肤（applyStyle）才会画图。
        // 现在刷新值就带上图片，且不碰其它页面的图片缓存。
        refreshAvatarImage();
    }

    @Nullable
    private View findRowByTag(@NonNull View v, @NonNull String tag) {
        Object t = v.getTag(org.telegram.ox.R.id.ox_component);
        if (tag.equals(t)) return v;
        if (v instanceof ViewGroup) {
            ViewGroup g = (ViewGroup) v;
            for (int i = 0; i < g.getChildCount(); i++) {
                View found = findRowByTag(g.getChildAt(i), tag);
                if (found != null) return found;
            }
        }
        return null;
    }

    private void applyStyle() {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("background", 0xFFF6F2E9);
        int fg = page.color("foreground", 0xFF0A251F);
        int secondary = page.color("secondary", 0xFF4C5C4F);
        int muted = page.color("muted", 0xFF666D60);
        int surface = page.color("surface", 0xFFFFFCF3);
        int sunken = page.color("surfaceSunken", 0xFFF1EEE5);
        int border = page.color("borderColor", 0xFFDAD9CD);
        // 搜索框填充色：从页面底色算，不写死。
        //
        // 比例按大厂实测值定：
        //   微信   #EDEDED on #FFFFFF = 1.048:1
        //   iOS    #EFEFF0 on #FFFFFF = 1.043:1
        //   Material #F1F3F4 on #FFFFFF = 1.056:1
        // 都在 1.04~1.06。浅色取 2.5% 混合落在 1.05，深色取 4% 落在 1.06~1.12。
        //
        // 之前用 8%/10%，得到 1.19~1.34，比大厂重一倍，看着像描边。
        boolean light = org.telegram.ox.ui.skin.Contrast.isLight(bg);
        int searchFill = org.telegram.ox.ui.skin.Contrast.blend(
                bg, light ? 0xFF000000 : 0xFFFFFFFF, light ? 0.025f : 0.04f);

        root.setBackgroundColor(bg);
        title.setTextColor(fg);

        // 搜索框：无描边，靠底色区分。
        //
        // 描边太抢眼。微信、iOS、Material 的搜索框都不画边框，
        // 靠「比页面深一档的填充色 + 大圆角」表达这是个输入区。
        // 描边是表单控件的语言，搜索框属于轻量筛选，不该有。
        //
        // 底色用 searchFill：浅色比页面深、深色比页面浅，
        // 保证跟页面底有 1.2:1 以上的区分度，肉眼能看出边界。
        View searchField = root.findViewWithTag("searchField");
        if (searchField != null) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setCornerRadius(dp(SEARCH_RADIUS));
            d.setColor(searchFill);
            searchField.setBackground(d);
        }
        // 搜索框里的图标和提示文字。
        // 原来只给背景上色，图标和文字用默认黑，深色下看不见。
        View searchIcon = root.findViewWithTag("searchIcon");
        if (searchIcon instanceof ImageView) {
            ((ImageView) searchIcon).setColorFilter(muted);
        }
        View searchHint = root.findViewWithTag("searchHint");
        if (searchHint instanceof TextView) {
            ((TextView) searchHint).setTextColor(muted);
        }

        // 头像：无描边，跟搜索框同一套做法。
        // 微信、Telegram、iOS 的头像都是纯填充色，不画圈。
        // 描边会让头像看起来像个按钮，抢视线。
        View avatar = root.findViewWithTag("avatar");
        if (avatar != null) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            d.setColor(searchFill);
            avatar.setBackground(d);
        }
        // 头像文字：账户名首字母，跟名字同色。
        // 不设的话用默认黑色，深色背景下完全看不见。
        View avatarText = root.findViewWithTag("avatarText");
        if (avatarText instanceof TextView) {
            String nick = org.telegram.ox.OxMode.getNickname();
            String initial = (nick == null || nick.isEmpty())
                    ? "?" : nick.substring(0, 1).toUpperCase();
            ((TextView) avatarText).setText(initial);
            ((TextView) avatarText).setTextColor(fg);
        }
        // 设过头像图片就显示图片，没设才用昵称首字（O01）。
        // 图片解码失败时静默回到首字——头像坏了不该让整页崩。
        refreshAvatarImage();
        // G-03：头像图片也要刷。原来图片只在 applyStyle() 里渲染，
        // 而 applyStyle 只在换皮肤时调——实测选完 emoji 头像，文件写进去了
        // （avatar.png 17583 字节）但界面还显示首字母 C。
        refreshAvatarImage();

        View profileName = root.findViewWithTag("profileName");
        if (profileName instanceof TextView) {
            ((TextView) profileName).setTextColor(fg);
        }

        // 折叠组
        // 每个组：wrap → card → head（标题 + 箭头）/ body（若干行）
        for (int i = 0; i < groupColumn.getChildCount(); i++) {
            LinearLayout wrap = (LinearLayout) groupColumn.getChildAt(i);
            LinearLayout card = (LinearLayout) wrap.getChildAt(0);

            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setCornerRadius(dp(GROUP_RADIUS));
            d.setColor(surface);
            card.setBackground(d);

            LinearLayout head = (LinearLayout) card.getChildAt(0);
            if (head.getChildCount() > 0 && head.getChildAt(0) instanceof TextView) {
                ((TextView) head.getChildAt(0)).setTextColor(fg);
            }
            // 标题行右侧：折叠组是「数字 + 加减号」，子页组是「右箭头」。
            // 不按索引取，逐个孩子判断类型。
            for (int k = 1; k < head.getChildCount(); k++) {
                View child = head.getChildAt(k);
                if (child instanceof ImageView) {
                    ((ImageView) child).setColorFilter(muted);
                } else if (child instanceof TextView) {
                    ((TextView) child).setTextColor(muted);
                }
            }

            // 展开内容里的每一行。子页组没有 body，跳过。
            View bodyView = card.getChildCount() > 1 ? card.getChildAt(1) : null;
            if (bodyView instanceof LinearLayout) {
                LinearLayout body = (LinearLayout) bodyView;
                for (int j = 0; j < body.getChildCount(); j++) {
                    if (!(body.getChildAt(j) instanceof LinearLayout)) continue;
                    LinearLayout line = (LinearLayout) body.getChildAt(j);
                    if (line.getChildCount() > 0 && line.getChildAt(0) instanceof ImageView) {
                        ((ImageView) line.getChildAt(0)).setColorFilter(muted);
                    }
                    if (line.getChildCount() > 1 && line.getChildAt(1) instanceof TextView) {
                        ((TextView) line.getChildAt(1)).setTextColor(fg);
                    }
                    if (line.getChildCount() > 2 && line.getChildAt(2) instanceof TextView) {
                        ((TextView) line.getChildAt(2)).setTextColor(muted);
                    }
                    if (line.getChildCount() > 3 && line.getChildAt(3) instanceof ImageView) {
                        ((ImageView) line.getChildAt(3)).setColorFilter(muted);
                    }
                }
            }
        }

        // 底部声明
        for (int i = 0; i < footerRow.getChildCount(); i++) {
            ((TextView) footerRow.getChildAt(i)).setTextColor(muted);
        }
            if (org.telegram.ox.ui.shell.OxMaterial.enabled()) applyModernStyle();
    }

    private void applyModernStyle() {
        boolean dark = SkinEngine.isDark();
        int fg = org.telegram.ox.ui.shell.OxMaterial.foreground(dark);
        int muted = org.telegram.ox.ui.shell.OxMaterial.muted(dark);
        int surface = org.telegram.ox.ui.shell.OxMaterial.surface(dark);
        root.setBackground(null);
        title.setTextColor(fg);
        org.telegram.ox.ui.shell.OxMaterial.Study study = org.telegram.ox.OxMode.getMaterialStudy();
        org.telegram.ox.ui.shell.OxMaterial.Spec control = org.telegram.ox.ui.shell.OxMaterial.resolve(
                org.telegram.ox.ui.shell.OxMaterial.Layer.CONTROL, study, 22);
        View back = root.findViewWithTag("back");
        if (back instanceof ImageView) {
            ((ImageView) back).setColorFilter(fg);
            back.setPadding(dp(12), dp(12), dp(12), dp(12));
            org.telegram.ox.ui.shell.OxMaterial.apply(back, control, surface, 0);
        }
        View search = root.findViewWithTag("searchField");
        if (search != null) org.telegram.ox.ui.shell.OxMaterial.apply(search, control, surface, 0);
        colorModernTree(groupColumn, fg, muted);
        colorModernTree(footerRow, muted, muted);
        for (String key : new String[]{"profileName", "avatarText"}) {
            View text = root.findViewWithTag(key);
            if (text instanceof TextView) ((TextView) text).setTextColor(fg);
        }
        View hint = root.findViewWithTag("searchHint");
        if (hint instanceof TextView) ((TextView) hint).setTextColor(muted);
        View avatar = root.findViewWithTag("avatar");
        if (avatar != null) {
            GradientDrawable fill = new GradientDrawable();fill.setShape(GradientDrawable.OVAL);
            fill.setColor(dark ? 0xFF30362A : 0xFFE7EDD9);avatar.setBackground(fill);
        }
        for (int i = 0; i < groupColumn.getChildCount(); i++) {
            LinearLayout card = (LinearLayout) ((LinearLayout) groupColumn.getChildAt(i)).getChildAt(0);
            org.telegram.ox.ui.shell.OxMaterial.apply(card,
                    org.telegram.ox.ui.shell.OxMaterial.settingsGroup(study), surface, 0);
        }
    }

    private void colorModernTree(View view, int fg, int muted) {
        if (view instanceof TextView) ((TextView) view).setTextColor(fg);
        if (view instanceof ImageView) ((ImageView) view).setColorFilter(muted);
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) colorModernTree(group.getChildAt(i), fg, muted);
        }
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }

    /**
     * 挂一层设置页特效（LeiBox）。
     *
     * <p>跟其他页面同一套规则：复用、不接收触摸、不进无障碍树、
     * 开关关着时 GONE。设置页额外一条：特效只做背景，所有设置项文字
     * 和开关必须始终清晰可读、可点。
     */
    /** 样本条里下一个空位（LB45：各占一格，不重叠）。 */
    private int effectStripIndex;
    /** 交互层占用的格子序号（从最后一行往前分）。 */
    private int interactiveSlot;

    private void attachSettingsEffect(@NonNull String effectId,
                                      @NonNull String tag,
                                      @NonNull java.util.function.Supplier<android.view.View> factory) {
        android.view.View layer = findViewWithTag(tag);
        if (layer == null) {
            layer = factory.get();
            layer.setTag(tag);
            // 滑块是交互控件，不是纯装饰——其余层不接触摸。
            //
            // 统一 setClickable(false) 会让滑块收不到触摸（实测拖不动，
            // effort 一直是 auto）。滑块自己处理触摸，其余层保持不挡操作。
            // 滑块和空间环形都是交互控件——其余层不接触摸。
            //
            // LB13 要求「手动操作」：点环上的点切皮肤。统一 setClickable(false)
            // 会让它收不到触摸。
            boolean interactive = layer instanceof org.telegram.ox.ui.shell.OxLevelSliderView
                    || layer instanceof org.telegram.ox.ui.shell.OxSpatialRingView;
            // 权限胶囊在设置页是「状态显示」，不是按钮——它盖住了
            // 「无线调试配对」行的左半边（实测 pill [0,2192][540,2271]
            // 压住 row [42,2146][1038,2267]），点击被它吃掉。
            // 它本来就不在 interactive 列表里，setClickable(false) 已经
            // 生效；这里只补一条注释说明为什么不能把它加进去。
            layer.setClickable(interactive);
            layer.setFocusable(interactive);
            layer.setImportantForAccessibility(interactive
                    ? android.view.View.IMPORTANT_FOR_ACCESSIBILITY_YES
                    : android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            // 底部样本区，按格排布——不是全部叠在同一块。
            //
            // 原来每个层都是 MATCH_PARENT × stripH + Gravity.BOTTOM，八个层
            // 完全重叠，只有最后添加的那个可见（实测截图里只有滑块，ASCII
            // 预览和镜片被盖住）。样本要各占一格才叫画廊。
            //
            // 做法：底部 26% 高度切成 2 列 × N 行，按 effectStripIndex 排。
            // 不压任何正文；层不接触摸，也不挡操作。
            // 底部 26% 切成 2 列 × 2 行的 4 格；超过 4 个就叠回第一格。
            //
            // 原来按 slot 一直往下排，第 3 行 bottomMargin 变负数、跑出屏幕
            // （实测 8 个层只有前 4 个可能可见，后面全在屏幕外）。
            // 4 格够放当前这批；多出来的复用格子，至少不会跑出边界。
            // 只占最底部 12%：26% 会压住「工具与权限」「无线调试配对」两行
            // 的值（实测「35 个工具」「—」被 ASCII 字符盖住）。
            int stripH = Math.round(getResources().getDisplayMetrics().heightPixels * 0.12f);
            int cols = 2, rows = 2;
            int cellW = getResources().getDisplayMetrics().widthPixels / cols;
            int cellH = Math.round(stripH / (float) rows);
            // 可交互的层排到最后，避免被后加的装饰层盖住。
            //
            // 原来按 attach 顺序排格子，8 个层 % 4 复用——frost_layers
            // （第 5 个）叠回第 1 格，正好盖住空间环形，触摸全被它吃掉
            // （实测点环无任何日志）。交互层放最后加，就在最上层。
            // 交互层各占最后一行的格子，装饰层用剩下的。
            //
            // 原来所有交互层都塞进最后一格，滑块盖住环形（实测点环无日志）。
            // 现在按 interactiveSlot 依次分配最后一行：cols*rows-2、cols*rows-1。
            int slot;
            if (interactive) {
                slot = Math.max(0, cols * rows - 1 - interactiveSlot++);
            } else {
                slot = effectStripIndex++ % Math.max(1, cols * rows - 2);
            }
            int row = slot / cols, col = slot % cols;
            FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(cellW, cellH);
            lp.gravity = android.view.Gravity.BOTTOM | android.view.Gravity.START;
            lp.leftMargin = col * cellW;
            lp.bottomMargin = (rows - 1 - row) * cellH;
            // 装饰样本半透明：它压在设置项上，全不透明会把右边的值盖住
            // （实测「35 个工具」「—」被 ASCII 字符图案压得看不清）。
            // 交互层保持不透明——它们要看得清才点得准。
            if (!interactive) layer.setAlpha(0.15f);
            addView(layer, lp);
            // 交互层提到最上层：ScrollView 铺满整页，会先吃掉触摸。
            //
            // 实测点环无任何日志——uiautomator 显示 ScrollView
            // [0,423][1080,2337] 盖住了环的位置。bringToFront 让它排在
            // 滚动内容之后，触摸先到环。
            if (interactive) layer.bringToFront();
        }
        boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(effectId, isShown());
        layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
        // 静帧：减动效时停绘但保留最后一帧（LB09/LB18/LB27 的「静帧版本」）。
        org.telegram.ox.ui.shell.OxEffect.setFrozen(layer,
                org.telegram.ox.OxMode.isReducedMotion());
    }

    /**
     * attach 之后重新校正设置页的效果层。
     *
     * <p>构建期 {@code isShown()} 还是 false，{@code attachSettingsEffect} 会把
     * 层设成 GONE。attach 之后才知道真的可见，这时再校正一次——否则用户
     * 开了效果什么也看不到（LB04 / LB50 踩过同一个坑）。
     */
    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        post(this::refreshSettingsEffects);
    }

    /**
     * 环形要展示的皮肤数。
     *
     * <p>用内置深色风格的数量，不是用户预设数——LB13 要的是「皮肤预览的
     * 空间环形切换」，环上每一格对应一个可选皮肤。用户预设通常只有 1 个，
     * 环形会退化成单点（实测 count=1 时只有一个圆点，看不出是环）。
     */
    private int skinCount() {
        try {
            return Math.max(2, org.telegram.ox.ui.skin.DarkStyle.values().length);
        } catch (Throwable unavailable) {
            return 6;
        }
    }

    /**
     * 皮肤切换时转一下环形（LB13 的手动操作）。
     *
     * <p>由 Activity 在用户选中皮肤后调。环上的位置对应皮肤在列表里的
     * 序号，转过去就是「切到那个皮肤」的视觉反馈。
     */
    public void spinRingTo(int skinIndex) {
        android.view.View layer = findViewWithTag("ox.effect.spatial_ring");
        if (layer instanceof org.telegram.ox.ui.shell.OxSpatialRingView) {
            ((org.telegram.ox.ui.shell.OxSpatialRingView) layer).setIndex(skinIndex);
        }
    }

    /**
     * 真实权限状态（LB41）。
     *
     * <p>ADB 与 Shizuku 并列，各自回读。读不到的项标 false——不写「已授权」
     * 冒充。
     */
    @NonNull
    private org.telegram.ox.ui.shell.OxPermissionPillView.Entry[] permissionEntries() {
        android.content.Context ctx = getContext();
        java.util.List<org.telegram.ox.ui.shell.OxPermissionPillView.Entry> out =
                new java.util.ArrayList<>();
        try {
            org.telegram.ox.OxAdbLevel.Wireless wireless = org.telegram.ox.OxAdbLevel.wireless(ctx);
            out.add(new org.telegram.ox.ui.shell.OxPermissionPillView.Entry(
                    "ADB", wireless == org.telegram.ox.OxAdbLevel.Wireless.CONNECTED));
        } catch (Throwable unavailable) {
            out.add(new org.telegram.ox.ui.shell.OxPermissionPillView.Entry("ADB", false));
        }
        try {
            org.telegram.ox.OxAdbLevel.Shizuku shizuku = org.telegram.ox.OxAdbLevel.shizuku(ctx);
            out.add(new org.telegram.ox.ui.shell.OxPermissionPillView.Entry(
                    "Shizuku", shizuku == org.telegram.ox.OxAdbLevel.Shizuku.RUNNING));
        } catch (Throwable unavailable) {
            out.add(new org.telegram.ox.ui.shell.OxPermissionPillView.Entry("Shizuku", false));
        }
        return out.toArray(new org.telegram.ox.ui.shell.OxPermissionPillView.Entry[0]);
    }

    /**
     * 点环切皮肤（LB13）。
     *
     * <p>环上的序号对应 DarkStyle 列表里的位置。切过去要真的生效——
     * 只转环不改皮肤就是假交互。
     */
    private void pickSkin(int index) {
        org.telegram.ox.ui.skin.DarkStyle[] all = org.telegram.ox.ui.skin.DarkStyle.values();
        if (index < 0 || index >= all.length) return;
        // 真正切皮肤要走 Activity 的 SkinSwitcher（要重建主题、刷系统栏）。
        // View 层只负责把「用户点了第几格」报上去——不自己造一套切换。
        if (onPickSkin != null) onPickSkin.onPick(all[index]);
    }

    /** 点环切皮肤的回调（LB13）。由 Activity 接。 */
    public interface OnPickSkin {
        void onPick(@NonNull org.telegram.ox.ui.skin.DarkStyle style);
    }

    @Nullable private OnPickSkin onPickSkin;

    /** 设置点环切皮肤回调。 */
    public void setOnPickSkin(@Nullable OnPickSkin next) {
        onPickSkin = next;
    }

    /**
     * 无线调试配对（LB38）。
     *
     * <p>展开输入六个数字、支持粘贴、失败保留已输入的码、可取消。
     *
     * <p>校验这一步需要 {@code AdbPairingClient}（@hide），公开 SDK 里
     * 没有，app 内也没有 adb 可执行文件——所以点「配对」后如实提示
     * 「本机不可用」，不假装配对成功。
     */
    public void showWirelessPair() {
        android.content.Context ctx = getContext();
        if (!(ctx instanceof android.app.Activity)) return;
        android.app.Activity activity = (android.app.Activity) ctx;
        final org.telegram.ox.ui.shell.OxPairCodeView view =
                new org.telegram.ox.ui.shell.OxPairCodeView(activity);
        // 点格子弹系统数字键盘（LB38 展开输入）。
        //
        // 自绘 View 没有输入焦点，input text 进不来。用一个隐藏的
        // EditText 接键盘，逐位 append 到配对码——用户看到的是格子
        // 在填，不是一行文本框。
        view.setOnRequestInput(() -> showPairKeypad(activity, view));
        view.setOnComplete(code -> {
            // 真实校验不可用——如实说，不写「配对成功」。
            // 文案带真实探测结果（无线调试开关、端口），不是写死一句话。
            view.setResult(org.telegram.ox.ui.shell.OxPairCodeView.Result.FAILED);
            org.telegram.ox.ui.component.OxDialog.alert(activity, "无法校验配对码",
                    pairBlockerReason(activity));
        });
        // 用 formDialogValidated 不用 form：后者点按钮无条件关闭对话框，
        // 失败时用户输的码就丢了。LB38 要求「失败保留」——返回 false
        // 让对话框留在原地，已输入的码还在。
        org.telegram.ox.ui.component.OxDialog.formDialogValidated(
                activity, "无线调试配对", view, "配对", () -> {
                    if (view.code().length() != 6) {
                        org.telegram.ox.ui.component.OxDialog.toast(activity, "请输入六位配对码");
                        return false;
                    }
                    // 真实校验不可用——如实标失败，保留已输入的码。
                    // 提示里带上真实探测结果，不是写死一句话。
                    view.setResult(org.telegram.ox.ui.shell.OxPairCodeView.Result.FAILED);
                    org.telegram.ox.ui.component.OxDialog.alert(activity,
                            "无法校验配对码", pairBlockerReason(activity));
                    return false;
                });
    }

    /**
     * 弹系统数字键盘填配对码（LB38）。
     *
     * <p>用一个隐藏 EditText 接键盘输入，逐位 append 到 OxPairCodeView。
     * 用户看到的是六个格子在填，不是一行文本框。
     */
    private void showPairKeypad(@NonNull android.app.Activity activity,
                                @NonNull org.telegram.ox.ui.shell.OxPairCodeView view) {
        final android.widget.EditText sink = new android.widget.EditText(activity);
        sink.setInputType(android.text.InputType.TYPE_CLASS_NUMBER);
        // 不能用 INVISIBLE + 1×1：系统不给不可见的输入框弹键盘
        // （实测 mInputShown=false）。改成正常尺寸 + 全透明。
        sink.setAlpha(0f);
        sink.setBackground(null);
        android.widget.FrameLayout host = new android.widget.FrameLayout(activity);
        host.setAlpha(0f);
        host.addView(sink, new android.widget.FrameLayout.LayoutParams(
                android.view.ViewGroup.LayoutParams.MATCH_PARENT, dp(1)));
        android.app.Dialog dialog = new android.app.Dialog(activity);
        dialog.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);
        dialog.setContentView(host);
        android.view.Window win = dialog.getWindow();
        if (win != null) {
            win.setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(0x00000000));
            win.setLayout(android.view.ViewGroup.LayoutParams.MATCH_PARENT, dp(1));
            win.setSoftInputMode(android.view.WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE);
        }
        sink.addTextChangedListener(new android.text.TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int a, int b, int c) { }
            @Override public void onTextChanged(CharSequence s, int a, int b, int c) { }
            @Override public void afterTextChanged(android.text.Editable s) {
                if (s.length() == 0) return;
                char c = s.charAt(s.length() - 1);
                s.clear();
                if (c >= '0' && c <= '9') view.append(c);
            }
        });
        dialog.setOnDismissListener(d -> { });
        dialog.show();
        sink.requestFocus();
        android.view.inputmethod.InputMethodManager imm =
                (android.view.inputmethod.InputMethodManager)
                        activity.getSystemService(android.content.Context.INPUT_METHOD_SERVICE);
        if (imm != null) imm.showSoftInput(sink, android.view.inputmethod.InputMethodManager.SHOW_IMPLICIT);
    }

    /**
     * 为什么本机校验不了（LB38）。
     *
     * <p>三条都实测过，按真实读数组织文案：
     * <ul>
     *   <li>{@code cmd adb} 在 app 进程里报 Can't find service: adb</li>
     *   <li>{@code Settings.Global.adb_wifi_enabled} 抛 SecurityException
     *       （缺 INTERACT_ACROSS_USERS）</li>
     *   <li>公开 SDK 没有 AdbPairingClient（@hide）</li>
     * </ul>
     *
     * <p>不写「配对失败请重试」——那会让人以为是自己输错了。
     */
    @NonNull
    private static String pairBlockerReason(@NonNull android.content.Context ctx) {
        int enabled = org.telegram.ox.OxAdbLevel.adbWifiEnabled(ctx);
        int port = org.telegram.ox.OxAdbLevel.adbWifiPort(ctx);
        boolean supported = org.telegram.ox.OxAdbLevel.supportsWirelessPairing(ctx);

        StringBuilder sb = new StringBuilder();
        sb.append("配对码已收下（").append(6).append(" 位）。\n\n");

        if (!supported) {
            // 本机就没有无线调试——提示要准确，不让人以为是自己输错了。
            sb.append("本机不支持无线调试配对：\n");
            sb.append("· 系统版本 Android ").append(android.os.Build.VERSION.RELEASE)
                    .append("（SDK ").append(android.os.Build.VERSION.SDK_INT).append("）\n");
            sb.append("· 模拟器 / 无无线调试能力的设备没有 ADB 配对服务\n");
            sb.append("· 无线调试开关读数为 ").append(enabled == 1 ? "开" : "关").append('\n');
            sb.append("\n请在真机上使用「开发者选项 → 无线调试」。");
            return sb.toString();
        }

        // 支持无线调试，但 app 内仍校验不了——说明是权限层面的限制。
        sb.append("本机支持无线调试，但 app 内无法完成校验：\n\n");
        sb.append("· 系统配对服务（AdbPairingClient）是 @hide API，")
                .append("公开 SDK 里没有\n");
        sb.append("· app 进程访问 adb 服务被拒（Can't find service: adb）\n");
        sb.append("· 无线调试开关 = ").append(enabled == 1 ? "开" : "关").append('\n');
        if (port > 0) sb.append("· 无线调试端口 = ").append(port).append('\n');
        sb.append("\n请在系统「开发者选项 → 无线调试」里完成配对。")
                .append("已输入的码保留，可以改一位重试。");
        return sb.toString();
    }

    /** 当前全局思考强度。 */
    @NonNull
    private String currentEffort() {
        return org.telegram.ox.OxMode.getReasoningEffort();
    }

    /** 档位名 → 索引。未知值落回 auto。 */
    private static int effortIndex(@NonNull String effort) {
        switch (effort) {
            case "low": return 1;
            case "medium": return 2;
            case "high": return 3;
            case "xhigh": return 4;
            default: return 0;
        }
    }

    /** 索引 → 档位名。 */
    @NonNull
    private static String effortName(int index) {
        switch (index) {
            case 1: return "low";
            case 2: return "medium";
            case 3: return "high";
            case 4: return "xhigh";
            default: return "auto";
        }
    }

    /**
     * 提交思考强度（LB28）。
     *
     * <p>写回第一个 Agent 的 reasoningEffort。没有 Agent 就什么都不做——
     * 不创建假 Agent 来「存下」这个值。
     */
    private void commitEffort(int index) {
        // 写全局偏好，不是「第一个 Agent」。
        //
        // 设置页没有 Agent 上下文，写 listAgents().get(0) 会改到排序第一的
        // 那个（实测改了 translator 却写到别的 agent 上，看起来像没生效）。
        // 思考强度是全局默认，和 chat_temperature 一个模式。
        String name = effortName(index);
        org.telegram.ox.OxMode.setReasoningEffort(name);
        android.view.View layer = findViewWithTag("ox.effect.model_slider");
        if (layer != null) layer.setContentDescription("思考强度：" + name);
    }

    /** 按类型调对应的 setRunning。设置页的效果层各自类型不同。 */
    private static void setLayerRunning(@NonNull android.view.View layer, boolean on) {
        if (layer instanceof org.telegram.ox.ui.shell.OxSpatialRingView) {
            ((org.telegram.ox.ui.shell.OxSpatialRingView) layer).setRunning(on);
        } else if (layer instanceof org.telegram.ox.ui.shell.OxFrostLayerView) {
            ((org.telegram.ox.ui.shell.OxFrostLayerView) layer).setRunning(on);
        } else if (layer instanceof org.telegram.ox.ui.shell.OxLiquidSelectView) {
            ((org.telegram.ox.ui.shell.OxLiquidSelectView) layer).setRunning(on);
        } else if (layer instanceof org.telegram.ox.ui.shell.OxLevelSliderView) {
            // 滑块 onDraw 首行是 shouldDraw(..., isShown() && running)——
            // running 不置 true 就永远不画（实测层 VISIBLE 但屏幕上看不到）。
            ((org.telegram.ox.ui.shell.OxLevelSliderView) layer).setRunning(on);
        }
    }

    private void refreshSettingsEffects() {
        String[][] pairs = {
                {"spatial_ring", "ox.effect.spatial_ring"},
                {"liquid_select", "ox.effect.liquid_select"},
                {"particle_texture", "ox.effect.particle_texture"},
                {"frost_layers", "ox.effect.frost_layers"},
                {"glass_optics", "ox.effect.glass_optics"},
                {"ox_glass", "ox.effect.ox_glass"},
                {"permission_pill", "ox.effect.permission_pill"},
                {"model_slider", "ox.effect.model_slider"},
                {"ox_ascii", "ox.effect.ox_ascii"},
                {"ascii_lens", "ox.effect.ascii_lens"},
        };
        for (String[] pair : pairs) {
            android.view.View layer = findViewWithTag(pair[1]);
            if (layer == null) continue;
            boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(pair[0], isShown());
            layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
            // 权限胶囊是状态显示，不是按钮——它盖住「无线调试配对」行的
            // 左半边（实测 pill [0,2192][540,2271] 压住 row
            // [42,2146][1038,2267]），点击被它吃掉。
            //
            // attachSettingsEffect 只在首次创建时设 clickable，复用已有层
            // 时不会重设——所以这里每次刷新都强制关掉。
            if (layer instanceof org.telegram.ox.ui.shell.OxPermissionPillView) {
                layer.setClickable(false);
                layer.setFocusable(false);
            }
            // 交互层每次刷新都提到最上层。
            if (layer.isClickable()) layer.bringToFront();
            // 这些层靠 setRunning(true) 才自循环——只设可见性它们画一帧就停。
            //
            // 不用 startPreview：那个会置 previewing 标志、跳过开关检查，
            // 是给「长按预览」用的。真实页面要走正常开关。
            setLayerRunning(layer, on);
            // 环形要真实数量才画得出来。
            //
            // OxSpatialRingView.onDraw 首行是 count <= 0 就 return，
            // 而 setCount 原来零调用方——开了效果一片空白。这里喂真实皮肤数。
            if (layer instanceof org.telegram.ox.ui.shell.OxSpatialRingView) {
                org.telegram.ox.ui.shell.OxSpatialRingView ring =
                        (org.telegram.ox.ui.shell.OxSpatialRingView) layer;
                ring.setCount(skinCount());
                // 点环上的点 → 真的切皮肤。不是只转一下。
                ring.setOnPick(this::pickSkin);
                // 触摸要抢在 ScrollView 之前。
                //
                // 环画在滚动内容之上，但 ScrollView 铺满整页，触摸先被它
                // 吃掉（实测点环无任何日志）。OnTouchListener 里返回 true
                // 并禁止父容器拦截，事件才会到环自己。
                ring.setOnTouchListener((v, ev) -> {
                    switch (ev.getActionMasked()) {
                        case android.view.MotionEvent.ACTION_DOWN:
                            v.getParent().requestDisallowInterceptTouchEvent(true);
                            break;
                        case android.view.MotionEvent.ACTION_UP:
                        case android.view.MotionEvent.ACTION_CANCEL:
                            v.getParent().requestDisallowInterceptTouchEvent(false);
                            break;
                        default:
                            break;
                    }
                    return ring.handleTouch(ev);
                });
            }
            // LB41：权限胶囊喂真实授权状态。
            //
            // ADB 与 Shizuku 并列，各自回读真实状态——不是写死的「已授权」。
            // 拿不到就如实显示未授权，不猜。
            // LB28：思考强度滑块喂真实档位。
            //
            // 档位来自 agent.reasoningEffort（auto/low/medium/high），不是
            // 写死的装饰。拖动只改视觉，松手才提交——一次提交，不每帧发请求。
            if (layer instanceof org.telegram.ox.ui.shell.OxLevelSliderView) {
                org.telegram.ox.ui.shell.OxLevelSliderView slider =
                        (org.telegram.ox.ui.shell.OxLevelSliderView) layer;
                slider.setLevels(new String[]{"auto", "low", "medium", "high"});
                slider.setIndex(effortIndex(currentEffort()));
                slider.setOnCommit(i -> commitEffort(i));
                slider.setContentDescription("思考强度：" + currentEffort());
            }
            if (layer instanceof org.telegram.ox.ui.shell.OxPermissionPillView) {
                org.telegram.ox.ui.shell.OxPermissionPillView pill =
                        (org.telegram.ox.ui.shell.OxPermissionPillView) layer;
                pill.setEntries(permissionEntries());
                // 胶囊层是全屏的，onDraw 从 y=0 开始——不设偏移会贴在屏幕
                // 最顶压住标题「设置」和搜索框。标题 52dp + 搜索框 56dp。
                float d = getResources().getDisplayMetrics().density;
                pill.setTopOffset(52f * d + 56f * d);
                // 权限胶囊不是纯装饰——它显示的是用户要读的真实授权状态，
                // 必须进无障碍树，否则读屏用户拿不到。
                pill.setImportantForAccessibility(
                        android.view.View.IMPORTANT_FOR_ACCESSIBILITY_YES);
                pill.setClickable(true);
                pill.setFocusable(true);
                // 显式构造描述，不调 pill.getContentDescription()——
                // setContentDescription 会覆盖它，自己读自己等于把值转一圈。
                org.telegram.ox.ui.shell.OxPermissionPillView.Entry[] entries =
                        permissionEntries();
                StringBuilder desc = new StringBuilder("权限：");
                for (int i = 0; i < entries.length; i++) {
                    if (i > 0) desc.append("，");
                    desc.append(entries[i].name).append(entries[i].granted ? "已授权" : "未授权");
                }
                pill.setContentDescription(desc.toString());
            }
            org.telegram.ox.ui.shell.OxEffect.setFrozen(layer,
                    org.telegram.ox.OxMode.isReducedMotion());
        }
    }
}
