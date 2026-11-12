package org.telegram.ox.ui.onboarding;

import org.telegram.ox.ui.component.OxInput;
import org.telegram.ox.OxRuntime;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxAgent;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.OxHarnessAdapter;
import org.telegram.ox.OxMode;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;

/**
 * OxUI 版引导页的视图层。
 *
 * <p>七页，顶部进度点，中间可滚动内容，底部固定一行按钮。
 * 尺寸按 OxUI 规范：间距只用 4/8/12/16/24/32，圆角只用 6/10/16。
 *
 * <pre>
 * 0  开源与 AI 编码
 * 1  开源与许可
 * 2  选择使用方式
 * 3  选择界面
 * 4  配置 Agent（API / OxLinux / 局域网）
 * 5  权限配置
 * 6  OxLinux 容器环境
 * </pre>
 */
public class OxOnboardingOxView extends FrameLayout {

    /** 走完引导。 */
    public interface OnFinish {
        void onFinish();
    }

    /** 用户选了 Telegram UI，要切到 TeleUI 引导。 */
    // ------------------------------------------------------------------
    // 规格
    // ------------------------------------------------------------------

    private static final int PAGES = 6;

    /** 权限申请请求码。 */
    static final int REQ_PERMISSION = 7302;

    /** 设备管理员授权请求码。 */
    static final int REQ_DEVICE_ADMIN = 7303;

    /** 引导页默认配置的通用主对话 Agent（Q1=A / LIVE01）。 */
    private static final String ONBOARD_AGENT_ID = OxAgentStore.DEFAULT_AGENT_ID;

    private static final float PAGE_PAD_H = 24f;
    private static final float PAGE_PAD_TOP = 24f;
    private static final float PAGE_PAD_BOTTOM = 28f;

    private static final float DOT_SIZE = 7f;
    private static final float DOT_GAP = 6f;
    /** 进度点区域高度。含上下各 12dp 呼吸。 */
    private static final float DOTS_H = 40f;

    private static final float TITLE_SP = 26f;
    private static final float TITLE_LINE = 1.25f;
    private static final float BODY_SP = 14f;
    private static final float BODY_LINE = 1.65f;
    private static final float GROUP_SP = 12f;
    private static final float ROW_SP = 15f;
    private static final float ROW_SUB_SP = 13f;
    private static final float ROW_VALUE_SP = 13f;

    private static final float CARD_RADIUS = 16f;
    private static final float ROW_H = 52f;
    private static final float ROW_PAD_H = 16f;
    private static final float ROW_PAD_V = 12f;

    private static final float BOTTOM_H = 84f;
    private static final float BOTTOM_PAD_H = 20f;
    /** 底部内边距。手势条 24dp + 呼吸 8dp。 */
    private static final float BOTTOM_PAD_B = 32f;
    private static final float PRIMARY_H = 52f;
    private static final float PRIMARY_RADIUS = 26f;
    private static final float PRIMARY_SP = 15f;
    private static final float SECONDARY_H = 52f;
    private static final float SECONDARY_RADIUS = 26f;
    private static final float SECONDARY_SP = 15f;
    private static final float BTN_GAP = 8f;

    private static final float FIELD_H = 48f;
    private static final float FIELD_RADIUS = 10f;
    private static final float FIELD_PAD_H = 14f;

    private static final float CHECK_SIZE = 20f;

    // ------------------------------------------------------------------
    // 状态
    // ------------------------------------------------------------------

    private int page;
    /**
     * A-05：真实访问顺序栈。
     *
     * <p>「上一步」原来靠 {@code page - 1} 硬编码，一旦某页跳转不是线性
     * （比如从配置页直接跳到权限页），回退就会落错地方。
     *
     * <p>现在每次 {@link #goTo} 都把离开的页压栈，「上一步」= 弹栈。
     * 这样无论跳转多曲折，回退永远回到真正来过的上一页。
     */
    private final java.util.ArrayDeque<Integer> stepStack = new java.util.ArrayDeque<>();
    private int selectedMode = OxMode.MODE_OX;
    private int selectedUi = OxMode.UI_OX;
    private boolean legalAccepted;
    private int selectedAgent = -1;

    // 引导期草稿（M2.3：回退到接入方式列表时不丢已填草稿，离开本页时只提交最终选择）
    @NonNull private String draftProviderId = "deepseek";
    @NonNull private String draftApiBase = "https://api.deepseek.com";
    @NonNull private String draftApiKey = "";
    @NonNull private String draftApiModel = "deepseek-chat";
    /** lan = OpenAI 兼容局域网服务；bridge = Ox Harness HTTP 桥接。 */
    @NonNull private String draftLanProtocol = "lan";
    @NonNull private String draftLanAddr = "";
    @NonNull private String draftLanToken = "";

    @Nullable private OnFinish onFinish;

    // ------------------------------------------------------------------
    // 视图
    // ------------------------------------------------------------------

    @NonNull private final LinearLayout root;
    @NonNull private final LinearLayout dotsRow;
    @NonNull private final ScrollView scroll;
    @NonNull private final LinearLayout content;
    @NonNull private final TextView primaryBtn;
    @NonNull private final TextView secondaryBtn;
    @NonNull private final LinearLayout bottomActions;

    /** 第 4 页（选择界面）的卡片容器。刷新勾选时要用。 */
    @Nullable private LinearLayout uiCard;
    /** 第 4 页的接入方式内容容器，选完之后在这里重绘配置页。 */
    @Nullable private LinearLayout agentContent;

    // 接入配置的输入框。离开第 4 页时读这些值落盘。
    @Nullable private EditText apiBaseField;
    @Nullable private EditText apiKeyField;
    @Nullable private EditText apiModelField;
    @Nullable private EditText lanAddrField;
    @Nullable private EditText lanTokenField;
    /** 第 5 页的权限列表容器。 */
    @Nullable private LinearLayout permList;
    /** C-03：批量授权勾选集合（存 permission 字符串）。 */
    @NonNull private final java.util.LinkedHashSet<String> permChecked = new java.util.LinkedHashSet<>();
    /** C-03：底部「授权选中项 (N)」按钮。 */
    @Nullable private TextView permBatchBtn;
    /** C-01：等级选择列表。 */
    @Nullable private LinearLayout permLevelList;
    /** 第 5 页的权限计数。 */
    @Nullable private TextView permSummary;
    /** 第 6 页的容器状态标题。 */
    @Nullable private TextView containerStatusTitle;
    /** 第 6 页的容器状态副标题。 */
    @Nullable private TextView containerStatusSub;

    // ------------------------------------------------------------------
    // 构造
    // ------------------------------------------------------------------

    public OxOnboardingOxView(@NonNull Context context) {
        super(context);

        root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);
        addView(root, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        dotsRow = new LinearLayout(context);
        dotsRow.setOrientation(LinearLayout.HORIZONTAL);
        dotsRow.setGravity(Gravity.CENTER);
        root.addView(dotsRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(DOTS_H)));

        scroll = new ScrollView(context);
        scroll.setFillViewport(true);
        scroll.setVerticalScrollBarEnabled(false);
        content = new LinearLayout(context);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(PAGE_PAD_H), dp(PAGE_PAD_TOP),
                dp(PAGE_PAD_H), dp(PAGE_PAD_BOTTOM));
        scroll.addView(content, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        LinearLayout bottom = new LinearLayout(context);bottomActions=bottom;
        bottom.setOrientation(LinearLayout.HORIZONTAL);
        bottom.setGravity(Gravity.CENTER_VERTICAL);
        bottom.setPadding(dp(BOTTOM_PAD_H), dp(8), dp(BOTTOM_PAD_H), dp(BOTTOM_PAD_B));
        bottom.setMinimumHeight(dp(BOTTOM_H));

        secondaryBtn = new TextView(context);
        secondaryBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, SECONDARY_SP);
        secondaryBtn.setTypeface(OxFonts.medium(context));
        secondaryBtn.setIncludeFontPadding(false);
        secondaryBtn.setGravity(Gravity.CENTER);
        secondaryBtn.setClickable(true);
        secondaryBtn.setContentDescription("次要操作");
        secondaryBtn.setFocusable(true);
        LinearLayout.LayoutParams secLp = new LinearLayout.LayoutParams(
                0, dp(SECONDARY_H), 1f);
        secLp.rightMargin = dp(BTN_GAP);
        bottom.addView(secondaryBtn, secLp);
        OxMotion.press(secondaryBtn);

        primaryBtn = new TextView(context);
        primaryBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, PRIMARY_SP);
        primaryBtn.setTypeface(OxFonts.medium(context));
        primaryBtn.setIncludeFontPadding(false);
        primaryBtn.setGravity(Gravity.CENTER);
        primaryBtn.setClickable(true);
        primaryBtn.setContentDescription("主要操作");
        primaryBtn.setFocusable(true);
        bottom.addView(primaryBtn, new LinearLayout.LayoutParams(
                0, dp(PRIMARY_H), 1f));
        OxMotion.press(primaryBtn);

        root.addView(bottom, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        primaryBtn.setOnClickListener(v -> onPrimary());
        secondaryBtn.setOnClickListener(v -> onSecondary());

        applyStyle();
        goTo(0, false);
    }

    // ------------------------------------------------------------------
    // 对外
    // ------------------------------------------------------------------

    public void setOnFinish(@Nullable OnFinish l) {
        onFinish = l;
    }

    public int selectedMode() {
        return selectedMode;
    }

    public int selectedUi() {
        return selectedUi;
    }

    // ------------------------------------------------------------------
    // 页切换
    // ------------------------------------------------------------------

    private void goTo(int target, boolean animate) {
        if (target < 0 || target >= PAGES) return;

        // 先记下当前页，再改 page。
        // 原来写成 page = target 之后才判断 page == 4，
        // 那时 page 已经是新页了，提交永远不会执行。
        int leaving = page;
        if (leaving == 3) {
            stashAgentDraft();
            commitAgentConfig();
        }
        // A-05：把离开的页压栈，供「上一步」弹栈用。
        // 只在真正换页时压，避免 previewStep 之类重复压同一页。
        if (leaving != target) {
            stepStack.push(leaving);
            // 栈深上限 32，防止极端情况下无限增长。
            while (stepStack.size() > 32) stepStack.removeLast();
        }
        page = target;

        uiCard = null;
        agentContent = null;
        apiBaseField = null;
        apiKeyField = null;
        apiModelField = null;
        lanAddrField = null;
        lanTokenField = null;
        permList = null;
        permSummary = null;
        containerStatusTitle = null;
        containerStatusSub = null;
        content.removeAllViews();
        switch (page) {
            case 0: buildOpenSourcePage(content); break;
            case 1: buildLegalPage(content); break;
            case 2: buildOxModelPage(content); break;
            case 3: buildAgentPage(content); break;
            case 4: buildPermissionPage(content); break;
            default: buildContainerPage(content); break;
        }
        updateDots();
        updateBottom();
        if (animate) OxMotion.fadeSlideIn(content, 8f);
        scroll.post(() -> scroll.scrollTo(0, 0));
    }

    private void updateDots() {
        dotsRow.removeAllViews();
        int accent = color("accent", 0xFFC8EF6A);
        // 未选中点用 muted，不用 borderColor。
        // borderColor #DAD9CD 配 background #F6F2E9 对比度只有 1.09，看不见。
        int idle = color("muted", 0xFF666D60);
        for (int i = 0; i < PAGES; i++) {
            View dot = new View(getContext());
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            if (i == page) {
                d.setColor(accent);
            } else {
                // 未选中：描边不填充，比实心更轻，但能看见。
                d.setColor(0x00000000);
                d.setStroke(Math.max(1, dp(1.5f)), idle);
            }
            dot.setBackground(d);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    dp(DOT_SIZE), dp(DOT_SIZE));
            if (i > 0) lp.leftMargin = dp(DOT_GAP);
            dotsRow.addView(dot, lp);
        }
    }

    /**
     * 就地更新一行的勾选标记。
     *
     * <p>勾选框是行尾的一个圆形 View。这里只改它的背景和图标，不重建行。
     */
    /**
     * A-01：更新勾选标记，带动画。
     *
     * <p>原来这里直接换 {@code GradientDrawable} 背景——瞬间切换，用户说
     * 「有点丑」。现在交给 {@link OxCheckView#setChecked}：先 0.92→1.0
     * 弹一下（120ms），再让勾从 0 长到 1（280ms）。
     */
    private void setRowChecked(@NonNull View rowView, boolean checked) {
        try {
            View mark = rowView.findViewWithTag("rowCheck");
            if (mark == null) return;
            if (mark instanceof OxCheckView) {
                ((OxCheckView) mark).setChecked(checked, true);
            }
            mark.setContentDescription(checked ? "已勾选" : "未勾选");
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxOnboarding", "更新勾选标记失败", t);
        }
    }

    /**
     * 把 fg 按比例混进 bg。
     *
     * @param ratio 0 = 全 bg，1 = 全 fg
     */
    private static int blend(int fg, int bg, float ratio) {
        float r = Math.max(0f, Math.min(1f, ratio));
        int a = Math.round(android.graphics.Color.alpha(fg) * r
                + android.graphics.Color.alpha(bg) * (1 - r));
        int rr = Math.round(android.graphics.Color.red(fg) * r
                + android.graphics.Color.red(bg) * (1 - r));
        int gg = Math.round(android.graphics.Color.green(fg) * r
                + android.graphics.Color.green(bg) * (1 - r));
        int bb = Math.round(android.graphics.Color.blue(fg) * r
                + android.graphics.Color.blue(bg) * (1 - r));
        return android.graphics.Color.argb(a, rr, gg, bb);
    }

    private void updateBottom() {
        switch (page) {
            case 0:
            case 1:
                secondaryBtn.setText("\u9000\u51fa");
                primaryBtn.setText("\u4e0b\u4e00\u6b65");
                break;
            case 2:
            case 3:
            case 4:
                // 第 3 页是接入方式，选不选都能往下走，但「跳过」在这里
                // 语义不对（它不是可跳过的收尾步骤），统一成「上一步」。
                secondaryBtn.setText("\u4e0a\u4e00\u6b65");
                primaryBtn.setText("\u4e0b\u4e00\u6b65");
                break;
            case 5:
                // 最后一页。次按钮回上一页，别让用户只能「开始使用」或退出。
                secondaryBtn.setText("\u4e0a\u4e00\u6b65");
                primaryBtn.setText("\u5f00\u59cb\u4f7f\u7528");
                break;
            default:
                secondaryBtn.setText("上一步");
                primaryBtn.setText("\u4e0b\u4e00\u6b65");
                break;
        }
        // A-06：「下一步」绑定当前页必填项。
        //
        // 原来只有第 2 屏（法律声明）有门控。第 4 屏选 API Key 后点
        // 「换一种接入方式」（等于取消），再点「下一步」会直接跳过——
        // 因为 commitAgentConfig() 拿空值也放行。
        //
        // 现在：第 4 屏（page==3）如果选了 API Key 但 Key 为空，按钮禁用；
        // 选了局域网但地址为空，也禁用。用户要么填完，要么显式点
        // 「换一种接入方式」回到选择页。
        boolean enabled = !(page == 1 && !legalAccepted);
        if (page == 3 && selectedAgent == 0) {
            // API 直连：Base URL 和 Key 都必须有。
            String base = apiBaseField == null ? "" : apiBaseField.getText().toString().trim();
            String key = apiKeyField == null ? "" : apiKeyField.getText().toString().trim();
            if (base.isEmpty() || key.isEmpty()) enabled = false;
        } else if (page == 3 && selectedAgent == 2) {
            // 局域网：地址必须有。
            String addr = lanAddrField == null ? "" : lanAddrField.getText().toString().trim();
            if (addr.isEmpty()) enabled = false;
        }
        primaryBtn.setEnabled(enabled);
        // 背景色跟着状态走，不靠 alpha。
        GradientDrawable pb = new GradientDrawable();
        pb.setShape(GradientDrawable.RECTANGLE);
        pb.setColor(enabled ? color("accent", 0xFFC8EF6A)
                : blend(color("accent", 0xFFC8EF6A),
                color("background", 0xFFF6F2E9), 0.18f));
        pb.setCornerRadius(dp(PRIMARY_RADIUS));
        primaryBtn.setBackground(pb);
        primaryBtn.setTextColor(enabled ? color("accentOn", 0xFF141210)
                : blend(color("accentOn", 0xFF141210),
                color("background", 0xFFF6F2E9), 0.45f));
        balanceBottomActions();
    }
    private void balanceBottomActions(){
        int available=(getWidth()>0?getWidth():getResources().getDisplayMetrics().widthPixels)-dp(BOTTOM_PAD_H*2+BTN_GAP);
        float first=secondaryBtn.getPaint().measureText(secondaryBtn.getText().toString())+dp(36);
        float next=primaryBtn.getPaint().measureText(primaryBtn.getText().toString())+dp(36);
        int height=Math.max(dp(52),(int)Math.ceil(Math.max(
                secondaryBtn.getPaint().getFontMetrics().descent-secondaryBtn.getPaint().getFontMetrics().ascent,
                primaryBtn.getPaint().getFontMetrics().descent-primaryBtn.getPaint().getFontMetrics().ascent))+dp(16));
        boolean stack=first+next>available;bottomActions.setOrientation(stack?LinearLayout.VERTICAL:LinearLayout.HORIZONTAL);
        float extra=Math.max(0,available-first-next)*.5f;
        LinearLayout.LayoutParams a=new LinearLayout.LayoutParams(stack?-1:0,height,stack?0:first+extra);
        LinearLayout.LayoutParams z=new LinearLayout.LayoutParams(stack?-1:0,height,stack?0:next+extra);
        if(stack)a.bottomMargin=dp(BTN_GAP);else a.rightMargin=dp(BTN_GAP);
        secondaryBtn.setLayoutParams(a);primaryBtn.setLayoutParams(z);
    }
    @Override protected void onSizeChanged(int w,int h,int oldw,int oldh){super.onSizeChanged(w,h,oldw,oldh);post(this::balanceBottomActions);}
    /** Debug fixture only, never changes configuration or completes onboarding. */
    public void previewStep(int step){if(org.telegram.ox.BuildConfig.DEBUG)goTo(Math.max(0,Math.min(PAGES-1,step)),false);}


    private void onPrimary() {
        if (page == 1 && !legalAccepted) {
            toast("\u8bf7\u5148\u52fe\u9009\u540c\u610f\u4e0a\u8ff0\u58f0\u660e");
            return;
        }
        if (page == 3) {
            stashAgentDraft();
            commitAgentConfig();
        }
        if (page == PAGES - 1) {
            if (onFinish != null) onFinish.onFinish();
            return;
        }
        goTo(page + 1, true);
    }

    /**
     * A-05 + M2.3：「上一步」在接入子流程中优先回到三种接入方式选择列表，
     * 与「换一种接入方式」共用同一动作且保留输入草稿；否则弹访问栈。
     */
    private void onSecondary() {
        if (page == 3 && selectedAgent >= 0) {
            backToAgentPicker();
            return;
        }
        if (stepStack.isEmpty()) {
            if (getContext() instanceof Activity) {
                ((Activity) getContext()).finish();
            }
            return;
        }
        int prev = stepStack.pop();
        // 弹栈后直接设 page 并重建，不再走 goTo（否则会把 prev 又压回去）。
        page = prev;
        uiCard = null;
        agentContent = null;
        apiBaseField = null;
        apiKeyField = null;
        apiModelField = null;
        lanAddrField = null;
        lanTokenField = null;
        permList = null;
        permSummary = null;
        containerStatusTitle = null;
        containerStatusSub = null;
        content.removeAllViews();
        switch (page) {
            case 0: buildOpenSourcePage(content); break;
            case 1: buildLegalPage(content); break;
            case 2: buildOxModelPage(content); break;
            case 3: buildAgentPage(content); break;
            case 4: buildPermissionPage(content); break;
            default: buildContainerPage(content); break;
        }
        updateDots();
        updateBottom();
        OxMotion.fadeSlideIn(content, 8f);
        scroll.post(() -> scroll.scrollTo(0, 0));
    }

    // ------------------------------------------------------------------
    // 样式
    // ------------------------------------------------------------------

    private void applyStyle() {
        int bg = color("background", 0xFFF6F2E9);
        int fg = color("foreground", 0xFF0A251F);
        int accent = color("accent", 0xFFC8EF6A);
        int accentOn = color("accentOn", 0xFF141210);
        int border = color("borderColor", 0xFFDAD9CD);

        setBackgroundColor(bg);
        scroll.setBackgroundColor(bg);

        // 主按钮：禁用时用低饱和底色 + 淡字，不只靠 alpha。
        //
        // 原来无条件设成 accent 色，禁用态只靠 setAlpha(0.4) 压暗——
        // 但 applyStyle 在 updateBottom 之后跑，setBackground 会把
        // drawable 状态重置，alpha 看着还是满亮度（R01 实测：未勾选时
        // 「下一步」仍是鲜绿色，像能点）。
        GradientDrawable primary = new GradientDrawable();
        primary.setShape(GradientDrawable.RECTANGLE);
        boolean primaryOn = primaryBtn.isEnabled();
        primary.setColor(primaryOn ? accent : blend(accent, bg, 0.18f));
        primary.setCornerRadius(dp(PRIMARY_RADIUS));
        primaryBtn.setBackground(primary);
        primaryBtn.setTextColor(primaryOn ? accentOn : blend(accentOn, bg, 0.45f));

        GradientDrawable secondary = new GradientDrawable();
        secondary.setShape(GradientDrawable.RECTANGLE);
        secondary.setColor(0x00000000);
        secondary.setStroke(Math.max(1, dp(1f)), border);
        secondary.setCornerRadius(dp(SECONDARY_RADIUS));
        secondaryBtn.setBackground(secondary);
        secondaryBtn.setTextColor(fg);
        if(org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxAction.apply(primaryBtn,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
            org.telegram.ox.ui.shell.OxAction.apply(secondaryBtn,org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        }
    }

    // ------------------------------------------------------------------
    // 构件
    // ------------------------------------------------------------------

    private int color(@NonNull String key, int fallback) {
        ResolvedStyle pageStyle = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        return pageStyle.color(key, fallback);
    }

    @NonNull
    private TextView title(@NonNull String text) {
        TextView t = new TextView(getContext());
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, TITLE_SP);
        t.setTypeface(OxFonts.medium(getContext()));
        t.setIncludeFontPadding(false);
        t.setLineSpacing(0, TITLE_LINE);
        t.setTextColor(color("foreground", 0xFF0A251F));
        return t;
    }

    @NonNull
    private TextView body(@NonNull String text) {
        TextView t = new TextView(getContext());
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, BODY_SP);
        t.setTypeface(OxFonts.regular(getContext()));
        t.setIncludeFontPadding(false);
        t.setLineSpacing(0, BODY_LINE);
        t.setTextColor(color("secondary", 0xFF4C5C4F));
        return t;
    }

    @NonNull
    private TextView groupTitle(@NonNull String text) {
        TextView t = new TextView(getContext());
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, GROUP_SP);
        t.setTypeface(OxFonts.medium(getContext()));
        t.setIncludeFontPadding(false);
        t.setTextColor(color("muted", 0xFF666D60));
        t.setPadding(dp(4), 0, dp(4), dp(8));
        return t;
    }

    @NonNull
    private LinearLayout card() {
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setColor(color("surface", 0xFFFFFCF3));
        bg.setCornerRadius(dp(CARD_RADIUS));
        c.setBackground(bg);
        c.setClipToOutline(true);
        return c;
    }

    @NonNull
    private View divider() {
        View v = new View(getContext());
        v.setBackgroundColor(color("borderColor", 0xFFDAD9CD));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, dp(1f)));
        lp.leftMargin = dp(ROW_PAD_H);
        lp.rightMargin = dp(ROW_PAD_H);
        v.setLayoutParams(lp);
        return v;
    }

    @NonNull
    private LinearLayout row(@NonNull String label,
                             @Nullable String sub,
                             @Nullable String value,
                             @Nullable Boolean checked,
                             @Nullable Runnable onClick) {
        int fg = color("foreground", 0xFF0A251F);
        int muted = color("muted", 0xFF666D60);
        int accent = color("accent", 0xFFC8EF6A);
        int accentOn = color("accentOn", 0xFF141210);

        LinearLayout r = new LinearLayout(getContext());
        r.setOrientation(LinearLayout.HORIZONTAL);
        r.setGravity(Gravity.CENTER_VERTICAL);
        r.setPadding(dp(ROW_PAD_H), dp(ROW_PAD_V), dp(ROW_PAD_H), dp(ROW_PAD_V));
        r.setMinimumHeight(dp(ROW_H));
        if (onClick != null) {
            r.setClickable(true);
            r.setContentDescription("选项");
            r.setFocusable(true);
            r.setOnClickListener(v -> onClick.run());
            OxMotion.press(r);
        }

        LinearLayout textCol = new LinearLayout(getContext());
        textCol.setOrientation(LinearLayout.VERTICAL);

        TextView t = new TextView(getContext());
        t.setText(label);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_SP);
        t.setTypeface(OxFonts.regular(getContext()));
        t.setIncludeFontPadding(false);
        t.setTextColor(fg);
        textCol.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (sub != null && !sub.isEmpty()) {
            TextView s = new TextView(getContext());
            s.setText(sub);
            s.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_SUB_SP);
            s.setTypeface(OxFonts.regular(getContext()));
            s.setIncludeFontPadding(false);
            s.setLineSpacing(0, 1.5f);
            s.setTextColor(muted);
            LinearLayout.LayoutParams sLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            sLp.topMargin = dp(4);
            textCol.addView(s, sLp);
        }

        r.addView(textCol, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        if (value != null && !value.isEmpty()) {
            TextView v = new TextView(getContext());
            v.setText(value);
            v.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_VALUE_SP);
            v.setTypeface(OxFonts.regular(getContext()));
            v.setIncludeFontPadding(false);
            v.setTextColor(muted);
            v.setGravity(Gravity.END);
            LinearLayout.LayoutParams vLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            vLp.leftMargin = dp(12);
            r.addView(v, vLp);
        }

        if (checked != null) {
            // A-01：换成自绘的 OxCheckView。
            //
            // 原来是一个 FrameLayout 换 GradientDrawable 背景 + 静态 ImageView：
            // 切换是瞬间的，未选中态填 surfaceSunken（偏暗），用户说「有点丑」。
            // 现在这个 View 自己画圆环和勾，勾用 PathMeasure 从 0 长到 1。
            OxCheckView check = new OxCheckView(getContext());
            check.setTag("rowCheck");
            // LIVE06：未选中态使用全透明空心描边环（0x00000000），避免在深色卡片上画出实心亮白圆点造成「三项均已选中」误解。
            check.setColors(accent, 0x00000000, accentOn);
            check.setChecked(checked, false);
            check.setContentDescription(checked ? "已勾选" : "未勾选");
            LinearLayout.LayoutParams cLp = new LinearLayout.LayoutParams(
                    dp(CHECK_SIZE), dp(CHECK_SIZE));
            cLp.leftMargin = dp(12);
            r.addView(check, cLp);
        }

        return r;
    }

    @NonNull
    private EditText field(@NonNull String hint, @Nullable String value) {
        EditText e = OxInput.raw(getContext());
        e.setHint(hint);
        if (value != null) e.setText(value);
        e.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        e.setTypeface(OxFonts.regular(getContext()));
        e.setIncludeFontPadding(false);
        e.setSingleLine(true);
        e.setTextColor(color("foreground", 0xFF0A251F));
        e.setHintTextColor(color("muted", 0xFF666D60));
        e.setPadding(dp(FIELD_PAD_H), 0, dp(FIELD_PAD_H), 0);
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        bg.setColor(color("surfaceSunken", 0xFFF1EEE5));
        bg.setCornerRadius(dp(FIELD_RADIUS));
        e.setBackground(bg);
        return e;
    }

    @NonNull
    private View gap(float h) {
        View v = new View(getContext());
        v.setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(h)));
        return v;
    }

    /**
     * 提示。
     *
     * <p>抬到页面底部按钮栏上方，否则会被按钮盖住。
     * 按钮栏 84dp（含底部内边距 32），再留 12dp 呼吸。
     */
    private void toast(@NonNull String text) {
        if (getContext() instanceof Activity) {
            OxDialog.toastAt((Activity) getContext(), text, BOTTOM_H + 12f);
        }
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }

    // ==================================================================
    // 第 0 页：开源与 AI 编码
    // ==================================================================

    private void buildOpenSourcePage(@NonNull LinearLayout col) {
        col.addView(title("\u5f00\u6e90\u4e0e AI Coding"),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.SNUG));
        col.addView(body("OrionekoX \u91c7\u7528 AGPL-3.0-or-later \u6388\u6743\uff0c\u6e90\u7801\u516c\u5f00\uff1b\u4f7f\u7528\u672c\u8f6f\u4ef6\uff0c\u610f\u5473\u7740\u4f60\u7406\u89e3\u5e76\u540c\u610f AI Coding \u9879\u76ee\u53ef\u80fd\u5b58\u5728\u7740\u5c1a\u672a\u88ab\u53d1\u73b0\u7684\u5b89\u5168\u9690\u60a3\uff0c\u5f00\u53d1\u8005\u627f\u8bfa\u4e0d\u4f1a\u4e3b\u52a8\u6dfb\u52a0\u540e\u95e8\uff0c\u4f46\u56e0\u975e\u4e3b\u89c2\u758f\u5ffd\u5bfc\u81f4\u7684\u8f6f\u4ef6\u8bbe\u8ba1\u6216\u529f\u80fd\u7f3a\u9677\uff0c\u4ee5\u53ca\u7531\u6b64\u5f15\u53d1\u7684\u6570\u636e\u4e22\u5931\u6216\u6cc4\u9732\uff0c\u540e\u679c\u81ea\u8d1f\u3002"),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.SECTION));

        LinearLayout repoCard = card();
        repoCard.addView(row("github.com/BlanCatOra/OrionekoX", "\u6253\u5f00\u4ed3\u5e93",
                "\u203a", null, () -> {
                    try {
                        Intent i = new Intent(Intent.ACTION_VIEW,
                                Uri.parse("https://github.com/BlanCatOra/OrionekoX"));
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                        getContext().startActivity(i);
                    } catch (Throwable t) {
                    org.telegram.ox.OxLog.e("OxOnboardingOxView", "解析 URI 失败", t);
                    }
                }), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(repoCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    }

    // ==================================================================
    // 第 1 页：开源与许可
    // ==================================================================

    /** A-09：读字符串资源，取不到用兜底值。 */
    @NonNull
    private String getStringResource(int resId, @NonNull String fallback) {
        try {
            String s = getContext().getString(resId);
            return s == null || s.isEmpty() ? fallback : s;
        } catch (Throwable t) {
            return fallback;
        }
    }

    private void buildLegalPage(@NonNull LinearLayout col) {
        // A-09：标题也读资源，和正文同一套。
        col.addView(title(getStringResource(
                        org.telegram.ox.R.string.OxObLegalTitle, "\u5f00\u6e90\u4e0e\u8bb8\u53ef")),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        LinearLayout legalCard = card();
        // 第 0 页已经讲过 AGPLv3 授权和再分发要求，这页不重复。
        // 这里只说第 0 页没说的：许可全文在哪、离线可读、第三方组件。
        // A-02：文案按「标题 ≤12 字 + 说明 ≤30 字」重写。
        //
        // 原来这段 100+ 字，把「在哪看」「离线可读」「第三方组件清单」
        // 三件事挤成一段——用户扫一眼抓不到重点。
        //
        // 现在：主说明只回答「在哪、要不要联网」（28 字），
        // 第三方组件清单降级成副行（小一号字、次要色），
        // 想看的能看，不想看的不会被它挡住。
        // 标题「开源与许可」4 字，不用改。
        // A-09：正文改成读 OxObLegalBody（五段式），不再硬编码。
        //
        // 原来这段文案写死在代码里，strings.xml 里的 OxObLegalBody
        // 改了也不生效——中英两版各写一套的根源就在这里。
        TextView legalBody = body(getStringResource(
                org.telegram.ox.R.string.OxObLegalBody,
                "\u8bb8\u53ef\u5168\u6587\u5728\u300c\u8bbe\u5b9a \u203a "
                        + "\u5f00\u6e90\u534f\u8bae\u300d\uff0c\u79bb\u7ebf\u53ef\u8bfb\u3002"));
        legalBody.setPadding(dp(16), dp(16), dp(16), dp(4));
        legalBody.setLineSpacing(dp(4), 1f);
        legalCard.addView(legalBody, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // A-02：第三方组件清单降级成副行。
        TextView legalSub = body(
                "PRoot\u3001talloc\u3001libvterm \u7b49 5 \u4e2a"
                        + "\u7ec4\u4ef6\u7684\u5f52\u56e0\u4e0e\u539f\u6587\u4e5f\u5728\u8fd9\u91cc\u3002");
        legalSub.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12f);
        legalSub.setPadding(dp(16), 0, dp(16), dp(16));
        legalCard.addView(legalSub, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(legalCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        LinearLayout consentCard = card();
        // 勾选只更新勾选框和底部按钮，不重建整页。
        //
        // 原来调 goTo(1, false)，那会把 content 全部 removeAllViews 再重建，
        // 整页闪一下（R01 实测）。勾选是个局部状态变化，不该动整页。
        final View[] consentRow = new View[1];
        consentRow[0] = row("我已阅读并同意",
                null, null, legalAccepted, () -> {
                    legalAccepted = !legalAccepted;
                    OxMode.setLegalAccepted(legalAccepted);
                    // 就地更新勾选标记，不重建。
                    if (consentRow[0] != null) {
                        setRowChecked(consentRow[0], legalAccepted);
                    }
                    updateBottom();
                });
        consentCard.addView(consentRow[0], new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(consentCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    }

    // ==================================================================
    // 第 2 页：选择使用方式
    // ==================================================================

    private void buildOxModelPage(@NonNull LinearLayout col) {
        // M2.1：移除冗余的「#3」静态序号，直接展示大标题
        TextView headline = title("Ox Model");
        headline.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 20f);
        headline.setTypeface(android.graphics.Typeface.create(
                org.telegram.ox.ui.font.OxFonts.medium(getContext()),
                android.graphics.Typeface.BOLD));
        col.addView(headline, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.SNUG));

        // 一句说明 14sp 灰
        col.addView(body("Agent \u8dd1\u5728\u8fd9\u53f0\u8bbe\u5907\u4e0a\uff0c"
                        + "\u4e0d\u9700\u8981\u8d26\u53f7\u3002"),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        // 示意图：手机轮廓 + 内部齿轮（自绘，不用图片资源）
        OxModelDiagramView diagram = new OxModelDiagramView(getContext());
        diagram.setColors(color("accent", 0xFFC8EF6A),
                color("surface", 0xFFF5F2EA),
                color("muted", 0xFF666D60));
        LinearLayout.LayoutParams dLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(180));
        dLp.bottomMargin = dp(org.telegram.ox.ui.shell.OxSpace.BASE);
        col.addView(diagram, dLp);

        // 能力点横排：三个标签，不是勾选框
        LinearLayout caps = new LinearLayout(getContext());
        caps.setOrientation(LinearLayout.HORIZONTAL);
        caps.setGravity(Gravity.CENTER);
        String[] labels = {"\u672c\u5730\u8fd0\u884c", "\u65e0\u8d26\u53f7", "OxUI"};
        for (int i = 0; i < labels.length; i++) {
            TextView chip = body(labels[i]);
            chip.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13f);
            chip.setGravity(Gravity.CENTER);
            chip.setPadding(dp(14), dp(8), dp(14), dp(8));
            GradientDrawable chipBg = new GradientDrawable();
            chipBg.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_CARD));
            chipBg.setColor(0x1A000000 | (color("accent", 0xFFC8EF6A) & 0xFFFFFF));
            chip.setBackground(chipBg);
            chip.setTextColor(color("accent", 0xFFC8EF6A));
            LinearLayout.LayoutParams cLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            if (i > 0) cLp.leftMargin = dp(8);
            caps.addView(chip, cLp);
        }
        col.addView(caps, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    }

    /**
     * 把勾选圈画成选中或未选中。
     *
     * <p>同时更新无障碍状态：自定义 View 不实现 AccessibilityNodeInfo 的话，
     * 读屏软件和 uiautomator 都读不到勾没勾。
     */
    private void applyCheck(@NonNull FrameLayout check, boolean checked) {
        // 无障碍：告诉系统这是可勾选的，当前状态是什么
        check.setAccessibilityDelegate(new android.view.View.AccessibilityDelegate() {
            @Override
            public void onInitializeAccessibilityNodeInfo(
                    @NonNull android.view.View host,
                    @NonNull android.view.accessibility.AccessibilityNodeInfo info) {
                super.onInitializeAccessibilityNodeInfo(host, info);
                info.setCheckable(true);
                info.setChecked(checked);
                info.setClassName("android.widget.CheckBox");
            }
        });
        int accent = color("accent", 0xFFC8EF6A);
        int accentOn = color("accentOn", 0xFF141210);
        int muted = color("muted", 0xFF666D60);

        GradientDrawable cd = new GradientDrawable();
        cd.setShape(GradientDrawable.OVAL);
        if (checked) {
            cd.setColor(accent);
        } else {
            cd.setColor(0x00000000);
            cd.setStroke(Math.max(1, dp(1.5f)), muted);
        }
        check.setBackground(cd);
        check.removeAllViews();
        if (checked) {
            ImageView tick = new ImageView(getContext());
            tick.setImageDrawable(new OxIconDrawable(OxIcons.get("check")).tint(accentOn));
            check.addView(tick, new FrameLayout.LayoutParams(
                    dp(CHECK_SIZE * 0.6f), dp(CHECK_SIZE * 0.6f), Gravity.CENTER));
        }
        // 勾选切换给个缩放反馈
        check.setScaleX(0.85f);
        check.setScaleY(0.85f);
        check.animate().scaleX(1f).scaleY(1f).setDuration(OxMotion.MICRO_MS)
                .setInterpolator(new android.view.animation.OvershootInterpolator(2f))
                .start();
    }

    // ==================================================================
    // 第 4 页：配置 Agent
    // ==================================================================

    private void buildAgentPage(@NonNull LinearLayout col) {
        col.addView(title("\u914d\u7f6e\u4f60\u7684 Agent"),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        agentContent = new LinearLayout(getContext());
        agentContent.setOrientation(LinearLayout.VERTICAL);
        col.addView(agentContent, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        renderAgentPicker();
    }

    /**
     * A-06：输入变化时刷新「下一步」可用性。
     *
     * <p>没有这个的话，用户填完 Key 按钮还是灰的——因为 updateBottom()
     * 只在换页时跑。
     */
    private void watchForRequired(@Nullable EditText field) {
        if (field == null) return;
        field.addTextChangedListener(new android.text.TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int a, int b, int c) {}
            @Override public void onTextChanged(CharSequence s, int a, int b, int c) {}
            @Override public void afterTextChanged(android.text.Editable s) {
                updateBottom();
            }
        });
    }

    /** 把当前子表单里的草稿暂存到内存（回退重选时不丢已填内容）。 */
    private void stashAgentDraft() {
        if (apiBaseField != null) draftApiBase = text(apiBaseField);
        if (apiKeyField != null) draftApiKey = text(apiKeyField);
        if (apiModelField != null) draftApiModel = text(apiModelField);
        if (lanAddrField != null) draftLanAddr = text(lanAddrField);
        if (lanTokenField != null) draftLanToken = text(lanTokenField);
    }

    /** M2.3：从子配置回退到三种接入方式列表，保留草稿并恢复底部按钮可用性。 */
    private void backToAgentPicker() {
        stashAgentDraft();
        apiBaseField = null;
        apiKeyField = null;
        apiModelField = null;
        lanAddrField = null;
        lanTokenField = null;
        selectedAgent = -1;
        renderAgentPicker();
        updateBottom();
    }

    /** 三种接入方式的选择列表（LIVE06 选中态清晰可辨 + Q1=A 显式暂不配置入口）。 */
    private void renderAgentPicker() {
        if (agentContent == null) return;
        agentContent.removeAllViews();

        LinearLayout picker = card();
        picker.addView(row("API Key",
                "OpenAI \u517c\u5bb9\uff08\u9ed8\u8ba4 DeepSeek\uff09\uff0c\u586b\u5199 Base URL \u4e0e Key",
                null, selectedAgent == 0,
                () -> pickAgent(0)), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        picker.addView(divider());
        picker.addView(row("\u5bb9\u5668\u4e2d\u8fd0\u884c",
                "OxLinux\uff08Ubuntu\uff09\uff0c\u672c\u673a\u7ec8\u7aef\u4e0e Harness",
                null, selectedAgent == 1,
                () -> pickAgent(1)), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        picker.addView(divider());
        picker.addView(row("\u5c40\u57df\u7f51 Agent",
                "OpenAI \u517c\u5bb9\u670d\u52a1\uff08Ollama / LM Studio\uff09\u6216 Ox Harness \u6865\u63a5",
                null, selectedAgent == 2,
                () -> pickAgent(2)), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        agentContent.addView(picker, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        agentContent.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));
        agentContent.addView(body("\u4f60\u4e5f\u53ef\u4ee5\u7a0d\u540e\u5728\u8bbe\u7f6e\u4e2d\u914d\u7f6e"),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        agentContent.addView(gap(org.telegram.ox.ui.shell.OxSpace.SNUG));
        TextView skipNow = link("\u6682\u4e0d\u914d\u7f6e\uff0c\u5148\u8fdb\u5165\u4e3b\u9875");
        skipNow.setOnClickListener(v -> {
            selectedAgent = -1;
            OxMode.setActiveAgentId(ONBOARD_AGENT_ID);
            if (onFinish != null) onFinish.onFinish();
        });
        agentContent.addView(skipNow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    }

    /** 点了某个接入方式：先弹提示，点「我知道了」再切内容。 */
    private void pickAgent(int mode) {
        // A-04：选 API Key 直接进输入页，不弹确认框。
        //
        // 原来三种模式都先弹一个「API Key 接入 / 需要 Base URL 和 Key…」的确认框，
        // 用户点「我知道了」才进下一页。这一步没有任何决策价值——用户已经点了
        // 这个选项，弹窗只是把同一句话再说一遍。竞品（DSH Go 的 Use API key、
        // Chatbox 的 provider 选择）都是点了就进。
        //
        // 只有 OxLinux 和局域网保留提示：这两个门槛高，用户需要知道代价。
        if (mode == 0) {
            applyAgent(0);
            return;
        }
        if (!(getContext() instanceof Activity)) return;
        String title;
        String body;
        if (mode == 1) {
            title = "OxLinux \u63a5\u5165";
            body = "OxLinux \u63a5\u5165\u65b9\u5f0f\u95e8\u69db\u8f83\u9ad8\uff0c\u53ef\u80fd\u5e76\u4e0d\u9002\u5408\u6bcf\u4e00\u4f4d\u7528\u6237\uff1b\u4f60\u53ef\u4ee5\u5728\u540e\u7eed\u9875\u9762\u5feb\u901f\u914d\u7f6e OxLinux\uff0c\u4f46\u4ecd\u9700\u8981\u4f60\u5728\u7ec8\u7aef\u624b\u52a8\u5b89\u88c5 Harness";
        } else {
            title = "\u5c40\u57df\u7f51\u8bbe\u5907\u63a5\u5165";
            body = "\u5c40\u57df\u7f51\u8bbe\u5907\u63a5\u5165\u65b9\u5f0f\u53ef\u80fd\u56e0\u4e3a\u8ddd\u79bb\u7b49\u9650\u5236\u5f71\u54cd\u4f60\u7684\u5b9e\u9645\u4f53\u9a8c\uff0c\u6211\u4eec\u5efa\u8bae\u4f60\u540e\u7eed\u914d\u7f6e\u5185\u7f51\u7a7f\u900f\u6216\u8fc1\u79fb\u81f3\u4e91\u670d\u52a1\u5668";
        }
        OxDialog.confirm((Activity) getContext(), title, body,
                "\u6211\u77e5\u9053\u4e86", () -> applyAgent(mode));
    }

    /** 确认之后：切到对应配置内容。 */
    private void applyAgent(int mode) {
        selectedAgent = mode;
        if (agentContent == null) return;
        agentContent.removeAllViews();
        if (mode == 1) {
            // A-07：容器不再跳到最后一页，就地渲染容器配置。
            //
            // 原来这里 goTo(6, false) 直接跳到底——用户选完容器就看不到
            // 权限、外观那些步骤了。现在留在第 4 页渲染容器配置，
            // 配完点「下一步」继续走原来的后续步骤。
            OxMode.setContainerEnabled(true);
            renderContainerConfig();
        } else if (mode == 0) {
            renderApiConfig();
        } else {
            renderLanConfig();
        }
        // A-06：渲染完立刻按当前值刷新按钮状态。
        updateBottom();
    }

    /**
     * A-07：容器配置就地渲染（第 4 页内）。
     *
     * <p>照 DSH Go 的「在哪运行」：给出资源占用 + 推荐标记 + 「随时可改」，
     * 不跳页。
     */
    private void renderContainerConfig() {
        if (agentContent == null) return;
        LinearLayout col = new LinearLayout(getContext());
        col.setOrientation(LinearLayout.VERTICAL);

        // 资源占用卡：照 DSH Go 的「750 MB storage · 300 MB memory」量级。
        LinearLayout info = card();
        LinearLayout infoCol = new LinearLayout(getContext());
        infoCol.setOrientation(LinearLayout.VERTICAL);
        infoCol.setPadding(dp(16), dp(14), dp(16), dp(14));

        TextView resTitle = new TextView(getContext());
        resTitle.setText("\u5bb9\u5668\u8d44\u6e90");
        resTitle.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        resTitle.setTypeface(OxFonts.medium(getContext()));
        resTitle.setIncludeFontPadding(false);
        infoCol.addView(resTitle);

        TextView resBody = new TextView(getContext());
        resBody.setText("\u7ea6 750 MB \u5b58\u50a8 \u00b7 300 MB \u5185\u5b58");
        resBody.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f);
        resBody.setIncludeFontPadding(false);
        LinearLayout.LayoutParams rbLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        rbLp.topMargin = dp(6);
        infoCol.addView(resBody, rbLp);

        info.addView(infoCol, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(info, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.SNUG));

        // 状态行：容器是否已就绪。
        TextView status = new TextView(getContext());
        boolean ready = org.telegram.ox.OxContainerManager.getState()
                == org.telegram.ox.OxContainerManager.STATE_READY;
        status.setText(ready ? "\u5df2\u5c31\u7eea" : "\u5c1a\u672a\u5b89\u88c5\uff0c\u53ef\u7a0d\u540e\u5728\u8bbe\u7f6e\u91cc\u5b89\u88c5");
        status.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        status.setTextColor(color(ready ? "accent" : "muted", 0xFF666D60));
        status.setPadding(dp(4), 0, dp(4), 0);
        col.addView(status, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.SNUG));

        // A-07 要求：加一句「随时可改」消除顾虑。
        TextView later = new TextView(getContext());
        later.setText("\u968f\u65f6\u53ef\u4ee5\u5728\u8bbe\u7f6e\u91cc\u6539\u3002");
        later.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        later.setTextColor(color("muted", 0xFF666D60));
        later.setPadding(dp(4), 0, dp(4), 0);
        col.addView(later, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        agentContent.addView(col, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    }

    /** API 直连配置（Q1=A 默认 DeepSeek 预设 + Q2=A 单行掩码与显隐切换 + Q1=A 跳过入口）。 */
    private void renderApiConfig() {
        if (agentContent == null) return;

        OxAgent saved = OxAgentStore.loadAgent(ONBOARD_AGENT_ID);
        if (draftApiKey.isEmpty() && saved != null && saved.apiKey != null && !saved.apiKey.isEmpty()) {
            draftProviderId = saved.providerId == null || saved.providerId.isEmpty() ? "deepseek" : saved.providerId;
            draftApiBase = saved.baseUrl == null || saved.baseUrl.isEmpty() ? "https://api.deepseek.com" : saved.baseUrl;
            draftApiKey = saved.apiKey;
            draftApiModel = saved.model == null || saved.model.isEmpty() ? "deepseek-v4.1-flash" : saved.model;
        } else if (draftApiKey.isEmpty() && !OxMode.getGlobalApiKey().isEmpty()) {
            draftProviderId = OxMode.getGlobalProviderId();
            draftApiBase = OxMode.getGlobalBaseUrl().isEmpty() ? "https://api.deepseek.com" : OxMode.getGlobalBaseUrl();
            draftApiKey = OxMode.getGlobalApiKey();
            draftApiModel = OxMode.getGlobalModel().isEmpty() ? "deepseek-v4.1-flash" : OxMode.getGlobalModel();
        } else {
            org.telegram.ox.OxProviderPreset def = org.telegram.ox.OxProviderPreset.byId(draftProviderId);
            if (draftApiBase.isEmpty() && def != null && !def.baseUrl.isEmpty()) draftApiBase = def.baseUrl;
            if (("deepseek-chat".equals(draftApiModel) || draftApiModel.isEmpty()) && def != null && !def.defaultModel.isEmpty()) {
                draftApiModel = def.defaultModel;
            }
        }

        LinearLayout apiCard = card();
        org.telegram.ox.OxProviderPreset currentPreset = org.telegram.ox.OxProviderPreset.byId(draftProviderId);
        View providerRow = row("服务商", currentPreset.name, "▾", null, () -> {
            if (!(getContext() instanceof Activity)) return;
            Activity act = (Activity) getContext();
            java.util.List<org.telegram.ox.OxProviderPreset> presets = org.telegram.ox.OxProviderPreset.ALL;
            boolean darkSheet = SkinEngine.isDark();
            OxDialog.Item[] items = new OxDialog.Item[presets.size()];
            for (int i = 0; i < presets.size(); i++) {
                org.telegram.ox.OxProviderPreset p = presets.get(i);
                android.graphics.drawable.Drawable ic =
                        org.telegram.ox.ui.icon.OxProviderIcons.loadPresetIcon(act, p, darkSheet, 22f);
                items[i] = new OxDialog.Item(p.name, false, p.id.equals(draftProviderId), ic);
            }
            OxDialog.sheet(act, "选择服务商", items, idx -> {
                if (idx < 0 || idx >= presets.size()) return;
                org.telegram.ox.OxProviderPreset picked = presets.get(idx);
                stashAgentDraft();
                draftProviderId = picked.id;
                if (!picked.baseUrl.isEmpty()) draftApiBase = picked.baseUrl;
                if (!picked.defaultModel.isEmpty()) draftApiModel = picked.defaultModel;
                applyAgent(0);
            });
        });
        apiCard.addView(providerRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        apiCard.addView(divider());

        apiCard.addView(fieldLabel("Base URL"));
        apiBaseField = field("https://api.deepseek.com", draftApiBase);
        apiCard.addView(apiBaseField, fieldLp());

        LinearLayout keyHead = new LinearLayout(getContext());
        keyHead.setOrientation(LinearLayout.HORIZONTAL);
        keyHead.setGravity(Gravity.CENTER_VERTICAL);
        TextView keyLbl = fieldLabel("API Key");
        keyHead.addView(keyLbl, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        final boolean[] masked = {true};
        TextView revealBtn = link("显示");
        revealBtn.setPadding(dp(12), dp(10), dp(16), dp(4));
        keyHead.addView(revealBtn, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        apiCard.addView(keyHead, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        apiKeyField = secretField("sk-...", draftApiKey, true);
        revealBtn.setOnClickListener(v -> {
            masked[0] = !masked[0];
            applySecretMask(apiKeyField, masked[0]);
            revealBtn.setText(masked[0] ? "显示" : "隐藏");
        });
        apiCard.addView(apiKeyField, fieldLp());

        apiCard.addView(fieldLabel("\u6a21\u578b\u540d"));
        apiModelField = field("deepseek-v4.1-flash", draftApiModel);
        apiCard.addView(apiModelField, fieldLp());

        watchForRequired(apiBaseField);
        watchForRequired(apiKeyField);
        watchForRequired(apiModelField);
        agentContent.addView(apiCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        agentContent.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));
        agentContent.addView(body("\u914d\u7f6e\u5c06\u4f5c\u4e3a\u5168\u5c40\u9ed8\u8ba4\u63a5\u5165\u5e76\u542f\u7528 Ox \u52a9\u624b\uff1b\u5404 Agent \u7684\u4e13\u5c5e\u51ed\u636e\u4e0d\u4f1a\u88ab\u8986\u76d6\u3002"),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        agentContent.addView(gap(org.telegram.ox.ui.shell.OxSpace.SNUG));
        TextView back = link("\u6362\u4e00\u79cd\u63a5\u5165\u65b9\u5f0f");
        back.setOnClickListener(v -> backToAgentPicker());
        agentContent.addView(back, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        agentContent.addView(gap(org.telegram.ox.ui.shell.OxSpace.TIGHT));
        TextView skipNow = link("\u6682\u4e0d\u914d\u7f6e\uff0c\u5148\u8fdb\u5165\u4e3b\u9875");
        skipNow.setOnClickListener(v -> {
            selectedAgent = -1;
            OxMode.setActiveAgentId(ONBOARD_AGENT_ID);
            if (onFinish != null) onFinish.onFinish();
        });
        agentContent.addView(skipNow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    }

    /** 局域网配置（Q1=A：收敛为 OpenAI 兼容服务与 Ox Harness HTTP 桥接）。 */
    private void renderLanConfig() {
        if (agentContent == null) return;

        OxAgent saved = OxAgentStore.loadAgent(ONBOARD_AGENT_ID);
        if (draftLanAddr.isEmpty() && saved != null && saved.harnessEndpoint != null
                && !saved.harnessEndpoint.isEmpty()) {
            draftLanAddr = saved.harnessEndpoint;
            draftLanToken = saved.harnessToken == null ? "" : saved.harnessToken;
            draftLanProtocol = "lan".equals(saved.harness) ? "lan" : "bridge";
        }

        LinearLayout lanCard = card();
        String protoLabel = "lan".equals(draftLanProtocol)
                ? "OpenAI \u517c\u5bb9 HTTP\uff08Ollama / LM Studio\uff09"
                : "Ox Harness \u6865\u63a5\uff08HTTP\uff09";
        lanCard.addView(row("\u534f\u8bae\u7c7b\u578b", protoLabel, "▾", null, () -> {
            if (!(getContext() instanceof Activity)) return;
            String[] opts = {
                    "OpenAI \u517c\u5bb9 HTTP\uff08Ollama / LM Studio / vLLM\uff09",
                    "Ox Harness \u6865\u63a5\uff08HTTP + mDNS\uff09"
            };
            OxDialog.list((Activity) getContext(), opts, idx -> {
                stashAgentDraft();
                draftLanProtocol = (idx == 1) ? "bridge" : "lan";
                applyAgent(2);
            });
        }), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        lanCard.addView(divider());

        lanCard.addView(fieldLabel("\u670d\u52a1\u5730\u5740"));
        String addrHint = "lan".equals(draftLanProtocol)
                ? "http://192.168.1.10:11434/v1"
                : "http://192.168.1.10:8765";
        lanAddrField = field(addrHint, draftLanAddr);
        lanCard.addView(lanAddrField, fieldLp());

        lanCard.addView(fieldLabel("Token / API Key\uff08\u53ef\u9009\uff09"));
        lanTokenField = secretField("", draftLanToken, true);
        lanCard.addView(lanTokenField, fieldLp());

        watchForRequired(lanAddrField);
        agentContent.addView(lanCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        agentContent.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));
        agentContent.addView(body("\u586b\u5199\u5c40\u57df\u7f51\u670d\u52a1\u5730\u5740\u540e\u70b9\u51fb\u4e0b\u4e00\u6b65\u7ee7\u7eed"),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        agentContent.addView(gap(org.telegram.ox.ui.shell.OxSpace.SNUG));
        TextView back = link("\u6362\u4e00\u79cd\u63a5\u5165\u65b9\u5f0f");
        back.setOnClickListener(v -> backToAgentPicker());
        agentContent.addView(back, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    }

    /** Q2=A：敏感输入框统一禁自动填充；仅在用户开启隐私「请求系统安全键盘」时附加密码输入变体。 */
    @NonNull
    private EditText secretField(@NonNull String hint, @Nullable String value, boolean masked) {
        EditText e = field(hint, value);
        if (android.os.Build.VERSION.SDK_INT >= 26) {
            e.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        }
        applySecretMask(e, masked);
        return e;
    }

    private static void applySecretMask(@NonNull EditText e, boolean masked) {
        int sel = Math.max(0, e.getSelectionEnd());
        boolean requestSysSecure = OxMode.isSecureKeyboardEnabled();
        int type = android.text.InputType.TYPE_CLASS_TEXT
                | android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
        if (requestSysSecure) {
            type |= masked
                    ? android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD
                    : android.text.InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD;
        }
        e.setInputType(type);
        e.setTransformationMethod(masked
                ? android.text.method.PasswordTransformationMethod.getInstance()
                : null);
        if (e.getText() != null) {
            e.setSelection(Math.min(sel, e.getText().length()));
        }
    }

    /**
     * 把第 3 页（索引 3）配置写入全局 Provider 与主默认对话 Agent（ox），
     * 并将其标记为当前活跃 Agent（修复 LIVE01 三处错位，且不批量覆盖其他 Agent 专属凭据）。
     */
    private void commitAgentConfig() {
        if (selectedAgent < 0) return;
        try {
            OxAgentStore.seedBuiltInsIfNeeded();
            OxAgent a = OxAgentStore.loadAgent(ONBOARD_AGENT_ID);
            if (a == null) {
                a = new OxAgent();
                a.id = ONBOARD_AGENT_ID;
                a.name = "Ox 助手";
                a.emoji = "✨";
                a.builtIn = true;
                a.pinned = true;
            }
            boolean dirty = false;

            if (selectedAgent == 0) {
                String base = !text(apiBaseField).isEmpty() ? text(apiBaseField) : draftApiBase;
                String key = !text(apiKeyField).isEmpty() ? text(apiKeyField) : draftApiKey;
                String model = !text(apiModelField).isEmpty() ? text(apiModelField) : draftApiModel;
                if (!base.isEmpty() && !key.isEmpty()) {
                    a.providerId = draftProviderId;
                    a.baseUrl = base;
                    a.apiKey = key;
                    if (!model.isEmpty()) a.model = model;
                    a.harness = "api";
                    dirty = true;
                    OxMode.saveGlobalProvider(draftProviderId, base, key, model);
                }
            } else if (selectedAgent == 1) {
                OxMode.setContainerEnabled(true);
                a.harness = "oxlinux";
                dirty = true;
            } else if (selectedAgent == 2) {
                String addr = !text(lanAddrField).isEmpty() ? text(lanAddrField) : draftLanAddr;
                String token = !text(lanTokenField).isEmpty() ? text(lanTokenField) : draftLanToken;
                if (!addr.isEmpty()) {
                    if ("lan".equals(draftLanProtocol)) {
                        a.harness = "lan";
                        a.baseUrl = addr;
                        a.apiKey = token;
                        a.harnessEndpoint = addr;
                        a.harnessToken = token;
                        OxMode.saveGlobalProvider("custom", addr, token, a.model);
                    } else {
                        a.harness = "generic";
                        a.harnessTransport = "http";
                        a.harnessEndpoint = addr;
                        a.harnessToken = token;
                    }
                    dirty = true;
                }
            }

            if (dirty) {
                OxAgentStore.saveAgent(a);
                OxMode.setActiveAgentId(a.id);
            }
        } catch (Throwable t) {
            OxRuntime.e("OxOnboardingOx", t);
        }
    }

    /** 读输入框文字，null 和空白都返回空串。 */
    @NonNull
    private static String text(@Nullable EditText e) {
        if (e == null) return "";
        CharSequence cs = e.getText();
        return cs == null ? "" : cs.toString().trim();
    }

    /** 字段标签。 */
    @NonNull
    private TextView fieldLabel(@NonNull String text) {
        TextView t = new TextView(getContext());
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        t.setTypeface(OxFonts.regular(getContext()));
        t.setIncludeFontPadding(false);
        t.setTextColor(color("muted", 0xFF666D60));
        t.setPadding(dp(16), dp(12), dp(16), dp(6));
        return t;
    }

    /** 字段布局：左右留 16，底部留 8。 */
    @NonNull
    private LinearLayout.LayoutParams fieldLp() {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(FIELD_H));
        lp.leftMargin = dp(16);
        lp.rightMargin = dp(16);
        lp.bottomMargin = dp(8);
        return lp;
    }

    /** 文字链接。 */
    @NonNull
    private TextView link(@NonNull String text) {
        TextView t = new TextView(getContext());
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        t.setTypeface(OxFonts.medium(getContext()));
        t.setIncludeFontPadding(false);
        t.setTextColor(color("accentText", 0xFF567500));
        t.setPadding(dp(4), dp(8), dp(4), dp(8));
        t.setClickable(true);
        t.setContentDescription("链接");
        t.setFocusable(true);
        OxMotion.press(t);
        return t;
    }

    // ==================================================================
    // 第 5 页：权限配置
    // ==================================================================

    private void buildPermissionPage(@NonNull LinearLayout col) {
        col.addView(title("\u6743\u9650\u914d\u7f6e"),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.SNUG));

        // ── 第一级：等级选择 ──
        col.addView(body("\u5148\u9009\u4e00\u4e2a\u7b49\u7ea7\u3002"
                        + "\u7b49\u7ea7\u51b3\u5b9a\u4e0b\u9762\u5217\u51fa\u54ea\u4e9b\u6743\u9650\uff0c"
                        + "\u968f\u65f6\u53ef\u4ee5\u5728\u8bbe\u7f6e\u91cc\u6539\u3002"),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.SNUG));

        permLevelList = new LinearLayout(getContext());
        permLevelList.setOrientation(LinearLayout.VERTICAL);
        LinearLayout levelCard = card();
        levelCard.addView(permLevelList, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(levelCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        // ── 第二级：该等级下的清单 ──
        permSummary = body("");
        col.addView(permSummary, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.SNUG));

        permList = new LinearLayout(getContext());
        permList.setOrientation(LinearLayout.VERTICAL);
        LinearLayout permCard = card();
        permCard.addView(permList, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(permCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        // C-01 要求底部固定这句。
        col.addView(body("\u968f\u65f6\u53ef\u4ee5\u5728\u8bbe\u7f6e\u91cc\u6539\u7b49\u7ea7\u3002"),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        rebuildPermissionLevels();
        rebuildPermissions();
    }

    /**
     * C-01：重建等级选择列表。
     *
     * <p>每档一行：等级名 + 「能做什么」+ 右侧状态徽章。选中档有强调色边框。
     */
    private void rebuildPermissionLevels() {
        if (permLevelList == null) return;
        permLevelList.removeAllViews();
        String current = org.telegram.ox.OxPermissionLevel.current(getContext());
        org.telegram.ox.OxPermissionLevel.Level[] levels =
                org.telegram.ox.OxPermissionLevel.ALL;
        for (int i = 0; i < levels.length; i++) {
            if (i > 0) permLevelList.addView(divider());
            org.telegram.ox.OxPermissionLevel.Level lv = levels[i];
            boolean selected = lv.id.equals(current);
            boolean ok = org.telegram.ox.OxPermissionLevel.satisfied(getContext(), lv.id);
            // C-04：每档两行说明——「能做什么」+「需要什么前提」。
            //
            // 原来只有 lv.can，用户不知道开这一档要做什么准备
            // （无障碍要去系统设置开、无线调试要配对、Root 要 Magisk）。
            String sub = lv.can + "\n" + lv.requires;
            permLevelList.addView(row(lv.label, sub,
                    ok ? "\u5df2\u6ee1\u8db3" : "\u672a\u6ee1\u8db3", ok,
                    () -> {
                        org.telegram.ox.OxPermissionLevel.set(getContext(), lv.id);
                        rebuildPermissionLevels();
                        rebuildPermissions();
                    }), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }
    }

    /**
     * 重建权限列表。
     *
     * <p>S01：每一项显示真实状态（已允许 / 未允许 / 已拒绝需去设置 /
     * 此系统不支持），摘要显示「已授权 N / 可申请 M」。
     *
     * <p>原来六项全是写死的 checked=false，摘要写「当前权限级别：6」——
     * 那是数组长度，不是任何权限状态。
     */
    /**
     * C-03：带勾选框的权限行。
     *
     * <p>照 DSH Go 的「勾选多个能力 → 一次性请求全部」：左侧勾选框只负责
     * 选中，点右侧文字区才触发单项授权。两者互不干扰。
     */
    @NonNull
    private LinearLayout permRow(@NonNull String permission,
                                 @NonNull String label,
                                 @Nullable String note,
                                 @NonNull String badge,
                                 boolean granted) {
        int fg = color("foreground", 0xFF0A251F);
        int muted = color("muted", 0xFF666D60);
        int accent = color("accent", 0xFFC8EF6A);
        int accentOn = color("accentOn", 0xFF141210);

        LinearLayout r = new LinearLayout(getContext());
        r.setOrientation(LinearLayout.HORIZONTAL);
        r.setGravity(Gravity.CENTER_VERTICAL);
        r.setPadding(dp(ROW_PAD_H), dp(ROW_PAD_V), dp(ROW_PAD_H), dp(ROW_PAD_V));
        r.setMinimumHeight(dp(ROW_H));

        // 左侧勾选框：已授权的不给勾（没意义）。
        if (!granted) {
            OxCheckView box = new OxCheckView(getContext());
            box.setChecked(permChecked.contains(permission), false);
            box.setClickable(false);
            box.setFocusable(false);
            LinearLayout.LayoutParams bLp = new LinearLayout.LayoutParams(dp(24), dp(24));
            bLp.rightMargin = dp(12);
            r.addView(box, bLp);
            // 点勾选框区域切换选中。
            box.setOnClickListener(v -> {});
            r.setTag("permRow:" + permission);
            r.setOnClickListener(v -> {
                if (permChecked.contains(permission)) permChecked.remove(permission);
                else permChecked.add(permission);
                box.setChecked(permChecked.contains(permission), true);
                updatePermBatchButton();
            });
        } else {
            // 已授权：留占位保持对齐。
            View spacer = new View(getContext());
            LinearLayout.LayoutParams sLp = new LinearLayout.LayoutParams(dp(24), dp(24));
            sLp.rightMargin = dp(12);
            r.addView(spacer, sLp);
        }

        // 文字区：能力名 + 权限说明
        LinearLayout textCol = new LinearLayout(getContext());
        textCol.setOrientation(LinearLayout.VERTICAL);
        TextView name = new TextView(getContext());
        name.setText(label);
        name.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f);
        name.setTypeface(OxFonts.medium(getContext()));
        name.setTextColor(fg);
        name.setIncludeFontPadding(false);
        textCol.addView(name);
        if (note != null && !note.isEmpty()) {
            TextView sub = new TextView(getContext());
            sub.setText(note);
            sub.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
            sub.setTextColor(muted);
            sub.setIncludeFontPadding(false);
            LinearLayout.LayoutParams nLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            nLp.topMargin = dp(4);
            textCol.addView(sub, nLp);
        }
        r.addView(textCol, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 右侧状态徽章
        TextView badgeView = new TextView(getContext());
        badgeView.setText(badge);
        badgeView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        badgeView.setTypeface(OxFonts.medium(getContext()));
        badgeView.setIncludeFontPadding(false);
        badgeView.setTextColor(granted ? accentOn : muted);
        badgeView.setPadding(dp(10), dp(4), dp(10), dp(4));
        GradientDrawable bd = new GradientDrawable();
        bd.setCornerRadius(dp(999));
        bd.setColor(granted ? accent : 0x00000000);
        if (!granted) bd.setStroke(dp(1), muted);
        badgeView.setBackground(bd);
        r.addView(badgeView, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        return r;
    }

    /** C-03：刷新底部「授权选中项 (N)」按钮。 */
    private void updatePermBatchButton() {
        if (permBatchBtn == null) return;
        int n = permChecked.size();
        if (n == 0) {
            permBatchBtn.setVisibility(View.GONE);
        } else {
            permBatchBtn.setVisibility(View.VISIBLE);
            permBatchBtn.setText("\u6388\u6743\u9009\u4e2d\u9879\uff08" + n + "\uff09");
        }
    }

    /**
     * C-03：批量授权。
     *
     * <p>Android 一次只能弹一个权限框，所以按顺序串行请求——但用户只点一次。
     * 已授权 / 不适用的项直接跳过。
     */
    private void requestBatchPermissions() {
        if (!(getContext() instanceof Activity)) return;
        Activity act = (Activity) getContext();
        java.util.List<String> pending = new java.util.ArrayList<>();
        for (String perm : permChecked) {
            org.telegram.ox.OxPermissions.Item target = null;
            for (org.telegram.ox.OxPermissions.Item it : org.telegram.ox.OxPermissions.items()) {
                if (it.permission.equals(perm)) { target = it; break; }
            }
            if (target == null) continue;
            org.telegram.ox.OxPermissions.State st =
                    org.telegram.ox.OxPermissions.state(act, target, act);
            if (st == org.telegram.ox.OxPermissions.State.GRANTED) continue;
            if (st == org.telegram.ox.OxPermissions.State.NOT_APPLICABLE) continue;
            org.telegram.ox.OxPermissions.markAsked(act, perm);
            pending.add(perm);
        }
        if (pending.isEmpty()) {
            toast("\u9009\u4e2d\u7684\u90fd\u5df2\u6388\u6743\u6216\u4e0d\u9002\u7528\u3002");
            permChecked.clear();
            updatePermBatchButton();
            rebuildPermissions();
            return;
        }
        act.requestPermissions(pending.toArray(new String[0]), REQ_PERMISSION);
    }

    private void rebuildPermissions() {
        if (permList == null) return;
        permList.removeAllViews();

        Activity act = getContext() instanceof Activity ? (Activity) getContext() : null;

        // C-01：清单按当前等级过滤。
        //
        // 原来这里直接 OxPermissions.items() 全给——不管用户选了什么等级，
        // 9 项全列出来。现在只列当前等级包含的那几项。
        String levelId = org.telegram.ox.OxPermissionLevel.current(getContext());
        org.telegram.ox.OxPermissionLevel.Level level =
                org.telegram.ox.OxPermissionLevel.byId(levelId);
        java.util.List<org.telegram.ox.OxPermissions.Item> filtered =
                org.telegram.ox.OxPermissionLevel.itemsFor(getContext(), levelId);
        org.telegram.ox.OxPermissions.Item[] items =
                filtered.toArray(new org.telegram.ox.OxPermissions.Item[0]);

        // 摘要：等级名 + 已授权 N / 共 M
        if (permSummary != null && level != null) {
            int granted = 0;
            for (org.telegram.ox.OxPermissions.Item it : items) {
                if (org.telegram.ox.OxPermissions.state(getContext(), it, act)
                        == org.telegram.ox.OxPermissions.State.GRANTED) granted++;
            }
            permSummary.setText(level.label + " \u00b7 \u5df2\u6388\u6743 "
                    + granted + " / " + items.length);
        }

        for (int i = 0; i < items.length; i++) {
            if (i > 0) permList.addView(divider());
            org.telegram.ox.OxPermissions.Item item = items[i];
            org.telegram.ox.OxPermissions.State st =
                    org.telegram.ox.OxPermissions.state(getContext(), item, act);
            boolean granted = st == org.telegram.ox.OxPermissions.State.GRANTED;
            final String perm = item.permission;
            // C-03：换成带勾选框的行。点勾选框=选中批量，点文字区=单项授权。
            LinearLayout pr = permRow(perm, item.label, item.note,
                    org.telegram.ox.OxPermissions.label(st), granted);
            // 文字区单独挂单项授权（勾选框区域已占用整行点击）。
            if (!granted) {
                // 整行点击已用于切换选中，单项授权挪到状态徽章上。
                View badge = pr.getChildAt(pr.getChildCount() - 1);
                if (badge != null) {
                    badge.setClickable(true);
                    badge.setFocusable(true);
                    badge.setContentDescription("\u6388\u6743 " + item.label);
                    badge.setOnClickListener(v -> onPermissionTapped(perm));
                }
            }
            permList.addView(pr, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        // C-03：底部「授权选中项 (N)」按钮。
        permBatchBtn = new TextView(getContext());
        permBatchBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        permBatchBtn.setTypeface(OxFonts.medium(getContext()));
        permBatchBtn.setIncludeFontPadding(false);
        permBatchBtn.setGravity(Gravity.CENTER);
        permBatchBtn.setPadding(dp(16), dp(11), dp(16), dp(11));
        permBatchBtn.setClickable(true);
        permBatchBtn.setFocusable(true);
        GradientDrawable bd = new GradientDrawable();
        bd.setCornerRadius(dp(999));
        bd.setColor(color("accent", 0xFFC8EF6A));
        permBatchBtn.setBackground(bd);
        permBatchBtn.setTextColor(color("accentOn", 0xFF141210));
        permBatchBtn.setOnClickListener(v -> requestBatchPermissions());
        LinearLayout.LayoutParams bbLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        bbLp.topMargin = dp(12);
        permList.addView(permBatchBtn, bbLp);
        updatePermBatchButton();

        // 非运行时权限的入口单独放：它们走系统设置，不在 requestPermissions 范围。
        permList.addView(divider());
        permList.addView(row("无障碍服务",
                "读屏幕上的按钮位置",
                org.telegram.ox.OxAccessibility.granted(getContext()) ? "已开启" : "未开启",
                org.telegram.ox.OxAccessibility.granted(getContext()),
                () -> {
                    if (!org.telegram.ox.OxAccessibility.openSettings(getContext())) {
                        toast("这台设备没有可用的无障碍设置页。");
                    }
                }), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 特权等级：设备管理员与 Root（S04）。
        // 这两项不是运行时权限，走各自的系统流程，单独列。
        permList.addView(divider());
        boolean adminOn = org.telegram.ox.OxPrivilege.isDeviceAdmin(getContext());
        boolean adminOk = org.telegram.ox.OxPrivilege.deviceAdminAvailable(getContext());
        permList.addView(row("设备管理员",
                "锁屏、清数据等高级操作",
                adminOn ? "已激活" : (adminOk ? "未激活" : "此设备不支持"),
                adminOn,
                () -> onDeviceAdminTapped()), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        permList.addView(divider());
        boolean rootOn = org.telegram.ox.OxPrivilege.hasRoot();
        permList.addView(row("Root",
                "系统级操作，需自行刷入",
                rootOn ? "可用" : "不可用",
                rootOn,
                () -> onRootTapped()), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // ADB 级：两条并列路径（S03）。各自显示真实状态，不分主次。
        permList.addView(divider());
        org.telegram.ox.OxAdbLevel.Wireless w =
                org.telegram.ox.OxAdbLevel.wireless(getContext());
        permList.addView(row("应用内无线调试",
                org.telegram.ox.OxWirelessPairing.note(getContext()),
                org.telegram.ox.OxAdbLevel.label(w), w == org.telegram.ox.OxAdbLevel.Wireless.CONNECTED,
                () -> onWirelessTapped()), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // C-02：配对成功后显示「已连接 · 设备名」，不要只显示一个勾。
        if (w == org.telegram.ox.OxAdbLevel.Wireless.CONNECTED
                || w == org.telegram.ox.OxAdbLevel.Wireless.PAIRED) {
            String target = org.telegram.ox.OxWirelessPairing.lastTarget(getContext());
            if (target != null && !target.isEmpty()) {
                permList.addView(divider());
                permList.addView(row("已连接",
                        "\u5f53\u524d\u76ee\u6807 " + target,
                        w == org.telegram.ox.OxAdbLevel.Wireless.CONNECTED
                                ? "\u8fde\u63a5\u4e2d" : "\u5df2\u914d\u5bf9",
                        w == org.telegram.ox.OxAdbLevel.Wireless.CONNECTED,
                        () -> onWirelessTapped()), new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            }
        }

        permList.addView(divider());
        // Shizuku 用三维核对（S05）：声明 / 可见 / 可用分开报，
        // 不再只按「装没装」一个假设下结论。
        org.telegram.ox.OxThirdParty.Probe shizuku =
                org.telegram.ox.OxThirdParty.probeShizuku(getContext());
        permList.addView(row("Shizuku",
                shizuku.note,
                shizuku.state(), shizuku.ok(),
                () -> onShizukuTapped()), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // C-02 第三条兜底：USB + adb tcpip 5555。前两条都不可用时给这条。
        //
        // 为什么需要它：应用内配对要 Android 11+ 且用户会点开发者选项；
        // Shizuku 要装第三方 app。两条都走不通时，用户手上还有电脑和
        // USB 线——`adb tcpip 5555` 之后无线调试就能连上，这是最后一条路。
        boolean needFallback = w != org.telegram.ox.OxAdbLevel.Wireless.CONNECTED
                && !shizuku.usable;
        if (needFallback) {
            permList.addView(divider());
            permList.addView(row("USB \u515c\u5e95",
                    "\u9700\u8981\u7535\u8111\u548c\u6570\u636e\u7ebf",
                    "\u5907\u9009", false,
                    () -> onUsbFallbackTapped()), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        // 「打开应用」能力：不查权限，直接发一次 launcher 查询看能列出多少。
        permList.addView(divider());
        String appList = org.telegram.ox.OxThirdParty.probeAppList(getContext());
        permList.addView(row("打开应用",
                appList,
                appList.startsWith("能看到") ? "可用" : "受限",
                appList.startsWith("能看到"),
                () -> org.telegram.ox.ui.component.OxDialog.alert(
                        (Activity) getContext(), "打开应用",
                        appList + "\n\n这个能力靠清单里的 queries 声明，"
                                + "不靠「获取应用列表」权限。\n\n"
                                + "工具 builtin_app_open 按 launcher 图标查应用，"
                                + "只能看到声明过的那些。")), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (permSummary != null) {
            int granted = org.telegram.ox.OxPermissions.grantedCount(getContext(), act);
            int applicable = org.telegram.ox.OxPermissions.applicableCount(getContext());
            String lvl = org.telegram.ox.OxPrivilege.label(
                    org.telegram.ox.OxPrivilege.level(getContext()));
            permSummary.setText("已授权 " + granted + " / 可申请 " + applicable
                    + " · 特权等级：" + lvl + "。点条目查看或申请。");
        }
    }

    /**
     * 点无线调试。
     *
     * <p>两条路：系统没开就引导去开发者选项；开了就说明配对怎么走。
     * 配对码的输入在终端页的配对视图里，这里只做状态与引导。
     */
    private void onWirelessTapped() {
        if (!(getContext() instanceof Activity)) return;
        Activity act = (Activity) getContext();
        org.telegram.ox.OxAdbLevel.Wireless w =
                org.telegram.ox.OxAdbLevel.wireless(act);
        if (w == org.telegram.ox.OxAdbLevel.Wireless.UNSUPPORTED) {
            toast("无线调试需要 Android 11 或更高版本。");
            return;
        }
        if (w == org.telegram.ox.OxAdbLevel.Wireless.OFF) {
            if (!org.telegram.ox.OxAdbLevel.openWirelessDebugging(act)) {
                toast("打不开开发者选项。请手动打开：系统设置 › 开发者选项 › 无线调试");
            }
            return;
        }
        org.telegram.ox.ui.component.OxDialog.alert(act, "应用内无线调试",
                org.telegram.ox.OxWirelessPairing.note(act)
                        + "\n\n配对码输入在终端页的「无线调试配对」里。");
    }

    /** 点 Shizuku：已装就打开它，没装就说明去哪装。 */
    /**
     * C-02 第三条兜底：USB + {@code adb tcpip 5555}。
     *
     * <p>前两条路径都不可用时给这条。用户手上有电脑和 USB 线就能走通：
     * 插上 USB → 电脑跑 {@code adb tcpip 5555} → 拔线 → 无线调试就能连。
     *
     * <p>这里只给步骤说明，不自动执行——{@code adb tcpip} 必须在电脑上跑，
     * app 内做不到。写清每一步，用户照着做就行。
     */
    private void onUsbFallbackTapped() {
        if (!(getContext() instanceof Activity)) return;
        Activity act = (Activity) getContext();
        org.telegram.ox.ui.component.OxDialog.alert(act, "USB \u515c\u5e95",
                "\u524d\u4e24\u6761\u8def\u90fd\u8d70\u4e0d\u901a\u65f6\uff0c"
                        + "\u7528\u7535\u8111\u548c\u6570\u636e\u7ebf\u3002\n\n"
                        + "1. \u624b\u673a\u7528 USB \u8fde\u7535\u8111\uff0c"
                        + "\u5f00\u542f\u300cUSB \u8c03\u8bd5\u300d\n"
                        + "2. \u7535\u8111\u4e0a\u8dd1\uff1aadb tcpip 5555\n"
                        + "3. \u62d4\u6389\u6570\u636e\u7ebf\uff0c"
                        + "\u56de\u5230\u8fd9\u91cc\u70b9\u300c\u5e94\u7528\u5185"
                        + "\u65e0\u7ebf\u8c03\u8bd5\u300d\u8f93\u5165\u914d\u5bf9\u7801\n\n"
                        + "\u7b2c 2 \u6b65\u5fc5\u987b\u5728\u7535\u8111\u4e0a\u505a\uff0c"
                        + "app \u5185\u65e0\u6cd5\u4ee3\u66ff\u3002");
    }

    private void onShizukuTapped() {
        if (!(getContext() instanceof Activity)) return;
        Activity act = (Activity) getContext();
        org.telegram.ox.OxAdbLevel.Shizuku sh = org.telegram.ox.OxAdbLevel.shizuku(act);
        if (sh == org.telegram.ox.OxAdbLevel.Shizuku.NOT_INSTALLED) {
            org.telegram.ox.ui.component.OxDialog.alert(act, "Shizuku 未安装",
                    "Shizuku 是一个独立的开源应用，需要你从应用商店或它的"
                            + "官网安装。装好并启动服务后，在 Shizuku 里授权本应用。\n\n"
                            + "不想装也可以用上面那条「应用内无线调试」。");
            return;
        }
        if (!org.telegram.ox.OxAdbLevel.openShizuku(act)) {
            toast("打不开 Shizuku。");
        }
    }

    /**
     * 点设备管理员。
     *
     * <p>未激活就发起系统授权；已激活说明怎么关；设备不支持就说清原因。
     * 跳转不等于激活——回来时 onResume 会重建，状态重新查。
     */
    private void onDeviceAdminTapped() {
        if (!(getContext() instanceof Activity)) return;
        Activity act = (Activity) getContext();
        if (org.telegram.ox.OxPrivilege.isDeviceAdmin(act)) {
            org.telegram.ox.ui.component.OxDialog.confirm(act, "设备管理员",
                    "已激活。\n\n要关闭请到系统设置里操作——"
                            + "应用内不能替用户撤销系统级授权。",
                    "去系统设置", () -> {
                        if (!org.telegram.ox.OxPrivilege.openDeviceAdminSettings(act)) {
                            toast("打不开设备管理设置页。");
                        }
                    });
            return;
        }
        if (!org.telegram.ox.OxPrivilege.deviceAdminAvailable(act)) {
            toast("这台设备不支持设备管理员（可能被定制 ROM 或工作资料禁用）。");
            return;
        }
        if (!org.telegram.ox.OxPrivilege.requestDeviceAdmin(act, REQ_DEVICE_ADMIN)) {
            toast("发起设备管理员授权失败：系统没有可用的授权页面。");
        }
    }

    /**
     * 点 Root。
     *
     * <p>Root 不能由应用发起——它是用户在系统层面刷的。这里只如实说明
     * 为什么没有（S04 要求失败原因可见）。
     */
    private void onRootTapped() {
        if (!(getContext() instanceof Activity)) return;
        Activity act = (Activity) getContext();
        if (org.telegram.ox.OxPrivilege.hasRoot()) {
            toast("Root 可用。");
            return;
        }
        org.telegram.ox.ui.component.OxDialog.alert(act, "Root 不可用",
                org.telegram.ox.OxPrivilege.rootReason()
                        + "\n\nRoot 需要你自己在系统层面刷入，应用无法代为申请。");
    }

    /**
     * 点一项权限。
     *
     * <p>按状态分流：已授权就说明怎么关；被永久拒绝只能去设置页；
     * 其余发起真实申请。
     */
    private void onPermissionTapped(@NonNull String permission) {
        if (!(getContext() instanceof Activity)) return;
        Activity act = (Activity) getContext();
        org.telegram.ox.OxPermissions.Item target = null;
        for (org.telegram.ox.OxPermissions.Item it : org.telegram.ox.OxPermissions.items()) {
            if (it.permission.equals(permission)) {
                target = it;
                break;
            }
        }
        if (target == null) return;
        org.telegram.ox.OxPermissions.State st =
                org.telegram.ox.OxPermissions.state(act, target, act);
        switch (st) {
            case GRANTED:
                toast("已授权。要关闭请到系统设置里操作。");
                return;
            case NOT_APPLICABLE:
                toast("这个系统版本没有这项权限，或应用没有声明它。");
                return;
            case PERMANENTLY_DENIED:
                // 系统不会再弹窗，只能去应用详情页手动开。
                org.telegram.ox.ui.component.OxDialog.confirm(act, target.label,
                        "这项权限已被拒绝且系统不再询问。\n\n"
                                + "要到应用设置里手动打开吗？",
                        "去设置", () -> {
                            if (!org.telegram.ox.OxPermissions.openAppSettings(act)) {
                                toast("打不开应用设置页。");
                            }
                        });
                return;
            case DENIED:
            default:
                // 记一笔「申请过」，下次才能区分「拒绝」与「永久拒绝」。
                org.telegram.ox.OxPermissions.markAsked(act, permission);
                act.requestPermissions(new String[]{permission}, REQ_PERMISSION);
                return;
        }
    }

    /**
     * 权限申请结果。
     *
     * <p>原来整个 App 没有这个方法——申请发出去了，结果从未被接收。
     * 这里收到就重建列表，状态立刻反映真实结果。
     */
    void onPermissionResult() {
        // R04：把每项权限的真实结果记下来，事后可回看。
        if (getContext() instanceof Activity) {
            Activity act = (Activity) getContext();
            for (org.telegram.ox.OxPermissions.Item item
                    : org.telegram.ox.OxPermissions.items()) {
                org.telegram.ox.OxPermissions.State st =
                        org.telegram.ox.OxPermissions.state(act, item, act);
                org.telegram.ox.OxPlanLog.append(act,
                        org.telegram.ox.OxPlanLog.Kind.PERMISSION,
                        item.label,
                        org.telegram.ox.OxPermissions.label(st),
                        "");
            }
        }
        rebuildPermissions();
    }

    // ==================================================================
    // 第 6 页：OxLinux 容器环境
    // ==================================================================

    private void buildContainerPage(@NonNull LinearLayout col) {
        col.addView(title("\u914d\u7f6e OxLinux"),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        // 状态卡
        LinearLayout statusCard = card();
        LinearLayout statusRow = new LinearLayout(getContext());
        statusRow.setOrientation(LinearLayout.VERTICAL);
        statusRow.setPadding(dp(16), dp(16), dp(16), dp(16));

        containerStatusTitle = new TextView(getContext());
        containerStatusTitle.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f);
        containerStatusTitle.setTypeface(OxFonts.medium(getContext()));
        containerStatusTitle.setIncludeFontPadding(false);
        statusRow.addView(containerStatusTitle, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        containerStatusSub = new TextView(getContext());
        containerStatusSub.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        containerStatusSub.setTypeface(OxFonts.regular(getContext()));
        containerStatusSub.setIncludeFontPadding(false);
        containerStatusSub.setLineSpacing(0, 1.5f);
        LinearLayout.LayoutParams subLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        subLp.topMargin = dp(4);
        statusRow.addView(containerStatusSub, subLp);

        statusCard.addView(statusRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(statusCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        // 镜像源
        LinearLayout configCard = card();
        configCard.addView(row("\u955c\u50cf\u6e90", null, mirrorName(), null,
                () -> pickMirror()), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        configCard.addView(divider());
        configCard.addView(row("\u7cfb\u7edf\u7248\u672c", null,
                OxMode.getContainerVersion(), null,
                () -> pickVersion()), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(configCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        // 组件
        col.addView(groupTitle("\u52fe\u9009\u8981\u5b89\u88c5\u7684\u7ec4\u4ef6"),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        LinearLayout compCard = card();
        String[][] comps = {
                {"nodejs", "Node.js"},
                {"python3", "Python 3"},
                {"git", "Git"},
                {"curl", "curl"},
                {"tools", "\u547d\u4ee4\u884c\u5de5\u5177"},
        };
        for (int i = 0; i < comps.length; i++) {
            if (i > 0) compCard.addView(divider());
            final String key = comps[i][0];
            compCard.addView(row(comps[i][1], null, null, componentOn(key),
                    () -> {
                        setComponent(key, !componentOn(key));
                        goTo(6, false);
                    }), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }
        col.addView(compCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        // 安装入口（R03）：现在装 / 稍后到设置装。
        //
        // 原来这一页只有状态、镜像源、版本、组件勾选，没有任何安装入口——
        // 用户勾完组件不知道下一步做什么，状态文案还写着「回到第 5 步」，
        // 而第 5 步根本没有安装动作。
        col.addView(groupTitle("安装"), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        LinearLayout installCard = card();
        installCard.addView(row("现在安装", "下载并解包，约 30 MB", null, null,
                () -> installNow()), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        installCard.addView(divider());
        installCard.addView(row("稍后到设置安装", "设置 › 终端 › 安装 OxLinux 容器", null, null,
                () -> skipInstall()), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(installCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        updateContainerStatus();
    }

    /**
     * 现在安装容器。
     *
     * <p>跟设置页走同一个入口 {@code OxContainerManager.ensureInstalled()}，
     * 不另写一套——两条路径必须是同一件事，否则装出来的东西可能不一样。
     */
    private void installNow() {
        if (!(getContext() instanceof Activity)) return;
        Activity act = (Activity) getContext();
        if (org.telegram.ox.OxContainerManager.getState()
                == org.telegram.ox.OxContainerManager.STATE_INSTALLING) {
            OxDialog.toast(act, "正在安装，请稍候");
            return;
        }
        if (org.telegram.ox.OxContainerManager.isRootfsReady()) {
            OxDialog.toast(act, "容器已经装好了");
            updateContainerStatus();
            return;
        }
        OxMode.setContainerEnabled(true);
        final Runnable closer = OxDialog.progress(act, "正在安装容器…（约 30 MB）");
        org.telegram.ox.OxRuntime.io().execute(() -> {
            String message;
            try {
                String r = org.telegram.ox.OxContainerManager.ensureInstalled();
                message = "ready".equals(r)
                        ? "安装完成。\n\n" + org.telegram.ox.OxContainerManager.rootfsDiagnostics()
                        : "安装失败：" + r;
            } catch (Throwable t) {
                message = "安装失败：" + (t.getMessage() == null
                        ? t.getClass().getSimpleName() : t.getMessage());
            }
            final String text = message;
            org.telegram.ox.OxRuntime.runOnUi(() -> {
                closer.run();
                if (act.isFinishing() || act.isDestroyed()) return;
                OxDialog.alert(act, "OxLinux 容器", text);
                updateContainerStatus();
            });
        });
    }

    /**
     * 稍后到设置安装。
     *
     * <p>不假装装过：只记下「用户选择稍后」，并在状态里写清去哪装。
     * 容器保持未启用，用户到设置里点安装时才真正开始。
     */
    private void skipInstall() {
        if (!(getContext() instanceof Activity)) return;
        Activity act = (Activity) getContext();
        OxMode.setContainerEnabled(false);
        OxDialog.toast(act, "已跳过。随时可在 设置 › 终端 里安装。");
        updateContainerStatus();
    }

    /** 刷新容器状态。 */
    private void updateContainerStatus() {
        if (containerStatusTitle == null) return;
        boolean on = OxMode.isContainerEnabled();
        containerStatusTitle.setText(on
                ? "OxLinux \u5bb9\u5668\u5df2\u542f\u7528"
                : "OxLinux \u5bb9\u5668\u672a\u542f\u7528");
        containerStatusTitle.setTextColor(on
                ? color("foreground", 0xFF0A251F)
                : color("muted", 0xFF666D60));
        if (containerStatusSub != null) {
            // 状态文案指向真实存在的操作。
            // 原来写「回到第 5 步选择…以启用」，但第 5 步没有安装动作，
            // 用户照着做只会迷路（R03）。
            containerStatusSub.setText(on
                    ? "\u5df2\u5b89\u88c5\u5e76\u542f\u7528\uff0c\u53ef\u4ee5\u5728\u8bbe\u7f6e\u91cc\u5173\u95ed"
                    : "\u70b9\u4e0a\u9762\u7684\u300c\u73b0\u5728\u5b89\u88c5\u300d\u5f00\u59cb\uff0c"
                        + "\u6216\u7a0d\u540e\u5230 \u8bbe\u7f6e \u203a \u7ec8\u7aef \u91cc\u5b89\u88c5");
            containerStatusSub.setTextColor(color("muted", 0xFF666D60));
        }
    }

    /** 镜像源名。 */
    @NonNull
    private String mirrorName() {
        switch (OxMode.getContainerMirror()) {
            case "tuna": return "\u6e05\u534e TUNA";
            case "ustc": return "\u4e2d\u79d1\u5927 USTC";
            case "aliyun": return "\u963f\u91cc\u4e91";
            default: return "Ubuntu \u5b98\u65b9";
        }
    }

    /** 选镜像源。 */
    private void pickMirror() {
        if (!(getContext() instanceof Activity)) return;
        String[] labels = {"Ubuntu \u5b98\u65b9", "\u6e05\u534e TUNA",
                "\u4e2d\u79d1\u5927 USTC", "\u963f\u91cc\u4e91"};
        OxDialog.sheet((Activity) getContext(), "\u955c\u50cf\u6e90",
                toItems(labels, -1), which -> {
                    OxMode.setContainerMirror(
                            new String[]{"official", "tuna", "ustc", "aliyun"}[which]);
                    goTo(6, false);
                });
    }

    /** 选系统版本。 */
    private void pickVersion() {
        if (!(getContext() instanceof Activity)) return;
        String[] labels = {"Ubuntu 22.04 LTS", "Ubuntu 24.04 LTS"};
        OxDialog.sheet((Activity) getContext(), "\u7cfb\u7edf\u7248\u672c",
                toItems(labels, -1), which -> {
                    OxMode.setContainerVersion(which == 0 ? "22.04" : "24.04");
                    goTo(6, false);
                });
    }

    /** 字符串数组转菜单项。 */
    @NonNull
    private OxDialog.Item[] toItems(@NonNull String[] labels, int selected) {
        OxDialog.Item[] items = new OxDialog.Item[labels.length];
        for (int i = 0; i < labels.length; i++) {
            items[i] = new OxDialog.Item(labels[i], false, i == selected);
        }
        return items;
    }

    /** 组件是否勾选。 */
    private boolean componentOn(@NonNull String key) {
        return OxMode.isComponentOn(key);
    }

    /** 设置组件。 */
    private void setComponent(@NonNull String key, boolean on) {
        OxMode.setComponentOn(key, on);
    }
}
