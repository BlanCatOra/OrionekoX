package org.telegram.ox.ui.shell;

import androidx.annotation.NonNull;
import org.telegram.ox.OxRuntime;

import android.content.Intent;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.Nullable;

import org.telegram.ox.OxMode;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.home.OxHomeData;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.settings.OxStartupSettingsActivity;
import org.telegram.ox.ui.skin.SkinEngine;

/** Welcome content uses local days and diary data; no demonstration history is invented. */
public class OxSplashActivity extends OxMaterialActivity {
    public static final String EXTRA_PREVIEW = "preview";
    private static final String STATE_SKIP = "welcome_skip_draft";
    private static final String STATE_DATE = "welcome_saved_date";
    private static final String STATE_DAY = "welcome_draft_day";
    private static final String STATE_DIRTY = "welcome_draft_changed";

    private boolean skipChecked;
    private boolean saving;
    private String lastPersistedDate;
    private String displayedDay;
    private boolean skipDraftChanged;
    private OxMaterialScene scene;
    private LinearLayout center;
    private View skipRow;
    private FrameLayout skipBox;
    private ImageView skipTick;
    private TextView skipLabel;
    private TextView enter;
    private ImageView settings;
    private TextView error;
    private long skinRevision = -1;
    private final Runnable refreshAtMidnight = () -> {
        if (isFinishing() || isDestroyed()) return;
        refreshPersistedChoice();
        scheduleMidnight();
    };

    @Override protected void onCreate(@Nullable Bundle state) {
        super.onCreate(state);
        lastPersistedDate = state == null ? OxMode.getSplashSkipDate()
                : state.getString(STATE_DATE, OxMode.getSplashSkipDate());
        skipChecked = state == null ? OxMode.isSplashSuppressedToday() : state.getBoolean(STATE_SKIP);
        displayedDay = state == null ? OxMode.todayYmd() : state.getString(STATE_DAY, OxMode.todayYmd());
        skipDraftChanged = state != null && state.getBoolean(STATE_DIRTY);

        scene = new OxMaterialScene(this, "onboarding");
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(24), 0, dp(24), 0);

        // D-01：设置按钮在右上角，44dp 圆形，不和主按钮同排。
        LinearLayout topBar = new LinearLayout(this);
        topBar.setOrientation(LinearLayout.HORIZONTAL);
        topBar.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        topBar.setPadding(0, dp(8), 0, 0);
        settings = new ImageView(this);
        settings.setImageDrawable(new OxIconDrawable(OxIcons.get("settings")));
        settings.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        settings.setPadding(dp(11), dp(11), dp(11), dp(11));
        settings.setContentDescription("启动页设置");
        settings.setFocusable(true);
        settings.setClickable(true);
        settings.setOnClickListener(v -> startActivity(new Intent(this, OxStartupSettingsActivity.class)));
        GradientDrawable circle = new GradientDrawable();
        circle.setShape(GradientDrawable.OVAL);
        circle.setColor(0x14FFFFFF);
        settings.setBackground(circle);
        settings.setColorFilter(OxMaterial.muted(SkinEngine.isDark()));
        OxMotion.press(settings);
        topBar.addView(settings, new LinearLayout.LayoutParams(dp(44), dp(44)));
        root.addView(topBar, new LinearLayout.LayoutParams(-1, -2));

        center = new LinearLayout(this);
        center.setOrientation(LinearLayout.VERTICAL);
        center.setGravity(Gravity.CENTER);
        center.setPadding(dp(12), dp(32), dp(12), dp(32));
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.addView(center, new ScrollView.LayoutParams(-1, -1));
        root.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
        LinearLayout footer = new LinearLayout(this);
        footer.setOrientation(LinearLayout.VERTICAL);
        footer.setPadding(0, dp(8), 0, dp(16));
        buildSkipRow(footer);
        error = text("", 13, false);
        error.setTextColor(0xFFFF8A85);
        error.setVisibility(View.GONE);
        error.setPadding(dp(16), dp(4), dp(16), dp(12));
        error.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        footer.addView(error, new LinearLayout.LayoutParams(-1, -2));

        // D-01：主按钮全宽、实心强调色、56dp 高、28dp 圆角。
        //
        // 原来 enter 和 settings 同排：enter 用 weight=1 被设置按钮挤掉
        // 56+12dp，不是全宽；而且 OxAction.apply(PRIMARY) 走的是
        // OxMaterial.surface 填充——实测是描边样式（绿字 + 细边框），
        // 不是 D-01 要求的「实心强调色」。
        //
        // 现在：主按钮独占一行、全宽；设置按钮移到右上角（见 buildTopBar）。
        enter = text("进入主页", 16, true);
        enter.setContentDescription("进入主页");
        enter.setClickable(true);
        enter.setFocusable(true);
        enter.setOnClickListener(v -> enterHome());
        enter.setGravity(Gravity.CENTER);
        enter.setIncludeFontPadding(false);
        enter.setMinHeight(dp(56));
        paintPrimary(enter);
        OxMotion.press(enter);
        LinearLayout.LayoutParams enterLp = new LinearLayout.LayoutParams(-1, dp(56));
        footer.addView(enter, enterLp);
        root.addView(footer, new LinearLayout.LayoutParams(-1, -2));
        scene.addView(root, new FrameLayout.LayoutParams(-1, -1));
        setContentView(scene);
        OxInsets.edgeToEdge(this);
        OxInsets.applyBoth(scene);
        applyStyle();
        OxMotion.fadeSlideIn(root, 12);
    }

    private void buildContent() {
        center.removeAllViews();
        boolean dark = SkinEngine.isDark();
        int fg = OxMaterial.foreground(dark);
        int muted = OxMaterial.muted(dark);
        // D-03：按用户在设置里勾选的应用随机挑一个展示。
        //
        // 原来固定展示「在一起」。现在先 pickRandom()，挑到哪个就展示哪个；
        // 一个都没勾（或挑不到）时回落到原来的逻辑。
        org.telegram.ox.OxSplashApps.App pickedApp =
                org.telegram.ox.OxSplashApps.pickRandom(this);
        String appId = pickedApp == null ? "days" : pickedApp.id;
        boolean hasTogether = !OxHomeData.togetherStart(this).isEmpty();
        if ("days".equals(appId) && hasTogether) {
            TextView label = text("在一起", 13, false);
            label.setTextColor(muted);
            center.addView(label, spaced(0));
            TextView days = text(String.valueOf(OxHomeData.togetherDays(this)), 88, false);
            days.setTypeface(OxFonts.regular(this), Typeface.NORMAL);
            days.setTextColor(fg);
            days.setSingleLine(true);
            if (android.os.Build.VERSION.SDK_INT >= 26) {
                days.setAutoSizeTextTypeUniformWithConfiguration(44, 104, 2,
                        android.util.TypedValue.COMPLEX_UNIT_SP);
            }
            center.addView(days, new LinearLayout.LayoutParams(-1, dp(136)));
            TextView unit = text("天", 14, false);
            unit.setTextColor(muted);
            center.addView(unit, spaced(0));
        } else if ("notes".equals(appId) || "todo".equals(appId)) {
            // 便签 / 待办：展示标题 + 条数。
            String kind = "notes".equals(appId) ? "note" : "todo";
            String labelText = "notes".equals(appId) ? "便签" : "待办";
            int n = OxHomeData.listCount(this, kind);
            TextView label = text(labelText, 13, false);
            label.setTextColor(muted);
            center.addView(label, spaced(0));
            TextView num = text(String.valueOf(n), 88, false);
            num.setTypeface(OxFonts.regular(this), Typeface.NORMAL);
            num.setTextColor(fg);
            num.setSingleLine(true);
            if (android.os.Build.VERSION.SDK_INT >= 26) {
                num.setAutoSizeTextTypeUniformWithConfiguration(44, 104, 2,
                        android.util.TypedValue.COMPLEX_UNIT_SP);
            }
            center.addView(num, new LinearLayout.LayoutParams(-1, dp(136)));
            TextView unit = text("条", 14, false);
            unit.setTextColor(muted);
            center.addView(unit, spaced(0));
        } else if ("together".equals(appId) || "recent".equals(appId)) {
            // 一起听 / 最近在听：展示当前曲目。
            String track = OxHomeData.togetherStart(this);
            TextView label = text("together".equals(appId) ? "一起听" : "最近在听", 13, false);
            label.setTextColor(muted);
            center.addView(label, spaced(0));
            TextView song = text(track.isEmpty() ? "还没有记录" : track, 24, true);
            song.setTextColor(fg);
            song.setMaxLines(3);
            song.setEllipsize(android.text.TextUtils.TruncateAt.END);
            center.addView(song, spaced(0));
        } else {
            ImageView brand = new ImageView(this);
            brand.setImageResource(org.telegram.ox.R.drawable.ox_ears_white);
            brand.setColorFilter(fg);
            brand.setContentDescription("OrionekoX");
            center.addView(brand, new LinearLayout.LayoutParams(dp(72), dp(72)));
            TextView welcome = text("欢迎回来", 24, true);
            welcome.setTextColor(fg);
            center.addView(welcome, spaced(16));
        }
        View divider = new View(this);
        divider.setBackgroundColor(dark ? 0x33FFFFFF : 0x33000000);
        LinearLayout.LayoutParams dividerLp = new LinearLayout.LayoutParams(dp(44), dp(1));
        dividerLp.topMargin = dp(28);
        dividerLp.bottomMargin = dp(24);
        center.addView(divider, dividerLp);
        String body = OxHomeData.listFirstBody(this, "diary");
        TextView quote = text(body.isEmpty() ? "还没有日记" : "「" + body + "」", 17, false);
        quote.setTextColor(fg);
        quote.setLineSpacing(dp(5), 1);
        // A long real diary excerpt must not push the bottom actions off screen.
        quote.setMaxLines(5);
        quote.setEllipsize(android.text.TextUtils.TruncateAt.END);
        center.addView(quote, spaced(0));
        int count = OxHomeData.listCount(this, "diary");
        TextView page = text(count > 0 ? "日记 · 共 " + count + " 篇" : "日记", 12, false);
        page.setTextColor(muted);
        center.addView(page, spaced(14));
    }

    private void buildSkipRow(LinearLayout footer) {
        LinearLayout row = new LinearLayout(this) {
            @Override public void onInitializeAccessibilityNodeInfo(AccessibilityNodeInfo info) {
                super.onInitializeAccessibilityNodeInfo(info);
                info.setClassName("android.widget.CheckBox");
                info.setCheckable(true);
                info.setChecked(skipChecked);
            }
        };
        skipRow = row;
        row.setGravity(Gravity.CENTER_VERTICAL);
        // 勾选框跟下方「进入主页」按钮的左边缘对齐（A02）。
        //
        // 原来这里是 16dp 内边距：勾选框从 16dp 处开始，而按钮外框从 0 处
        // 开始——视觉上勾选框比按钮更靠右，两者左边缘差一个内边距。
        // 改成 0 左内边距，勾选框直接贴行左边缘，跟按钮外框对齐。
        row.setPadding(0, dp(12), dp(16), dp(12));
        row.setMinimumHeight(dp(48));
        row.setClickable(true);
        row.setFocusable(true);
        row.setOnClickListener(v -> {
            skipChecked = !skipChecked;
            skipDraftChanged = true;
            error.setVisibility(View.GONE);
            renderCheck();
        });
        skipBox = new FrameLayout(this);
        skipBox.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        // D-01：勾选框 24dp（原来 20dp，比主按钮的视觉重量轻太多）。
        row.addView(skipBox, new LinearLayout.LayoutParams(dp(24), dp(24)));
        skipTick = new ImageView(this);
        skipTick.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        skipTick.setImageDrawable(new OxIconDrawable(OxIcons.get("check")));
        skipBox.addView(skipTick, new FrameLayout.LayoutParams(dp(16), dp(16), Gravity.CENTER));
        skipLabel = text("今日不再展示此页面", 13, false);
        skipLabel.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
        skipLabel.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        LinearLayout.LayoutParams labelLp = new LinearLayout.LayoutParams(0, -2, 1);
        labelLp.leftMargin = dp(10);
        row.addView(skipLabel, labelLp);
        footer.addView(row, new LinearLayout.LayoutParams(-1, -2));
    }

    private void renderCheck() {
        boolean dark = SkinEngine.isDark();
        int accent = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null)
                .color("accent", dark ? 0xFFC8EF6A : 0xFF4D6D2E);
        GradientDrawable background = new GradientDrawable();
        background.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_HAIR));
        background.setColor(skipChecked ? accent : 0);
        background.setStroke(dp(1.5f), skipChecked ? accent : OxMaterial.muted(dark));
        skipBox.setBackground(background);
        skipTick.setVisibility(skipChecked ? View.VISIBLE : View.INVISIBLE);
        skipTick.setColorFilter(OxMaterial.legibleOn(accent));
        skipLabel.setTextColor(OxMaterial.muted(dark));
        skipRow.setContentDescription("今日不再展示此页面");
        skipRow.setSelected(skipChecked);
    }

    private void enterHome() {
        if (saving) return;
        // Crossing midnight while this page is open applies the choice to the day of entry.
        String oldDate = OxMode.getSplashSkipDate();
        String targetDate = skipChecked ? OxMode.todayYmd()
                : OxMode.isSplashSuppressedToday() ? "" : oldDate;
        if (targetDate.equals(oldDate)) {
            openHome();
            return;
        }
        saving = true;
        enter.setText("正在保存…");
        enter.setEnabled(false);
        settings.setEnabled(false);
        skipRow.setEnabled(false);
        OxRuntime.io().execute(() -> {
            boolean saved = OxMode.saveSplashSkipDate(targetDate);
            runOnUiThread(() -> {
                saving = false;
                if (isFinishing() || isDestroyed()) return;
                enter.setText("进入主页");
                enter.setEnabled(true);
                settings.setEnabled(true);
                skipRow.setEnabled(true);
                if (saved) openHome();
                else {
                    error.setText("未能保存展示偏好，请重试。");
                    error.setVisibility(View.VISIBLE);
                }
            });
        });
    }

    private void openHome() {
        startActivity(new Intent(this, org.telegram.ox.ui.home.OxHomeActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP));
        finish();
    }

    @Override protected void onResume() {
        super.onResume();
        if (scene == null) return;
        refreshPersistedChoice();
        if (skinRevision != SkinEngine.revision()) {
            buildContent();
            applyStyle();
        }
        scheduleMidnight();
    }

    private void refreshPersistedChoice() {
        String current = OxMode.getSplashSkipDate();
        String today = OxMode.todayYmd();
        if (!current.equals(lastPersistedDate)) {
            // Settings may explicitly change the saved choice; untouched drafts survive navigation.
            skipChecked = OxMode.isSplashSuppressedToday();
            lastPersistedDate = current;
            skipDraftChanged = false;
        } else if (!today.equals(displayedDay) && !skipDraftChanged) {
            skipChecked = OxMode.isSplashSuppressedToday();
        }
        displayedDay = today;
        renderCheck();
    }

    private void scheduleMidnight() {
        scene.removeCallbacks(refreshAtMidnight);
        java.util.Calendar next = java.util.Calendar.getInstance();
        next.add(java.util.Calendar.DAY_OF_MONTH, 1);
        next.set(java.util.Calendar.HOUR_OF_DAY, 0);
        next.set(java.util.Calendar.MINUTE, 0);
        next.set(java.util.Calendar.SECOND, 0);
        next.set(java.util.Calendar.MILLISECOND, 0);
        scene.postDelayed(refreshAtMidnight, Math.max(1000, next.getTimeInMillis() - System.currentTimeMillis()));
    }

    @Override protected void onPause() {
        super.onPause();
        if (scene != null) scene.removeCallbacks(refreshAtMidnight);
    }

    @Override protected void onSaveInstanceState(Bundle out) {
        out.putBoolean(STATE_SKIP, skipChecked);
        out.putString(STATE_DATE, lastPersistedDate);
        out.putString(STATE_DAY, displayedDay);
        out.putBoolean(STATE_DIRTY, skipDraftChanged);
        super.onSaveInstanceState(out);
    }

    /**
     * D-01：主按钮画成实心强调色 + 28dp 圆角。
     *
     * <p>为什么不用 {@code OxAction.apply(PRIMARY)}：那个走
     * {@code OxMaterial.surface} 填充，PRIMARY 也变成描边（绿字 + 细边框）。
     * D-01 要求「主按钮（实心强调色）> 次要按钮（描边）> 图标按钮（无背景）」
     * 的视觉权重排序，主按钮必须是实心的。
     */
    private void paintPrimary(@NonNull TextView button) {
        boolean dark = SkinEngine.isDark();
        int accent = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null)
                .color("accent", dark ? 0xFFC8EF6A : 0xFF4D6D2E);
        GradientDrawable solid = new GradientDrawable();
        solid.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_PILL));
        solid.setColor(accent);
        button.setBackground(solid);
        button.setTextColor(OxMaterial.legibleOn(accent));
    }

    private void applyStyle() {
        boolean dark = SkinEngine.isDark();
        if (!OxMaterial.enabled()) scene.setBackgroundColor(SkinEngine.resolve(
                "page", null, SkinEngine.STATE_DEFAULT, null).color("background", dark ? 0xFF111315 : 0xFFF5F5F7));
        else scene.setBackground(null);
        // D-01：主按钮实心强调色。
        //
        // 不能调 OxAction.apply(enter, PRIMARY)——那个走 OxMaterial 的
        // surface 填充，PRIMARY 也变成描边（绿字 + 细边框）。实测截图
        // 按钮内部像素 (49,52,56) 是深灰，不是绿色。
        // 抽成 paintPrimary()，onCreate 和 applyStyle 都调它。
        paintPrimary(enter);
        OxAction.apply(settings, OxAction.Role.SECONDARY);
        renderCheck();
        OxMaterialScene.styleSystemBars(this, dark);
        skinRevision = SkinEngine.revision();
    }

    private TextView text(String value, int size, boolean medium) {
        TextView view = new TextView(this);
        view.setText(value);
        view.setTextSize(size);
        view.setTypeface(medium ? OxFonts.medium(this) : OxFonts.regular(this));
        view.setIncludeFontPadding(false);
        view.setGravity(Gravity.CENTER);
        return view;
    }
    private LinearLayout.LayoutParams spaced(int top) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.topMargin = dp(top);
        return lp;
    }
    private int dp(float value) { return Math.round(value * getResources().getDisplayMetrics().density); }
}
