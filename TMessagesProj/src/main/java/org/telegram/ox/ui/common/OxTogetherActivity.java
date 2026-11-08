package org.telegram.ox.ui.common;

import android.content.Context;
import android.content.Intent;
import android.os.Bundle;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import android.widget.LinearLayout;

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

        col.addView(gap(16));

        LinearLayout c = card();
        c.addView(row("起始日", startDate()));
        c.addView(divider());
        c.addView(row("日记", diaryCount() + " 篇"));
        c.addView(divider());
        c.addView(row("最近一条", latestDiary()));
        col.addView(c, cardLp());

        col.addView(gap(16));

        // 改起始日
        LinearLayout edit = card();
        edit.addView(row("修改起始日", "点一下"));
        edit.setOnClickListener(v -> editStartDate());
        edit.setClickable(true);
        edit.setFocusable(true);
        edit.setContentDescription("修改起始日");
        org.telegram.ox.ui.motion.OxMotion.press(edit);
        col.addView(edit, cardLp());
    }

    /** 起始日。 */
    @NonNull
    private String startDate() {
        return getSharedPreferences(PREF, MODE_PRIVATE)
                .getString(KEY_START, today());
    }

    /** 改起始日。 */
    private void editStartDate() {
        org.telegram.ox.ui.component.OxDialog.prompt(this, "起始日",
                startDate(), text -> {
                    if (text == null || text.trim().isEmpty()) return;
                    getSharedPreferences(PREF, MODE_PRIVATE).edit()
                            .putString(KEY_START, text.trim()).apply();
                    rebuild();
                });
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

        col.addView(gap(16));

        LinearLayout card = card();
        card.addView(row("日期", today()));
        card.addView(divider());
        card.addView(row("星期", weekday()));
        card.addView(divider());
        card.addView(row("今年第", c.get(Calendar.DAY_OF_YEAR) + " 天"));
        col.addView(card, cardLp());

        col.addView(gap(16));

        LinearLayout weather = card();
        weather.addView(row("天气", "未配置"));
        weather.setClickable(true);
        weather.setFocusable(true);
        weather.setContentDescription("天气，未配置，点一下去设置");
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
