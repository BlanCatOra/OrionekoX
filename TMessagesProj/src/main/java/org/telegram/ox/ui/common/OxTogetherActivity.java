package org.telegram.ox.ui.common;

import android.content.Context;
import android.content.Intent;
import android.os.Bundle;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.Date;
import java.util.Locale;

/**
 * 「在一起」和「现在」两张卡片的页面。
 *
 * <p>在一起：算从起始日到今天的天数，引用日记最新一条。
 * 现在：显示当前时间、日期、星期。
 *
 * <p>起始日存 SharedPreferences，默认今天。
 */
public class OxTogetherActivity extends OxCardPageActivity {

    public static final String EXTRA_KIND = "kind";
    public static final String KIND_TOGETHER = "together";
    public static final String KIND_NOW = "now";

    private static final String PREF = "ox_together";
    private static final String KEY_START = "start_date";

    @NonNull
    private String kind = KIND_TOGETHER;

    @Override
    protected void onCreate(@Nullable Bundle b) {
        String k = getIntent() == null ? null : getIntent().getStringExtra(EXTRA_KIND);
        if (k != null && !k.isEmpty()) kind = k;
        super.onCreate(b);
    }

    @NonNull
    @Override
    protected String pageTitle() {
        return KIND_NOW.equals(kind) ? "现在" : "在一起";
    }

    @Override
    protected void buildContent(@NonNull LinearLayout col) {
        if (KIND_NOW.equals(kind)) {
            buildNow(col);
        } else {
            buildTogether(col);
        }
    }

    // ══════════════════════════════════════════════════════
    // 在一起
    // ══════════════════════════════════════════════════════

    private void buildTogether(@NonNull LinearLayout col) {
        int days = daysSince(startDate());
        addBigNumber(col, String.valueOf(days), "天", "从 " + startDate() + " 算起");

        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        LinearLayout c = card();
        c.addView(row("起始日", startDate()));
        c.addView(divider());
        c.addView(row("日记", diaryCount() + " 篇"));
        c.addView(divider());
        c.addView(row("最近一条", latestDiary()));
        col.addView(c, cardLp());

        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        // 改起始日：居中独立长条（G03）。
        //
        // 原来是普通卡片行「修改起始日 / 点一下」，跟上面的信息行长得一样，
        // 看不出这是个操作。改成独立长条、文字居中、强调色。
        TextView edit = new TextView(this);
        edit.setText("修改起始日");
        edit.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14f);
        edit.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(this));
        edit.setIncludeFontPadding(false);
        edit.setGravity(android.view.Gravity.CENTER);
        edit.setTextColor(color("accentText", 0xFF567500));
        android.graphics.drawable.GradientDrawable bar =
                new android.graphics.drawable.GradientDrawable();
        bar.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
        bar.setColor(color("surface", 0xFFFFFDF7));
        bar.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_CARD));
        edit.setBackground(bar);
        edit.setClickable(true);
        edit.setFocusable(true);
        edit.setContentDescription("修改起始日");
        edit.setOnClickListener(v -> editStartDate());
        org.telegram.ox.ui.motion.OxMotion.press(edit);
        LinearLayout.LayoutParams editLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(52));
        editLp.leftMargin = dp(16);
        editLp.rightMargin = dp(16);
        col.addView(edit, editLp);
    }

    /** 起始日。 */
    @NonNull
    private String startDate() {
        return getSharedPreferences(PREF, MODE_PRIVATE)
                .getString(KEY_START, today());
    }

    /**
     * 改起始日。
     *
     * <p>用系统日期选择器（可滚动选年月日），不是让用户手打字符串——
     * 手打要记格式、打错了还不报错（G03）。
     */
    private void editStartDate() {
        java.util.Calendar c = java.util.Calendar.getInstance();
        try {
            java.text.SimpleDateFormat f =
                    new java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.getDefault());
            java.util.Date parsed = f.parse(startDate());
            if (parsed != null) c.setTime(parsed);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxTogether", "起始日解析失败用今天", t);
        }
        new android.app.DatePickerDialog(this, (view, year, month, day) -> {
            String picked = String.format(java.util.Locale.US, "%04d-%02d-%02d",
                    year, month + 1, day);
            getSharedPreferences(PREF, MODE_PRIVATE).edit()
                    .putString(KEY_START, picked).apply();
            rebuild();
        }, c.get(java.util.Calendar.YEAR), c.get(java.util.Calendar.MONTH),
                c.get(java.util.Calendar.DAY_OF_MONTH)).show();
    }

    /** 从起始日到今天的天数。 */
    private int daysSince(@NonNull String start) {
        try {
            SimpleDateFormat f = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
            Date d = f.parse(start);
            if (d == null) return 0;
            long ms = System.currentTimeMillis() - d.getTime();
            return (int) Math.max(0, ms / (1000L * 60 * 60 * 24));
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxTogether", "解析起始日失败: " + start, t);
            return 0;
        }
    }

    /** 日记篇数。 */
    private int diaryCount() {
        try {
            java.io.File f = new java.io.File(getFilesDir(), "oxcards/diary.json");
            if (!f.exists()) return 0;
            byte[] buf = new byte[(int) f.length()];
            java.io.FileInputStream in = new java.io.FileInputStream(f);
            int off = 0;
            while (off < buf.length) {
                int r = in.read(buf, off, buf.length - off);
                if (r < 0) break;
                off += r;
            }
            in.close();
            return new org.json.JSONArray(new String(buf, 0, off, "UTF-8")).length();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxTogether", "读日记失败", t);
            return 0;
        }
    }

    /** 最新一条日记标题。 */
    @NonNull
    private String latestDiary() {
        try {
            java.io.File f = new java.io.File(getFilesDir(), "oxcards/diary.json");
            if (!f.exists()) return "还没有";
            byte[] buf = new byte[(int) f.length()];
            java.io.FileInputStream in = new java.io.FileInputStream(f);
            int off = 0;
            while (off < buf.length) {
                int r = in.read(buf, off, buf.length - off);
                if (r < 0) break;
                off += r;
            }
            in.close();
            org.json.JSONArray arr =
                    new org.json.JSONArray(new String(buf, 0, off, "UTF-8"));
            if (arr.length() == 0) return "还没有";
            return arr.optJSONObject(0).optString("t", "还没有");
        } catch (Throwable t) {
            return "还没有";
        }
    }

    // ══════════════════════════════════════════════════════
    // 现在
    // ══════════════════════════════════════════════════════

    private void buildNow(@NonNull LinearLayout col) {
        Calendar c = Calendar.getInstance();
        String hhmm = String.format(Locale.US, "%02d:%02d",
                c.get(Calendar.HOUR_OF_DAY), c.get(Calendar.MINUTE));
        addBigNumber(col, hhmm, "", weekday() + " · " + today());

        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        LinearLayout card = card();
        card.addView(row("日期", today()));
        card.addView(divider());
        card.addView(row("星期", weekday()));
        card.addView(divider());
        card.addView(row("今年第", c.get(Calendar.DAY_OF_YEAR) + " 天"));
        col.addView(card, cardLp());

        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

        LinearLayout weather = card();
        String wxSummary = org.telegram.ox.OxWeather.summaryForUi(this);
        weather.addView(row("天气", wxSummary));
        weather.setClickable(true);
        weather.setFocusable(true);
        weather.setContentDescription("天气，" + wxSummary + "，点一下查看或设置");
        weather.setOnClickListener(v -> {
            startActivity(new Intent(this, OxWeatherActivity.class));
        });
        org.telegram.ox.ui.motion.OxMotion.press(weather);
        col.addView(weather, cardLp());
    }

    @NonNull
    private String today() {
        return new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(new Date());
    }

    @NonNull
    private String weekday() {
        String[] names = {"周日", "周一", "周二", "周三", "周四", "周五", "周六"};
        return names[Calendar.getInstance().get(Calendar.DAY_OF_WEEK) - 1];
    }

    // ══════════════════════════════════════════════════════

    /** 重建内容区。 */
    private void rebuild() {
        content.removeAllViews();
        buildContent(content);
    }

    @NonNull
    private android.view.View gap(float h) {
        android.view.View v = new android.view.View(this);
        v.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(h)));
        return v;
    }

    @NonNull
    public static Intent intentFor(@NonNull Context ctx, @NonNull String kind) {
        Intent i = new Intent(ctx, OxTogetherActivity.class);
        i.putExtra(EXTRA_KIND, kind);
        return i;
    }
}
