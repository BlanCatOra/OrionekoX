package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.Locale;

/**
 * M5.8：检查更新。
 *
 * <p>之前「检查更新」只是一个占位弹窗（「自动检查还没接入」），与验收要求的
 * 「进行中 / 失败 / 无更新 / 可更新」四态不符。这里补上真实检查：
 *
 * <ul>
 *   <li>版本号取实际安装信息（{@link OxMode#versionName()} 读 PackageManager），不看偏好；</li>
 *   <li>向 GitHub Releases 的最新版接口查询，按 tag 与当前版本比较；</li>
 *   <li>失败要能说清原因：仓库不可匿名访问、限流、网络不可达、响应异常分别给不同文案；</li>
 *   <li>网络与解析逻辑抽成可单测的纯函数，UI 只负责展示。</li>
 * </ul>
 *
 * <p>仓库当前是私有的，匿名请求会得到 404。这不是「已是最新」，而应明确告知
 * 用户去发布页查看，并把打开发布页作为可操作项。
 */
public final class OxUpdateChecker {

    public static final String LATEST_RELEASE_API =
            "https://api.github.com/repos/BlanCatOra/OrionekoX/releases/latest";
    public static final String RELEASES_PAGE =
            "https://github.com/BlanCatOra/OrionekoX/releases";

    public enum State { UPDATE_AVAILABLE, UP_TO_DATE, FAILED }

    public static final class Result {
        @NonNull public final State state;
        @NonNull public final String message;
        /** 可更新时为新版本 tag，否则为空串。 */
        @NonNull public final String latestTag;
        /** 发布页或具体版本页，供「打开发布页」使用。 */
        @NonNull public final String pageUrl;

        Result(@NonNull State state, @NonNull String message,
               @NonNull String latestTag, @NonNull String pageUrl) {
            this.state = state;
            this.message = message;
            this.latestTag = latestTag;
            this.pageUrl = pageUrl;
        }
    }

    private OxUpdateChecker() {}

    /**
     * 比较两个版本号（可带 v 前缀与 -debug/-beta 这类后缀）。
     *
     * @return 负数表示 a &lt; b，0 相等，正数表示 a &gt; b
     */
    public static int compareVersions(@Nullable String a, @Nullable String b) {
        int[] left = numbers(a);
        int[] right = numbers(b);
        int n = Math.max(left.length, right.length);
        for (int i = 0; i < n; i++) {
            int l = i < left.length ? left[i] : 0;
            int r = i < right.length ? right[i] : 0;
            if (l != r) return Integer.compare(l, r);
        }
        return 0;
    }

    @NonNull
    private static int[] numbers(@Nullable String version) {
        if (version == null) return new int[0];
        String v = version.trim().toLowerCase(Locale.ROOT);
        if (v.startsWith("v")) v = v.substring(1);
        int cut = v.length();
        for (int i = 0; i < v.length(); i++) {
            char c = v.charAt(i);
            if (c != '.' && (c < '0' || c > '9')) {
                cut = i;
                break;
            }
        }
        String core = v.substring(0, cut);
        if (core.isEmpty()) return new int[0];
        String[] parts = core.split("\\.");
        int[] out = new int[parts.length];
        for (int i = 0; i < parts.length; i++) {
            try {
                out[i] = Integer.parseInt(parts[i]);
            } catch (NumberFormatException e) {
                out[i] = 0;
            }
        }
        return out;
    }

    /** 解析 GitHub Releases 最新版接口的响应。 */
    @NonNull
    public static Result parseLatestRelease(int httpCode, @Nullable String body, @Nullable String currentVersion) {
        if (httpCode == 200) {
            try {
                JSONObject json = new JSONObject(body == null ? "" : body);
                String tag = json.optString("tag_name", "");
                String url = json.optString("html_url", RELEASES_PAGE);
                if (tag.isEmpty()) {
                    return new Result(State.FAILED,
                            "更新源返回的内容缺少版本号，无法判断是否有新版本", "", RELEASES_PAGE);
                }
                if (compareVersions(tag, currentVersion) > 0) {
                    return new Result(State.UPDATE_AVAILABLE,
                            "发现新版本 " + tag + "（当前 " + currentVersion + "）", tag, url);
                }
                return new Result(State.UP_TO_DATE,
                        "当前已是最新版本（" + currentVersion + "）", tag, URL_PAGE(url));
            } catch (Throwable t) {
                return new Result(State.FAILED,
                        "更新源返回的内容无法解析，请到发布页查看", "", RELEASES_PAGE);
            }
        }
        return httpFailure(httpCode);
    }

    @NonNull
    private static String URL_PAGE(@NonNull String ignored) {
        return RELEASES_PAGE;
    }

    /** HTTP 失败时给用户能理解的解释。 */
    @NonNull
    public static Result httpFailure(int httpCode) {
        if (httpCode == 404) {
            return new Result(State.FAILED,
                    "更新源不可匿名访问（仓库未公开或暂无 Release），请到发布页查看最新版",
                    "", RELEASES_PAGE);
        }
        if (httpCode == 403 || httpCode == 429) {
            return new Result(State.FAILED,
                    "查询过于频繁被限流，请稍后再试", "", RELEASES_PAGE);
        }
        if (httpCode <= 0) {
            return new Result(State.FAILED,
                    "网络不可用，未能连接更新源", "", RELEASES_PAGE);
        }
        return new Result(State.FAILED,
                "更新源返回 HTTP " + httpCode + "，请稍后再试", "", RELEASES_PAGE);
    }

    /** 真正发起查询；网络或解析失败都收敛成 {@link State#FAILED} 与可读原因。 */
    @NonNull
    public static Result fetch(@Nullable String currentVersion) {
        HttpURLConnection conn = null;
        try {
            URL url = new URL(LATEST_RELEASE_API);
            conn = (HttpURLConnection) url.openConnection();
            conn.setConnectTimeout(10_000);
            conn.setReadTimeout(10_000);
            conn.setRequestMethod("GET");
            conn.setRequestProperty("Accept", "application/vnd.github+json");
            conn.setRequestProperty("User-Agent", "OrionekoX-Android");
            int code = conn.getResponseCode();
            if (code == 200) {
                try (InputStream in = conn.getInputStream()) {
                    return parseLatestRelease(200, readAll(in), currentVersion);
                }
            }
            return httpFailure(code);
        } catch (Throwable t) {
            return httpFailure(0);
        } finally {
            if (conn != null) {
                try {
                    conn.disconnect();
                } catch (Throwable ignored) {
                }
            }
        }
    }

    @NonNull
    private static String readAll(@NonNull InputStream in) throws Exception {
        StringBuilder sb = new StringBuilder();
        try (BufferedReader reader = new BufferedReader(
                new InputStreamReader(in, StandardCharsets.UTF_8))) {
            String line;
            while ((line = reader.readLine()) != null) sb.append(line);
        }
        return sb.toString();
    }
}
