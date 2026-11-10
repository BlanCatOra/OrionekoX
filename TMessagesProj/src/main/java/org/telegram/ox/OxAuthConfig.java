package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * B-08：统一的鉴权配置。
 *
 * <p>局域网连接和云端 provider 共用这一套，不再各处硬编码 {@code Bearer}。
 *
 * <p>支持四种类型：
 * <ul>
 *   <li>{@link Type#BEARER} —— {@code Authorization: Bearer <token>}</li>
 *   <li>{@link Type#HEADER} —— {@code <headerName>: <token>}（如 {@code X-API-Key}）</li>
 *   <li>{@link Type#CUSTOM} —— 直接展开 {@code customHeaders}</li>
 *   <li>{@link Type#NONE} —— 不鉴权</li>
 * </ul>
 *
 * <p>多 key 池：{@code keyPool} 非空时按 {@code keyRotation} 轮询，失败自动切下一个。
 * 纯数据 + 纯函数，不依赖 Android 框架，便于单测。
 */
public final class OxAuthConfig {

    /** 鉴权方式。 */
    public enum Type { BEARER, HEADER, CUSTOM, NONE }

    /** 多 key 轮询策略。 */
    public enum KeyRotation { ROUND_ROBIN, RANDOM }

    @NonNull public Type type = Type.BEARER;
    /** BEARER / HEADER 用的 token。 */
    @Nullable public String token;
    /** HEADER 用的头名，如 {@code X-API-Key}。 */
    @Nullable public String headerName;
    /** CUSTOM 用的自定义头。 */
    @NonNull public final Map<String, String> customHeaders = new LinkedHashMap<>();
    /** 多 key 池。非空时优先于 {@link #token}。 */
    @NonNull public final List<String> keyPool = new ArrayList<>();
    @NonNull public KeyRotation keyRotation = KeyRotation.ROUND_ROBIN;

    /** 轮询游标（ROUND_ROBIN 用）。 */
    private int cursor;

    public OxAuthConfig() {}

    /** 从单个 token 建 Bearer 配置。 */
    @NonNull
    public static OxAuthConfig bearer(@Nullable String token) {
        OxAuthConfig c = new OxAuthConfig();
        c.type = Type.BEARER;
        c.token = token;
        return c;
    }

    /** 无鉴权。 */
    @NonNull
    public static OxAuthConfig none() {
        OxAuthConfig c = new OxAuthConfig();
        c.type = Type.NONE;
        return c;
    }

    /**
     * 组装请求头。
     *
     * <p>按 {@code type} 决定加什么头；{@code keyPool} 非空时用池里选出的 key
     * 覆盖 {@code token}。
     *
     * @return 要设置的头（可能为空 Map）
     */
    @NonNull
    public Map<String, String> headers() {
        Map<String, String> out = new LinkedHashMap<>();
        if (type == Type.NONE) return out;

        String effective = effectiveToken();
        switch (type) {
            case BEARER:
                if (effective != null && !effective.isEmpty()) {
                    out.put("Authorization", "Bearer " + effective);
                }
                break;
            case HEADER: {
                String name = headerName == null || headerName.trim().isEmpty()
                        ? "X-API-Key" : headerName.trim();
                if (effective != null && !effective.isEmpty()) {
                    out.put(name, effective);
                }
                break;
            }
            case CUSTOM:
                // CUSTOM 直接展开，token 不参与。
                out.putAll(customHeaders);
                break;
            case NONE:
            default:
                break;
        }
        return out;
    }

    /**
     * 当前生效的 token。
     *
     * <p>keyPool 非空时按策略取一个；否则用 {@link #token}。
     */
    @Nullable
    public String effectiveToken() {
        if (!keyPool.isEmpty()) {
            return pickFromPool();
        }
        return token;
    }

    /**
     * 从 key 池取一个。
     *
     * <p>ROUND_ROBIN 用游标顺序取；RANDOM 随机取。
     */
    @Nullable
    private String pickFromPool() {
        int n = keyPool.size();
        if (n == 0) return null;
        if (keyRotation == KeyRotation.RANDOM) {
            int i = (int) (Math.random() * n);
            return keyPool.get(Math.min(i, n - 1));
        }
        String picked = keyPool.get(cursor % n);
        cursor = (cursor + 1) % n;
        return picked;
    }

    /**
     * 标记某个 key 失败，下次换下一个。
     *
     * <p>ROUND_ROBIN 下把游标推进一格；RANDOM 下什么都不用做（下次自然随机）。
     *
     * @return 还有没有别的 key 可试
     */
    public boolean markKeyFailed(@Nullable String failedKey) {
        if (keyPool.size() <= 1) return false;
        if (keyRotation == KeyRotation.ROUND_ROBIN) {
            // 游标已经指向「下一个要用的 key」（effectiveToken 取完就推进了），
            // 所以这里只在失败 key 恰好是游标前一个时才需要额外推进——
            // 实际场景下调用方是「取 key → 失败 → 再取」，游标已就位，不用动。
            // 保留方法是为了让调用方能显式表达「这个 key 废了」。
            int failedIdx = keyPool.indexOf(failedKey);
            if (failedIdx >= 0 && failedIdx == cursor) {
                cursor = (cursor + 1) % keyPool.size();
            }
        }
        return true;
    }

    /** 是否有可用的鉴权信息。 */
    public boolean hasCredentials() {
        if (type == Type.NONE) return true;
        if (type == Type.CUSTOM) return !customHeaders.isEmpty();
        if (!keyPool.isEmpty()) return true;
        return token != null && !token.trim().isEmpty();
    }

    /** 序列化成一行摘要，给日志和诊断用（不含 token 明文）。 */
    @NonNull
    public String describe() {
        StringBuilder sb = new StringBuilder();
        sb.append(type.name());
        if (type == Type.HEADER) {
            sb.append("(").append(headerName == null ? "X-API-Key" : headerName).append(")");
        }
        if (!keyPool.isEmpty()) {
            sb.append(" · ").append(keyPool.size()).append(" keys · ")
                    .append(keyRotation.name());
        } else if (token != null && !token.isEmpty()) {
            sb.append(" · 1 key");
        }
        if (type == Type.CUSTOM && !customHeaders.isEmpty()) {
            sb.append(" · ").append(customHeaders.size()).append(" headers");
        }
        return sb.toString();
    }

    /**
     * 校验：当前配置能不能用。
     *
     * @return 错误信息；能用返回 null
     */
    @Nullable
    public String validate() {
        switch (type) {
            case NONE:
                return null;
            case CUSTOM:
                return customHeaders.isEmpty() ? "自定义鉴权至少要有一个请求头" : null;
            case HEADER:
                if (headerName == null || headerName.trim().isEmpty()) {
                    return "请填写请求头名称";
                }
                if (!keyPool.isEmpty()) return null;
                return (token == null || token.trim().isEmpty()) ? "请填写 token" : null;
            case BEARER:
            default:
                if (!keyPool.isEmpty()) return null;
                return (token == null || token.trim().isEmpty()) ? "请填写 token" : null;
        }
    }
}
