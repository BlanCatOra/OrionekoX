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
    private OxMaterialScene scene;
    private LinearLayout center;
    private TextView enter;
    private ImageView settings;
    private long skinRevision = -1;
    private final Runnable refreshAtMidnight = () -> {
        if (isFinishing() || isDestroyed()) return;
        // 跨日：日期/天数与「今天是否跳过」都按本地日历日重新算。
        buildContent();
        applyStyle();
        scheduleMidnight();
    };

    @Override protected void onCreate(@Nullable Bundle state) {
        super.onCreate(state);

        scene = new OxMaterialScene(this, "onboarding");
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(24), 0, dp(24), 0);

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

        // M2.8：设置入口回到「进入主页」右侧，不再是右上角的浮标；
        // 欢迎页上也不再放「今日不再展示」勾选——显示政策统一在设置页里。
        LinearLayout actions = new LinearLayout(this);
        actions.setOrientation(LinearLayout.HORIZONTAL);
        actions.setGravity(Gravity.CENTER_VERTICAL);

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
        actions.addView(enter, new LinearLayout.LayoutParams(0, dp(56), 1f));

        settings = new ImageView(this);
        settings.setImageDrawable(new OxIconDrawable(OxIcons.get("settings")));
        settings.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        settings.setPadding(dp(16), dp(16), dp(16), dp(16));
        settings.setContentDescription("启动页设置");
        settings.setFocusable(true);
        settings.setClickable(true);
        settings.setOnClickListener(v -> startActivity(new Intent(this, OxStartupSettingsActivity.class)));
        settings.setColorFilter(OxMaterial.muted(SkinEngine.isDark()));
        OxMotion.press(settings);
        LinearLayout.LayoutParams settingsLp = new LinearLayout.LayoutParams(dp(56), dp(56));
        settingsLp.leftMargin = dp(12);
        actions.addView(settings, settingsLp);

        footer.addView(actions, new LinearLayout.LayoutParams(-1, -2));
        root.addView(footer, new LinearLayout.LayoutParams(-1, -2));
        scene.addView(root, new FrameLayout.LayoutParams(-1, -1));
        setContentView(scene);
        OxInsets.edgeToEdge(this);
        OxInsets.applyBoth(scene);
        // 骨架建好后必须立刻填内容：onResume 只在皮肤版本变化时才重建，
        // 首次进入不保证命中（skinRevision 已在 applyStyle 里对齐），会出现空白欢迎页。
        buildContent();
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
            if (n == 0) {
                // M2.10：0 不是一个「可理解的空态」——直接说明还没有内容。
                TextView empty = text("还没有" + labelText, 24, true);
                empty.setTextColor(fg);
                empty.setGravity(Gravity.CENTER);
                center.addView(empty, spaced(0));
            } else {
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
            }
        } else if ("recent".equals(appId)) {
            // M2.10：没有系统「正在播放」数据源，不再拿别的值冒充歌曲；
            // 只展示可理解的真空态，等接入媒体监听后再显示真实曲目。
            TextView label = text("最近在听", 13, false);
            label.setTextColor(muted);
            center.addView(label, spaced(0));
            TextView song = text("还没有记录", 24, true);
            song.setTextColor(fg);
            center.addView(song, spaced(0));
            TextView hint = text("授权通知使用权后可读取正在播放的曲目", 12, false);
            hint.setTextColor(muted);
            hint.setGravity(Gravity.CENTER);
            center.addView(hint, spaced(12));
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

    /** M2.8：显示政策在设置页保存，欢迎页只负责进入。 */
    private void enterHome() {
        openHome();
    }

    private void openHome() {
        startActivity(new Intent(this, org.telegram.ox.ui.home.OxHomeActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP));
        finish();
    }

    @Override protected void onResume() {
        super.onResume();
        if (scene == null) return;
        if (skinRevision != SkinEngine.revision()) {
            buildContent();
            applyStyle();
        }
        scheduleMidnight();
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
