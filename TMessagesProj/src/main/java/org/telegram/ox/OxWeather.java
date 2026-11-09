package org.telegram.ox;

import android.content.Context;
import android.location.Location;
import android.location.LocationManager;
import android.os.Build;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;

/**
 * 天气数据源。
 *
 * <p>主源是 Open-Meteo：免 Key、免注册、CC BY 4.0，非商业使用免费。
 * 这一点很重要——原来要求用户自己申请和风或 OpenWeather 的 API key，
 * 大多数人到这一步就放弃了（N01）。
 *
 * <p>自定义接入保留：用户仍可填自己的 key 走和风/OpenWeather，走
 * {@link #custom} 分支。
 *
 * <p>所有失败都返回明确的 {@link State}，不返回空数据冒充成功。
 */
public final class OxWeather {

    /** 读取结果状态。 */
    public enum State {
        /** 有数据。 */
        OK,
        /** 没有网络。 */
        NO_NETWORK,
        /** 没有定位权限，且用户没填城市。 */
        NO_LOCATION,
        /** 城市名查不到坐标。 */
        CITY_NOT_FOUND,
        /** 数据源不可用（服务端错误、超时）。 */
        SOURCE_UNAVAILABLE
    }

    /** 一次天气读数。 */
    public static final class Reading {
        @NonNull public final State state;
        /** 城市显示名；无数据时为空串。 */
        @NonNull public final String city;
        /** 温度，摄氏度。 */
        public final double temperature;
        /** 相对湿度，百分比。 */
        public final int humidity;
        /** 风速，km/h。 */
        public final double wind;
        /** WMO 天气代码。 */
        public final int code;
        /** 数据时间（ISO8601，来自数据源）。 */
        @NonNull public final String observedAt;
        /** 数据来源显示名。 */
        @NonNull public final String source;

        Reading(@NonNull State state, @NonNull String city, double temperature,
                int humidity, double wind, int code, @NonNull String observedAt,
                @NonNull String source) {
            this.state = state;
            this.city = city;
            this.temperature = temperature;
            this.humidity = humidity;
            this.wind = wind;
            this.code = code;
            this.observedAt = observedAt;
            this.source = source;
        }

        static Reading fail(@NonNull State state, @NonNull String city) {
            return new Reading(state, city, 0, 0, 0, -1, "", "");
        }
    }

    /** Open-Meteo 的署名（CC BY 4.0 要求）。 */
    public static final String OPEN_METEO_ATTRIBUTION = "Open-Meteo (CC BY 4.0)";

    private OxWeather() {
    }

    /**
     * 按城市名读天气。
     *
     * @param city 城市名，中英文都行；空串表示用定位
     */
    @NonNull
    public static Reading byCity(@NonNull Context ctx, @NonNull String city) {
        String name = city.trim();
        if (name.isEmpty()) return byLocation(ctx);
        double[] ll = geocode(name);
        if (ll == null) return Reading.fail(State.CITY_NOT_FOUND, name);
        return fetch(ll[0], ll[1], name);
    }

    /**
     * 按当前定位读天气。
     *
     * <p>没有定位权限时返回 {@link State#NO_LOCATION}，由界面提示用户
     * 填城市或去授权——不静默回落到某个默认城市。
     */
    @NonNull
    public static Reading byLocation(@NonNull Context ctx) {
        try {
            if (!hasLocationPermission(ctx)) {
                return Reading.fail(State.NO_LOCATION, "");
            }
            LocationManager lm =
                    (LocationManager) ctx.getSystemService(Context.LOCATION_SERVICE);
            if (lm == null) return Reading.fail(State.NO_LOCATION, "");
            Location last = null;
            for (String p : lm.getProviders(true)) {
                Location l = lm.getLastKnownLocation(p);
                if (l != null && (last == null || l.getTime() > last.getTime())) last = l;
            }
            if (last == null) return Reading.fail(State.NO_LOCATION, "");
            return fetch(last.getLatitude(), last.getLongitude(), "当前位置");
        } catch (SecurityException e) {
            OxLog.ignorable("OxWeather", "定位无权限", e);
            return Reading.fail(State.NO_LOCATION, "");
        } catch (Throwable t) {
            OxLog.w("OxWeather", "定位失败", t);
            return Reading.fail(State.NO_LOCATION, "");
        }
    }

    /**
     * 自定义数据源：用户填自己的 OpenWeather key（N01）。
     *
     * <p>注释里一直写着「自定义接入保留」，但代码里根本没有这个方法——
     * 只有 byCity 和 byLocation 两个走 Open-Meteo 的入口。用户想用自己
     * 的 key 走 OpenWeather 无路可走。
     *
     * <p>这里补上：{@code apiKey} 为空时退回 Open-Meteo（不因为没填 key
     * 就报错）；填了就按 OpenWeather 的 current weather 接口取。
     *
     * @param city   城市名
     * @param apiKey 用户自己的 OpenWeather key，可空
     */
    @NonNull
    public static Reading custom(@NonNull Context ctx, @NonNull String city,
                                 @Nullable String apiKey) {
        String key = apiKey == null ? "" : apiKey.trim();
        if (key.isEmpty()) {
            // 没填 key 就走免 Key 的 Open-Meteo，不报错。
            return byCity(ctx, city);
        }
        String name = city.trim();
        if (name.isEmpty()) return Reading.fail(State.CITY_NOT_FOUND, "");
        try {
            String q = URLEncoder.encode(name, StandardCharsets.UTF_8.name());
            String url = "https://api.openweathermap.org/data/2.5/weather?q=" + q
                    + "&appid=" + URLEncoder.encode(key, StandardCharsets.UTF_8.name())
                    + "&units=metric&lang=zh_cn";
            JSONObject o = getJson(url);
            if (o == null) return Reading.fail(State.SOURCE_UNAVAILABLE, name);
            // OpenWeather 用 cod 表示结果：200 成功，404 城市查不到，401 key 无效。
            int cod = o.optInt("cod", 0);
            if (cod == 404) return Reading.fail(State.CITY_NOT_FOUND, name);
            if (cod != 200) return Reading.fail(State.SOURCE_UNAVAILABLE, name);
            JSONObject main = o.optJSONObject("main");
            JSONObject wind = o.optJSONObject("wind");
            JSONArray wx = o.optJSONArray("weather");
            String desc = "";
            int code = -1;
            if (wx != null && wx.length() > 0) {
                JSONObject w0 = wx.optJSONObject(0);
                if (w0 != null) {
                    desc = w0.optString("description", "");
                    code = w0.optInt("id", -1);
                }
            }
            double windKmh = wind == null ? Double.NaN : wind.optDouble("speed", Double.NaN) * 3.6;
            return new Reading(State.OK,
                    o.optString("name", name),
                    main == null ? Double.NaN : main.optDouble("temp", Double.NaN),
                    main == null ? -1 : main.optInt("humidity", -1),
                    windKmh,
                    code,
                    "",
                    "OpenWeather（用户自备 key）" + (desc.isEmpty() ? "" : " · " + desc));
        } catch (Throwable t) {
            OxLog.w("OxWeather", "自定义源取天气失败", t);
            return Reading.fail(State.SOURCE_UNAVAILABLE, name);
        }
    }

    /** 城市名转坐标；查不到返回 null。 */
    @Nullable
    private static double[] geocode(@NonNull String name) {
        try {
            String q = URLEncoder.encode(name, StandardCharsets.UTF_8.name());
            String url = "https://geocoding-api.open-meteo.com/v1/search?name=" + q
                    + "&count=1&language=zh&format=json";
            JSONObject o = getJson(url);
            if (o == null) return null;
            JSONArray arr = o.optJSONArray("results");
            if (arr == null || arr.length() == 0) return null;
            JSONObject first = arr.optJSONObject(0);
            if (first == null) return null;
            return new double[]{first.optDouble("latitude"), first.optDouble("longitude")};
        } catch (Throwable t) {
            OxLog.ignorable("OxWeather", "地理编码失败", t);
            return null;
        }
    }

    /** 按坐标取当前天气。 */
    @NonNull
    private static Reading fetch(double lat, double lon, @NonNull String city) {
        try {
            String url = String.format(java.util.Locale.US,
                    "https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f"
                            + "&current=temperature_2m,relative_humidity_2m,weather_code,"
                            + "wind_speed_10m&timezone=auto", lat, lon);
            JSONObject o = getJson(url);
            if (o == null) return Reading.fail(State.SOURCE_UNAVAILABLE, city);
            JSONObject cur = o.optJSONObject("current");
            if (cur == null) return Reading.fail(State.SOURCE_UNAVAILABLE, city);
            return new Reading(State.OK, city,
                    cur.optDouble("temperature_2m", Double.NaN),
                    cur.optInt("relative_humidity_2m", -1),
                    cur.optDouble("wind_speed_10m", Double.NaN),
                    cur.optInt("weather_code", -1),
                    cur.optString("time", ""),
                    OPEN_METEO_ATTRIBUTION);
        } catch (Throwable t) {
            OxLog.w("OxWeather", "取天气失败", t);
            return Reading.fail(State.SOURCE_UNAVAILABLE, city);
        }
    }

    /** 发 GET 拿 JSON；失败返回 null。 */
    @Nullable
    private static JSONObject getJson(@NonNull String url) {
        HttpURLConnection conn = null;
        try {
            conn = (HttpURLConnection) new URL(url).openConnection();
            conn.setConnectTimeout(8000);
            conn.setReadTimeout(8000);
            conn.setRequestMethod("GET");
            int code = conn.getResponseCode();
            if (code != 200) return null;
            StringBuilder sb = new StringBuilder();
            try (BufferedReader r = new BufferedReader(
                    new InputStreamReader(conn.getInputStream(), StandardCharsets.UTF_8))) {
                String line;
                while ((line = r.readLine()) != null) sb.append(line);
            }
            return new JSONObject(sb.toString());
        } catch (Throwable t) {
            OxLog.ignorable("OxWeather", "网络请求失败", t);
            return null;
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    /** 是否已有定位权限。 */
    private static boolean hasLocationPermission(@NonNull Context ctx) {
        if (Build.VERSION.SDK_INT < 23) return true;
        return ctx.checkSelfPermission(android.Manifest.permission.ACCESS_COARSE_LOCATION)
                == android.content.pm.PackageManager.PERMISSION_GRANTED
                || ctx.checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION)
                == android.content.pm.PackageManager.PERMISSION_GRANTED;
    }

    /**
     * WMO 天气代码转中文描述。
     *
     * <p>代码表来自 WMO 4677；Open-Meteo 用这套编码。
     */
    @NonNull
    public static String describe(int code) {
        if (code < 0) return "";
        if (code == 0) return "晴";
        if (code == 1) return "大致晴";
        if (code == 2) return "局部多云";
        if (code == 3) return "阴";
        if (code == 45 || code == 48) return "雾";
        if (code >= 51 && code <= 57) return "毛毛雨";
        if (code >= 61 && code <= 67) return "雨";
        if (code >= 71 && code <= 77) return "雪";
        if (code >= 80 && code <= 82) return "阵雨";
        if (code >= 85 && code <= 86) return "阵雪";
        if (code >= 95 && code <= 99) return "雷雨";
        return "未知";
    }
}
