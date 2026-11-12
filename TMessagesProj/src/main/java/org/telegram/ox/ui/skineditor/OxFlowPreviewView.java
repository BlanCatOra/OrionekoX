package org.telegram.ox.ui.skineditor;

import android.content.Context;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;

/**
 * 全流程预览页。设计稿 D1 定稿 TODO-D1-04。
 *
 * <p>不是标签栏切换，是真的像用 app 一样走一遍：
 * 从开屏页开始，点「进入主页」进主页，点卡片进对应页面，
 * 每页的返回键回到上一页。
 *
 * <p>右下角两个常驻按钮：
 * <ul>
 *   <li>edit：进微调页改当前页面的元素</li>
 *   <li>view：切回单页，隐藏流程提示</li>
 * </ul>
 */
public class OxFlowPreviewView extends FrameLayout {

    // ---------- 规格 ----------


    /** 右下角浮动按钮尺寸。 */
    private static final float FAB = 48f;
    /** 浮动按钮图标尺寸。 */
    private static final float FAB_ICON = 18f;
    /** 浮动按钮距右边距。 */
    private static final float FAB_MARGIN_R = 16f;
    /**
     * 浮动按钮距底边距。
     *
     * <p>留出 88dp：主页自带一个「编辑」胶囊（88×48，距底 20dp），
     * 预览页的两个按钮要在它上面，不能盖住。
     */
    private static final float FAB_MARGIN_B = 92f;
    /** 页面没有自带浮动按钮时的底边距。 */
    private static final float FAB_MARGIN_B_NORMAL = 16f;
    /** 两个浮动按钮之间的间距。 */
    private static final float FAB_GAP = 10f;

    /** 返回回调。 */
    public interface OnBack {
        void onBack();
    }

    /** 编辑回调。参数是当前页面的 key。 */
    public interface OnEdit {
        void onEdit(@NonNull String pageKey);
    }

    /** 页面跳转回调。预览页自己处理跳转，不跳 Activity。 */
    public interface OnNavigate {
        void onNavigate(@NonNull String pageKey);
    }

    @Nullable private OnBack onBack;
    @Nullable private OnEdit onEdit;

    /** 返回栈。每项是页面 key。栈底是开屏页。 */
    @NonNull private final List<String> stack = new ArrayList<>();

    @NonNull private final LinearLayout root;
    @NonNull private final FrameLayout stage;
    /** 右下角两个浮动按钮的容器。页面自带按钮时要往上让。 */
    @NonNull private final LinearLayout fabCol;

    public OxFlowPreviewView(@NonNull Context context) {
        super(context);

        root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);

        // ---------- 舞台：放当前页面 ----------
        stage = new FrameLayout(context);
        root.addView(stage, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        addView(root, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // U13 / LIVE03：顶部常驻显著「示例」徽章，防止把预览页演示数字误认作真实历史数据
        TextView demoBanner = new TextView(context);
        demoBanner.setText("\u793a\u4f8b\u9884\u89c8 \u00b7 \u4ec5\u4f9b\u5916\u89c2\u4e0e\u5143\u7d20\u9009\u62e9");
        demoBanner.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f);
        demoBanner.setTypeface(OxFonts.medium(context));
        demoBanner.setIncludeFontPadding(false);
        demoBanner.setGravity(Gravity.CENTER);
        demoBanner.setPadding(dp(12), dp(5), dp(12), dp(5));
        demoBanner.setTag("demoBanner");
        GradientDrawable bannerBg = new GradientDrawable();
        bannerBg.setShape(GradientDrawable.RECTANGLE);
        bannerBg.setCornerRadius(dp(14));
        bannerBg.setColor(0xCC1E2420);
        bannerBg.setStroke(Math.max(1, dp(1)), 0x55C8EF6A);
        demoBanner.setBackground(bannerBg);
        demoBanner.setTextColor(0xFFEAF7C8);
        LayoutParams bannerLp = new LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        bannerLp.topMargin = dp(8);
        addView(demoBanner, bannerLp);

        // ---------- 右下角微调浮动按钮（移除无动作的占位搜索圆钮，抬高避开底部主按钮） ----------
        fabCol = new LinearLayout(context);
        fabCol.setOrientation(LinearLayout.VERTICAL);
        fabCol.setGravity(Gravity.END);

        FrameLayout editFab = fab("edit");
        editFab.setContentDescription("\u5fae\u8c03\u5f53\u524d\u9875\u9762");
        fabCol.addView(editFab, new LinearLayout.LayoutParams(dp(FAB), dp(FAB)));

        LayoutParams fabLp = new LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.END | Gravity.BOTTOM);
        fabLp.rightMargin = dp(FAB_MARGIN_R);
        fabLp.bottomMargin = dp(108);
        addView(fabCol, fabLp);

        editFab.setOnClickListener(v -> {
            if (onEdit != null) onEdit.onEdit(currentKey());
        });
        OxMotion.press(editFab);

        // 从开屏页开始
        push("splash");
        applyStyle();
    }

    /** 建一个浮动按钮。 */
    @NonNull
    private FrameLayout fab(@NonNull String tag) {
        FrameLayout f = new FrameLayout(getContext());
        f.setTag("fab:" + tag);
        // applyStyle 用 findViewWithTag("fab:edit") / ("fab:view") 找，
        // 上面这行已经设了默认 key，这里不用再补。
        // 保留注释说明：findViewWithTag 走默认 key，不是 ox_component。
        f.setClickable(true);
        f.setContentDescription("新建");
        f.setFocusable(true);

        ImageView icon = new ImageView(getContext());
        icon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        icon.setImageDrawable(new OxIconDrawable(OxIcons.get(
                "edit".equals(tag) ? "edit" : "search")));
        icon.setTag("fabIcon:" + tag);
        f.addView(icon, new FrameLayout.LayoutParams(
                dp(FAB_ICON), dp(FAB_ICON), Gravity.CENTER));

        return f;
    }

    // ---------- 导航 ----------

    /** 进下一页。 */
    public void push(@NonNull String key) {
        stack.add(key);
        render();
    }

    /**
     * 系统返回键入口（LB16.3）。
     *
     * <p>{@code goBack()} 原来只有子页的返回按钮调，系统 BACK 键走的是
     * Activity 默认 finish——按返回直接退出预览，而不是弹栈回上一页
     * （实测：启动页 → 主页 → 按 BACK → 直接回桌面）。
     *
     * @return true 表示消费了这次返回（还有上一页），false 表示已在栈底
     */
    public boolean back() {
        if (stack.size() <= 1) return false;
        goBack();
        return true;
    }

    /** 回上一页。到栈底就退出。 */
    private void goBack() {
        if (stack.size() <= 1) {
            if (onBack != null) onBack.onBack();
            return;
        }
        stack.remove(stack.size() - 1);
        render();
    }

    /** 当前页面 key。 */
    @NonNull
    public String currentKey() {
        return stack.isEmpty() ? "splash" : stack.get(stack.size() - 1);
    }

    /**
     * 浮动按钮让位。
     *
     * <p>页面自带浮动按钮时（主页的「编辑」胶囊），预览页的按钮往上让；
     * 页面没有时贴底，不挡内容。
     */
    private void adjustFabPosition(@NonNull View page) {
        boolean hasBottomBar = page.findViewWithTag("edit") != null
                || page.findViewWithTag("splashSettings") != null
                || page.findViewWithTag("splashEnter") != null
                || "chat".equals(currentKey())
                || "terminal".equals(currentKey());
        LayoutParams lp = (LayoutParams) fabCol.getLayoutParams();
        if (lp == null) return;
        lp.bottomMargin = dp(hasBottomBar ? 108f : 24f);
        fabCol.setLayoutParams(lp);
    }

    /** 重画当前页面。 */
    private void render() {
        String key = currentKey();
        stage.removeAllViews();

        View page = buildPage(key);
        if (page != null) {
            stage.addView(page, new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT));
            adjustFabPosition(page);
            OxMotion.fadeIn(page);
        }

        applyStyle();
    }

    // ---------- 建页面 ----------

    /**
     * 按 key 建页面，并把点击接上真实跳转。
     *
     * <p>所有跳转都在预览页内部完成，不跳 Activity，
     * 这样能连续走完整个流程。
     */
    @Nullable
    private View buildPage(@NonNull String key) {
        try {
            switch (key) {
                case "splash":
                    return buildSplash();
                case "home":
                    return buildHome();
                case "chat":
                    return buildChat();
                case "settings":
                    return buildSettings();
                case "agents":
                    return buildAgents();
                case "profile":
                    return buildProfile();
                case "files":
                    return buildFiles();
                case "memory":
                    return buildMemory();
                case "terminal":
                    return buildTerminal();
                case "group":
                    return buildGroup();
                case "tune":
                    return new OxTuneView(getContext());
                case "wip":
                default:
                    return null;
            }
        } catch (Throwable e) {
            return null;
        }
    }

    /**
     * 开屏页。
     *
     * <p>跟 OxSplashActivity 的布局一致：在一起 / 232 / 天 / 分隔线 / 引用 / 页码，
     * 底部主按钮进主页，圆形按钮进设置。
     */
    @NonNull
    private View buildSplash() {
        LinearLayout root = new LinearLayout(getContext());
        root.setOrientation(LinearLayout.VERTICAL);

        LinearLayout center = new LinearLayout(getContext());
        center.setOrientation(LinearLayout.VERTICAL);
        center.setGravity(Gravity.CENTER_HORIZONTAL);
        center.setPadding(0, dp(48), 0, 0);

        LinearLayout stack = new LinearLayout(getContext());
        stack.setOrientation(LinearLayout.VERTICAL);
        stack.setGravity(Gravity.CENTER_HORIZONTAL);

        // 示例 · 在一起（U13 / LIVE03：显著标明示例，不冒充真实天数）
        TextView label = new TextView(getContext());
        label.setText("\u793a\u4f8b \u00b7 \u5728\u4e00\u8d77");
        label.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        label.setTypeface(OxFonts.regular(getContext()));
        label.setIncludeFontPadding(false);
        label.setGravity(Gravity.CENTER);
        label.setTag("splashLabel");
        stack.addView(label, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 232
        TextView days = new TextView(getContext());
        days.setText("232");
        days.setTextSize(TypedValue.COMPLEX_UNIT_SP, 104);
        days.setTypeface(OxFonts.medium(getContext()));
        days.setIncludeFontPadding(false);
        days.setGravity(Gravity.CENTER);
        days.setTag("splashDays");
        LinearLayout.LayoutParams dLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(104));
        dLp.topMargin = dp(12);
        stack.addView(days, dLp);

        // 天
        TextView unit = new TextView(getContext());
        unit.setText("\u5929");
        unit.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        unit.setTypeface(OxFonts.regular(getContext()));
        unit.setIncludeFontPadding(false);
        unit.setGravity(Gravity.CENTER);
        unit.setTag("splashUnit");
        LinearLayout.LayoutParams uLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        uLp.topMargin = dp(6);
        stack.addView(unit, uLp);

        // 分隔线
        View divider = new View(getContext());
        divider.setTag("splashDivider");
        LinearLayout.LayoutParams divLp = new LinearLayout.LayoutParams(dp(44), dp(1));
        divLp.topMargin = dp(32);
        stack.addView(divider, divLp);

        // 引用
        TextView quote = new TextView(getContext());
        quote.setText("\u300c\u4eca\u5929\u4ed6\u8bf4\u60f3\u53bb\u770b\u6d77\u3002\u300d");
        quote.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17);
        quote.setTypeface(OxFonts.regular(getContext()));
        quote.setIncludeFontPadding(false);
        quote.setGravity(Gravity.CENTER);
        quote.setTag("splashQuote");
        LinearLayout.LayoutParams qLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(30));
        qLp.topMargin = dp(26);
        stack.addView(quote, qLp);

        // 页码（显著标注示例）
        TextView page = new TextView(getContext());
        page.setText("\u793a\u4f8b \u00b7 \u65e5\u8bb0\u7b2c 348 \u9875");
        page.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        page.setTypeface(OxFonts.regular(getContext()));
        page.setIncludeFontPadding(false);
        page.setGravity(Gravity.CENTER);
        page.setTag("splashPage");
        LinearLayout.LayoutParams pLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(18));
        pLp.topMargin = dp(12);
        stack.addView(page, pLp);

        center.addView(stack, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        // 底部按钮行
        LinearLayout bottom = new LinearLayout(getContext());
        bottom.setOrientation(LinearLayout.HORIZONTAL);
        bottom.setGravity(Gravity.TOP);
        bottom.setPadding(dp(20), 0, dp(20), dp(28));

        // 主按钮
        LinearLayout primary = new LinearLayout(getContext());
        primary.setOrientation(LinearLayout.HORIZONTAL);
        primary.setGravity(Gravity.CENTER);
        primary.setClickable(true);
        primary.setContentDescription("主要操作");
        primary.setFocusable(true);
        primary.setTag("splashEnter");

        TextView enter = new TextView(getContext());
        enter.setText("\u8fdb\u5165\u4e3b\u9875");
        enter.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        enter.setTypeface(OxFonts.medium(getContext()));
        enter.setIncludeFontPadding(false);
        enter.setGravity(Gravity.CENTER);
        enter.setTag("splashEnterText");
        primary.addView(enter, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        ImageView arrow = new ImageView(getContext());
        arrow.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        arrow.setImageDrawable(new OxIconDrawable(OxIcons.get("chevron")));
        arrow.setTag("splashArrow");
        LinearLayout.LayoutParams aLp = new LinearLayout.LayoutParams(dp(15), dp(15));
        aLp.leftMargin = dp(9);
        primary.addView(arrow, aLp);

        primary.setOnClickListener(v -> push("home"));
        OxMotion.press(primary);
        bottom.addView(primary, new LinearLayout.LayoutParams(
                0, dp(56), 1f));

        // 设置按钮
        FrameLayout settings = new FrameLayout(getContext());
        settings.setClickable(true);
        settings.setContentDescription("设置");
        settings.setFocusable(true);
        settings.setTag("splashSettings");
        ImageView gear = new ImageView(getContext());
        gear.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        gear.setImageDrawable(new OxIconDrawable(OxIcons.get("settings")));
        gear.setTag("splashGear");
        settings.addView(gear, new FrameLayout.LayoutParams(
                dp(20), dp(20), Gravity.CENTER));
        settings.setOnClickListener(v -> push("settings"));
        OxMotion.press(settings);
        LinearLayout.LayoutParams sLp = new LinearLayout.LayoutParams(dp(56), dp(56));
        sLp.leftMargin = dp(12);
        bottom.addView(settings, sLp);

        // LIVE03：移除导致主按钮与浮动控件挤到底部重叠的 24.7dp 下移偏移
        center.addView(bottom, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(84)));

        root.addView(center, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));
        root.addView(new View(getContext()), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(16)));

        return root;
    }

    /** 主页：卡片瀑布流，点卡片进对应页。 */
    @NonNull
    private View buildHome() {
        org.telegram.ox.ui.home.OxHomeView home =
                new org.telegram.ox.ui.home.OxHomeView(getContext());
        home.setOnCard(this::onCardTap);
        home.setOnMore(() -> push("settings"));
        return home;
    }

    /** 卡片点击：按 id 决定去哪一页。 */
    private void onCardTap(@NonNull String id) {
        switch (id) {
            case "messages": push("chat"); break;
            case "memory":   push("memory"); break;
            case "files":    push("files"); break;
            case "terminal": push("terminal"); break;
            default:         push("wip"); break;
        }
    }

    /**
     * 聊天页。
     *
     * <p>加载真实对话数据看样式。发送不接：预览页不产生真实事件。
     */
    @NonNull
    private View buildChat() {
        org.telegram.ox.ui.chat.OxChatView chat =
                new org.telegram.ox.ui.chat.OxChatView(getContext());
        chat.setOnBack(this::goBack);
        chat.setTitle("\u793a\u4f8b \u00b7 Puppy");
        chat.setJumpLabel("\u793a\u4f8b \u00b7 3 \u6761\u65b0\u6d88\u606f", "09:41");
        chat.adapter().setDialogId("preview-dialog");
        chat.adapter().submit(previewMessages());
        return chat;
    }

    /**
     * 预览用的对话数据。
     *
     * <p>跟设计稿 3-7 那份一致：用户问、Agent 答、带思考和工具调用的行。
     */
    @NonNull
    private java.util.List<org.telegram.ox.ui.chat.ChatMessage> previewMessages() {
        java.util.List<org.telegram.ox.ui.chat.ChatMessage> out = new java.util.ArrayList<>();
        long base = System.currentTimeMillis() - 6 * 60_000L;

        out.add(msg("user", "\u5e2e\u6211\u770b\u4e0b\u8fd9\u4e2a\u9879\u76ee\u7684\u72b6\u6001",
                null, base));
        out.add(msg("assistant", "thinking 2.4s", "Puppy", base + 30_000L));
        out.add(msg("assistant", "\u2713 tool_calling 1.2s \u00b7 4.8 KB", "Puppy",
                base + 60_000L));
        out.add(msg("assistant",
                "\u9879\u76ee\u5728 main \u5206\u652f\uff0c\u6700\u8fd1\u4e00\u6b21\u63d0\u4ea4\u662f"
                        + "\u4e3b\u9875\u5361\u7247\u7684\u7f51\u683c\u5e03\u5c40\u3002"
                        + "\u5f53\u524d\u6709 3 \u4e2a\u672a\u63d0\u4ea4\u7684\u6539\u52a8\u3002",
                "Puppy", base + 90_000L));
        out.add(msg("user", "\u90a3\u5e2e\u6211\u63d0\u4ea4\u4e86\u5427", null, base + 120_000L));
        out.add(msg("assistant",
                "\u597d\u7684\uff0c\u63d0\u4ea4\u5b8c\u4e86\u3002\u63d0\u4ea4\u53f7 b344c4a4\uff0c"
                        + "\u5df2\u63a8\u5230 autoco-publish\u3002",
                "Puppy", base + 150_000L));
        return out;
    }

    /** 造一条消息。 */
    @NonNull
    private org.telegram.ox.ui.chat.ChatMessage msg(@NonNull String role,
                                                    @NonNull String content,
                                                    @Nullable String sender,
                                                    long ts) {
        org.telegram.ox.OxChatEntry e =
                new org.telegram.ox.OxChatEntry(role, content, ts);
        e.sender = sender;
        return org.telegram.ox.ui.chat.ChatMessage.of(e, "preview-dialog");
    }

    /** 设置页。 */
    @NonNull
    private View buildSettings() {
        org.telegram.ox.ui.settings.OxSettingsView v =
                new org.telegram.ox.ui.settings.OxSettingsView(getContext());
        v.setOnBack(this::goBack);
        v.setOnGroupClick((index, title) -> {
            if (title.contains("Agent") || title.contains("\u667a\u80fd")) push("agents");
        });
        return v;
    }

    /** Agent 列表。 */
    @NonNull
    private View buildAgents() {
        org.telegram.ox.ui.agents.OxAgentListView v =
                new org.telegram.ox.ui.agents.OxAgentListView(getContext(),false);
        v.setOnBack(this::goBack);
        v.setOnCreateAgent(()->push("profile"));
        v.setOnAgentClick(a -> push("profile"));
        return v;
    }

    /** Agent 资料页。 */
    @NonNull
    private View buildProfile() {
        org.telegram.ox.ui.agents.OxAgentProfileView v =
                new org.telegram.ox.ui.agents.OxAgentProfileView(getContext());
        v.setOnBack(this::goBack);
        v.setOnFiles(() -> push("files"));
        return v;
    }

    /** 设定文件。 */
    @NonNull
    private View buildFiles() {
        org.telegram.ox.ui.files.OxFilesView v =
                new org.telegram.ox.ui.files.OxFilesView(getContext());
        v.setOnBack(this::goBack);
        v.setOnMemorySettings(() -> push("memory"));
        return v;
    }

    /** 记忆页。 */
    @NonNull
    private View buildMemory() {
        org.telegram.ox.ui.memory.OxMemoryView v =
                new org.telegram.ox.ui.memory.OxMemoryView(getContext());
        v.setOnBack(this::goBack);
        return v;
    }

    /**
     * 终端页。
     *
     * <p>只加载真实数据看样式。按键不接：预览页不产生真实事件。
     */
    @NonNull
    private View buildTerminal() {
        org.telegram.ox.ui.terminal.OxTerminalView v =
                new org.telegram.ox.ui.terminal.OxTerminalView(getContext());
        v.setOnBack(this::goBack);
        v.appendLine("# [\u793a\u4f8b\u7ec8\u7aef\u9884\u89c8\uff0c\u975e\u771f\u5b9e\u4f1a\u8bdd]", 0xFF7A857C);
        v.appendLine("~/OrionekoX $ echo preview_ok", 0xFFD8DED9);
        v.appendLine("preview_ok", 0xFF45F08C);
        v.appendLine("~/OrionekoX $ ", 0xFF45F08C);
        return v;
    }

    /** 群组页。 */
    @NonNull
    private View buildGroup() {
        org.telegram.ox.ui.agents.OxGroupView v =
                new org.telegram.ox.ui.agents.OxGroupView(getContext());
        return v;
    }

    // ---------- 对外 ----------

    public void setOnBack(@Nullable OnBack l) {
        onBack = l;
    }

    public void setOnEdit(@Nullable OnEdit l) {
        onEdit = l;
    }

    /** 直接跳到某一页，栈重置成 开屏 › 目标页。 */
    public void goTo(@NonNull String key) {
        stack.clear();
        stack.add("splash");
        if (!"splash".equals(key)) stack.add(key);
        render();
    }

    /** 皮肤变了重绘。 */
    public void onSkinChanged() {
        render();
    }

    // ---------- 内部 ----------

    private void applyStyle() {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("background", 0xFFF6F2E9);
        int fg = page.color("foreground", 0xFF0A251F);
        int muted = page.color("muted", 0xFF666D60);
        int surface = page.color("surface", 0xFFFFFCF3);
        int accent = page.color("accent", 0xFFC8EF6A);
        int accentOn = page.color("accentOn", 0xFF0A251F);
        int accentText = page.color("accentText", 0xFF567500);
        int border = page.color("borderColor", 0xFFDAD9CD);

        root.setBackgroundColor(bg);

        // 开屏页
        View sl = stage.findViewWithTag("splashLabel");
        if (sl instanceof TextView) ((TextView) sl).setTextColor(muted);
        View sd = stage.findViewWithTag("splashDays");
        if (sd instanceof TextView) ((TextView) sd).setTextColor(fg);
        View su = stage.findViewWithTag("splashUnit");
        if (su instanceof TextView) ((TextView) su).setTextColor(muted);
        View sv = stage.findViewWithTag("splashDivider");
        if (sv != null) sv.setBackgroundColor(border);
        View sq = stage.findViewWithTag("splashQuote");
        if (sq instanceof TextView) ((TextView) sq).setTextColor(fg);
        View sp = stage.findViewWithTag("splashPage");
        if (sp instanceof TextView) ((TextView) sp).setTextColor(muted);

        // 主按钮
        View se = stage.findViewWithTag("splashEnter");
        if (se != null) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_PILL));
            d.setColor(accent);
            se.setBackground(d);
        }
        View set = stage.findViewWithTag("splashEnterText");
        if (set instanceof TextView) ((TextView) set).setTextColor(accentOn);
        View sa = stage.findViewWithTag("splashArrow");
        if (sa instanceof ImageView) ((ImageView) sa).setColorFilter(accentOn);

        // 设置按钮
        View ss = stage.findViewWithTag("splashSettings");
        if (ss != null) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            d.setColor(surface);
            d.setStroke(dp(1), border);
            ss.setBackground(d);
        }
        View sg = stage.findViewWithTag("splashGear");
        if (sg instanceof ImageView) ((ImageView) sg).setColorFilter(fg);

        // 浮动按钮
        View editFab = findViewWithTag("fab:edit");
        if (editFab != null) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            d.setColor(accent);
            editFab.setBackground(d);
            View icon = ((ViewGroup) editFab).getChildAt(0);
            if (icon instanceof ImageView) ((ImageView) icon).setColorFilter(accentOn);
        }
        View viewFab = findViewWithTag("fab:view");
        if (viewFab != null) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            d.setColor(surface);
            d.setStroke(dp(1), border);
            viewFab.setBackground(d);
            View icon = ((ViewGroup) viewFab).getChildAt(0);
            if (icon instanceof ImageView) ((ImageView) icon).setColorFilter(fg);
        }
    }

    private int dp(float v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }
}
