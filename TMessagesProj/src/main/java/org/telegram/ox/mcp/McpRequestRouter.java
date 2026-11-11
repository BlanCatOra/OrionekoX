package org.telegram.ox.mcp;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.concurrent.atomic.AtomicInteger;

/**
 * L-07：MCP 请求路由。
 *
 * <p>从 {@code OxMcpManager} 拆出来的单一职责类：<b>只管发请求、管超时、管 JSON-RPC id</b>，
 * 不碰连接生命周期、不碰工具注册、不碰存储。
 *
 * <p>职责边界：
 * <ul>
 *   <li>✅ JSON-RPC id 分配</li>
 *   <li>✅ 请求体构造</li>
 *   <li>✅ 超时策略</li>
 *   <li>✅ 响应解析（交给 {@link Transport}）</li>
 *   <li>❌ 连接/断开/重连 → {@code McpConnectionManager}</li>
 *   <li>❌ 工具注册 → {@link McpToolRegistry}</li>
 * </ul>
 *
 * <p>传输层通过 {@link Transport} 注入——这样路由逻辑可以单测，
 * 不用真起 HTTP 连接或 stdio 进程。
 */
public final class McpRequestRouter {

    private McpRequestRouter() {}

    /** JSON-RPC 请求 id 计数器。 */
    private static final AtomicInteger IDS = new AtomicInteger(1);

    /** 默认连接超时（毫秒）。 */
    public static final int DEFAULT_CONNECT_TIMEOUT_MS = 10_000;
    /** 默认读超时（毫秒）。 */
    public static final int DEFAULT_READ_TIMEOUT_MS = 30_000;

    /** 分配一个请求 id。 */
    public static int nextId() {
        return IDS.getAndIncrement();
    }

    /**
     * 构造 JSON-RPC 请求体。
     *
     * @param method 方法名，如 {@code tools/list}
     * @param params 参数，可为 null
     */
    @NonNull
    public static JSONObject buildRequest(@NonNull String method, @Nullable JSONObject params) {
        JSONObject req = new JSONObject();
        try {
            req.put("jsonrpc", "2.0");
            req.put("id", nextId());
            req.put("method", method);
            if (params != null) req.put("params", params);
        } catch (Exception ignored) {
            // key 都是常量
        }
        return req;
    }

    /**
     * 构造 JSON-RPC 通知体（无 id，不等响应）。
     */
    @NonNull
    public static JSONObject buildNotification(@NonNull String method,
                                               @Nullable JSONObject params) {
        JSONObject msg = new JSONObject();
        try {
            msg.put("jsonrpc", "2.0");
            msg.put("method", method);
            if (params != null) msg.put("params", params);
        } catch (Exception ignored) {
            // key 都是常量
        }
        return msg;
    }

    /**
     * 发一个请求并等响应。
     *
     * @param transport 传输层（HTTP 或 stdio）
     * @param method    方法名
     * @param params    参数
     * @param readTimeout 读超时；≤0 用默认值
     */
    @NonNull
    public static JSONObject call(@NonNull Transport transport,
                                  @NonNull String method,
                                  @Nullable JSONObject params,
                                  int readTimeout) throws Exception {
        JSONObject req = buildRequest(method, params);
        int timeout = readTimeout > 0 ? readTimeout : DEFAULT_READ_TIMEOUT_MS;
        JSONObject res = transport.send(req, DEFAULT_CONNECT_TIMEOUT_MS, timeout);
        return unwrapResult(res, method);
    }

    /**
     * 发一个通知（不等响应）。
     */
    public static void notify(@NonNull Transport transport,
                              @NonNull String method,
                              @Nullable JSONObject params,
                              int timeout) throws Exception {
        JSONObject msg = buildNotification(method, params);
        transport.send(msg, DEFAULT_CONNECT_TIMEOUT_MS,
                timeout > 0 ? timeout : DEFAULT_READ_TIMEOUT_MS);
    }

    /**
     * 解包 JSON-RPC 响应：有 {@code error} 就抛，否则返回 {@code result}。
     */
    @NonNull
    public static JSONObject unwrapResult(@NonNull JSONObject response,
                                          @NonNull String method) throws Exception {
        JSONObject error = response.optJSONObject("error");
        if (error != null) {
            String message = error.optString("message", "unknown error");
            int code = error.optInt("code", 0);
            throw new Exception(method + " 失败（" + code + "）：" + message);
        }
        JSONObject result = response.optJSONObject("result");
        return result == null ? new JSONObject() : result;
    }

    /** 传输层接口——HTTP 和 stdio 各自实现。 */
    public interface Transport {
        /**
         * 发一个 JSON-RPC 消息，返回响应。
         *
         * @param body           请求体
         * @param connectTimeout 连接超时（毫秒）
         * @param readTimeout    读超时（毫秒）
         */
        @NonNull
        JSONObject send(@NonNull JSONObject body, int connectTimeout, int readTimeout)
                throws Exception;
    }
}
