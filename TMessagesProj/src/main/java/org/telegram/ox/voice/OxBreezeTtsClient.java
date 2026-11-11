package org.telegram.ox.voice;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * P6-2：托管 WebSocket TTS 客户端（A 路径）。
 *
 * <p>接 BreezeTTS2 官方 WebSocket 实时接口。
 *
 * <p><b>关键约束</b>（P6-2 明确）：
 * <ul>
 *   <li>API Key <b>用户自填、本地保存</b>——不打包、不上传</li>
 *   <li>处理<b>单并发限制与 409 忙碌</b>——同一时刻只能有一个合成请求</li>
 *   <li>界面说明<b>定价与条款由服务商决定</b></li>
 * </ul>
 *
 * <p><b>为什么状态机单独抽出来</b>：WebSocket 是网络依赖，纯 JVM 测不了。
 * 这个类管「能不能发请求」「409 怎么退避」「Key 校验」，网络由调用方注入。
 */
public final class OxBreezeTtsClient {

    /** 路径 A：托管 WebSocket。 */
    public static final String PATH_A = "A";
    /** 路径 B：自托管。 */
    public static final String PATH_B = "B";
    /** 路径 C：离线本地。 */
    public static final String PATH_C = "C";

    /**
     * 默认 WebSocket 端点——<b>空串，必须用户自填</b>。
     *
     * <p><b>为什么不是写死的地址</b>：原来这里写的是
     * {@code wss://breezett2.example.com/v1/stream}，但
     * {@code example.com} 是 IANA 保留的示例域名，<b>永远解析不到</b>。
     * 用户填了 API Key 点合成，只会得到「连接失败」——
     * 而且看不出是端点没配还是服务商挂了。
     *
     * <p>BreezeTTS2 的官方端点由服务商提供，会随版本变。
     * 写死一个假地址比留空更糟：用户以为能用。
     *
     * <p>所以默认空串，{@link Config#validate()} 会报「端点未填」，
     * 设置页显示「请填服务商给的 WebSocket 地址」。
     */
    @NonNull
    public static final String WS_ENDPOINT = "";

    /** HTTP 409：忙碌。 */
    public static final int HTTP_BUSY = 409;

    /** 忙碌重试的初始退避（毫秒）。 */
    public static final long BUSY_BACKOFF_MS = 300L;

    /** 忙碌最多重试次数。 */
    public static final int BUSY_MAX_RETRY = 3;

    /** 界面说明（P6-2 明确：定价与条款由服务商决定）。 */
    @NonNull
    public static final String PRICING_NOTICE =
            "本功能通过第三方服务 BreezeTTS2 的官方 WebSocket 接口合成语音。\n"
                    + "\n"
                    + "· 定价、配额、服务条款均由服务商决定，本应用不代收费用、不做承诺。\n"
                    + "· API Key 由你自己在服务商处申请，只保存在本机应用私有设置中，"
                    + "不会上传到任何服务器，也不会打包进安装包。\n"
                    + "· 服务商可能调整价格、限制并发或停止服务，届时本功能可能不可用。\n"
                    + "· 合成内容会发送到服务商服务器，请自行判断是否适合。";

    /**
     * 端点未填时的提示。
     *
     * <p>比「连接失败」有用——用户知道该去服务商控制台找地址。
     */
    @NonNull
    public static final String ENDPOINT_MISSING_HINT =
            "端点未填。请到 BreezeTTS2 服务商控制台复制 WebSocket 地址（形如 wss://...），"
                    + "填到下面的输入框。地址由服务商决定，本应用不预置。";

    /** 单并发限制说明。 */
    @NonNull
    public static final String CONCURRENCY_NOTICE =
            "服务商限制同一 API Key 同时只能有一个合成请求。"
                    + "如果上一次还没结束就发新的，会收到 409（忙碌）。"
                    + "本应用会自动退避重试最多 " + BUSY_MAX_RETRY + " 次。";

    // ---------- 配置 ----------

    /** 客户端配置。 */
    public static final class Config {
        /** API Key（用户自填）。 */
        @NonNull public String apiKey = "";
        /** 音色 id。 */
        @NonNull public String voiceId = "default";
        /** 采样率。 */
        public int sampleRate = 24000;
        /** 端点（可覆盖，给自建代理用）。 */
        @NonNull public String endpoint = WS_ENDPOINT;

        public Config() {}

        public Config(@NonNull String apiKey) {
            this.apiKey = apiKey;
        }

        /** Key 填了吗。 */
        public boolean hasKey() {
            return !apiKey.trim().isEmpty();
        }

        /** 校验。 */
        @Nullable
        public String validate() {
            if (!hasKey()) return "API Key 未填";
            if (apiKey.trim().length() < 8) return "API Key 太短（至少 8 位）";
            if (voiceId.trim().isEmpty()) return "音色 id 不能为空";
            if (sampleRate < 8000 || sampleRate > 48000) {
                return "采样率应在 8000-48000 之间";
            }
            if (endpoint.trim().isEmpty()) return "端点不能为空";
            return null;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                // 注意：Key 不进 JSON——导出配置时不该带 Key
                o.put("voice_id", voiceId);
                o.put("sample_rate", sampleRate);
                o.put("endpoint", endpoint);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        public static Config fromJson(@Nullable JSONObject o) {
            Config c = new Config();
            if (o == null) return c;
            c.voiceId = o.optString("voice_id", "default");
            c.sampleRate = o.optInt("sample_rate", 24000);
            c.endpoint = o.optString("endpoint", WS_ENDPOINT);
            // Key 不从 JSON 读——必须用户手动填
            return c;
        }
    }

    // ---------- 单并发状态机 ----------

    /** 客户端状态。 */
    public static final String STATE_IDLE = "idle";
    /** 状态：连接中。 */
    public static final String STATE_CONNECTING = "connecting";
    /** 状态：合成中。 */
    public static final String STATE_SYNTHESIZING = "synthesizing";
    /** 状态：忙碌（409）。 */
    public static final String STATE_BUSY = "busy";
    /** 状态：出错。 */
    public static final String STATE_ERROR = "error";

    /** 一次合成请求的结果。 */
    public static final class Result {
        public final boolean ok;
        /** 收到几包音频。 */
        public final int chunks;
        /** 总字节数。 */
        public final long bytes;
        /** 首包耗时（毫秒）。 */
        public final long firstChunkMs;
        /** 重试了几次。 */
        public final int retries;
        @NonNull public final String error;

        Result(boolean ok, int chunks, long bytes, long firstChunkMs,
               int retries, @NonNull String error) {
            this.ok = ok;
            this.chunks = chunks;
            this.bytes = bytes;
            this.firstChunkMs = firstChunkMs;
            this.retries = retries;
            this.error = error;
        }

        @NonNull
        public String toLogLine() {
            if (ok) {
                return "TTS OK / " + chunks + " 包 / " + bytes + " 字节 / 首包 "
                        + firstChunkMs + "ms" + (retries > 0 ? " / 重试 " + retries : "");
            }
            return "TTS FAILED: " + error + (retries > 0 ? " / 重试 " + retries : "");
        }
    }

    /** 传输层（可注入，测试用假实现）。 */
    public interface Transport {
        /**
         * 发一次合成请求。
         *
         * @param config 配置
         * @param text   待合成文本
         * @return HTTP 状态码 + 音频包数 + 字节数 + 首包耗时；失败返回 null
         */
        @Nullable
        Response send(@NonNull Config config, @NonNull String text) throws Exception;
    }

    /** 传输响应。 */
    public static final class Response {
        public final int status;
        public final int chunks;
        public final long bytes;
        public final long firstChunkMs;

        public Response(int status, int chunks, long bytes, long firstChunkMs) {
            this.status = status;
            this.chunks = chunks;
            this.bytes = bytes;
            this.firstChunkMs = firstChunkMs;
        }

        public boolean isOk() {
            return status >= 200 && status < 300;
        }

        public boolean isBusy() {
            return status == HTTP_BUSY;
        }
    }

    /** 客户端实例。 */
    public static final class Client {
        @NonNull private final Config config;
        @Nullable private final Transport transport;
        @NonNull private String state = STATE_IDLE;
        /** 当前有请求在跑吗。 */
        private boolean inFlight;
        @NonNull private String lastError = "";

        public Client(@NonNull Config config, @Nullable Transport transport) {
            this.config = config;
            this.transport = transport;
        }

        /**
         * 合成一段文本。
         *
         * <p>P6-2：处理单并发限制与 409 忙碌——自动退避重试。
         *
         * @param text 待合成文本
         * @return 结果
         */
        @NonNull
        public Result synthesize(@NonNull String text) {
            // 1. 校验配置
            String err = config.validate();
            if (err != null) {
                state = STATE_ERROR;
                lastError = err;
                return new Result(false, 0, 0, 0, 0, err);
            }
            // 2. 单并发：已有请求在跑 → 直接拒绝
            if (inFlight) {
                state = STATE_BUSY;
                lastError = "已有合成请求在跑（单并发限制）";
                return new Result(false, 0, 0, 0, 0, lastError);
            }
            if (transport == null) {
                state = STATE_ERROR;
                lastError = "没有传输层";
                return new Result(false, 0, 0, 0, 0, lastError);
            }

            inFlight = true;
            state = STATE_CONNECTING;
            try {
                int retries = 0;
                while (true) {
                    Response r;
                    try {
                        r = transport.send(config, text);
                    } catch (Throwable t) {
                        state = STATE_ERROR;
                        lastError = t.getMessage() == null
                                ? t.getClass().getSimpleName() : t.getMessage();
                        return new Result(false, 0, 0, 0, retries, lastError);
                    }
                    if (r == null) {
                        state = STATE_ERROR;
                        lastError = "传输层返回 null";
                        return new Result(false, 0, 0, 0, retries, lastError);
                    }
                    // 409 忙碌 → 退避重试
                    if (r.isBusy() && retries < BUSY_MAX_RETRY) {
                        state = STATE_BUSY;
                        retries++;
                        sleep(BUSY_BACKOFF_MS * retries);
                        continue;
                    }
                    if (r.isBusy()) {
                        state = STATE_BUSY;
                        lastError = "服务商忙碌（409），已重试 " + retries + " 次";
                        return new Result(false, 0, 0, 0, retries, lastError);
                    }
                    if (!r.isOk()) {
                        state = STATE_ERROR;
                        lastError = "HTTP " + r.status;
                        return new Result(false, 0, 0, 0, retries, lastError);
                    }
                    // 成功
                    state = STATE_IDLE;
                    lastError = "";
                    return new Result(true, r.chunks, r.bytes, r.firstChunkMs, retries, "");
                }
            } finally {
                inFlight = false;
            }
        }

        /** 当前状态。 */
        @NonNull
        public String state() {
            return state;
        }

        /** 有请求在跑吗。 */
        public boolean isInFlight() {
            return inFlight;
        }

        @NonNull
        public String lastError() {
            return lastError;
        }

        @NonNull
        public Config config() {
            return config;
        }
    }

    /** 新建客户端。 */
    @NonNull
    public static Client newClient(@NonNull Config config, @Nullable Transport transport) {
        return new Client(config, transport);
    }

    /** 睡眠（可被中断）。 */
    private static void sleep(long ms) {
        try {
            Thread.sleep(ms);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    // ---------- 路径说明（P6-5） ----------

    /** 一条路径的说明。 */
    public static final class PathInfo {
        @NonNull public final String path;
        @NonNull public final String name;
        /** 能用吗。 */
        public final boolean usable;
        /** 限制说明。 */
        @NonNull public final String limitation;

        PathInfo(@NonNull String path, @NonNull String name,
                 boolean usable, @NonNull String limitation) {
            this.path = path;
            this.name = name;
            this.usable = usable;
            this.limitation = limitation;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("path", path);
                o.put("name", name);
                o.put("usable", usable);
                o.put("limitation", limitation);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /**
     * 三条路径的说明（P6-5 明确）。
     *
     * <ul>
     *   <li><b>A 托管</b>：可用，走 BreezeTTS2 官方 WebSocket</li>
     *   <li><b>B 自托管</b>：<b>只留接口</b>，注明「研究与非商业使用」</li>
     *   <li><b>C 离线本地</b>：<b>只留接口</b>，注明「未真机实测前不得宣称可用」</li>
     * </ul>
     */
    @NonNull
    public static List<PathInfo> paths() {
        return Collections.unmodifiableList(java.util.Arrays.asList(
                new PathInfo(PATH_A, "托管 WebSocket（BreezeTTS2）", true,
                        "需用户自填 API Key；单并发；定价与条款由服务商决定"),
                new PathInfo(PATH_B, "自托管", false,
                        "仅留接口，未实现。仅供研究与非商业使用"),
                new PathInfo(PATH_C, "离线本地", false,
                        "仅留接口，未实现。未真机实测前不得宣称可用")));
    }

    /**
     * 某档位能用 C 路径吗。
     *
     * <p>P6-5：8GB 及以下机型默认不启用 C。
     *
     * @param ramGb 设备 RAM（GB）
     * @return 能用吗
     */
    public static boolean canUseOfflinePath(int ramGb) {
        return ramGb > 8;
    }

    /** C 路径的 RAM 门槛。 */
    public static final int OFFLINE_MIN_RAM_GB = 8;

    /** 按路径取说明。 */
    @Nullable
    public static PathInfo pathInfo(@Nullable String path) {
        if (path == null) return null;
        for (PathInfo p : paths()) {
            if (p.path.equals(path)) return p;
        }
        return null;
    }

    /** 路径可用吗。 */
    public static boolean isPathUsable(@Nullable String path) {
        PathInfo p = pathInfo(path);
        return p != null && p.usable;
    }
}
