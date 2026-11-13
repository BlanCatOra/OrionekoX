package org.telegram.ox.ui.terminal;

import org.telegram.ox.terminalnative.TerminalPty;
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
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 终端页。按设计稿 D1 定稿 6-1。
 *
 * <p>深色主题，自上而下：状态栏 / 标签栏 40dp / 状态条 26dp / 输出区 / 键盘 83dp / 手势条。
 * 标签栏右侧是加号和齿轮，没有底部标签页。
 */
public class OxTerminalView extends FrameLayout {

    // ---------- 规格（dp / sp）----------

    /** 状态栏高度。系统绘制。 */
    private static final float STATUS_BAR_H = 48f;
    /** 手势条高度。 */
    private static final float GESTURE_BAR_H = 24f;

    /** 标签栏高度。设计稿 40dp。 */
    private static final float TABBAR_H = 44f;
    /** 标签栏左右内边距。 */
    private static final float TABBAR_PAD_H = 4f;
    /** 标签字号。 */
    private static final float TAB_SP = 12f;
    /** 标签左右内边距。 */
    private static final float TAB_PAD_H = 8f;
    /** 标签下划线高度。 */
    private static final float TAB_UNDERLINE_H = 2f;

    /** 加号按钮尺寸。 */
    private static final float PLUS_W = 44f;
    /** 加号按钮高度。 */
    private static final float PLUS_H = 44f;
    /** 加号按钮圆角。 */
    private static final float PLUS_RADIUS = 6f;
    /** 齿轮按钮宽度。 */
    private static final float GEAR_W = 44f;
    /** 齿轮按钮高度。 */
    private static final float GEAR_H = 44f;
    /** 齿轮按钮圆角。 */
    private static final float GEAR_RADIUS = 6f;
    /** 加号和齿轮之间的间距。 */
    private static final float BTN_GAP = 0f;

    /** 状态条高度。 */
    private static final float STATUS_ROW_H = 22f;
    /** 状态条左右内边距。 */
    private static final float STATUS_ROW_PAD_H = 21f;
    /** 状态圆点尺寸。 */
    private static final float DOT = 4f;
    /** 圆点到文字的间距。 */
    private static final float DOT_GAP = 7f;
    /** 状态文字字号。 */
    private static final float STATUS_SP = 11f;

    /** 输出区左右内边距。 */
    private static final float OUT_PAD_H = 20f;
    /** 输出区顶部内边距。 */
    private static final float OUT_PAD_TOP = 30f;
    /** 输出行高。 */
    private static final float OUT_LINE_H = 25.9f;
    /** 输出字号。 */
    /** 输出字号下限，避免用户设得过小看不清。 */
    private static final float OUT_SP_MIN = 9f;

    /**
     * 当前输出字号。
     *
     * <p>原来写死 14sp，设置页里的「字号」只改了 OxTerminalScreen 的
     * 画布，文本视图这条路完全不受影响——用户改了字号看不到变化。
     * 现在统一读 {@code OxMode.getTermFontSize()}，并夹到合理范围。
     */
    private float outSp() {
        int configured = org.telegram.ox.OxMode.getTermFontSize();
        return Math.max(OUT_SP_MIN, Math.min(28f, configured));
    }

    /** 键盘区高度。 */
    private static final float KEYPAD_H = 104f;
    /** 键盘左右内边距。 */
    private static final float KEYPAD_PAD_H = 8f;
    /** 每行高度。设计稿按键 32dp。 */
    private static final float KEY_ROW_H = 44f;
    /** 键盘顶部内边距。 */
    private static final float KEYPAD_PAD_TOP = 8f;
    /** 键盘底部内边距。 */
    private static final float KEYPAD_PAD_BOTTOM = 8f;
    /** 两行之间的间距。 */
    private static final float KEY_ROW_GAP = 0f;
    /** 按键高度。 */
    private static final float KEY_H = 44f;
    /** 按键圆角。 */
    private static final float KEY_RADIUS = 14f;
    /** 按键之间的间距。 */
    private static final float KEY_GAP = 3f;
    /** 第一行按键字号。 */
    private static final float KEY_SP_1 = 12f;
    /** 第二行按键字号。 */
    private static final float KEY_SP_2 = 12f;

    /** 第一行按键。 */
    @NonNull
    private static final String[] ROW1 = {"ESC", "TAB", "\u2191", "\u2193", "\u2190", "\u2192"};
    /** 第二行按键。 */
    @NonNull
    private static final String[] ROW2 = {
            "\u2318C", "\u2318D", "\u2318Z", "\u7c98\u8d34", "\u5bc6\u7801", "\u2328"};

    /**
     * 第二行里哪几个是功能键，对应 {@link OnAction} 的常量。
     *
     * <p>-1 表示普通键（往终端发字符）。
     */
    private static final int[] ROW2_ACTION = {
            -1, -1, -1, OnAction.PASTE, OnAction.PASSWORD, OnAction.KEYBOARD};

    // 标签名来自 TerminalEngine 的会话，不再写死。

    /** 返回回调。 */
    public interface OnBack {
        void onBack();
    }

    /**
     * 功能键回调。
     *
     * <p>粘贴 / 密码 / 键盘这三个键不是往终端发字符，是触发本机行为，
     * 不能走 {@link OnKey}（那会把键名当命令打出去）。
     */
    public interface OnAction {
        /** 粘贴剪贴板内容到输入框。 */
        int PASTE = 0;
        /** 切换密码输入模式（输入框显示为圆点）。 */
        int PASSWORD = 1;
        /** 唤起或收起软键盘。 */
        int KEYBOARD = 2;

        void onAction(int action);
    }

    @Nullable private OnAction onAction;

    public void setOnAction(@Nullable OnAction l) {
        this.onAction = l;
    }

    /** 按键回调。 */
    public interface OnKey {
        void onKey(@NonNull String key);
    }

    @Nullable private OnBack onBack;
    @Nullable private OnKey onKey;

    /** 命令输入框。 */
    @Nullable private android.widget.EditText inputField;

    /** 实时回显行。输入框内容变化时更新它。 */
    @Nullable private TextView echoLine;
    @Nullable private TextView transcript;
    public interface OnSelectTab { void onSelectTab(int index); }
    private OnSelectTab onSelectTab;
    public void setOnSelectTab(OnSelectTab listener) { onSelectTab = listener; }

    /** 提交回调。参数是整行命令。 */
    public interface OnSubmit {
        void onSubmit(@NonNull String command);
    }

    /** 新建标签。 */
    public interface OnNewTab {
        void onNewTab();
    }

    /** 长按标签要重命名。 */
    public interface OnRenameTab {
        void onRenameTab(int index, @NonNull String currentName);
    }

    /** 点齿轮。 */
    public interface OnSettings {
        void onSettings();
    }

    @Nullable private OnNewTab onNewTab;
    @Nullable private OnRenameTab onRenameTab;
    @Nullable private OnSettings onSettings;

    public void setOnNewTab(@Nullable OnNewTab l) {
        this.onNewTab = l;
    }

    public void setOnRenameTab(@Nullable OnRenameTab l) {
        this.onRenameTab = l;
    }

    public void setOnSettings(@Nullable OnSettings l) {
        this.onSettings = l;
    }

    @Nullable private OnSubmit onSubmit;

    public void setOnSubmit(@Nullable OnSubmit l) {
        onSubmit = l;
    }

    /** 提交输入框里的命令。IME action 和硬件回车都走这里。 */
    private void submitInput() {
        if (inputField == null) return;
        String cmd = inputField.getText().toString().trim();
        inputField.setText("");
        if (!cmd.isEmpty() && onSubmit != null) onSubmit.onSubmit(cmd);
    }

    @NonNull private final LinearLayout root;
    @NonNull private final LinearLayout tabRow;
    @NonNull private final LinearLayout tabSegments;
    @NonNull private final android.widget.HorizontalScrollView tabScroll;
    @NonNull private final LinearLayout tabActions;
    @NonNull private final LinearLayout output;
    @NonNull private final ScrollView outputScroll;
    @NonNull private final TextView statusText;
    @NonNull private final View statusDot;
    @NonNull private final LinearLayout keypad;
    @NonNull private final LinearLayout statusRow;
    /** 横幅插槽。放在状态条和输出区之间，不遮挡内容。 */
    @NonNull private final LinearLayout bannerSlot;

    private final org.telegram.ox.ui.shell.OxFluidHint fluidHint;
    private int currentTab = 0;
    private boolean followPending;
    private final OxTerminalScreen terminalScreen;
    private TerminalPty boundTerminal;

    public OxTerminalView(@NonNull Context context) {
        super(context);
        fluidHint=new org.telegram.ox.ui.shell.OxFluidHint(this,true);

        root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);
        // 状态栏由 Activity 的 window 处理，这里不再占位
        root.setPadding(0, 0, 0, 0);

        // ---------- 标签栏 ----------
        tabRow = new LinearLayout(context);
        tabRow.setOrientation(LinearLayout.HORIZONTAL);
        tabRow.setGravity(Gravity.CENTER_VERTICAL);
        tabSegments = new LinearLayout(context);
        tabSegments.setGravity(Gravity.CENTER_VERTICAL);
        tabSegments.setPadding(dp(4), 0, dp(4), 0);
        tabScroll = new android.widget.HorizontalScrollView(context);
        tabScroll.setHorizontalScrollBarEnabled(false);
        tabScroll.setClipToPadding(false);
        // I-01：内容按胶囊圆角裁切。
        //
        // 背景移到 tabScroll 后曲线保住了，但标签滚到边缘时文字被方角裁掉
        // （实测「TTY 1」被裁成「Y 1」，字符断在半截）。开 clipToOutline
        // 并给一个圆角 Outline，内容就按胶囊形状裁——和 iOS 分段控件一致。
        tabScroll.setClipToOutline(true);
        tabScroll.setOutlineProvider(new android.view.ViewOutlineProvider() {
            @Override public void getOutline(@NonNull android.view.View v,
                                             @NonNull android.graphics.Outline o) {
                o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), dp(22));
            }
        });
        tabScroll.addView(tabSegments, new android.widget.HorizontalScrollView.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(44)));
        tabRow.addView(tabScroll, new LinearLayout.LayoutParams(0, dp(44), 1f));
        tabActions = new LinearLayout(context);
        tabActions.setGravity(Gravity.CENTER);
        tabActions.setPadding(dp(4), 0, dp(4), 0);

        // 标签由 rebuildTabs() 动态填，不再用写死的 TABS。
        // 写死的话新建/关闭会话后标签栏不跟着变，用户看到的是假标签。


        // 加号
        FrameLayout plus = new FrameLayout(context);
        plus.setTag(org.telegram.ox.R.id.ox_component, "plus");
        plus.setTag("plus");
        plus.setClickable(true);
        plus.setContentDescription("新建");
        plus.setFocusable(true);
        plus.setOnClickListener(v -> {
            if (onNewTab != null) onNewTab.onNewTab();
        });
        org.telegram.ox.ui.motion.OxMotion.press(plus);
        fluidHint.bind(plus,"新建终端会话");
        TextView plusLabel = new TextView(context);
        plusLabel.setText("\uff0b");
        plusLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        plusLabel.setTypeface(OxFonts.regular(context));
        plusLabel.setIncludeFontPadding(false);
        plusLabel.setGravity(Gravity.CENTER);
        plus.addView(plusLabel, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        LinearLayout.LayoutParams plusLp = new LinearLayout.LayoutParams(
                dp(PLUS_W), dp(PLUS_H));
        plusLp.rightMargin = dp(BTN_GAP);
        tabActions.addView(plus, plusLp);

        // 齿轮
        FrameLayout gear = new FrameLayout(context);
        gear.setTag(org.telegram.ox.R.id.ox_component, "gear");
        gear.setTag("gear");
        gear.setClickable(true);
        gear.setContentDescription("设置");
        gear.setFocusable(true);
        gear.setOnClickListener(v -> {
            if (onSettings != null) onSettings.onSettings();
        });
        org.telegram.ox.ui.motion.OxMotion.press(gear);
        fluidHint.bind(gear,"终端设置");
        TextView gearLabel = new TextView(context);
        gearLabel.setText("\u2699");
        gearLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        gearLabel.setIncludeFontPadding(false);
        gearLabel.setGravity(Gravity.CENTER);
        gear.addView(gearLabel, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        tabActions.addView(gear, new LinearLayout.LayoutParams(dp(GEAR_W), dp(GEAR_H)));
        tabRow.addView(tabActions, new LinearLayout.LayoutParams(dp(96), dp(44)));

        LinearLayout.LayoutParams tabLayout = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(TABBAR_H));
        tabLayout.setMargins(dp(14), dp(6), dp(14), dp(12));
        root.addView(tabRow, tabLayout);

        // ---------- 状态条 ----------
        statusRow = new LinearLayout(context);
        statusRow.setOrientation(LinearLayout.HORIZONTAL);
        statusRow.setGravity(Gravity.CENTER_VERTICAL);
        statusRow.setPadding(dp(STATUS_ROW_PAD_H), 0, dp(STATUS_ROW_PAD_H), 0);

        statusDot = new View(context);
        LinearLayout.LayoutParams dotLp = new LinearLayout.LayoutParams(dp(DOT), dp(DOT));
        dotLp.rightMargin = dp(DOT_GAP);
        statusRow.addView(statusDot, dotLp);

        statusText = new TextView(context);
        statusText.setTextSize(TypedValue.COMPLEX_UNIT_SP, STATUS_SP);
        statusText.setTypeface(OxFonts.mono());
        statusText.setIncludeFontPadding(false);
        statusText.setSingleLine(true);
        statusRow.addView(statusText, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        root.addView(statusRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(STATUS_ROW_H)));

        // ---------- 输出区 ----------
        outputScroll = new ScrollView(context);
        outputScroll.setVerticalScrollBarEnabled(false);
        outputScroll.setFillViewport(true);
        output = new LinearLayout(context);
        output.setOrientation(LinearLayout.VERTICAL);
        output.setPadding(dp(OUT_PAD_H), dp(OUT_PAD_TOP), dp(OUT_PAD_H), 0);
        outputScroll.setBackgroundColor(0xFF0D100E);
        output.setBackgroundColor(0xFF0D100E);
        outputScroll.addView(output, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        outputScroll.getViewTreeObserver().addOnGlobalLayoutListener(() -> {
            if (!followPending) return;
            followPending = false;
            outputScroll.scrollTo(0, Math.max(0, output.getHeight() - outputScroll.getHeight()));
        });
        // 横幅插槽：放在状态条和输出区之间。
        //
        // 不用独立 Dialog 窗口：独立窗口会盖住输出区，
        // 而且位置要手算顶栏高度，容易错位。
        // 插进布局里就是普通一行，不遮挡任何内容。
        bannerSlot = new LinearLayout(context);
        bannerSlot.setOrientation(LinearLayout.VERTICAL);
        bannerSlot.setVisibility(View.GONE);
        root.addView(bannerSlot, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 点输出区任何位置都唤起输入法，像 Termux。
        // 不挂这个监听的话，用户点屏幕没反应，只能去点底部输入框。
        outputScroll.setOnClickListener(v -> showKeyboard());
        output.setOnClickListener(v -> showKeyboard());

        FrameLayout terminalArea=new FrameLayout(context);
        terminalArea.addView(outputScroll,new FrameLayout.LayoutParams(-1,-1));
        terminalScreen=new OxTerminalScreen(context);terminalScreen.setVisibility(GONE);
        terminalArea.addView(terminalScreen,new FrameLayout.LayoutParams(-1,-1));
        root.addView(terminalArea, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        // ---------- 键盘 ----------
        keypad = new LinearLayout(context);
        keypad.setOrientation(LinearLayout.VERTICAL);
        keypad.setPadding(dp(KEYPAD_PAD_H), dp(KEYPAD_PAD_TOP),
                dp(KEYPAD_PAD_H), dp(KEYPAD_PAD_BOTTOM));
        keypad.addView(buildKeyRow(ROW1, KEY_SP_1, false));

        View rowGap = new View(context);
        keypad.addView(rowGap, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(KEY_ROW_GAP)));

        keypad.addView(buildKeyRow(ROW2, ROW2_ACTION, KEY_SP_2, true));
        LinearLayout.LayoutParams keypadLayout = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(KEYPAD_H));
        keypadLayout.setMargins(dp(14), dp(12), dp(14), dp(14));
        root.addView(keypad, keypadLayout);

        // ---------- 命令输入行 ----------
        // 原来只有快捷键按钮，打不了命令。加一个输入框。
        LinearLayout inputRow = new LinearLayout(context);
        inputRow.setOrientation(LinearLayout.HORIZONTAL);
        inputRow.setGravity(Gravity.CENTER_VERTICAL);
        inputRow.setPadding(dp(12), dp(6), dp(12), dp(6));

        TextView prompt = new TextView(context);
        prompt.setText("$ ");
        prompt.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        prompt.setTypeface(OxFonts.mono());
        prompt.setIncludeFontPadding(false);
        prompt.setTag("termPrompt");
        inputRow.addView(prompt, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        inputField = new android.widget.EditText(context);
        // Q2=A：常规命令输入不带 VISIBLE_PASSWORD 变体，防止在 HyperOS 上唤起系统安全键盘禁用剪贴板。
        inputField.setInputType(android.text.InputType.TYPE_CLASS_TEXT
                | android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        // M2.12：命令输入框不参与自动填充，避免系统把账号/密码建议插进命令里。
        if (android.os.Build.VERSION.SDK_INT >= 26) {
            inputField.setImportantForAutofill(android.view.View.IMPORTANT_FOR_AUTOFILL_NO);
        }
        inputField.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        inputField.setTypeface(OxFonts.mono());
        inputField.setSingleLine(true);
        inputField.setPadding(0, 0, 0, 0);
        inputField.setBackground(null);
        inputField.setHint("\u8f93\u5165\u547d\u4ee4");
        inputField.setImeOptions(android.view.inputmethod.EditorInfo.IME_ACTION_GO
                | android.view.inputmethod.EditorInfo.IME_FLAG_NO_EXTRACT_UI
                | android.view.inputmethod.EditorInfo.IME_FLAG_NO_FULLSCREEN);
        inputField.setTag("termInput");
        inputField.setOnEditorActionListener((v, actionId, event) -> {
            if (actionId == android.view.inputmethod.EditorInfo.IME_ACTION_GO
                    || (event != null && event.getKeyCode() == android.view.KeyEvent.KEYCODE_ENTER)) {
                submitInput();
                return true;
            }
            return false;
        });
        // 硬件回车兜底。
        //
        // setOnEditorActionListener 只接 IME action，adb input keyevent
        // KEYCODE_ENTER 走的是硬件按键路径，不触发 IME action。
        // 加 OnKeyListener 才能让物理键盘和外接调试都提交。
        inputField.setOnKeyListener((v, keyCode, event) -> {
            if (keyCode == android.view.KeyEvent.KEYCODE_ENTER) {
                if (event.getAction() == android.view.KeyEvent.ACTION_DOWN && event.getRepeatCount() == 0)
                    submitInput();
                // Consume the matching key-up too; TextView otherwise advances focus.
                return true;
            }
            return false;
        });
        // 实时回显：输入框每变一个字符，输出区底部那行跟着变。
        //
        // Termux 是直接把字符打进终端。Android 上没法真的把 IME 输入
        // 塞进 PTY（没有原生终端控件），能做到的是让用户看到自己打的字
        // 已经出现在终端里，而不是只在输入框里。
        inputField.addTextChangedListener(new android.text.TextWatcher() {
            @Override
            public void beforeTextChanged(CharSequence s, int st, int c, int a) {
            }

            @Override
            public void onTextChanged(CharSequence s, int st, int b, int c) {
            }

            @Override
            public void afterTextChanged(android.text.Editable e) {
                updateEchoLine(e == null ? "" : e.toString());
            }
        });
        // 输入框只作为 IME 的接收器，不显示。
        //
        // 用户要的是 Termux 那样：点终端直接打字，字出现在终端里，
        // 底部没有独立输入框。所以这一行不加进布局，
        // 输入框本身零尺寸、不可见、无背景，只负责接键盘事件。
        inputField.setAlpha(0f);
        inputField.setBackground(null);
        inputRow.addView(inputField, new LinearLayout.LayoutParams(0, 0));

        // 输入行不加入 root。IME 仍能通过 inputField 拿到焦点。
        inputRow.setVisibility(android.view.View.GONE);

        addView(root, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // 终端页的可选特效层（LeiBox）。
        //
        // 这些 View 写好了但从来没有页面实例化——用户开了效果什么都不显示。
        // 挂在 root 之上：装饰在终端文字背后，不挡点击、不进无障碍树、
        // 开关关着时 GONE。终端正文永远清晰可读——这是硬约束。
        attachTerminalEffect("scroll_indicator", "ox.effect.scroll_indicator",
                () -> new org.telegram.ox.ui.shell.OxScrollIndicatorView(getContext()));
        attachTerminalEffect("edge_glow", "ox.effect.edge_glow",
                () -> new org.telegram.ox.ui.shell.OxEdgeGlowView(getContext()));

        // IME needs an attached, visible View to own an InputConnection. A receiver
        // inside the detached GONE inputRow can never summon the keyboard.
        inputRow.removeView(inputField);
        inputField.setFocusableInTouchMode(true);
        inputField.setCursorVisible(false);
        inputField.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        addView(inputField, new FrameLayout.LayoutParams(1, 1, Gravity.TOP | Gravity.START));

        // 输入法弹出时整块内容上浮，快捷键栏跟着走。
        //
        // 原来没有 insets 处理，键盘一弹就把快捷键栏和输入行盖住，
        // 用户看不到也点不到。这里给 root 加底部 padding，等于把
        // 整个内容顶上去。
        setOnApplyWindowInsetsListener((v, insets) -> {
            int imeBottom = 0;
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                imeBottom = Math.max(0, insets.getInsets(android.view.WindowInsets.Type.ime()).bottom
                        - insets.getInsets(android.view.WindowInsets.Type.navigationBars()).bottom);
            } else {
                imeBottom = insets.getSystemWindowInsetBottom();
            }
            if (v.getPaddingBottom() != imeBottom) {
                v.setPadding(v.getPaddingLeft(), v.getPaddingTop(),
                        v.getPaddingRight(), imeBottom);
            }
            return insets;
        });

        // 状态条内容由 Activity 用真实数据填（PID / CPU / 会话数）。
        // 原来写死 "PID 4821 · 12% CPU"，是假的。
        applyStyle();
    }

    // ---------- 对外 ----------

    public void bindTerminal(TerminalPty terminal,OxTerminalScreen.Resize resize) {
        boolean focused=terminalScreen.hasFocus()||inputField.hasFocus();
        boolean changed=boundTerminal!=terminal;
        boundTerminal=terminal;
        terminalScreen.setVisibility(terminal==null?GONE:VISIBLE);
        outputScroll.setVisibility(terminal==null?VISIBLE:GONE);
        // The preview's hidden receiver must never compete with the live screen.
        inputField.setFocusable(false);inputField.clearFocus();
        if(terminal!=null&&focused)terminalScreen.requestFocus();
        terminalScreen.setResize(resize);terminalScreen.bind(terminal);
        if(changed&&terminal!=null)terminalScreen.restartInput();
    }
    public void terminalKey(int code,int modifiers,boolean unicode) {
        if(boundTerminal!=null){boundTerminal.key(code,modifiers,unicode);terminalScreen.toBottom();}
    }
    public void setOnBack(@Nullable OnBack l) {
        this.onBack = l;
    }

    public void setOnKey(@Nullable OnKey l) {
        this.onKey = l;
    }

    /** 状态条文字。 */
    public void setStatus(@Nullable CharSequence s) {
        if(!android.text.TextUtils.equals(statusText.getText(),s))statusText.setText(s);
    }

    /**
     * 追加一行输出。
     *
     * <p>高度用 WRAP_CONTENT + 最小行高，不用固定 {@code OUT_LINE_H}。
     * 原来写死 19dp，长行换行后第二行被裁掉，只能看到一行加第二行的一点点。
     * 终端输出必须能完整显示换行后的内容。
     */
    public void appendLine(@NonNull String text, int color) {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            if (color == 0xFF45F08C) color = 0xFF8AC6AA;
            else if (color == 0xFFD8DED9) color = 0xFFF5F5F7;
            else if (color == 0xFF7A857C) color = 0xFF9A9EA6;
            else if (color == 0xFFE0A030) color = 0xFFD4BC88;
        }
        // ANSI 解析：有转义码就拆成多段，每段一个 TextView。
        //
        // 为什么需要这一步：2026-11-11 查 G1-4「终端配色预设 ≥ 6 套」时发现，
        // 整个 terminal 包里 grep "ansi|ANSI|\033|\u001b" 零命中——
        // 终端完全不解析 ANSI。跑 ls --color 会看到 ^[[01;34mfile^[[0m
        // 这样的原始转义码，或者颜色全丢。
        //
        // 只有一段时走原来的单 TextView 路径（不增加开销）。
        // 解析失败时用原文——不会把输出搞没。
        java.util.List<org.telegram.ox.ui.terminal.OxAnsiParser.Segment> segs = null;
        try {
            if (org.telegram.ox.ui.terminal.OxAnsiParser.hasAnsi(text)) {
                segs = org.telegram.ox.ui.terminal.OxAnsiParser.parse(text);
            }
        } catch (Throwable ignored) {
            // 解析失败用原文
        }
        if (segs != null && segs.size() > 1) {
            appendSegments(segs, color);
            return;
        }
        // 单段（或无 ANSI）：走原路径
        if (segs != null && segs.size() == 1) {
            org.telegram.ox.ui.terminal.OxAnsiParser.Segment one = segs.get(0);
            text = one.text;
            if (one.fg != org.telegram.ox.ui.terminal.OxAnsiParser.NO_COLOR) {
                color = one.fg;
            }
        }
        TextView tv = new TextView(getContext());
        tv.setText(text);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, outSp());
        tv.setTypeface(OxFonts.mono());
        tv.setIncludeFontPadding(false);
        tv.setTextColor(color);
        // 长行自动换行，不横向截断
        tv.setSingleLine(false);
        tv.setHorizontallyScrolling(false);
        tv.setLineSpacing(0f, org.telegram.ox.ui.shell.OxMaterial.enabled() ? 1.42f : 1.15f);
        tv.setMinHeight(dp(OUT_LINE_H));
        tv.setGravity(Gravity.TOP | Gravity.START);
        output.addView(tv, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        scrollOutputToBottom();
    }

    /**
     * 追加一行多段彩色输出（ANSI 解析后）。
     *
     * <p>用一个横向 LinearLayout 装多个 TextView，每段自己的颜色。
     * 长行仍能自动换行——LinearLayout 宽度 MATCH_PARENT，子 TextView
     * 用 WRAP_CONTENT + 不横向滚动。
     *
     * @param segs  段列表（至少 2 段）
     * @param base  默认前景色（段没指定 fg 时用）
     */
    private void appendSegments(
            @NonNull java.util.List<org.telegram.ox.ui.terminal.OxAnsiParser.Segment> segs,
            int base) {
        android.widget.LinearLayout row = new android.widget.LinearLayout(getContext());
        row.setOrientation(android.widget.LinearLayout.HORIZONTAL);
        row.setMinimumHeight(dp(OUT_LINE_H));
        float sp = outSp();
        float lineMul = org.telegram.ox.ui.shell.OxMaterial.enabled() ? 1.42f : 1.15f;
        for (org.telegram.ox.ui.terminal.OxAnsiParser.Segment seg : segs) {
            if (seg.text.isEmpty()) continue;
            TextView tv = new TextView(getContext());
            tv.setText(seg.text);
            tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
            tv.setTypeface(OxFonts.mono());
            tv.setIncludeFontPadding(false);
            int fg = seg.fg != org.telegram.ox.ui.terminal.OxAnsiParser.NO_COLOR
                    ? seg.fg : base;
            int bg = seg.bg;
            if (seg.reverse) {
                int tmp = fg;
                fg = bg != org.telegram.ox.ui.terminal.OxAnsiParser.NO_COLOR
                        ? bg : 0xFF0D100E;
                bg = tmp;
            }
            tv.setTextColor(fg);
            if (bg != org.telegram.ox.ui.terminal.OxAnsiParser.NO_COLOR) {
                tv.setBackgroundColor(bg);
            }
            if (seg.bold) {
                tv.setTypeface(OxFonts.mono(), android.graphics.Typeface.BOLD);
            }
            if (seg.italic) {
                tv.setTypeface(OxFonts.mono(), android.graphics.Typeface.ITALIC);
            }
            if (seg.underline) {
                tv.setPaintFlags(tv.getPaintFlags()
                        | android.graphics.Paint.UNDERLINE_TEXT_FLAG);
            }
            if (seg.dim) {
                tv.setAlpha(0.6f);
            }
            tv.setSingleLine(false);
            tv.setHorizontallyScrolling(false);
            tv.setLineSpacing(0f, lineMul);
            tv.setGravity(Gravity.TOP | Gravity.START);
            row.addView(tv, new android.widget.LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT));
        }
        output.addView(row, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        scrollOutputToBottom();
    }

    /**
     * 显示一条内联横幅。
     *
     * <p>插在状态条下面、输出区上面，不遮挡任何内容。
     * 同一时间只显示一条，新的会替换旧的。
     *
     * @param view 横幅内容，用 OxDialog.notice 或自己建
     */
    public void showBanner(@NonNull View view) {
        bannerSlot.removeAllViews();
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) view = modernBanner(view);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.leftMargin = dp(OUT_PAD_H);
        lp.rightMargin = dp(OUT_PAD_H);
        lp.topMargin = dp(org.telegram.ox.ui.shell.OxMaterial.enabled() ? 30 : 8);
        lp.bottomMargin = dp(org.telegram.ox.ui.shell.OxMaterial.enabled() ? 0 : 8);
        bannerSlot.addView(view, lp);
        bannerSlot.setVisibility(View.VISIBLE);
        org.telegram.ox.ui.motion.OxMotion.fadeSlideIn(view, -8f);
    }

    public void showBannerContent(View content) {
        bannerSlot.removeAllViews();
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);
        lp.setMargins(dp(20),dp(10),dp(20),dp(8));bannerSlot.addView(content,lp);bannerSlot.setVisibility(VISIBLE);
    }

    private View modernBanner(View original) {
        String message = bannerText(original).trim();
        LinearLayout row = new LinearLayout(getContext());row.setGravity(Gravity.TOP);
        row.setPadding(dp(13), dp(13), dp(13), dp(13));
        GradientDrawable fill = new GradientDrawable();fill.setColor(0x0AF5F5F7);
        fill.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_CARD));row.setBackground(fill);
        ImageView icon = new ImageView(getContext());
        icon.setImageDrawable(new OxIconDrawable(OxIcons.get("info")));icon.setColorFilter(0xFF9A9EA6);
        LinearLayout.LayoutParams ilp = new LinearLayout.LayoutParams(dp(17), dp(17));
        ilp.rightMargin = dp(10);ilp.topMargin = dp(2);row.addView(icon, ilp);
        TextView text = new TextView(getContext());
        text.setText(message.contains("容器还没安装")
                ? "尚未安装容器\n命令在 Android 本机运行。输入 install 可安装 Ubuntu。" : message);
        text.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);text.setTextColor(0xFFD0D2D6);
        text.setIncludeFontPadding(false);text.setLineSpacing(0, 1.42f);
        row.addView(text, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
        return row;
    }

    private String bannerText(View view) {
        if (view instanceof TextView) return ((TextView) view).getText().toString() + " ";
        StringBuilder result = new StringBuilder();
        if (view instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) view).getChildCount(); i++)
            result.append(bannerText(((ViewGroup) view).getChildAt(i)));
        return result.toString();
    }

    /** 隐藏横幅。 */
    public void hideBanner() {
        bannerSlot.removeAllViews();
        bannerSlot.setVisibility(View.GONE);
    }

    /** 清空输出。 */
    public void clearOutput() {
        output.removeAllViews();
        echoLine = null;
        transcript = null;
    }

    public String inputDraft() { return inputField == null ? "" : inputField.getText().toString(); }
    public void setInputDraft(String draft) {
        if (inputField == null) return;
        inputField.setText(draft);
        inputField.setSelection(inputField.length());
        updateEchoLine(draft);
    }
    /** Reuse one text view for bounded scrollback instead of creating thousands of views. */
    public void setTranscript(String text) {
        if (transcript == null) {
            clearOutput();
            transcript = new TextView(getContext());
            transcript.setTextSize(TypedValue.COMPLEX_UNIT_SP, outSp());
            transcript.setTypeface(OxFonts.mono());
            transcript.setIncludeFontPadding(false);
            transcript.setTextColor(0xFFF5F5F7);
            transcript.setLineSpacing(0, 1.42f);
            transcript.setTextIsSelectable(true);
            output.addView(transcript, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            updateEchoLine(inputDraft());
        }
        if (!text.contentEquals(transcript.getText())) {
            boolean following = outputScroll.getScrollY() + outputScroll.getHeight()
                    >= output.getHeight() - dp(48);
            transcript.setText(text);
            if (following) scrollOutputToBottom();
        }
    }

    /**
     * 更新实时回显行。
     *
     * <p>输出区最后一行显示 {@code $ 当前输入}，跟着输入框走。
     * 提交时这行会被正式的命令行替换。
     */
    private void updateEchoLine(@NonNull String text) {
        if (echoLine == null) {
            echoLine = new TextView(getContext());
            echoLine.setTextSize(TypedValue.COMPLEX_UNIT_SP, outSp());
            echoLine.setTypeface(OxFonts.mono());
            echoLine.setIncludeFontPadding(false);
            echoLine.setTextColor(0xFF45F08C);
            echoLine.setSingleLine(false);
            echoLine.setHorizontallyScrolling(false);
            echoLine.setMinHeight(dp(OUT_LINE_H));
            output.addView(echoLine, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }
        echoLine.setText("$ " + text);
        // 只改文字，不滚动。
        //
        // 原来每次输入都 outputScroll.post(fullScroll)，
        // 滚动会触发 output 重绘，重绘时 inputField 失焦，
        // 结果只能输入第一个字符。滚动交给 appendLine 和 commitEcho。
    }

    /** 提交后把回显行转成正式命令行，并开一条新的回显行。 */
    public void commitEcho(@NonNull String command) {
        String shown = command;
        if (echoLine != null) {
            echoLine.setText("$ " + shown);
            echoLine.setTextColor(0xFF45F08C);
            echoLine = null;
        } else {
            appendLine("$ " + shown, 0xFF45F08C);
        }
        updateEchoLine("");
        // 提交时才滚动一次。
        scrollOutputToBottom();
    }

    private void scrollOutputToBottom() {
        // fullScroll also moves focus, which can steal keys from the IME receiver
        // while asynchronous shell output is arriving.
        followPending = true;
        outputScroll.requestLayout();
    }

    /** 切标签。 */
    public void selectTab(int index) {
        if (index < 0) return;
        currentTab = index;
        for (int i = 0; i < tabSegments.getChildCount(); i++) {
            View v = tabSegments.getChildAt(i);
            if (v.getTag() instanceof String && ((String) v.getTag()).startsWith("tab:")) {
                int idx = Integer.parseInt(((String) v.getTag()).substring(4));
                ((TabView) v).setActive(idx == currentTab);
                v.setSelected(idx == currentTab);
                if (idx == currentTab) tabScroll.post(() -> {
                    int left = v.getLeft(), right = v.getRight();
                    if (left < tabScroll.getScrollX()) tabScroll.smoothScrollTo(left, 0);
                    else if (right > tabScroll.getScrollX() + tabScroll.getWidth())
                        tabScroll.smoothScrollTo(right - tabScroll.getWidth(), 0);
                });
            }
        }
    }

    public void onSkinChanged() {
        terminalScreen.configure();
        applyStyle();
    }

    // ---------- 内部 ----------

    /**
     * 一个标签。
     *
     * <p>下划线由 {@link TabView} 自己画，不用子 View 也不用背景 drawable。
     * 子 View 用 MATCH_PARENT 会把 WRAP_CONTENT 的父容器撑满，
     * 结果第一个标签占满整行，后面的标签和按钮全被挤出屏幕。
     */
    @NonNull
    private View buildTab(@NonNull String label, int index) {
        TabView tab = new TabView(getContext());
        tab.setTag("tab:" + index);
        tab.setClickable(true);
        tab.setContentDescription("会话 " + label);
        tab.setFocusable(true);
        tab.setLongClickable(true);
        tab.setLabel(label);
        tab.setOnClickListener(v -> {
            if (onSelectTab != null) onSelectTab.onSelectTab(index); else selectTab(index);
        });
        // 长按重命名。原来标签只能点，不能改名。
        tab.setOnLongClickListener(v -> {
            if (onRenameTab != null) onRenameTab.onRenameTab(index, label);
            return true;
        });
        org.telegram.ox.ui.motion.OxMotion.press(tab);
        tab.setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(TABBAR_H)));
        return tab;
    }

    /**
     * 用真实会话列表重建标签栏。
     *
     * <p>标签名来自 {@link TerminalEngine.Session#name}，不再写死。
     * 新建、关闭、重命名之后都要调这个。
     *
     * @param names 会话名，按顺序
     * @param active 当前选中的索引
     */
    public void rebuildTabs(@NonNull java.util.List<String> names, int active) {
        currentTab = active;
        // 先删掉所有 tab: 开头的子 View，保留 spacer 和按钮
        for (int i = tabSegments.getChildCount() - 1; i >= 0; i--) {
            View v = tabSegments.getChildAt(i);
            if (v.getTag() instanceof String && ((String) v.getTag()).startsWith("tab:")) {
                tabSegments.removeViewAt(i);
            }
        }
        // 插到 spacer 前面
        int insertAt = 0;
        for (int i = 0; i < names.size(); i++) {
            tabSegments.addView(buildTab(names.get(i), i), insertAt + i);
        }
        selectTab(active);
    }

    /** 标签：文字居中，选中时底部画一条 2dp 的线。 */
    private final class TabView extends View {

        @NonNull private final android.graphics.Paint textPaint = new android.graphics.Paint();
        @NonNull private final android.graphics.Paint linePaint = new android.graphics.Paint();
        @NonNull private final android.graphics.Rect textBounds = new android.graphics.Rect();
        @NonNull private String label = "";
        private boolean active;
        private final float padH;
        private final float lineH;

        TabView(@NonNull Context context) {
            super(context);
            textPaint.setAntiAlias(true);
            textPaint.setTypeface(OxFonts.mono());
            textPaint.setTextSize(TypedValue.applyDimension(
                    TypedValue.COMPLEX_UNIT_SP, TAB_SP, getResources().getDisplayMetrics()));
            linePaint.setAntiAlias(true);
            linePaint.setColor(0xFF45F08C);
            padH = dp(TAB_PAD_H);
            lineH = dp(TAB_UNDERLINE_H);
        }

        void setLabel(@NonNull String s) {
            label = s;
            textPaint.getTextBounds(label, 0, label.length(), textBounds);
            requestLayout();
        }

        void setActive(boolean a) {
            active = a;
            textPaint.setColor(org.telegram.ox.ui.shell.OxMaterial.enabled()
                    ? a ? 0xFFF5F5F7 : 0xFF9A9EA6 : a ? 0xFFD8DED9 : 0xFF7A857C);
            invalidate();
        }

        @Override
        protected void onMeasure(int widthSpec, int heightSpec) {
            int w = Math.max(dp(80), Math.min(dp(200), Math.round(textPaint.measureText(label) + padH * 2)));
            int h = dp(TABBAR_H);
            setMeasuredDimension(resolveSize(w, widthSpec), resolveSize(h, heightSpec));
        }

        @Override
        protected void onDraw(@NonNull android.graphics.Canvas canvas) {
            super.onDraw(canvas);
            float cx = getWidth() / 2f;
            float cy = getHeight() / 2f - (textBounds.top + textBounds.bottom) / 2f;
            if (active && org.telegram.ox.ui.shell.OxMaterial.enabled()) {
                linePaint.setColor(0x1FF5F5F7);
                canvas.drawRoundRect(dp(4), dp(4), getWidth() - dp(4), getHeight() - dp(4),
                        dp(18), dp(18), linePaint);
            }
            String visible = android.text.TextUtils.ellipsize(label,
                    new android.text.TextPaint(textPaint), Math.max(0, getWidth() - padH * 2),
                    android.text.TextUtils.TruncateAt.END).toString();
            canvas.drawText(visible, cx - textPaint.measureText(visible) / 2f, cy, textPaint);
            if (active && !org.telegram.ox.ui.shell.OxMaterial.enabled()) {
                canvas.drawRect(0, getHeight() - lineH, getWidth(), getHeight(), linePaint);
            }
        }
    }

    @NonNull
    private View buildKeyRow(@NonNull String[] keys, float sp, boolean dark) {
        return buildKeyRow(keys, null, sp, dark);
    }

    /**
     * 建一行按键。
     *
     * @param actions 每个键对应的功能动作，-1 或 null 表示普通键
     */
    private View buildKeyRow(@NonNull String[] keys, @Nullable int[] actions,
                             float sp, boolean dark) {
        LinearLayout row = new LinearLayout(getContext());
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(KEY_ROW_H)));

        for (int i = 0; i < keys.length; i++) {
            TextView key = new TextView(getContext());
            key.setText(keys[i]);
            key.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
            key.setTypeface(OxFonts.mono());
            key.setIncludeFontPadding(false);
            key.setGravity(Gravity.CENTER);
            key.setClickable(true);
            key.setContentDescription("⌨".equals(keys[i]) ? "键盘" : keys[i]);
            key.setFocusable(true);
            key.setTag("key:" + keys[i]);
            key.setTag(org.telegram.ox.R.id.ox_component, "key");

            final String k = keys[i];
            final int action = (actions != null && i < actions.length) ? actions[i] : -1;

            key.setOnClickListener(v -> {
                if (action >= 0) {
                    // 功能键：交给 Activity 做真实行为，不发字符
                    if (onAction != null) onAction.onAction(action);
                } else {
                    if (onKey != null) onKey.onKey(k);
                }
            });
            org.telegram.ox.ui.motion.OxMotion.press(key);
            fluidHint.bind(key,keyDescription(k),keypad);

            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                    0, dp(KEY_H), 1f);
            if (i > 0) lp.leftMargin = dp(KEY_GAP);
            row.addView(key, lp);
        }
        return row;
    }

    private static String keyDescription(String key){
        switch(key){
            case "ESC":return "Escape · 取消当前输入";
            case "TAB":return "Tab · 补全或缩进";
            case "↑":return "上方向键 · 上一条历史";
            case "↓":return "下方向键 · 下一条历史";
            case "←":return "左方向键 · 向左移动";
            case "→":return "右方向键 · 向右移动";
            case "⌘C":return "Ctrl+C · 中断当前命令";
            case "⌘D":return "Ctrl+D · 输入结束符";
            case "⌘Z":return "Ctrl+Z · 挂起当前进程";
            case "粘贴":return "粘贴剪贴板内容";
            case "密码":return "填入已配置的密码";
            case "⌨":return "显示或收起输入法";
            default:return key;
        }
    }

    public void showKeyboard() {
        if (boundTerminal != null) { terminalScreen.showKeyboard(); return; }
        if (inputField == null) return;
        inputField.requestFocus();
        android.view.inputmethod.InputMethodManager ime =
                (android.view.inputmethod.InputMethodManager)
                        getContext().getSystemService(android.content.Context.INPUT_METHOD_SERVICE);
        if (ime != null) {
            ime.showSoftInput(inputField, android.view.inputmethod.InputMethodManager.SHOW_IMPLICIT);
        }
    }

    /** 收起软键盘。 */
    public void hideKeyboard() {
        if (inputField == null) return;
        android.view.inputmethod.InputMethodManager ime =
                (android.view.inputmethod.InputMethodManager)
                        getContext().getSystemService(android.content.Context.INPUT_METHOD_SERVICE);
        if (ime != null) {
            ime.hideSoftInputFromWindow(inputField.getWindowToken(), 0);
        }
    }

    /**
     * 把按键对应的字符送进输入框。
     *
     * <p>控制字符（ESC / TAB / 方向键 / Ctrl-C 等）直接进输入框，
     * 用户按回车时原样发给 shell。
     */
    public void sendKeyToInput(@NonNull String text) {
        if (inputField == null) return;
        inputField.append(text);
        inputField.setSelection(inputField.getText().length());
        showKeyboard();
    }

    /** 往输入框追加文字（粘贴用）。 */
    public void appendInput(@NonNull String text) {
        if (boundTerminal != null) { boundTerminal.paste(text); terminalScreen.toBottom(); return; }
        if (inputField == null) return;
        inputField.append(text);
    }

    /** 切换密码模式：输入框内容显示为圆点，并在开启安全键盘请求时同步 PTY 输入连接。 */
    public void togglePasswordMode() {
        boolean next = !terminalScreen.isPasswordMode();
        terminalScreen.setPasswordMode(next);
        if (inputField == null) return;
        int type = android.text.InputType.TYPE_CLASS_TEXT
                | android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
        if (next && org.telegram.ox.OxMode.isSecureKeyboardEnabled()) {
            type |= android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD;
        }
        inputField.setInputType(type);
        inputField.setTransformationMethod(next
                ? new android.text.method.PasswordTransformationMethod()
                : null);
        inputField.setSelection(inputField.getText().length());
    }

    private void applyStyle() {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) { applyModernStyle(); return; }
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        // 终端页固定深色，不跟皮肤走
        int bg = 0xFF0D100E;
        int barBg = 0xFF141816;
        int statusBg = 0xFF1A2418;
        int keyBg = 0xFF232624;
        int keyBgAlt = 0xFF2A2320;
        int keyBgBlue = 0xFF1F2A33;
        int fg = 0xFFD8DED9;
        int muted = 0xFF7A857C;
        int accent = 0xFF45F08C;

        root.setBackgroundColor(bg);
        tabRow.setBackgroundColor(barBg);
        keypad.setBackgroundColor(barBg);

        // 状态条
        statusRow.setBackgroundColor(statusBg);
        GradientDrawable dotDraw = new GradientDrawable();
        dotDraw.setShape(GradientDrawable.OVAL);
        dotDraw.setColor(accent);
        statusDot.setBackground(dotDraw);
        statusText.setTextColor(accent);

        // 标签
        for (int i = 0; i < tabSegments.getChildCount(); i++) {
            View v = tabSegments.getChildAt(i);
            if (v.getTag() instanceof String && ((String) v.getTag()).startsWith("tab:")) {
                int idx = Integer.parseInt(((String) v.getTag()).substring(4));
                ((TabView) v).setActive(idx == currentTab);
            }
        }

        // 加号和齿轮
        View plus = tabRow.findViewWithTag("plus");
        if (plus != null) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setCornerRadius(dp(PLUS_RADIUS));
            d.setColor(keyBg);
            plus.setBackground(d);
            View child = ((FrameLayout) plus).getChildAt(0);
            if (child instanceof TextView) ((TextView) child).setTextColor(fg);
            else if (child instanceof ImageView) ((ImageView) child).setColorFilter(fg);
        }
        View gear = tabRow.findViewWithTag("gear");
        if (gear != null) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setCornerRadius(dp(GEAR_RADIUS));
            d.setColor(0xFF2A2A20);
            gear.setBackground(d);
            View child = ((FrameLayout) gear).getChildAt(0);
            if (child instanceof TextView) ((TextView) child).setTextColor(0xFFC8C87A);
            else if (child instanceof ImageView) ((ImageView) child).setColorFilter(0xFFC8C87A);
        }

        // 输入行
        View tp = findViewWithTag("termPrompt");
        if (tp instanceof TextView) ((TextView) tp).setTextColor(0xFF45F08C);
        if (inputField != null) {
            inputField.setTextColor(0xFFD8DED9);
            inputField.setHintTextColor(0xFF7A857C);
        }

        // 键盘
        int rowIndex = 0;
        for (int r = 0; r < keypad.getChildCount(); r++) {
            if (!(keypad.getChildAt(r) instanceof LinearLayout)) continue;
            LinearLayout row = (LinearLayout) keypad.getChildAt(r);
            final int rr = rowIndex++;
            for (int c = 0; c < row.getChildCount(); c++) {
                TextView key = (TextView) row.getChildAt(c);
                GradientDrawable d = new GradientDrawable();
                d.setShape(GradientDrawable.RECTANGLE);
                d.setCornerRadius(dp(KEY_RADIUS));
                if (rr == 0) {
                    d.setColor(keyBg);
                    key.setTextColor(fg);
                } else {
                    d.setColor(c < 3 ? keyBgAlt : keyBgBlue);
                    key.setTextColor(c < 3 ? 0xFFC87A7A : 0xFF8AA8C8);
                }
                key.setBackground(d);
            }
        }
    }

    private void applyModernStyle() {
        root.setBackground(null);output.setBackground(null);outputScroll.setBackground(null);
        tabRow.setBackground(null);statusRow.setBackground(null);
        org.telegram.ox.ui.shell.OxMaterial.Study study = org.telegram.ox.OxMode.getMaterialStudy();
        org.telegram.ox.ui.shell.OxMaterial.Spec control = org.telegram.ox.ui.shell.OxMaterial.resolve(
                org.telegram.ox.ui.shell.OxMaterial.Layer.CONTROL, study, 22);
        // I-01：胶囊背景画在 tabScroll（不滚动）上，不画在 tabSegments（滚动内容）上。
        //
        // 原来背景在 tabSegments 上——它是 HorizontalScrollView 的内容，
        // 会跟着标签一起横向滚动。实测往左滑后，胶囊的左圆角跟着滚出视口，
        // 曲线消失，观感奇怪」。
        //
        // 改成：背景给外层 tabScroll，内容 tabSegments 透明。这样胶囊是
        // 一个固定的容器，只有里面的标签在滑——和「胶囊固定、内部文字滑动」
        // 的要求一致。
        org.telegram.ox.ui.shell.OxMaterial.apply(tabScroll, control, 0xFF292C30, 0);
        tabSegments.setBackground(null);
        org.telegram.ox.ui.shell.OxMaterial.apply(tabActions, control, 0xFF292C30, 0);
        org.telegram.ox.ui.shell.OxMaterial.apply(keypad,
                org.telegram.ox.ui.shell.OxMaterial.resolve(
                        org.telegram.ox.ui.shell.OxMaterial.Layer.CONTROL, study, 26), 0xFF292C30, 0);
        statusText.setTextColor(0xFF9A9EA6);
        GradientDrawable dot = new GradientDrawable();dot.setShape(GradientDrawable.OVAL);
        dot.setColor(0xFF8AC6AA);statusDot.setBackground(dot);
        for (int i = 0; i < tabSegments.getChildCount(); i++) {
            View tab = tabSegments.getChildAt(i);
            if (tab instanceof TabView) ((TabView) tab).setActive(
                    ("tab:" + currentTab).equals(tab.getTag()));
        }
        for (String tag : new String[]{"plus", "gear"}) {
            FrameLayout action = (FrameLayout) tabRow.findViewWithTag(tag);
            if (action == null) continue;
            action.setBackground(null);
            action.removeAllViews();
            ImageView icon = new ImageView(getContext());
            icon.setImageDrawable(new OxIconDrawable(OxIcons.get("plus".equals(tag) ? "plus" : "settings")));
            icon.setColorFilter(0xFFF5F5F7);
            action.addView(icon, new FrameLayout.LayoutParams(dp(19), dp(19), Gravity.CENTER));
        }
        for (int i = 0; i < keypad.getChildCount(); i++) {
            View row = keypad.getChildAt(i);
            if (!(row instanceof LinearLayout)) continue;
            for (int j = 0; j < ((LinearLayout) row).getChildCount(); j++) {
                TextView key = (TextView) ((LinearLayout) row).getChildAt(j);
                key.setBackground(null);key.setTextColor(0xFFF5F5F7);
            }
        }
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }

    /**
     * 挂一层终端页特效（LeiBox）。
     *
     * <p>跟首页壁纸层同一套规则：复用、不接收触摸、不进无障碍树、
     * 开关关着时 GONE。终端页额外一条：特效只画在边缘或滚动条位置，
     * 绝不覆盖正文——终端文字必须清晰可读。
     */
    private void attachTerminalEffect(@NonNull String effectId,
                                      @NonNull String tag,
                                      @NonNull java.util.function.Supplier<android.view.View> factory) {
        android.view.View layer = findViewWithTag(tag);
        if (layer == null) {
            layer = factory.get();
            layer.setTag(tag);
            layer.setClickable(false);
            layer.setFocusable(false);
            layer.setImportantForAccessibility(android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            addView(layer, new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT));
        }
        boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(effectId, isShown());
        layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
    }

    /**
     * attach 之后重新校正终端页效果层。
     *
     * <p>构建期 {@code isShown()} 还是 false，{@code attachTerminalEffect} 会把
     * 层设成 GONE。attach 之后才知道真的可见（LB04/LB50/设置页/聊天页同一个坑）。
     */
    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        post(() -> {
            refreshTerminalEffect("scroll_indicator", "ox.effect.scroll_indicator");
            refreshTerminalEffect("edge_glow", "ox.effect.edge_glow");
            bindScrollIndicator();
        });
    }

    /**
     * 把触点转给边缘柔光层（LB37）。
     *
     * <p>装饰层在内容之下，OnTouchListener 收不到事件（被终端输出区消费）。
     * 在 dispatchTouchEvent 里转发，返回 false 不影响正常分发。
     */
    @Override
    public boolean dispatchTouchEvent(@NonNull android.view.MotionEvent event) {
        android.view.View glow = findViewWithTag("ox.effect.edge_glow");
        if (glow != null && glow.getVisibility() == android.view.View.VISIBLE) {
            boolean lifting = event.getActionMasked() == android.view.MotionEvent.ACTION_UP
                    || event.getActionMasked() == android.view.MotionEvent.ACTION_CANCEL;
            org.telegram.ox.ui.shell.OxEffect.touch(glow,
                    lifting ? -1 : event.getX(), lifting ? -1 : event.getY());
        }
        return super.dispatchTouchEvent(event);
    }

    private void refreshTerminalEffect(@NonNull String effectId, @NonNull String tag) {
        android.view.View layer = findViewWithTag(tag);
        if (layer == null) return;
        boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(effectId, isShown());
        layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
        // 这些层靠 setRunning(true) 才画——只设可见性 running 还是 false，
        // onDraw 首行就 return（实测 setLight 收到了但 running=false）。
        if (layer instanceof org.telegram.ox.ui.shell.OxEdgeGlowView) {
            ((org.telegram.ox.ui.shell.OxEdgeGlowView) layer).setRunning(on);
        }
        org.telegram.ox.ui.shell.OxEffect.setFrozen(layer,
                org.telegram.ox.OxMode.isReducedMotion());
    }

    /**
     * 把终端真实滚动位置喂给章节指示器（LB33）。
     *
     * <p>「章节」在这里是输出缓冲的分段：按固定行数切，滚动到哪一段就点亮
     * 哪一格。用真实 scrollY 算，不是定时器转圈。
     */
    private void bindScrollIndicator() {
        android.view.View layer = findViewWithTag("ox.effect.scroll_indicator");
        if (!(layer instanceof org.telegram.ox.ui.shell.OxScrollIndicatorView)) return;
        final org.telegram.ox.ui.shell.OxScrollIndicatorView indicator =
                (org.telegram.ox.ui.shell.OxScrollIndicatorView) layer;
        outputScroll.setOnScrollChangeListener((v, sx, sy, osx, osy) -> {
            int content = output.getHeight();
            int viewport = outputScroll.getHeight();
            int total = Math.max(1, content - viewport);
            // 章节数：每屏算一段，至少 1 段。
            int sections = Math.max(1, (int) Math.ceil(content / (float) Math.max(1, viewport)));
            int active = Math.min(sections - 1, (int) ((sy / (float) total) * sections));
            indicator.setSections(sections, active);
            indicator.setContentDescription("第 " + (active + 1) + " / " + sections + " 段");
        });
        // 首帧先算一次，不然要等用户滚动才显示。
        int content = output.getHeight();
        int viewport = outputScroll.getHeight();
        int sections = Math.max(1, (int) Math.ceil(content / (float) Math.max(1, viewport)));
        indicator.setSections(sections, 0);
        indicator.setContentDescription("第 1 / " + sections + " 段");
    }
}
