package org.telegram.ox.ui.common;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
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

import org.json.JSONObject;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 卡片页基类。
 *
 * <p>承载「在一起 / 现在 / 天气 / 最近在听 / 拍立得」这几张卡片的页面。
 * 提供：顶栏、内容区、状态栏配色、皮肤加载、空状态。
 *
 * <p>子类只需实现 {@link #buildContent(LinearLayout)}。
 */
public abstract class OxCardPageActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    protected static final float HEADER_H = 52f;
    protected static final float HEADER_PAD_H = 8f;
    protected static final float HEADER_BTN = 44f;
    protected static final float TITLE_SP = 17f;

    protected static final float CARD_RADIUS = 16f;
    protected static final float GROUP_MARGIN_H = 16f;
    protected static final float ROW_PAD_H = 16f;
    protected static final float ROW_MIN_H = 48f;

    /** 内容列。子类往这里加东西。 */
    @NonNull
    protected LinearLayout content;

    @Override
    protected void onCreate(@Nullable Bundle b) {
        super.onCreate(b);
        loadSkinIfNeeded();

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);

        root.addView(buildHeader(), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(HEADER_H)));

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(0, dp(20), 0, dp(40));
        scroll.addView(content, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        FrameLayout wrap = new FrameLayout(this);
        wrap.addView(root, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setContentView(wrap);

        OxInsets.edgeToEdge(this);
        OxInsets.applyTop(wrap);
        OxMotion.fadeSlideInX(wrap, OxMotion.PAGE_ENTER_DX);
        OxMotion.applyPageTransition(this);

        buildContent(content);
        applyBarColors();
    }

    /** 子类实现：往 content 里加内容。 */
    protected abstract void buildContent(@NonNull LinearLayout col);

    /** 页面标题。 */
    @NonNull
    protected abstract String pageTitle();

    // ══════════════════════════════════════════════════════
    // 组件
    // ══════════════════════════════════════════════════════

    @NonNull
    private View buildHeader() {
        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(HEADER_PAD_H), 0, dp(HEADER_PAD_H), 0);

        ImageView back = new ImageView(this);
        back.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        back.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        back.setTag("back");
        back.setBackground(null);
        back.setClickable(true);
        back.setContentDescription("返回");
        back.setOnClickListener(v -> finish());
        OxMotion.press(back);
        header.addView(back, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        TextView title = new TextView(this);
        title.setText(pageTitle());
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, TITLE_SP);
        title.setTypeface(OxFonts.medium(this));
        title.setIncludeFontPadding(false);
        title.setGravity(Gravity.CENTER);
        title.setTag("title");
        header.addView(title, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        View spacer = new View(this);
        header.addView(spacer, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        return header;
    }

    /** 一张卡片。 */
    @NonNull
    protected LinearLayout card() {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        android.graphics.drawable.GradientDrawable bg =
                new android.graphics.drawable.GradientDrawable();
        bg.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
        bg.setColor(color("surface", 0xFFFFFDF7));
        bg.setCornerRadius(dp(CARD_RADIUS));
        c.setBackground(bg);
        return c;
    }

    /** 卡片布局参数：左右留边距。 */
    @NonNull
    protected LinearLayout.LayoutParams cardLp() {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        p.leftMargin = dp(GROUP_MARGIN_H);
        p.rightMargin = dp(GROUP_MARGIN_H);
        return p;
    }

    /** 一行：左标题 + 右值。 */
    @NonNull
    protected View row(@NonNull String label, @NonNull String value) {
        LinearLayout line = new LinearLayout(this);
        line.setOrientation(LinearLayout.HORIZONTAL);
        line.setGravity(Gravity.CENTER_VERTICAL);
        line.setPadding(dp(ROW_PAD_H), dp(12), dp(ROW_PAD_H), dp(12));
        line.setMinimumHeight(dp(ROW_MIN_H));

        TextView name = new TextView(this);
        name.setText(label);
        name.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14.5f);
        name.setTypeface(OxFonts.regular(this));
        name.setIncludeFontPadding(false);
        name.setTextColor(color("foreground", 0xFF0A251F));
        line.addView(name, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        if (!value.isEmpty()) {
            TextView v = new TextView(this);
            v.setText(value);
            v.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
            v.setTypeface(OxFonts.regular(this));
            v.setIncludeFontPadding(false);
            v.setTextColor(color("muted", 0xFF666D60));
            line.addView(v, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT));
        }
        return line;
    }

    /** 分隔线。 */
    @NonNull
    protected View divider() {
        View v = new View(this);
        v.setBackgroundColor(color("borderColor", 0xFFDAD9CD));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, dp(0.5f)));
        lp.leftMargin = dp(ROW_PAD_H);
        lp.rightMargin = dp(ROW_PAD_H);
        v.setLayoutParams(lp);
        return v;
    }

    /** 空状态 / 提示块。 */
    protected void addNotice(@NonNull LinearLayout col,
                             @NonNull String title, @NonNull String hint) {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER);
        box.setPadding(dp(24), dp(40), dp(24), dp(40));

        TextView t = new TextView(this);
        t.setText(title);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        t.setTypeface(OxFonts.medium(this));
        t.setIncludeFontPadding(false);
        t.setGravity(Gravity.CENTER);
        t.setTextColor(color("foreground", 0xFF0A251F));
        box.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView h = new TextView(this);
        h.setText(hint);
        h.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        h.setTypeface(OxFonts.regular(this));
        h.setIncludeFontPadding(false);
        h.setGravity(Gravity.CENTER);
        h.setTextColor(color("muted", 0xFF666D60));
        LinearLayout.LayoutParams hlp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        hlp.topMargin = dp(10);
        box.addView(h, hlp);

        col.addView(box, cardLp());
    }

    /** 大数字展示（在一起的天数、现在的时间）。 */
    protected void addBigNumber(@NonNull LinearLayout col,
                                @NonNull String number, @NonNull String unit,
                                @NonNull String caption) {
        LinearLayout box = card();
        box.setGravity(Gravity.CENTER);
        box.setPadding(dp(24), dp(32), dp(24), dp(32));

        LinearLayout numRow = new LinearLayout(this);
        numRow.setOrientation(LinearLayout.HORIZONTAL);
        numRow.setGravity(Gravity.CENTER | Gravity.BOTTOM);

        TextView n = new TextView(this);
        n.setText(number);
        n.setTextSize(TypedValue.COMPLEX_UNIT_SP, 48);
        n.setTypeface(OxFonts.medium(this));
        n.setIncludeFontPadding(false);
        n.setTextColor(color("foreground", 0xFF0A251F));
        numRow.addView(n, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (!unit.isEmpty()) {
            TextView u = new TextView(this);
            u.setText(unit);
            u.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
            u.setTypeface(OxFonts.regular(this));
            u.setIncludeFontPadding(false);
            u.setTextColor(color("muted", 0xFF666D60));
            LinearLayout.LayoutParams ulp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            ulp.leftMargin = dp(8);
            ulp.bottomMargin = dp(8);
            numRow.addView(u, ulp);
        }
        box.addView(numRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (!caption.isEmpty()) {
            TextView c = new TextView(this);
            c.setText(caption);
            c.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
            c.setTypeface(OxFonts.regular(this));
            c.setIncludeFontPadding(false);
            c.setGravity(Gravity.CENTER);
            c.setTextColor(color("muted", 0xFF666D60));
            LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            clp.topMargin = dp(10);
            box.addView(c, clp);
        }

        col.addView(box, cardLp());
    }

    // ══════════════════════════════════════════════════════
    // 杂项
    // ══════════════════════════════════════════════════════

    protected int color(@NonNull String key, int fallback) {
        try {
            ResolvedStyle page = SkinEngine.resolve("page", null,
                    SkinEngine.STATE_DEFAULT, null);
            return page.color(key, fallback);
        } catch (Throwable t) {
            return fallback;
        }
    }

    protected int dp(float v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    protected void applyBarColors() {
        int bg = color("background", 0xFFF6F2E9);
        getWindow().setStatusBarColor(bg);
        getWindow().setNavigationBarColor(bg);
        getWindow().getDecorView().setBackgroundColor(bg);
        if (android.os.Build.VERSION.SDK_INT < 30) return;
        try {
            android.view.WindowInsetsController c = getWindow().getInsetsController();
            if (c == null) return;
            int mask = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                    | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            boolean dark;
            try {
                dark = SkinEngine.isDark();
            } catch (Throwable t) {
                dark = false;
            }
            c.setSystemBarsAppearance(dark ? 0 : mask, mask);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxCardPage", "低版本系统不支持该 API", t);
        }
    }

    protected void loadSkinIfNeeded() {
        try {
            org.telegram.ox.ui.skin.SkinStore store =
                    new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
            org.telegram.ox.ui.skin.SkinDocument saved =
                    store.loadCurrent(org.telegram.ox.ui.skin.SkinDocument.TARGET_OXUI);
            if (saved != null) {
                SkinEngine.setDocument(saved, saved.tokens, saved.isDark());
                return;
            }
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxCardPage", "读皮肤失败", t);
        }
        if (SkinEngine.document() != null) return;
        try {
            java.io.InputStream in = getAssets().open("oxskin/all-skins.json");
            byte[] buf = new byte[in.available()];
            int read = in.read(buf);
            in.close();
            JSONObject all = new JSONObject(new String(buf, 0, read, "UTF-8"));
            JSONObject first = all.optJSONObject("qingmo-light");
            if (first != null) {
                org.telegram.ox.ui.skin.SkinDocument doc =
                        org.telegram.ox.ui.skin.SkinDocument.fromJson(first);
                SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
            }
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxCardPage", "读内置皮肤失败", t);
        }
    }
}
