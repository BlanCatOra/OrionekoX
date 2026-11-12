package org.telegram.ox.ui.skineditor;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapShader;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Shader;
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
 * 皮肤微调页。按设计稿 D1 定稿 5-2。
 *
 * <p>自上而下：预览卡 / 已选中行 / 颜色组 / 强调色取色器 /
 * 排版组 / 形状组 / 动效组。
 *
 * <p>取色器是两条渐变条：上面色相，下面明度。都是自绘的，
 * 因为 Android 没有现成的色相条控件。
 */
public class OxTuneView extends FrameLayout {

    // ---------- 规格（dp / sp）----------

    /** 状态栏高度。系统绘制。 */
    private static final float STATUS_BAR_H = 48f;
    /** 手势条高度。 */
    private static final float GESTURE_BAR_H = 24f;

    /** 顶栏高度。 */
    private static final float HEADER_H = 52f;
    /** 顶栏图标按钮尺寸。 */
    private static final float HEADER_BTN = 40f;
    /** 顶栏左右内边距。 */
    private static final float HEADER_PAD_H = 8f;
    /** 顶栏标题字号。 */
    private static final float HEADER_SP = 16f;
    /** 保存字号。 */
    private static final float SAVE_SP = 13f;

    /** 内容区左右内边距。 */
    private static final float PAD_H = 16f;
    /** 内容区顶部内边距。 */
    private static final float PAD_TOP = 14f;
    /** 卡片之间的间距。 */
    private static final float CARD_GAP = 14f;
    /** 卡片圆角。 */
    private static final float CARD_RADIUS = 14f;
    /** 卡片内边距。 */
    private static final float CARD_PAD = 15f;

    /** 预览卡高度。 */
    private static final float PREVIEW_H = 93f;
    /** 预览头像尺寸。 */
    private static final float PREVIEW_AVATAR = 26f;
    /** 预览行高。 */
    private static final float PREVIEW_LINE_H = 26f;
    /** 预览行间距。 */
    private static final float PREVIEW_LINE_GAP = 11f;
    /** 预览文字字号。 */
    private static final float PREVIEW_SP = 13f;

    /** 已选中行高度。 */
    private static final float PICKED_H = 38f;
    /** 已选中行圆角。 */
    private static final float PICKED_RADIUS = 10f;
    /** 已选中行字号。 */
    private static final float PICKED_SP = 12f;
    /** 选择器按钮宽度。 */
    private static final float PICKER_W = 81f;
    /** 选择器按钮圆角。 */
    private static final float PICKER_RADIUS = 10f;
    /** 选择器图标尺寸。 */
    private static final float PICKER_ICON = 13f;

    /** 组标题行高。 */
    private static final float GROUP_HEAD_H = 47f;
    /** 组标题字号。 */
    private static final float GROUP_SP = 14f;
    /** 项数徽章字号。 */
    private static final float BADGE_SP = 10f;
    /** 项数徽章圆角。 */
    private static final float BADGE_RADIUS = 5f;
    /** 项数徽章内边距。 */
    private static final float BADGE_PAD_H = 6f;
    /** 项数徽章高度。 */
    private static final float BADGE_H = 15f;
    /** 色点尺寸。 */
    private static final float DOT = 11f;
    /** 色点圆角。 */
    private static final float DOT_RADIUS = 4f;
    /** 色点之间的间距。 */
    private static final float DOT_GAP = 3f;
    /** 箭头尺寸。 */
    private static final float ARROW = 14f;

    /** 颜色行高。 */
    private static final float ROW_H = 46f;
    /** 颜色行字号。 */
    private static final float ROW_SP = 13f;
    /** 十六进制字号。 */
    private static final float HEX_SP = 11f;
    /** 色块尺寸。 */
    private static final float SWATCH = 24f;
    /** 色块圆角。 */
    private static final float SWATCH_RADIUS = 7f;

    /** 取色器色相条高度。 */
    private static final float HUE_H = 20f;
    /** 取色器明度条高度。 */
    private static final float VALUE_H = 20f;
    /** 渐变条圆角。 */
    private static final float BAR_RADIUS = 10f;
    /** 渐变条之间的间距。 */
    private static final float BAR_GAP = 10f;

    /** 输入框高度。 */
    private static final float INPUT_H = 36f;
    /** 输入框圆角。 */
    private static final float INPUT_RADIUS = 9f;
    /** 输入框字号。 */
    private static final float INPUT_SP = 13f;
    /** 应用按钮宽度。 */
    private static final float APPLY_W = 58f;
    /** 预设色块尺寸。 */
    private static final float PRESET = 28f;
    /** 预设色块圆角。 */
    private static final float PRESET_RADIUS = 8f;
    /** 预设色块之间的间距。 */
    private static final float PRESET_GAP = 7f;

    /** 滑块行高度。 */
    private static final float SLIDER_ROW_H = 71f;
    /** 滑块条高度。 */
    private static final float SLIDER_H = 4f;
    /** 滑块条圆角。 */
    private static final float SLIDER_RADIUS = 2f;
    /** 滑块圆点尺寸。 */
    private static final float THUMB = 16f;
    /** 滑块标签字号。 */
    private static final float SLIDER_LABEL_SP = 13f;
    /** 滑块数值字号。 */
    private static final float SLIDER_VALUE_SP = 13f;
    /** 滑块范围字号。 */
    private static final float SLIDER_RANGE_SP = 10f;

    /** 返回回调。 */
    public interface OnBack {
        void onBack();
    }

    /** 保存回调。 */
    public interface OnSave {
        void onSave();
    }

    /** 选择器回调。 */
    public interface OnScope {
        void onScope(@Nullable String scope);
    }

    public interface OnPicker {
        void onPicker();
    }

    /** 文本组：只在选中标题或输入框时显示。 */
    @Nullable private LinearLayout textCard;
    /** 文本输入框。 */
    @Nullable private android.widget.EditText textInput;
    /** 文本项回调。 */
    public interface OnTextChanged {
        void onTextChanged(@NonNull String id, @NonNull String text);
    }
    @Nullable private OnTextChanged onTextChanged;
    /** 当前选中的元素 id，决定文本组改的是哪一项。 */
    @NonNull private String pickedId = "";

    /** 各滑块与颜色行的引用，用于进入页面或切换作用域时精确回填（LIVE09 / S05）。 */
    private final java.util.Map<String, View> sliderRowsByKey = new java.util.HashMap<>();
    private final java.util.Map<String, View> colorRowsByKey = new java.util.HashMap<>();

    @NonNull
    private org.telegram.ox.ui.skin.ScopeKey resolveScopeKey() {
        if (currentScope == null || currentScope.isEmpty()) {
            return org.telegram.ox.ui.skin.ScopeKey.GLOBAL;
        }
        if (currentScope.startsWith("dialog:")) {
            return org.telegram.ox.ui.skin.ScopeKey.ofDialog(
                    currentScope.substring("dialog:".length()));
        }
        if (currentScope.startsWith("agent:")) {
            return org.telegram.ox.ui.skin.ScopeKey.ofAgent(
                    null, currentScope.substring("agent:".length()));
        }
        return org.telegram.ox.ui.skin.ScopeKey.GLOBAL;
    }

    /**
     * 改一个令牌的值，按当前选中的作用域写入并实时刷新预览（LIVE09 / S05）。
     */
    void setToken(@NonNull String key, @NonNull Object value) {
        org.telegram.ox.ui.skin.SkinDocument doc =
                org.telegram.ox.ui.skin.SkinEngine.document();
        if (doc == null) return;
        try {
            if (currentScope != null && (currentScope.startsWith("dialog:")
                    || currentScope.startsWith("agent:"))) {
                boolean isDialog = currentScope.startsWith("dialog:");
                String id = currentScope.substring(isDialog ? "dialog:".length() : "agent:".length());
                org.json.JSONObject existing = isDialog ? doc.dialogScope(id) : doc.agentScope(id);
                org.json.JSONObject comps = existing == null
                        ? new org.json.JSONObject()
                        : new org.json.JSONObject(existing.toString());
                putComponentField(comps, "chat", key, value);
                if ("background".equals(key) || "surface".equals(key) || "accent".equals(key)) {
                    putComponentField(comps, "page", key, value);
                } else if ("radius".equals(key) || "borderWidth".equals(key)) {
                    putComponentField(comps, "header", key, value);
                    putComponentField(comps, "composer", key, value);
                }
                if (isDialog) doc.putDialogScope(id, comps);
                else doc.putAgentScope(id, comps);
            } else {
                // 全局作用域：同时写入标准 schema 路径、components.chat 与顶层兼容键
                doc.tokens.put(key, value);
                putComponentField(doc.components, "chat", key, value);
                if ("background".equals(key) || "surface".equals(key) || "accent".equals(key)) {
                    org.json.JSONObject colorObj = ensureObject(doc.tokens, "color");
                    colorObj.put(key, value);
                    if ("background".equals(key)) colorObj.put("bg", value);
                } else if ("bodySize".equals(key) && value instanceof Number) {
                    org.json.JSONObject typeObj = ensureObject(doc.tokens, "type");
                    org.json.JSONObject bodyObj = ensureObject(typeObj, "body");
                    bodyObj.put("size", ((Number) value).intValue());
                } else if ("lineHeight".equals(key) && value instanceof Number) {
                    org.json.JSONObject typeObj = ensureObject(doc.tokens, "type");
                    org.json.JSONObject bodyObj = ensureObject(typeObj, "body");
                    double lh = ((Number) value).doubleValue();
                    bodyObj.put("lineHeight", lh);
                    bodyObj.put("lineHeightCjk", lh);
                } else if ("radius".equals(key) && value instanceof Number) {
                    int rv = ((Number) value).intValue();
                    org.json.JSONObject radObj = ensureObject(doc.tokens, "radius");
                    ensureObject(radObj, "md").put("value", rv);
                    ensureObject(radObj, "lg").put("value", rv);
                    putComponentField(doc.components, "header", "radius", rv);
                    putComponentField(doc.components, "composer", "radius", rv);
                } else if ("borderWidth".equals(key) && value instanceof Number) {
                    double bw = ((Number) value).doubleValue();
                    putComponentField(doc.components, "header", "borderWidth", bw);
                    putComponentField(doc.components, "composer", "borderWidth", bw);
                } else if ("duration".equals(key) && value instanceof Number) {
                    org.json.JSONObject motionObj = ensureObject(doc.tokens, "motion");
                    org.json.JSONObject durObj = ensureObject(motionObj, "duration");
                    ensureObject(durObj, "base").put("ms", ((Number) value).intValue());
                }
            }
            org.telegram.ox.ui.skin.SkinEngine.invalidateCache();
            updateColorRowDisplay(key, value);
            applyStyle();
            if (onTokenChanged != null) onTokenChanged.onTokenChanged(key, value);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxTuneView", "操作失败", t);
        }
    }

    private static org.json.JSONObject ensureObject(
            @NonNull org.json.JSONObject parent, @NonNull String key) throws org.json.JSONException {
        org.json.JSONObject child = parent.optJSONObject(key);
        if (child == null) {
            child = new org.json.JSONObject();
            parent.put(key, child);
        }
        return child;
    }

    private static void putComponentField(
            @NonNull org.json.JSONObject components,
            @NonNull String componentId,
            @NonNull String field,
            @NonNull Object value) throws org.json.JSONException {
        org.json.JSONObject comp = ensureObject(components, componentId);
        comp.put(field, value);
    }

    /** 改一个颜色令牌，立刻生效。 */
    void setColorToken(@NonNull String key, int color) {
        setToken(key, String.format("#%06X", 0xFFFFFF & color));
    }

    /** 令牌变化回调。 */
    public interface OnTokenChanged {
        void onTokenChanged(@NonNull String key, @NonNull Object value);
    }

    @Nullable private OnTokenChanged onTokenChanged;

    public void setOnTokenChanged(@Nullable OnTokenChanged l) {
        onTokenChanged = l;
    }

    /**
     * 解析 HEX 颜色。
     *
     * <p>接受 #RRGGBB、RRGGBB、#AARRGGBB。解析不了返回兜底色。
     */
    private static int parseHex(@NonNull String raw, int fallback) {
        String t = raw.trim();
        if (t.startsWith("#")) t = t.substring(1);
        if (t.length() != 6 && t.length() != 8) return fallback;
        try {
            long v = Long.parseLong(t, 16);
            if (t.length() == 6) v |= 0xFF000000L;
            return (int) v;
        } catch (Throwable e) {
            return fallback;
        }
    }

    /** 取色器的预设色。五个常用色，点一下直接应用。 */
    private static final int[] PRESETS = {
            0xFFC8EF6A, 0xFFF6F2E9, 0xFF0A251F, 0xFFA32B22, 0xFF1E5FA8};

    /** 当前正在编辑的令牌名。取色器应用时改它。 */
    @NonNull private String editingToken = "accent";
    /** 当前正在编辑的令牌显示名。 */
    @NonNull private String editingLabel = "\u5f3a\u8c03";

    /** 应用颜色回调。 */
    public interface OnApplyColor {
        void onApplyColor(int color);
    }

    @Nullable private OnBack onBack;
    @Nullable private OnSave onSave;
    @Nullable private OnPicker onPicker;
    @Nullable private OnApplyColor onApplyColor;

    @NonNull private final LinearLayout root;
    @NonNull private final LinearLayout content;
    @NonNull private final TextView titleView;
    @NonNull private final TextView saveView;
    @NonNull private final LinearLayout previewCard;
    @NonNull private final LinearLayout pickedRow;
    @NonNull private final TextView pickedLabel;
    @NonNull private final LinearLayout pickerBtn;
    @NonNull private final TextView accentHex;
    @NonNull private final View accentSwatch;
    @NonNull private final HueBar hueBar;
    @NonNull private final ValueBar valueBar;
    /** HEX 输入框。取色器的「应用」从这里读颜色。 */
    @NonNull private final android.widget.EditText hexInput;
    @NonNull private final TextView applyBtn;
    @NonNull private final LinearLayout presetRow;

    public OxTuneView(@NonNull Context context) {
        super(context);

        root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);

        // ---------- 顶栏 ----------
        LinearLayout header = new LinearLayout(context);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(HEADER_PAD_H), 0, dp(HEADER_PAD_H), 0);

        ImageView back = new ImageView(context);
        back.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        back.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        back.setTag("back");
        // 去掉系统给可点击 ImageView 的默认灰底
        back.setBackground(null);
        header.addView(back, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        titleView = new TextView(context);
        // 标题是「微调」，不是「皮肤编辑器」。
        //
        // 这个 View 被 OxTuneActivity 用，标题原来照抄了皮肤编辑器的
        // 「皮肤编辑器」——用户点「设置 › 皮肤 › 微调」进来，看到的是
        // 「皮肤编辑器」，会以为自己进错了地方。
        titleView.setText("\u5fae\u8c03");
        titleView.setTextSize(TypedValue.COMPLEX_UNIT_SP, HEADER_SP);
        titleView.setTypeface(OxFonts.medium(context));
        titleView.setIncludeFontPadding(false);
        header.addView(titleView, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 右边补一个跟返回按钮等宽的占位。
        // 不补的话标题用 weight 吃满剩余空间，中心会偏右 20dp。
        View titleBalance = new View(context);
        header.addView(titleBalance, new LinearLayout.LayoutParams(
                dp(HEADER_BTN), dp(HEADER_BTN)));

        // 作用域按钮（2026-11-12 新增，UI-14）。
        //
        // 放在「保存」左边。默认显示「全局」，点开能选会话或 agent。
        // 选了之后微调页的改动只作用在选中的作用域上。
        scopeView = new TextView(context);
        scopeView.setText("\u5168\u5c40");
        scopeView.setTextSize(TypedValue.COMPLEX_UNIT_SP, SAVE_SP - 1);
        scopeView.setTypeface(OxFonts.medium(context));
        scopeView.setIncludeFontPadding(false);
        scopeView.setGravity(Gravity.CENTER);
        scopeView.setPadding(dp(10), 0, dp(10), 0);
        scopeView.setClickable(true);
        scopeView.setFocusable(true);
        scopeView.setContentDescription("\u4f5c\u7528\u57df");
        scopeView.setTag("scope");
        scopeView.setOnClickListener(v -> {
            if (onScope != null) onScope.onScope(currentScope);
        });
        header.addView(scopeView, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(HEADER_BTN)));

        saveView = new TextView(context);
        saveView.setText("\u4fdd\u5b58");
        saveView.setTextSize(TypedValue.COMPLEX_UNIT_SP, SAVE_SP);
        saveView.setTypeface(OxFonts.medium(context));
        saveView.setIncludeFontPadding(false);
        saveView.setGravity(Gravity.CENTER);
        saveView.setPadding(dp(12), 0, dp(12), 0);
        saveView.setClickable(true);
        saveView.setContentDescription("保存");
        saveView.setFocusable(true);
        saveView.setTag("save");
        header.addView(saveView, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(HEADER_BTN)));

        root.addView(header, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(HEADER_H)));

        // ---------- 滚动区 ----------
        ScrollView scroll = new ScrollView(context);
        scroll.setFillViewport(true);
        content = new LinearLayout(context);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(PAD_H), dp(PAD_TOP), dp(PAD_H), dp(GESTURE_BAR_H));

        // 预览卡
        previewCard = new LinearLayout(context);
        previewCard.setOrientation(LinearLayout.VERTICAL);
        previewCard.setPadding(dp(CARD_PAD), dp(CARD_PAD), dp(CARD_PAD), dp(CARD_PAD));
        previewCard.setTag("preview");
        // D-05：预览区不可点击，文案不能暗示「点元素选中」。
        //
        // 原来第一行写「这是预览，点元素选中。」——但 previewCard 没有
        // 点击监听，也不可点击。用户按提示点下去没反应，是「看起来能点的
        // 东西必须能点」的反例。
        //
        // 现在：文案改成「示意图，不可点击」，整卡降到 0.72 不透明度，
        // 让用户一眼看出这是展示而不是控件。
        previewCard.setAlpha(0.72f);
        previewCard.setClickable(false);
        previewCard.setFocusable(false);
        previewCard.setContentDescription("皮肤效果示意图，不可点击");
        previewCard.addView(previewLine("", "\u793a\u610f\u56fe\uff0c\u4e0d\u53ef\u70b9\u51fb", false));
        previewCard.addView(previewLine("\u6211", "\u597d\uff0c\u6211\u628a\u5706\u89d2\u8c03\u5230 23\u3002", true));
        content.addView(previewCard, cardLp(PREVIEW_H, 0f));

        // 已选中行
        LinearLayout pickedWrap = new LinearLayout(context);
        pickedWrap.setOrientation(LinearLayout.HORIZONTAL);
        pickedWrap.setGravity(Gravity.CENTER_VERTICAL);

        pickedRow = new LinearLayout(context);
        pickedRow.setOrientation(LinearLayout.HORIZONTAL);
        pickedRow.setGravity(Gravity.CENTER_VERTICAL);
        pickedRow.setPadding(dp(11), 0, dp(11), 0);
        pickedRow.setTag("picked");

        ImageView check = new ImageView(context);
        check.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        check.setImageDrawable(new OxIconDrawable(OxIcons.get("check")));
        check.setTag("pickedIcon");
        LinearLayout.LayoutParams checkLp = new LinearLayout.LayoutParams(
                dp(PICKER_ICON), dp(PICKER_ICON));
        checkLp.rightMargin = dp(7);
        pickedRow.addView(check, checkLp);

        pickedLabel = new TextView(context);
        pickedLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, PICKED_SP);
        pickedLabel.setTypeface(OxFonts.regular(context));
        pickedLabel.setIncludeFontPadding(false);
        pickedRow.addView(pickedLabel, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        pickedWrap.addView(pickedRow, new LinearLayout.LayoutParams(
                0, dp(PICKED_H), 1f));

        pickerBtn = new LinearLayout(context);
        pickerBtn.setOrientation(LinearLayout.HORIZONTAL);
        pickerBtn.setGravity(Gravity.CENTER);
        pickerBtn.setClickable(true);
        pickerBtn.setContentDescription("选择器");
        pickerBtn.setFocusable(true);
        pickerBtn.setTag("picker");

        ImageView pickerIcon = new ImageView(context);
        pickerIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        pickerIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("layout")));
        pickerIcon.setTag("pickerIcon");
        LinearLayout.LayoutParams piLp = new LinearLayout.LayoutParams(
                dp(PICKER_ICON), dp(PICKER_ICON));
        piLp.rightMargin = dp(6);
        pickerBtn.addView(pickerIcon, piLp);

        TextView pickerLabel = new TextView(context);
        pickerLabel.setText("\u9009\u62e9\u5668");
        pickerLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, PICKED_SP);
        pickerLabel.setTypeface(OxFonts.medium(context));
        pickerLabel.setIncludeFontPadding(false);
        pickerLabel.setTag("pickerLabel");
        pickerBtn.addView(pickerLabel, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        LinearLayout.LayoutParams pickerLp = new LinearLayout.LayoutParams(
                dp(PICKER_W), dp(PICKED_H));
        pickerLp.leftMargin = dp(8);
        pickedWrap.addView(pickerBtn, pickerLp);

        content.addView(pickedWrap, cardLp(PICKED_H, CARD_GAP));

        // ---------- 颜色组 ----------
        // 每行绑一个令牌名，点行把它设成当前编辑目标。
        LinearLayout colorCard = groupCard("color", "\u989c\u8272", 3, true);
        View bgRow = colorRow("\u80cc\u666f", "#F6F2E9", 0xFFF6F2E9, "background");
        View sfRow = colorRow("\u8868\u9762", "#FFFCF3", 0xFFFFFCF3, "surface");
        View acRow = colorRow("\u5f3a\u8c03", "#C8EF6A", 0xFFC8EF6A, "accent");
        colorRowsByKey.put("background", bgRow);
        colorRowsByKey.put("surface", sfRow);
        colorRowsByKey.put("accent", acRow);
        groupBody(colorCard).addView(bgRow);
        groupBody(colorCard).addView(sfRow);
        groupBody(colorCard).addView(acRow);
        content.addView(colorCard, cardLp(-1f, CARD_GAP));

        // ---------- 文本组 ----------
        //
        // 只在选中带文字的控件时出现：顶栏标题、输入框提示。
        // 选中颜色类控件时这一组隐藏，避免无关项占地方。
        textCard = groupCard("text", "\u6587\u672c", 1, true);
        textCard.setVisibility(GONE);

        textInput = new android.widget.EditText(context);
        textInput.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        textInput.setTypeface(OxFonts.regular(context));
        textInput.setSingleLine(true);
        textInput.setPadding(dp(11), 0, dp(11), 0);
        textInput.setTag("textInput");
        textInput.addTextChangedListener(new android.text.TextWatcher() {
            @Override public void beforeTextChanged(CharSequence c, int a, int b, int d) { }
            @Override public void onTextChanged(CharSequence c, int a, int b, int d) { }
            @Override public void afterTextChanged(android.text.Editable e) {
                if (onTextChanged != null && !pickedId.isEmpty()) {
                    onTextChanged.onTextChanged(pickedId, e.toString());
                }
            }
        });
        LinearLayout.LayoutParams tiLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(40));
        tiLp.leftMargin = dp(CARD_PAD);
        tiLp.rightMargin = dp(CARD_PAD);
        tiLp.bottomMargin = dp(CARD_PAD);
        groupBody(textCard).addView(textInput, tiLp);
        content.addView(textCard, cardLp(-1f, CARD_GAP));

        // ---------- 强调色取色器 ----------
        LinearLayout pickerCard = new LinearLayout(context);
        pickerCard.setOrientation(LinearLayout.VERTICAL);
        pickerCard.setPadding(dp(CARD_PAD), dp(CARD_PAD), dp(CARD_PAD), dp(CARD_PAD));
        pickerCard.setTag("pickerCard");

        // 标题行：强调色 + 色块 + hex
        LinearLayout accentHead = new LinearLayout(context);
        accentHead.setOrientation(LinearLayout.HORIZONTAL);
        accentHead.setGravity(Gravity.CENTER_VERTICAL);

        TextView accentLabel = new TextView(context);
        accentLabel.setText("\u5f3a\u8c03\u8272");
        accentLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, GROUP_SP);
        accentLabel.setTypeface(OxFonts.regular(context));
        accentLabel.setIncludeFontPadding(false);
        accentHead.addView(accentLabel, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        accentSwatch = new View(context);
        accentSwatch.setTag("accentSwatch");
        LinearLayout.LayoutParams asLp = new LinearLayout.LayoutParams(
                dp(26), dp(26));
        asLp.rightMargin = dp(10);
        accentHead.addView(accentSwatch, asLp);

        accentHex = new TextView(context);
        accentHex.setTextSize(TypedValue.COMPLEX_UNIT_SP, HEX_SP);
        accentHex.setTypeface(OxFonts.mono());
        accentHex.setIncludeFontPadding(false);
        accentHead.addView(accentHex, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        pickerCard.addView(accentHead, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(53)));

        // 色相条
        hueBar = new HueBar(context);
        LinearLayout.LayoutParams hueLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(HUE_H));
        hueLp.topMargin = dp(14);
        pickerCard.addView(hueBar, hueLp);

        // 明度条
        valueBar = new ValueBar(context);
        LinearLayout.LayoutParams valLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(VALUE_H));
        valLp.topMargin = dp(BAR_GAP);
        pickerCard.addView(valueBar, valLp);

        // hex 输入 + 应用
        LinearLayout inputRow = new LinearLayout(context);
        inputRow.setOrientation(LinearLayout.HORIZONTAL);
        inputRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams inputRowLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(INPUT_H));
        inputRowLp.topMargin = dp(13);

        hexInput = new android.widget.EditText(context);
        hexInput.setTextSize(TypedValue.COMPLEX_UNIT_SP, INPUT_SP);
        hexInput.setTypeface(OxFonts.mono());
        hexInput.setSingleLine(true);
        hexInput.setGravity(Gravity.CENTER_VERTICAL);
        hexInput.setPadding(dp(12), 0, dp(12), 0);
        hexInput.setTag("hexInput");
        hexInput.setText("#C8EF6A");
        inputRow.addView(hexInput, new LinearLayout.LayoutParams(
                0, dp(INPUT_H), 1f));

        applyBtn = new TextView(context);
        applyBtn.setText("\u5e94\u7528");
        applyBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, INPUT_SP);
        applyBtn.setTypeface(OxFonts.medium(context));
        applyBtn.setIncludeFontPadding(false);
        applyBtn.setGravity(Gravity.CENTER);
        applyBtn.setClickable(true);
        applyBtn.setContentDescription("应用");
        applyBtn.setFocusable(true);
        applyBtn.setTag("apply");
        LinearLayout.LayoutParams applyLp = new LinearLayout.LayoutParams(
                dp(APPLY_W), dp(INPUT_H));
        applyLp.leftMargin = dp(8);
        inputRow.addView(applyBtn, applyLp);

        pickerCard.addView(inputRow, inputRowLp);

        // 预设色块
        presetRow = new LinearLayout(context);
        presetRow.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams presetLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(PRESET));
        presetLp.topMargin = dp(11);
        for (int i = 0; i < PRESETS.length; i++) {
            final int presetColor = PRESETS[i];
            View sw = new View(context);
            sw.setTag("preset:" + i);
            GradientDrawable pd = new GradientDrawable();
            pd.setShape(GradientDrawable.RECTANGLE);
            pd.setColor(presetColor);
            pd.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_SMALL));
            sw.setBackground(pd);
            sw.setClickable(true);
            sw.setContentDescription("开关");
            sw.setFocusable(true);
            LinearLayout.LayoutParams swLp = new LinearLayout.LayoutParams(
                    dp(PRESET), dp(PRESET));
            if (i > 0) swLp.leftMargin = dp(PRESET_GAP);
            // 点色块直接应用，不用再点「应用」
            sw.setOnClickListener(v -> {
                setColorToken(editingToken, presetColor);
                setAccent(String.format("#%06X", 0xFFFFFF & presetColor), presetColor);
                if (hexInput != null) {
                    hexInput.setText(String.format("#%06X", 0xFFFFFF & presetColor));
                }
                if (onApplyColor != null) onApplyColor.onApplyColor(presetColor);
                org.telegram.ox.ui.motion.OxMotion.press(v);
            });
            presetRow.addView(sw, swLp);
        }
        pickerCard.addView(presetRow, presetLp);

        content.addView(pickerCard, cardLp(-1f, CARD_GAP));

        // ---------- 排版组 ----------
        // 正文字号 12..22sp，行高 1.2..2.2x
        LinearLayout typeCard = groupCard("type", "\u6392\u7248", 2, true);
        View bodySizeSlider = sliderRow("\u6b63\u6587\u5b57\u53f7",
                "16sp", "12sp", "22sp", 0.4f,
                p -> Math.round(12 + p * 10) + "sp",
                p -> setToken("bodySize", Math.round(12 + p * 10)));
        View lineHeightSlider = sliderRow("\u884c\u9ad8",
                "1.7x", "1.2x", "2.2x", 0.5f,
                p -> String.format(java.util.Locale.US, "%.1fx", 1.2f + p),
                p -> setToken("lineHeight", Math.round((1.2f + p) * 10) / 10f));
        sliderRowsByKey.put("bodySize", bodySizeSlider);
        sliderRowsByKey.put("lineHeight", lineHeightSlider);
        groupBody(typeCard).addView(bodySizeSlider);
        groupBody(typeCard).addView(lineHeightSlider);
        content.addView(typeCard, cardLp(-1f, CARD_GAP));

        // ---------- 形状组 ----------
        // 圆角 0..32dp，边框 0..4dp
        LinearLayout shapeCard = groupCard("shape", "\u5f62\u72b6", 2, false);
        View radiusSlider = sliderRow("\u5706\u89d2",
                "23dp", "0dp", "32dp", 0.72f,
                p -> Math.round(p * 32) + "dp",
                p -> setToken("radius", Math.round(p * 32)));
        View borderSlider = sliderRow("\u8fb9\u6846",
                "1.0dp", "0dp", "4dp", 0.25f,
                p -> String.format(java.util.Locale.US, "%.1fdp", p * 4),
                p -> setToken("borderWidth", Math.round(p * 40) / 10f));
        sliderRowsByKey.put("radius", radiusSlider);
        sliderRowsByKey.put("borderWidth", borderSlider);
        groupBody(shapeCard).addView(radiusSlider);
        groupBody(shapeCard).addView(borderSlider);
        content.addView(shapeCard, cardLp(-1f, CARD_GAP));

        // ---------- 动效组 ----------
        // 时长 0..600ms，缓动 0..1
        LinearLayout motionCard = groupCard("motion", "\u52a8\u6548", 2, false);
        View durationSlider = sliderRow("\u65f6\u957f",
                "240ms", "0ms", "600ms", 0.4f,
                p -> Math.round(p * 600) + "ms",
                p -> setToken("duration", Math.round(p * 600)));
        View easingSlider = sliderRow("\u7f13\u52a8",
                "0.30", "0", "1", 0.3f,
                p -> String.format(java.util.Locale.US, "%.2f", p),
                p -> setToken("easing", Math.round(p * 100) / 100f));
        sliderRowsByKey.put("duration", durationSlider);
        sliderRowsByKey.put("easing", easingSlider);
        groupBody(motionCard).addView(durationSlider);
        groupBody(motionCard).addView(easingSlider);
        content.addView(motionCard, cardLp(-1f, CARD_GAP));

        scroll.addView(content, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        addView(root, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // 事件
        back.setOnClickListener(v -> {
            if (onBack != null) onBack.onBack();
        });
        org.telegram.ox.ui.motion.OxMotion.press(back);
        saveView.setOnClickListener(v -> {
            if (onSave != null) onSave.onSave();
        });
        org.telegram.ox.ui.motion.OxMotion.press(saveView);
        pickerBtn.setOnClickListener(v -> {
            if (onPicker != null) onPicker.onPicker();
        });
        org.telegram.ox.ui.motion.OxMotion.press(pickerBtn);
        applyBtn.setOnClickListener(v -> {
            // 从 HEX 输入框读颜色，写进当前编辑的令牌。
            int c = hexInput != null
                    ? parseHex(hexInput.getText().toString(), 0xFFC8EF6A)
                    : 0xFFC8EF6A;
            setColorToken(editingToken, c);
            setAccent(String.format("#%06X", 0xFFFFFF & c), c);
            if (onApplyColor != null) onApplyColor.onApplyColor(c);
        });
        org.telegram.ox.ui.motion.OxMotion.press(applyBtn);

        setPicked("\u5df2\u9009\u4e2d \u00b7 \u6d88\u606f\u6c14\u6ce1\u5706\u89d2");
        hueBar.setOnPickHue(color -> {
            String hex = String.format("#%06X", 0xFFFFFF & color);
            setAccent(hex, color);
            setColorToken(editingToken, color);
        });
        valueBar.setOnPickValue(color -> {
            String hex = String.format("#%06X", 0xFFFFFF & color);
            accentHex.setText(hex);
            if (hexInput != null) hexInput.setText(hex);
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setColor(color);
            d.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_SMALL));
            accentSwatch.setBackground(d);
            setColorToken(editingToken, color);
        });
        syncFromDocument();
        applyStyle();
    }

    // ---------- 对外 ----------

    public void setOnBack(@Nullable OnBack l) {
        this.onBack = l;
    }

    public void setOnSave(@Nullable OnSave l) {
        this.onSave = l;
    }

    /** 作用域按钮的监听。 */
    @Nullable private OnScope onScope;

    /** 作用域按钮（顶栏，保存左边）。 */
    @Nullable private TextView scopeView;

    /** 当前作用域：null = 全局。 */
    @Nullable private String currentScope;

    public void setOnScope(@Nullable OnScope l) {
        onScope = l;
    }

    /**
     * 设置当前作用域并刷新按钮文案。
     *
     * @param scope null = 全局，或 {@code "dialog:<id>"} / {@code "agent:<id>"}
     * @param label 按钮上显示的文字（null 时用「全局」）
     */
    public void setScope(@Nullable String scope, @Nullable String label) {
        currentScope = scope;
        if (scopeView != null) {
            scopeView.setText(label == null || label.isEmpty() ? "\u5168\u5c40" : label);
        }
        syncFromDocument();
        applyStyle();
    }

    /**
     * 从当前 SkinEngine 文档及当前选中作用域回填全部滑块、色块和预览卡（LIVE09 / S05）。
     */
    public void syncFromDocument() {
        org.telegram.ox.ui.skin.SkinDocument doc =
                org.telegram.ox.ui.skin.SkinEngine.document();
        org.telegram.ox.ui.skin.ScopeKey sk = resolveScopeKey();
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, sk);
        ResolvedStyle chat = SkinEngine.resolve("chat", null, SkinEngine.STATE_DEFAULT, sk);
        ResolvedStyle header = SkinEngine.resolve("header", null, SkinEngine.STATE_DEFAULT, sk);

        int bg = page.color("background", 0xFFF6F2E9);
        int sf = page.color("surface", 0xFFFFFCF3);
        int ac = page.color("accent", 0xFFC8EF6A);
        updateColorRowView(colorRowsByKey.get("background"), bg);
        updateColorRowView(colorRowsByKey.get("surface"), sf);
        updateColorRowView(colorRowsByKey.get("accent"), ac);
        int activeColor = "background".equals(editingToken) ? bg
                : ("surface".equals(editingToken) ? sf : ac);
        setAccent(String.format("#%06X", 0xFFFFFF & activeColor), activeColor);

        float bodySize = chat.dimen("bodySize", -1f);
        if (bodySize <= 0f && doc != null) {
            double flat = doc.tokens.optDouble("bodySize", -1.0);
            if (flat > 0) bodySize = (float) flat;
            else {
                org.json.JSONObject t = doc.tokens.optJSONObject("type");
                org.json.JSONObject b = t == null ? null : t.optJSONObject("body");
                if (b != null) bodySize = (float) b.optDouble("size", 16.0);
            }
        }
        if (bodySize <= 0f) bodySize = 16f;
        bodySize = Math.max(12f, Math.min(22f, bodySize));
        updateSliderRowView(sliderRowsByKey.get("bodySize"),
                (bodySize - 12f) / 10f, Math.round(bodySize) + "sp");

        float lineHeight = chat.dimen("lineHeight", -1f);
        if (lineHeight <= 0f && doc != null) {
            double flat = doc.tokens.optDouble("lineHeight", -1.0);
            if (flat > 0) lineHeight = (float) flat;
            else {
                org.json.JSONObject t = doc.tokens.optJSONObject("type");
                org.json.JSONObject b = t == null ? null : t.optJSONObject("body");
                if (b != null) lineHeight = (float) b.optDouble("lineHeightCjk",
                        b.optDouble("lineHeight", 1.7));
            }
        }
        if (lineHeight <= 0f) lineHeight = 1.7f;
        lineHeight = Math.max(1.2f, Math.min(2.2f, lineHeight));
        updateSliderRowView(sliderRowsByKey.get("lineHeight"),
                lineHeight - 1.2f, String.format(java.util.Locale.US, "%.1fx", lineHeight));

        float radius = chat.dimen("radius", header.dimen("radius", -1f));
        if (radius < 0f && doc != null) {
            radius = (float) doc.tokens.optDouble("radius", 23.0);
        }
        if (radius < 0f) radius = 23f;
        radius = Math.max(0f, Math.min(32f, radius));
        updateSliderRowView(sliderRowsByKey.get("radius"),
                radius / 32f, Math.round(radius) + "dp");

        float borderW = chat.dimen("borderWidth", header.dimen("borderWidth", -1f));
        if (borderW < 0f && doc != null) {
            borderW = (float) doc.tokens.optDouble("borderWidth", 1.0);
        }
        if (borderW < 0f) borderW = 1f;
        borderW = Math.max(0f, Math.min(4f, borderW));
        updateSliderRowView(sliderRowsByKey.get("borderWidth"),
                borderW / 4f, String.format(java.util.Locale.US, "%.1fdp", borderW));

        float duration = chat.dimen("duration", -1f);
        if (duration < 0f && doc != null) {
            double flat = doc.tokens.optDouble("duration", -1.0);
            if (flat >= 0) duration = (float) flat;
            else {
                org.json.JSONObject m = doc.tokens.optJSONObject("motion");
                org.json.JSONObject d = m == null ? null : m.optJSONObject("duration");
                org.json.JSONObject base = d == null ? null : d.optJSONObject("base");
                if (base != null) duration = (float) base.optDouble("ms", 240.0);
            }
        }
        if (duration < 0f) duration = 240f;
        duration = Math.max(0f, Math.min(600f, duration));
        updateSliderRowView(sliderRowsByKey.get("duration"),
                duration / 600f, Math.round(duration) + "ms");

        float easing = chat.dimen("easing", -1f);
        if (easing < 0f && doc != null) {
            easing = (float) doc.tokens.optDouble("easing", 0.3);
        }
        if (easing < 0f) easing = 0.3f;
        easing = Math.max(0f, Math.min(1f, easing));
        updateSliderRowView(sliderRowsByKey.get("easing"),
                easing, String.format(java.util.Locale.US, "%.2f", easing));
    }

    private void updateColorRowDisplay(@NonNull String key, @NonNull Object value) {
        View row = colorRowsByKey.get(key);
        if (row == null) return;
        int parsed = parseHex(value.toString(), 0xFFC8EF6A);
        updateColorRowView(row, parsed);
    }

    private void updateColorRowView(@Nullable View row, int color) {
        if (row == null) return;
        String hex = String.format("#%06X", 0xFFFFFF & color);
        View h = row.findViewWithTag("rowHex");
        if (h instanceof TextView) ((TextView) h).setText(hex);
        View sw = row.findViewWithTag("rowSwatch");
        if (sw != null) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setColor(color);
            d.setCornerRadius(dp(SWATCH_RADIUS));
            d.setStroke(dp(1), 0x2E000000);
            sw.setBackground(d);
        }
    }

    private static void updateSliderRowView(@Nullable View row, float progress, @NonNull String text) {
        if (row == null) return;
        View val = row.findViewWithTag("sliderValue");
        if (val instanceof TextView) ((TextView) val).setText(text);
        if (row instanceof ViewGroup) {
            ViewGroup g = (ViewGroup) row;
            for (int i = 0; i < g.getChildCount(); i++) {
                View c = g.getChildAt(i);
                if (c instanceof SliderTrack) {
                    ((SliderTrack) c).setProgress(progress);
                }
            }
        }
    }

    /** 当前作用域，null = 全局。 */
    @Nullable
    public String getScope() {
        return currentScope;
    }

    public void setOnPicker(@Nullable OnPicker l) {
        this.onPicker = l;
    }

    public void setOnApplyColor(@Nullable OnApplyColor l) {
        this.onApplyColor = l;
    }

    /**
     * 设置已选中的项。
     *
     * <p>带文字的控件（顶栏标题、输入框提示）选中时，文本组出现，
     * 输入框里放当前文字。其余控件选中时文本组隐藏。
     */
    public void setPickedSize(int w, int h, @NonNull String label) {
        setPicked(label);
        if (previewCard == null || w <= 0 || h <= 0) return;
        try {
            int screenW = getResources().getDisplayMetrics().widthPixels;
            int maxW = (int) (screenW * 0.9f);
            int maxH = dp(220);
            float scale = Math.min(1f, Math.min(
                    (float) maxW / w, (float) maxH / h));
            int targetW = Math.max(dp(80), Math.round(w * scale));
            int targetH = Math.max(dp(40), Math.round(h * scale));
            LinearLayout.LayoutParams lp = previewCard.getLayoutParams() instanceof LinearLayout.LayoutParams
                    ? (LinearLayout.LayoutParams) previewCard.getLayoutParams()
                    : new LinearLayout.LayoutParams(
                            LinearLayout.LayoutParams.MATCH_PARENT, dp(PREVIEW_H));
            lp.width = targetW;
            lp.height = targetH;
            previewCard.setLayoutParams(lp);
            previewCard.requestLayout();
        } catch (Throwable ignored) {
            // 尺寸调整失败不影响微调
        }
    }

    public void setPicked(@NonNull String label) {
        pickedLabel.setText(label);
        pickedId = label;
        if (textCard == null) return;
        String current = currentTextFor(label);
        if (current == null) {
            textCard.setVisibility(GONE);
        } else {
            textCard.setVisibility(VISIBLE);
            if (textInput != null && !textInput.getText().toString().equals(current)) {
                textInput.setText(current);
            }
        }
    }

    /** 选中项对应的当前文字。没有文字的控件返回 null。 */
    @Nullable
    private String currentTextFor(@NonNull String id) {
        if (id.contains("\u6807\u9898") || id.contains("title")) {
            return org.telegram.ox.ui.chat.OxChatSpec.headerTitle;
        }
        if (id.contains("\u8f93\u5165") || id.contains("composer")) {
            return org.telegram.ox.ui.chat.OxChatSpec.composerHint;
        }
        return null;
    }

    public void setOnTextChanged(@Nullable OnTextChanged l) {
        this.onTextChanged = l;
    }

    /** 设置当前强调色。 */
    public void setAccent(@NonNull String hex, int color) {
        accentHex.setText(hex);
        if (hexInput != null && !hexInput.getText().toString().equals(hex)) {
            hexInput.setText(hex);
        }
        hexInput.setText(hex);
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setColor(color);
        d.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_SMALL));
        accentSwatch.setBackground(d);
        hueBar.setColor(color);
        valueBar.setBaseColor(color);
    }

    public void onSkinChanged() {
        applyStyle();
    }

    // ---------- 内部 ----------

    @NonNull
    private LinearLayout.LayoutParams cardLp(float heightDp, float topGap) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                heightDp < 0 ? ViewGroup.LayoutParams.WRAP_CONTENT : dp(heightDp));
        lp.topMargin = dp(topGap);
        return lp;
    }

    /** 一行预览：头像 + 文字。out 为 true 时头像在右。 */
    @NonNull
    private View previewLine(@NonNull String avatar, @NonNull String text, boolean out) {
        LinearLayout row = new LinearLayout(getContext());
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);

        TextView av = new TextView(getContext());
        av.setText(avatar);
        av.setTextSize(TypedValue.COMPLEX_UNIT_SP, 10);
        av.setTypeface(OxFonts.regular(getContext()));
        av.setIncludeFontPadding(false);
        av.setGravity(Gravity.CENTER);
        av.setTag(out ? "previewAvatarOut" : "previewAvatarIn");

        TextView tv = new TextView(getContext());
        tv.setText(text);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, PREVIEW_SP);
        tv.setTypeface(OxFonts.regular(getContext()));
        tv.setIncludeFontPadding(false);
        tv.setTag(out ? "previewTextOut" : "previewTextIn");

        if (out) {
            row.addView(tv, new LinearLayout.LayoutParams(
                    0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
            LinearLayout.LayoutParams avLp = new LinearLayout.LayoutParams(
                    dp(PREVIEW_AVATAR), dp(PREVIEW_AVATAR));
            avLp.leftMargin = dp(9);
            row.addView(av, avLp);
        } else {
            LinearLayout.LayoutParams avLp = new LinearLayout.LayoutParams(
                    dp(PREVIEW_AVATAR), dp(PREVIEW_AVATAR));
            avLp.rightMargin = dp(9);
            row.addView(av, avLp);
            row.addView(tv, new LinearLayout.LayoutParams(
                    0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        }

        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(PREVIEW_LINE_H));
        if (!out) lp.bottomMargin = dp(PREVIEW_LINE_GAP);
        row.setLayoutParams(lp);
        return row;
    }

    /** 一个折叠组：标题行（标题 + 项数徽章 + 色点 + 箭头）+ 内容。 */
    @NonNull
    private LinearLayout groupCard(@NonNull String id, @NonNull String title, int count,
                                   boolean expanded) {
        LinearLayout card = new LinearLayout(getContext());
        card.setOrientation(LinearLayout.VERTICAL);
        card.setTag("group:" + id);

        LinearLayout head = new LinearLayout(getContext());
        head.setOrientation(LinearLayout.HORIZONTAL);
        head.setGravity(Gravity.CENTER_VERTICAL);
        head.setPadding(dp(CARD_PAD), 0, dp(CARD_PAD), 0);

        TextView t = new TextView(getContext());
        t.setText(title);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, GROUP_SP);
        t.setTypeface(OxFonts.medium(getContext()));
        t.setIncludeFontPadding(false);
        t.setTag("groupTitle");
        head.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView badge = new TextView(getContext());
        badge.setText(count + " \u9879");
        badge.setTextSize(TypedValue.COMPLEX_UNIT_SP, BADGE_SP);
        badge.setTypeface(OxFonts.regular(getContext()));
        badge.setIncludeFontPadding(false);
        badge.setGravity(Gravity.CENTER);
        badge.setPadding(dp(BADGE_PAD_H), 0, dp(BADGE_PAD_H), 0);
        badge.setTag("badge");
        LinearLayout.LayoutParams badgeLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(BADGE_H));
        badgeLp.leftMargin = dp(9);
        head.addView(badge, badgeLp);

        View spacer = new View(getContext());
        head.addView(spacer, new LinearLayout.LayoutParams(0, 1, 1f));

        // 色点
        LinearLayout dots = new LinearLayout(getContext());
        dots.setOrientation(LinearLayout.HORIZONTAL);
        dots.setGravity(Gravity.CENTER_VERTICAL);
        dots.setTag("dots");
        head.addView(dots, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        ImageView arrow = new ImageView(getContext());
        arrow.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        arrow.setImageDrawable(new OxIconDrawable(OxIcons.get("arrowDown")));
        arrow.setTag("groupArrow");
        LinearLayout.LayoutParams arrowLp = new LinearLayout.LayoutParams(
                dp(ARROW), dp(ARROW));
        arrowLp.leftMargin = dp(17);
        head.addView(arrow, arrowLp);

        card.addView(head, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(GROUP_HEAD_H)));

        // 内容容器：折叠时整块隐藏。
        //
        // Q01 要求「重做折叠和控件功能」。原来 groupCard 只画了箭头，
        // 没有任何点击逻辑——箭头是装饰，点了不会折叠。这里给标题行绑
        // 点击，把内容行装进独立容器，折叠时隐藏容器、箭头转 90 度。
        LinearLayout body = new LinearLayout(getContext());
        body.setOrientation(LinearLayout.VERTICAL);
        body.setTag("groupBody");
        body.setVisibility(expanded ? View.VISIBLE : View.GONE);
        card.addView(body, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 箭头初始方向：展开时朝下，收起时朝右。
        arrow.setRotation(expanded ? 0f : -90f);

        final boolean[] open = {expanded};
        head.setClickable(true);
        head.setFocusable(true);
        head.setContentDescription(title + "，点击" + (expanded ? "收起" : "展开"));
        head.setOnClickListener(v -> {
            open[0] = !open[0];
            // 内容用 unfold 展开/收起，跟箭头动画同步（B06）。
            //
            // 原来是 setVisibility 硬切：箭头转 160ms，内容瞬间出现/消失，
            // 两者节奏对不上。unfold 会做高度动画，减少动态时直接 settle。
            org.telegram.ox.ui.motion.OxMotion.unfold(body, open[0]);
            arrow.animate().rotation(open[0] ? 0f : -90f)
                    .setDuration(org.telegram.ox.ui.motion.OxMotion.duration("fast"))
                    .start();
            head.setContentDescription(title + "，点击" + (open[0] ? "收起" : "展开"));
            org.telegram.ox.ui.motion.OxHaptic.play(head,
                    org.telegram.ox.ui.motion.OxHaptic.Kind.TAP);
        });
        org.telegram.ox.ui.motion.OxMotion.press(head);

        return card;
    }

    /**
     * 取一个组的内容容器。
     *
     * <p>调用方把内容行加到这里，而不是直接加到 card 上——否则折叠时
     * 内容不会跟着隐藏。
     */
    @NonNull
    private LinearLayout groupBody(@NonNull LinearLayout card) {
        for (int i = 0; i < card.getChildCount(); i++) {
            View c = card.getChildAt(i);
            if ("groupBody".equals(c.getTag()) && c instanceof LinearLayout) {
                return (LinearLayout) c;
            }
        }
        // 理论上不会走到这里；返回 card 本身至少不会崩。
        return card;
    }

    /** 一行颜色：名字 + hex + 色块。 */
    @NonNull
    private View colorRow(@NonNull String name, @NonNull String hex, int color) {
        return colorRow(name, hex, color, null);
    }

    /**
     * 一行颜色。
     *
     * @param name  名字
     * @param hex   色值文字
     * @param color 色块颜色
     * @param token 令牌名，点这行把它设成当前编辑目标；可空
     */
    private View colorRow(@NonNull String name, @NonNull String hex, int color,
                          @Nullable String token) {
        LinearLayout row = new LinearLayout(getContext());
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(CARD_PAD), 0, dp(CARD_PAD), 0);

        TextView n = new TextView(getContext());
        n.setText(name);
        n.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_SP);
        n.setTypeface(OxFonts.regular(getContext()));
        n.setIncludeFontPadding(false);
        n.setTag("rowName");
        row.addView(n, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView h = new TextView(getContext());
        h.setText(hex);
        h.setTextSize(TypedValue.COMPLEX_UNIT_SP, HEX_SP);
        h.setTypeface(OxFonts.mono());
        h.setIncludeFontPadding(false);
        h.setTag("rowHex");
        LinearLayout.LayoutParams hLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        hLp.rightMargin = dp(10);
        row.addView(h, hLp);

        View sw = new View(getContext());
        sw.setTag("rowSwatch");
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setColor(color);
        d.setCornerRadius(dp(SWATCH_RADIUS));
        // 边框 18% 黑：浅色块（#F6F2E9）在浅底上也能看出边界。
        d.setStroke(dp(1), 0x2E000000);
        sw.setBackground(d);
        row.addView(sw, new LinearLayout.LayoutParams(dp(SWATCH), dp(SWATCH)));

        row.setMinimumHeight(dp(ROW_H));

        // 点这行：把它设成当前编辑目标，取色器跟着切过去。
        if (token != null) {
            row.setTag("colorRow:" + token);
            row.setClickable(true);
            // F-09：微调行。
            row.setContentDescription("\u5fae\u8c03\u884c");
            row.setFocusable(true);
            row.setOnClickListener(v -> {
                editingToken = token;
                editingLabel = name;
                setPicked("\u5df2\u9009\u4e2d \u00b7 " + name);
                String curHex = h.getText() == null ? hex : h.getText().toString();
                int curColor = parseHex(curHex, color);
                setAccent(curHex, curColor);
                org.telegram.ox.ui.motion.OxMotion.press(row);
            });
        }
        return row;
    }

    /** 一行滑块：标签 + 数值 + 轨道 + 范围。 */
    @NonNull
    /**
     * 一行滑块。
     *
     * @param label   名字
     * @param value   当前值（显示用）
     * @param min     下界（显示用）
     * @param max     上界（显示用）
     * @param progress 0..1 的进度
     */
    private View sliderRow(@NonNull String label, @NonNull String value,
                           @NonNull String min, @NonNull String max, float progress) {
        return sliderRow(label, value, min, max, progress, null, null);
    }

    /**
     * 一行滑块，带拖动回调。
     *
     * @param label    名字
     * @param value    当前值（显示用）
     * @param min      下界
     * @param max      上界
     * @param progress 0..1 的进度
     * @param fmt      把 0..1 进度格式化成显示文字，可空
     * @param onDrag   拖动回调，参数是 0..1 进度，可空
     */
    private View sliderRow(@NonNull String label, @NonNull String value,
                           @NonNull String min, @NonNull String max, float progress,
                           @Nullable java.util.function.Function<Float, String> fmt,
                           @Nullable java.util.function.Consumer<Float> onDrag) {
        LinearLayout col = new LinearLayout(getContext());
        col.setOrientation(LinearLayout.VERTICAL);
        col.setPadding(dp(CARD_PAD), 0, dp(CARD_PAD), 0);
        col.setMinimumHeight(dp(SLIDER_ROW_H));

        // 标签 + 数值
        LinearLayout head = new LinearLayout(getContext());
        head.setOrientation(LinearLayout.HORIZONTAL);
        head.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams headLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(19));
        headLp.topMargin = dp(10);

        TextView l = new TextView(getContext());
        l.setText(label);
        l.setTextSize(TypedValue.COMPLEX_UNIT_SP, SLIDER_LABEL_SP);
        l.setTypeface(OxFonts.regular(getContext()));
        l.setIncludeFontPadding(false);
        l.setTag("sliderLabel");
        head.addView(l, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView v = new TextView(getContext());
        v.setText(value);
        v.setTextSize(TypedValue.COMPLEX_UNIT_SP, SLIDER_VALUE_SP);
        v.setTypeface(OxFonts.medium(getContext()));
        v.setIncludeFontPadding(false);
        v.setTag("sliderValue");
        head.addView(v, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        col.addView(head, headLp);

        // 轨道
        SliderTrack track = new SliderTrack(getContext());
        track.setProgress(progress);
        if (onDrag != null || fmt != null) {
            track.setOnProgress(p -> {
                if (fmt != null) v.setText(fmt.apply(p));
                if (onDrag != null) onDrag.accept(p);
            });
        }
        LinearLayout.LayoutParams trackLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(SLIDER_H + THUMB));
        trackLp.topMargin = dp(8);
        col.addView(track, trackLp);

        // 范围
        LinearLayout range = new LinearLayout(getContext());
        range.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams rangeLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(13));
        rangeLp.topMargin = dp(4);

        TextView mn = new TextView(getContext());
        mn.setText(min);
        mn.setTextSize(TypedValue.COMPLEX_UNIT_SP, SLIDER_RANGE_SP);
        mn.setTypeface(OxFonts.regular(getContext()));
        mn.setIncludeFontPadding(false);
        mn.setTag("sliderRange");
        range.addView(mn, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView mx = new TextView(getContext());
        mx.setText(max);
        mx.setTextSize(TypedValue.COMPLEX_UNIT_SP, SLIDER_RANGE_SP);
        mx.setTypeface(OxFonts.regular(getContext()));
        mx.setIncludeFontPadding(false);
        mx.setTag("sliderRange");
        range.addView(mx, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        col.addView(range, rangeLp);
        return col;
    }

    private void applyStyle() {
        org.telegram.ox.ui.skin.ScopeKey sk = resolveScopeKey();
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, sk);
        ResolvedStyle chatStyle = SkinEngine.resolve("chat", null, SkinEngine.STATE_DEFAULT, sk);
        int bg = page.color("background", 0xFFF6F2E9);
        int fg = page.color("foreground", 0xFF0A251F);
        int muted = page.color("muted", 0xFF666D60);
        int surface = page.color("surface", 0xFFFFFCF3);
        int sunken = page.color("surfaceSunken", 0xFFF1EEE5);
        int warm = page.color("accentSoft", 0xFFF6F0DC);
        int accent = page.color("accent", 0xFFC8EF6A);
        int accentOn = page.color("accentOn", 0xFF0A251F);
        int accentText = page.color("accentText", 0xFF567500);
        int border = page.color("borderColor", 0xFFDAD9CD);
        int ink = page.color("accentInk", 0xFF0A251F);

        root.setBackgroundColor(bg);
        titleView.setTextColor(fg);
        saveView.setTextColor(accentText);
        View back = root.findViewWithTag("back");
        if (back != null) ((ImageView) back).setColorFilter(fg);

        // 预览卡（实时预览字号、行高、圆角与描边宽度）
        float pvRadius = chatStyle.dimen("radius", CARD_RADIUS);
        float pvStroke = chatStyle.dimen("borderWidth", 1f);
        GradientDrawable pvDraw = new GradientDrawable();
        pvDraw.setShape(GradientDrawable.RECTANGLE);
        pvDraw.setColor(bg);
        pvDraw.setCornerRadius(dp(Math.max(0f, pvRadius)));
        pvDraw.setStroke(Math.max(0, dp(pvStroke)), border);
        previewCard.setBackground(pvDraw);

        for (String tag : new String[]{"previewAvatarIn", "previewAvatarOut"}) {
            View v = previewCard.findViewWithTag(tag);
            if (v == null) continue;
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            d.setColor(tag.endsWith("Out") ? warm : surface);
            d.setStroke(dp(1), border);
            v.setBackground(d);
            ((TextView) v).setTextColor(tag.endsWith("Out") ? accentText : muted);
        }
        float pvSp = org.telegram.ox.ui.chat.OxChatSpec.bodySp(sk);
        float pvLh = org.telegram.ox.ui.chat.OxChatSpec.bodyLineMult(sk);
        for (String tag : new String[]{"previewTextIn", "previewTextOut"}) {
            View v = previewCard.findViewWithTag(tag);
            if (v instanceof TextView) {
                TextView tv = (TextView) v;
                tv.setTextColor(fg);
                tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, pvSp);
                tv.setLineSpacing(0f, pvLh);
            }
        }

        // 已选中行
        GradientDrawable pickedDraw = new GradientDrawable();
        pickedDraw.setShape(GradientDrawable.RECTANGLE);
        pickedDraw.setColor(warm);
        pickedDraw.setCornerRadius(dp(PICKED_RADIUS));
        pickedRow.setBackground(pickedDraw);
        pickedLabel.setTextColor(accentText);
        View pickedIcon = pickedRow.findViewWithTag("pickedIcon");
        if (pickedIcon != null) ((ImageView) pickedIcon).setColorFilter(accentText);

        GradientDrawable pickerDraw = new GradientDrawable();
        pickerDraw.setShape(GradientDrawable.RECTANGLE);
        pickerDraw.setColor(ink);
        pickerDraw.setCornerRadius(dp(PICKER_RADIUS));
        pickerBtn.setBackground(pickerDraw);
        View pickerLabel = pickerBtn.findViewWithTag("pickerLabel");
        if (pickerLabel != null) ((TextView) pickerLabel).setTextColor(bg);
        View pickerIcon = pickerBtn.findViewWithTag("pickerIcon");
        if (pickerIcon != null) ((ImageView) pickerIcon).setColorFilter(bg);

        // 所有卡片底
        for (View v : findAll(content, "group:color")) styleCard(v, surface);
        for (View v : findAll(content, "group:type")) styleCard(v, surface);
        for (View v : findAll(content, "group:shape")) styleCard(v, surface);
        for (View v : findAll(content, "group:motion")) styleCard(v, surface);
        for (View v : findAll(content, "pickerCard")) styleCard(v, surface);

        // 组标题
        for (View v : findAll(content, "groupTitle")) ((TextView) v).setTextColor(fg);
        for (View v : findAll(content, "badge")) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setColor(sunken);
            d.setCornerRadius(dp(BADGE_RADIUS));
            v.setBackground(d);
            ((TextView) v).setTextColor(muted);
        }
        for (View v : findAll(content, "groupArrow")) ((ImageView) v).setColorFilter(muted);

        // 颜色行
        for (View v : findAll(content, "rowName")) ((TextView) v).setTextColor(fg);
        for (View v : findAll(content, "rowHex")) ((TextView) v).setTextColor(muted);

        // 取色器
        accentHex.setTextColor(muted);
        if (hexInput != null) hexInput.setTextColor(fg);
        // HEX 输入框：surface 底 + border 描边。
        // 只用 sunken 的话跟页面底只差 1.04:1，看不出是输入框。
        GradientDrawable inputDraw = new GradientDrawable();
        inputDraw.setShape(GradientDrawable.RECTANGLE);
        inputDraw.setColor(surface);
        inputDraw.setCornerRadius(dp(INPUT_RADIUS));
        // 边框用 muted，过 WCAG 非文本 3:1。
        inputDraw.setStroke(dp(1), muted);
        hexInput.setBackground(inputDraw);
        hexInput.setTextColor(fg);

        GradientDrawable applyDraw = new GradientDrawable();
        applyDraw.setShape(GradientDrawable.RECTANGLE);
        applyDraw.setColor(accent);
        applyDraw.setCornerRadius(dp(INPUT_RADIUS));
        applyBtn.setBackground(applyDraw);
        applyBtn.setTextColor(accentOn);

        // 预设色块：只更新圆角，颜色各自保留。
        // 原来这里无条件刷成 accent，五个色块全变同一个绿。
        for (int i = 0; i < presetRow.getChildCount(); i++) {
            View sw = presetRow.getChildAt(i);
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setCornerRadius(dp(PRESET_RADIUS));
            d.setColor(PRESETS[i % PRESETS.length]);
            sw.setBackground(d);
        }

        // 滑块
        for (View v : findAll(content, "sliderLabel")) ((TextView) v).setTextColor(fg);
        for (View v : findAll(content, "sliderValue")) ((TextView) v).setTextColor(fg);
        for (View v : findAll(content, "sliderRange")) ((TextView) v).setTextColor(muted);
    }

    private void styleCard(@NonNull View v, int color) {
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setColor(color);
        d.setCornerRadius(dp(CARD_RADIUS));
        v.setBackground(d);
    }

    /** 递归找所有带指定 tag 的 View。 */
    @NonNull
    private static java.util.List<View> findAll(@NonNull View rootView, @NonNull String tag) {
        java.util.List<View> out = new java.util.ArrayList<>();
        collect(rootView, tag, out);
        return out;
    }

    private static void collect(@NonNull View v, @NonNull String tag,
                                @NonNull java.util.List<View> out) {
        if (tag.equals(v.getTag())) out.add(v);
        if (v instanceof ViewGroup) {
            ViewGroup g = (ViewGroup) v;
            for (int i = 0; i < g.getChildCount(); i++) {
                collect(g.getChildAt(i), tag, out);
            }
        }
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }

    /** 色相条：从左到右是完整色环。 */
    private static final class HueBar extends View {

        @NonNull private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        @NonNull private final RectF rect = new RectF();
        private final float radius;

        @Nullable private java.util.function.IntConsumer onPickHue;

        HueBar(@NonNull Context context) {
            super(context);
            radius = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, BAR_RADIUS,
                    getResources().getDisplayMetrics());
            paint.setStyle(Paint.Style.FILL);
            setClickable(true);
        }

        void setOnPickHue(@Nullable java.util.function.IntConsumer l) {
            onPickHue = l;
        }

        @Override
        public boolean onTouchEvent(@NonNull android.view.MotionEvent event) {
            int action = event.getActionMasked();
            if (action == android.view.MotionEvent.ACTION_DOWN
                    || action == android.view.MotionEvent.ACTION_MOVE) {
                if (getParent() != null) getParent().requestDisallowInterceptTouchEvent(true);
                int w = Math.max(1, getWidth());
                float ratio = Math.max(0f, Math.min(1f, event.getX() / w));
                int rgb = 0xFF000000 | hsvToRgb(ratio * 360f, 0.85f, 0.95f);
                if (onPickHue != null) onPickHue.accept(rgb);
                return true;
            }
            return super.onTouchEvent(event);
        }

        @Override
        protected void onSizeChanged(int w, int h, int oldw, int oldh) {
            super.onSizeChanged(w, h, oldw, oldh);
            if (w <= 0) {
                paint.setShader(null);
                return;
            }
            int[] colors = new int[13];
            for (int i = 0; i <= 12; i++) {
                colors[i] = 0xFF000000 | hsvToRgb(i * 30f, 1f, 1f);
            }
            // Rasterize the static hue ramp once per width. Drawing the original
            // 13-stop shader caused the test emulator's renderer to exit; a
            // one-pixel strip also keeps that shader out of backdrop recordings.
            Bitmap strip = Bitmap.createBitmap(w, 1, Bitmap.Config.ARGB_8888);
            Paint ramp = new Paint(Paint.ANTI_ALIAS_FLAG);
            ramp.setShader(new LinearGradient(0, 0, w, 0, colors, null,
                    Shader.TileMode.CLAMP));
            new Canvas(strip).drawRect(0, 0, w, 1, ramp);
            paint.setShader(new BitmapShader(strip, Shader.TileMode.CLAMP,
                    Shader.TileMode.CLAMP));
        }

        @Override
        protected void onDraw(@NonNull Canvas canvas) {
            super.onDraw(canvas);
            rect.set(0, 0, getWidth(), getHeight());
            canvas.drawRoundRect(rect, radius, radius, paint);
        }

        void setColor(int color) {
            invalidate();
        }

        private static int hsvToRgb(float h, float s, float v) {
            int i = (int) (h / 60) % 6;
            float f = h / 60 - (int) (h / 60);
            int p = (int) (255 * v * (1 - s));
            int q = (int) (255 * v * (1 - f * s));
            int t = (int) (255 * v * (1 - (1 - f) * s));
            int vv = (int) (255 * v);
            switch (i) {
                case 0: return (vv << 16) | (t << 8) | p;
                case 1: return (q << 16) | (vv << 8) | p;
                case 2: return (p << 16) | (vv << 8) | t;
                case 3: return (p << 16) | (q << 8) | vv;
                case 4: return (t << 16) | (p << 8) | vv;
                default: return (vv << 16) | (p << 8) | q;
            }
        }
    }

    /** 明度条：从白到当前色到黑。 */
    private static final class ValueBar extends View {

        @NonNull private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        @NonNull private final RectF rect = new RectF();
        private final float radius;
        private int base = 0xFFC8EF6A;

        @Nullable private java.util.function.IntConsumer onPickValue;

        ValueBar(@NonNull Context context) {
            super(context);
            radius = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, BAR_RADIUS,
                    getResources().getDisplayMetrics());
            paint.setStyle(Paint.Style.FILL);
            setClickable(true);
        }

        void setOnPickValue(@Nullable java.util.function.IntConsumer l) {
            onPickValue = l;
        }

        @Override
        public boolean onTouchEvent(@NonNull android.view.MotionEvent event) {
            int action = event.getActionMasked();
            if (action == android.view.MotionEvent.ACTION_DOWN
                    || action == android.view.MotionEvent.ACTION_MOVE) {
                if (getParent() != null) getParent().requestDisallowInterceptTouchEvent(true);
                int w = Math.max(1, getWidth());
                float ratio = Math.max(0f, Math.min(1f, event.getX() / w));
                int c;
                if (ratio <= 0.5f) {
                    c = blendColor(0xFFFFFFFF, base, ratio * 2f);
                } else {
                    c = blendColor(base, 0xFF000000, (ratio - 0.5f) * 2f);
                }
                if (onPickValue != null) onPickValue.accept(c);
                return true;
            }
            return super.onTouchEvent(event);
        }

        private static int blendColor(int a, int b, float t) {
            float r = Math.max(0f, Math.min(1f, t));
            int rr = Math.round(android.graphics.Color.red(a) * (1f - r) + android.graphics.Color.red(b) * r);
            int gg = Math.round(android.graphics.Color.green(a) * (1f - r) + android.graphics.Color.green(b) * r);
            int bb = Math.round(android.graphics.Color.blue(a) * (1f - r) + android.graphics.Color.blue(b) * r);
            return 0xFF000000 | (rr << 16) | (gg << 8) | bb;
        }

        @Override
        protected void onSizeChanged(int w, int h, int oldw, int oldh) {
            super.onSizeChanged(w, h, oldw, oldh);
            rebuildShader(w);
        }

        /** 按当前底色重建渐变。宽度变了或者底色变了都要重建。 */
        private void rebuildShader(int w) {
            if (w <= 0) return;
            paint.setShader(new LinearGradient(0, 0, w, 0,
                    new int[]{0xFFFFFFFF, base, 0xFF000000},
                    new float[]{0f, 0.5f, 1f}, Shader.TileMode.CLAMP));
        }

        @Override
        protected void onDraw(@NonNull Canvas canvas) {
            super.onDraw(canvas);
            // 没 shader 时兜底重建一次，防止底色变了之后画成纯色
            if (paint.getShader() == null) rebuildShader(getWidth());
            rect.set(0, 0, getWidth(), getHeight());
            canvas.drawRoundRect(rect, radius, radius, paint);
        }

        void setBaseColor(int color) {
            base = color;
            // 不能把 shader 设 null：那样渐变就没了，只剩纯色。
            // 重建渐变，让中间色跟着新底色走。
            rebuildShader(getWidth());
            invalidate();
        }
    }

    /** 滑块轨道：底轨 + 已填充部分 + 圆点。 */
    private static final class SliderTrack extends View {

        @NonNull private final Paint trackPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        @NonNull private final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        @NonNull private final Paint thumbPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        @NonNull private final Paint thumbStroke = new Paint(Paint.ANTI_ALIAS_FLAG);
        private float progress = 0.5f;
        private final float trackH;
        private final float thumbR;

        SliderTrack(@NonNull Context context) {
            super(context);
            trackH = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, SLIDER_H,
                    getResources().getDisplayMetrics());
            thumbR = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, THUMB / 2f,
                    getResources().getDisplayMetrics());
            trackPaint.setColor(0xFFF1EEE5);
            fillPaint.setColor(0xFFC8EF6A);
            thumbPaint.setColor(0xFFFFFCF3);
            thumbStroke.setStyle(Paint.Style.STROKE);
            thumbStroke.setStrokeWidth(TypedValue.applyDimension(
                    TypedValue.COMPLEX_UNIT_DIP, 2, getResources().getDisplayMetrics()));
            thumbStroke.setColor(0xFF567500);
            // 不设 clickable 的话 onTouchEvent 收不到事件，滑块拖不动。
            setClickable(true);
            setFocusable(true);
        }

        void setProgress(float p) {
            progress = Math.max(0f, Math.min(1f, p));
            invalidate();
        }

        float progress() {
            return progress;
        }

        /** 拖动回调。参数是 0..1 的进度。 */
        interface OnProgress {
            void onProgress(float p);
        }

        @Nullable private OnProgress onProgress;

        void setOnProgress(@Nullable OnProgress l) {
            onProgress = l;
        }

        @Override
        public boolean onTouchEvent(@NonNull android.view.MotionEvent e) {
            if (!isEnabled()) return false;
            switch (e.getActionMasked()) {
                case android.view.MotionEvent.ACTION_DOWN:
                case android.view.MotionEvent.ACTION_MOVE: {
                    // 按下的位置换算成进度，圆点跟着手指走
                    float w = getWidth();
                    if (w <= 0) return false;
                    float p = Math.max(0f, Math.min(1f, e.getX() / w));
                    if (p != progress) {
                        progress = p;
                        invalidate();
                        if (onProgress != null) onProgress.onProgress(p);
                    }
                    // 拖动时禁止父 ScrollView 抢手势
                    if (getParent() != null) {
                        getParent().requestDisallowInterceptTouchEvent(true);
                    }
                    return true;
                }
                case android.view.MotionEvent.ACTION_UP:
                case android.view.MotionEvent.ACTION_CANCEL:
                    if (getParent() != null) {
                        getParent().requestDisallowInterceptTouchEvent(false);
                    }
                    return true;
                default:
                    return super.onTouchEvent(e);
            }
        }

        @Override
        protected void onDraw(@NonNull Canvas canvas) {
            super.onDraw(canvas);
            float cy = getHeight() / 2f;
            float r = trackH / 2f;
            // 底轨
            canvas.drawRoundRect(0, cy - r, getWidth(), cy + r, r, r, trackPaint);
            // 已填充
            float fillW = getWidth() * progress;
            canvas.drawRoundRect(0, cy - r, fillW, cy + r, r, r, fillPaint);
            // 圆点
            canvas.drawCircle(fillW, cy, thumbR, thumbPaint);
            canvas.drawCircle(fillW, cy, thumbR, thumbStroke);
        }
    }
}
