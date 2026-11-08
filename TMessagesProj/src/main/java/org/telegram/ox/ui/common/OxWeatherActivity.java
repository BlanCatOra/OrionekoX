package org.telegram.ox.ui.common;

import android.os.Bundle;
import android.widget.LinearLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 天气卡片页。
 *
 * <p>需要 API key（和风 / OpenWeather）。没配就显示「未配置」+ 配置入口。
 * 不编假数据 —— 没配就是没配。
 */
public class OxWeatherActivity extends OxCardPageActivity {

    private static final String PREF = "ox_weather";
    private static final String KEY_PROVIDER = "provider";
    private static final String KEY_API_KEY = "api_key";
    private static final String KEY_CITY = "city";

    @NonNull
    @Override
    protected String pageTitle() {
        return "天气";
    }

    @Override
    protected void buildContent(@NonNull LinearLayout col) {
        String provider = getSharedPreferences(PREF, MODE_PRIVATE)
                .getString(KEY_PROVIDER, "");
        String apiKey = getSharedPreferences(PREF, MODE_PRIVATE)
                .getString(KEY_API_KEY, "");
        String city = getSharedPreferences(PREF, MODE_PRIVATE)
                .getString(KEY_CITY, "");

        if (apiKey == null || apiKey.trim().isEmpty()) {
            addNotice(col, "还没配置天气",
                    "天气需要 API key。点下面的「配置」填一个，"
                            + "支持和风天气和 OpenWeather。");
            col.addView(gap(16));

            LinearLayout c = card();
            c.addView(row("配置", "点一下"));
            c.setClickable(true);
            c.setFocusable(true);
            c.setContentDescription("配置天气 API");
            c.setOnClickListener(v -> configure());
            org.telegram.ox.ui.motion.OxMotion.press(c);
            col.addView(c, cardLp());
            return;
        }

        // 已配置：显示配置信息（实际天气数据要接 API，这里先显示配置状态）
        col.addView(gap(8));
        LinearLayout c = card();
        c.addView(row("服务商", provider == null || provider.isEmpty() ? "未选" : provider));
        c.addView(divider());
        c.addView(row("城市", city == null || city.isEmpty() ? "未填" : city));
        c.addView(divider());
        c.addView(row("API Key", maskKey(apiKey)));
        col.addView(c, cardLp());

        col.addView(gap(16));
        addNotice(col, "天气数据待接入",
                "配置已保存。实际天气数据需要接 API 请求，"
                        + "当前版本先记录配置。");
    }

    @NonNull
    private static String maskKey(@NonNull String key) {
        if (key.length() <= 8) return "****";
        return key.substring(0, 4) + "****" + key.substring(key.length() - 4);
    }

    private void configure() {
        String[] providers = {"和风天气", "OpenWeather"};
        String[] keys = {"qweather", "openweather"};
        org.telegram.ox.ui.component.OxDialog.Item[] items = {
                new org.telegram.ox.ui.component.OxDialog.Item(providers[0]),
                new org.telegram.ox.ui.component.OxDialog.Item(providers[1])
        };
        org.telegram.ox.ui.component.OxDialog.sheet(this, "选服务商", items, which -> {
            getSharedPreferences(PREF, MODE_PRIVATE).edit()
                    .putString(KEY_PROVIDER, keys[which]).apply();
            askApiKey();
        });
    }

    private void askApiKey() {
        org.telegram.ox.ui.component.OxDialog.prompt(this, "API Key", "", key -> {
            if (key == null || key.trim().isEmpty()) return;
            getSharedPreferences(PREF, MODE_PRIVATE).edit()
                    .putString(KEY_API_KEY, key.trim()).apply();
            askCity();
        });
    }

    private void askCity() {
        org.telegram.ox.ui.component.OxDialog.prompt(this, "城市", "", city -> {
            if (city != null && !city.trim().isEmpty()) {
                getSharedPreferences(PREF, MODE_PRIVATE).edit()
                        .putString(KEY_CITY, city.trim()).apply();
            }
            rebuild();
        });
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
