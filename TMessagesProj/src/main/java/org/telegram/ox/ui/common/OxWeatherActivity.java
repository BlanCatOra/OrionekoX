package org.telegram.ox.ui.common;

import android.os.Bundle;
import android.widget.LinearLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxWeather;

/**
 * 天气卡片页。
 *
 * <p>默认走 Open-Meteo：免 Key、免注册。用户填一个城市名就能看天气，
 * 不需要先去申请 API key（N01）。
 *
 * <p>城市可以手填，也可以按当前定位。定位没权限时明确说没权限，不静默
 * 回落到某个默认城市。
 *
 * <p>五种状态分开显示：有数据 / 没网络 / 没定位 / 城市查不到 / 数据源不可用。
 * 每种都写明原因和下一步，不显示空卡片冒充成功（N02）。
 */
public class OxWeatherActivity extends OxCardPageActivity {

    private static final String PREF = "ox_weather";
    /** 用户自备的 OpenWeather key，空表示走免 Key 的 Open-Meteo。 */
    private static final String KEY_API_KEY = "weather_api_key";
    private static final String KEY_CITY = "city";
    /** 上次成功读到的数据，用于「过期天气」提示。 */
    private static final String KEY_LAST_AT = "last_at";
    private static final String KEY_LAST_TEMP = "last_temp";

    @NonNull
    @Override
    protected String pageTitle() {
        return "天气";
    }

    @Override
    protected void buildContent(@NonNull LinearLayout col) {
        String city = getSharedPreferences(PREF, MODE_PRIVATE)
                .getString(KEY_CITY, "");

        // 读数据放到后台线程：网络请求不能卡主线程。
        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.TIGHT));
        addNotice(col, "正在读取…", "正在向 Open-Meteo 请求当前天气。");
        org.telegram.ox.OxRuntime.io().execute(() -> {
            // 走 custom：填了自备 key 就用 OpenWeather，没填就退回
            // 免 Key 的 Open-Meteo（N01「保留自定义接入」）。
            String apiKey = getSharedPreferences(PREF, MODE_PRIVATE)
                    .getString(KEY_API_KEY, "");
            OxWeather.Reading r = city == null || city.trim().isEmpty()
                    ? OxWeather.byLocation(this)
                    : OxWeather.custom(this, city.trim(), apiKey);
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                render(r, city == null ? "" : city.trim());
            });
        });
    }

    /** 按读数状态渲染。 */
    private void render(@NonNull OxWeather.Reading r, @NonNull String city) {
        content.removeAllViews();

        if (r.state == OxWeather.State.OK) {
            // 记下这次成功，供「过期」判断。
            getSharedPreferences(PREF, MODE_PRIVATE).edit()
                    .putString(KEY_LAST_AT, r.observedAt)
                    .putString(KEY_LAST_TEMP, String.valueOf(r.temperature))
                    .apply();

            LinearLayout c = card();
            c.addView(row("城市", r.city));
            c.addView(divider());
            c.addView(row("温度", String.format(java.util.Locale.US, "%.1f °C", r.temperature)));
            c.addView(divider());
            c.addView(row("天气", OxWeather.describe(r.code)));
            c.addView(divider());
            c.addView(row("湿度", r.humidity < 0 ? "—" : r.humidity + " %"));
            c.addView(divider());
            c.addView(row("风速", Double.isNaN(r.wind)
                    ? "—" : String.format(java.util.Locale.US, "%.1f km/h", r.wind)));
            c.addView(divider());
            c.addView(row("更新时间", r.observedAt.isEmpty() ? "—" : r.observedAt));
            c.addView(divider());
            c.addView(row("数据来源", r.source));
            content.addView(c, cardLp());

            content.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));
            addActions();
            return;
        }

        // 失败：按状态给原因 + 下一步。
        String title = "读不到天气";
        String body = "原因未知。稍后再试。";
        switch (r.state) {
            case NO_NETWORK:
                title = "没有网络";
                body = "读不到天气数据。连上网络后再试。";
                break;
            case NO_LOCATION:
                title = "没有定位权限";
                body = "要么填一个城市名，要么到系统设置里给 OrionekoX 开启定位权限。";
                break;
            case CITY_NOT_FOUND:
                title = "查不到这个城市";
                body = "「" + r.city + "」找不到对应坐标。换个写法试试，"
                        + "比如用「北京」而不是「帝都」。";
                break;
            case SOURCE_UNAVAILABLE:
            default:
                title = "数据源暂时不可用";
                body = "Open-Meteo 没有正常返回。稍后再试，或换一个城市。";
                break;
        }
        addNotice(content, title, body);

        // 有过成功记录就显示上一份数据，标注它是旧的。
        String lastAt = getSharedPreferences(PREF, MODE_PRIVATE)
                .getString(KEY_LAST_AT, "");
        String lastTemp = getSharedPreferences(PREF, MODE_PRIVATE)
                .getString(KEY_LAST_TEMP, "");
        if (!lastAt.isEmpty() && !lastTemp.isEmpty()) {
            content.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));
            LinearLayout old = card();
            old.addView(row("上次读数", lastTemp + " °C"));
            old.addView(divider());
            old.addView(row("读数时间", lastAt));
            old.addView(divider());
            old.addView(row("说明", "这是旧数据，不是当前天气"));
            content.addView(old, cardLp());
        }

        content.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));
        addActions();
    }

    /** 操作区：改城市 / 用定位 / 重试。 */
    private void addActions() {
        LinearLayout c = card();
        c.addView(row("改城市", "点一下"));
        c.setClickable(true);
        c.setFocusable(true);
        c.setContentDescription("改城市");
        c.setOnClickListener(v -> askCity());
        org.telegram.ox.ui.motion.OxMotion.press(c);
        content.addView(c, cardLp());

        content.addView(gap(org.telegram.ox.ui.shell.OxSpace.SNUG));
        LinearLayout d = card();
        d.addView(row("用当前位置", "需要定位权限"));
        d.setClickable(true);
        d.setFocusable(true);
        d.setContentDescription("用当前位置");
        d.setOnClickListener(v -> useLocation());
        org.telegram.ox.ui.motion.OxMotion.press(d);
        content.addView(d, cardLp());

        content.addView(gap(org.telegram.ox.ui.shell.OxSpace.SNUG));
        LinearLayout e = card();
        e.addView(row("重新读取", "点一下"));
        e.setClickable(true);
        e.setFocusable(true);
        e.setContentDescription("重新读取");
        e.setOnClickListener(v -> rebuild());
        org.telegram.ox.ui.motion.OxMotion.press(e);
        content.addView(e, cardLp());
    }

    /** 改城市。 */
    private void askCity() {
        String cur = getSharedPreferences(PREF, MODE_PRIVATE).getString(KEY_CITY, "");
        org.telegram.ox.ui.component.OxDialog.prompt(this, "城市", cur, text -> {
            if (text == null) return;
            getSharedPreferences(PREF, MODE_PRIVATE).edit()
                    .putString(KEY_CITY, text.trim()).apply();
            rebuild();
        });
    }

    /** 用当前位置：清掉城市名，走定位。 */
    private void useLocation() {
        getSharedPreferences(PREF, MODE_PRIVATE).edit()
                .remove(KEY_CITY).apply();
        rebuild();
    }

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
}
