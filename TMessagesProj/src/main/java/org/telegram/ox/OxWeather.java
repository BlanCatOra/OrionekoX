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
    /** M6.2：超过 3 小时视为过期缓存（显示过期标记，不伪装实时）。 */
    public static final long STALE_AFTER_MS = 3L * 3600_000L;
    /** M6.2：自动取数失败后的最小重试冷却（10 分钟去重）。 */
    public static final long RETRY_COOLDOWN_MS = 10L * 60_000L;

    /** M6.2 / Q9=A：带缓存状态、过期标记与可理解摘要的受控只读天气快照。 */
    public static final class Snapshot {
        @NonNull public final Reading reading;
        public final long updatedAtMs;
        public final boolean stale;
        public final boolean fromCache;

        Snapshot(@NonNull Reading reading, long updatedAtMs, boolean stale, boolean fromCache) {
            this.reading = reading;
            this.updatedAtMs = updatedAtMs;
            this.stale = stale;
            this.fromCache = fromCache;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("state", reading.state.name());
                o.put("city", reading.city);
                if (reading.state == State.OK) {
                    o.put("temperature_c", reading.temperature);
                    o.put("humidity_percent", reading.humidity);
                    o.put("wind_kmh", reading.wind);
                    o.put("weather_code", reading.code);
                    o.put("condition", wmoLabel(reading.code));
                    o.put("observed_at", reading.observedAt);
                    o.put("source", reading.source);
                    o.put("updated_at_ms", updatedAtMs);
                    o.put("stale", stale);
                    o.put("from_cache", fromCache);
                }
            } catch (Throwable ignored) { }
            return o;
        }
    }

    @NonNull
    public static String wmoLabel(int code) {
        if (code == 0) return "晴";
        if (code == 1 || code == 2) return "少云";
        if (code == 3) return "阴";
        if (code == 45 || code == 48) return "雾";
        if (code >= 51 && code <= 57) return "毛毛雨";
        if (code >= 61 && code <= 67) return "雨";
        if (code >= 71 && code <= 77) return "雪";
        if (code >= 80 && code <= 82) return "阵雨";
        if (code >= 95) return "雷阵雨";
        return "未知天气代码(" + code + ")";
    }

    /**
     * M6.2 / Q9=A：受控只读天气查询（优先复用有效缓存；网络失败时返回明确错误或带 stale=true 的旧缓存，绝不虚构城市或温度）。
     */
    @NonNull
    public static Snapshot queryControlled(@NonNull Context ctx,
                                           @Nullable String requestedCity,
                                           boolean backgroundAuto) {
        android.content.SharedPreferences sp =
                ctx.getSharedPreferences("ox_weather", Context.MODE_PRIVATE);
        String savedCity = sp.getString("city", "");
        String targetCity = (requestedCity != null && !requestedCity.trim().isEmpty())
                ? requestedCity.trim() : (savedCity == null ? "" : savedCity.trim());
        String customKey = sp.getString("weather_api_key", sp.getString("api_key", ""));

        long now = System.currentTimeMillis();
        long lastUpdated = sp.getLong("last_updated_ms", 0L);
        long lastFail = sp.getLong("last_fail_ms", 0L);
        String cachedCity = sp.getString("cached_city", "");

        // 后台自动刷新遵守每天一次（或缓存未过期）与失败 10 分钟冷却
        if (backgroundAuto) {
            if (lastUpdated > 0 && (now - lastUpdated) < 24L * 3600_000L
                    && (targetCity.isEmpty() || targetCity.equalsIgnoreCase(cachedCity))) {
                Snapshot cached = readCachedSnapshot(sp, now);
                if (cached != null) return cached;
            }
            if (lastFail > 0 && (now - lastFail) < RETRY_COOLDOWN_MS) {
                Snapshot cached = readCachedSnapshot(sp, now);
                if (cached != null) return cached;
                return new Snapshot(Reading.fail(State.SOURCE_UNAVAILABLE, targetCity), 0L, false, false);
            }
        } else if (lastUpdated > 0 && (now - lastUpdated) < 15L * 60_000L
                && !cachedCity.isEmpty()
                && (targetCity.isEmpty() || targetCity.equalsIgnoreCase(cachedCity))) {
            Snapshot cached = readCachedSnapshot(sp, now);
            if (cached != null) return cached;
        }

        Reading live = (customKey != null && !customKey.trim().isEmpty() && !targetCity.isEmpty())
                ? custom(ctx, targetCity, customKey)
                : byCity(ctx, targetCity);

        if (live.state == State.OK) {
            sp.edit()
                    .putString("cached_city", live.city)
                    .putFloat("cached_temp", (float) live.temperature)
                    .putInt("cached_humidity", live.humidity)
                    .putFloat("cached_wind", (float) live.wind)
                    .putInt("cached_code", live.code)
                    .putString("cached_obs", live.observedAt)
                    .putString("cached_src", live.source)
                    .putLong("last_updated_ms", now)
                    .remove("last_fail_ms")
                    .apply();
            if (requestedCity == null || requestedCity.trim().isEmpty()) {
                if (!live.city.isEmpty() && !"当前位置".equals(live.city) && (savedCity == null || savedCity.isEmpty())) {
                    sp.edit().putString("city", live.city).apply();
                }
            }
            return new Snapshot(live, now, false, false);
        }

        sp.edit().putLong("last_fail_ms", now).apply();
        // 断网/上游不可用时：若有同城历史缓存，返回带 stale=true 的旧读数并标明来源时间
        if ((live.state == State.NO_NETWORK || live.state == State.SOURCE_UNAVAILABLE)
                && lastUpdated > 0
                && (targetCity.isEmpty() || targetCity.equalsIgnoreCase(cachedCity))) {
            Snapshot staleSnap = readCachedSnapshot(sp, now);
            if (staleSnap != null) {
                return new Snapshot(staleSnap.reading, staleSnap.updatedAtMs, true, true);
            }
        }
        return new Snapshot(live, 0L, false, false);
    }

    @Nullable
    public static Snapshot readCachedSnapshot(@NonNull android.content.SharedPreferences sp, long nowMs) {
        String c = sp.getString("cached_city", "");
        long ts = sp.getLong("last_updated_ms", 0L);
        if (c == null || c.isEmpty() || ts <= 0L) return null;
        Reading r = new Reading(
                State.OK,
                c,
                sp.getFloat("cached_temp", 0f),
                sp.getInt("cached_humidity", -1),
                sp.getFloat("cached_wind", 0f),
                sp.getInt("cached_code", -1),
                sp.getString("cached_obs", ""),
                sp.getString("cached_src", OPEN_METEO_ATTRIBUTION));
        boolean isStale = (nowMs - ts) > STALE_AFTER_MS;
        return new Snapshot(r, ts, isStale, true);
    }

    /** 供生活页/首页快速展示已缓存或已配置的城市状态，绝不虚构数据。 */
    @NonNull
    public static String summaryForUi(@NonNull Context ctx) {
        android.content.SharedPreferences sp =
                ctx.getSharedPreferences("ox_weather", Context.MODE_PRIVATE);
        Snapshot snap = readCachedSnapshot(sp, System.currentTimeMillis());
        if (snap != null) {
            String temp = String.format(java.util.Locale.US, "%.0f°C", snap.reading.temperature);
            return snap.reading.city + " · " + temp + " " + wmoLabel(snap.reading.code)
                    + (snap.stale ? "（已过期）" : "");
        }
        String city = sp.getString("city", "");
        if (city != null && !city.trim().isEmpty()) {
            return city.trim() + " · 点击刷新";
        }
        return "未配置";
    }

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
