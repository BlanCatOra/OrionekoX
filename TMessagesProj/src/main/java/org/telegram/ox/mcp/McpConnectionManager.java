package org.telegram.ox.mcp;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * L-07：MCP 连接生命周期。
 *
 * <p>从 {@code OxMcpManager} 拆出来的单一职责类：<b>只管连接/断开/重连</b>，
 * 不碰工具注册、不碰请求路由、不碰存储。
 *
 * <p>职责边界：
 * <ul>
 *   <li>✅ 按 server id 复用连接</li>
 *   <li>✅ 判活、死了重建</li>
 *   <li>✅ 崩溃后最多重连 N 次</li>
 *   <li>✅ 全部关闭</li>
 *   <li>❌ 工具注册 → {@link McpToolRegistry}</li>
 *   <li>❌ 发请求 → {@link McpRequestRouter}</li>
 * </ul>
 *
 * <p>连接实例通过 {@link Factory} 注入——这样生命周期逻辑可以单测，
 * 不用真起进程。
 */
public final class McpConnectionManager {

    private McpConnectionManager() {}

    /** 崩溃后最多重连几次。 */
    public static final int MAX_RESTARTS = 3;

    /** 活跃连接，按 server id 索引。 */
    private static final Map<String, Connection> CONNECTIONS = new ConcurrentHashMap<>();

    /** 每个 server 的重连计数。 */
    private static final Map<String, Integer> RESTARTS = new ConcurrentHashMap<>();

    /**
     * 拿一个可用连接。
     *
     * <p>已有且活着 → 直接返回；死了 → 关掉重建；没有 → 新建。
     *
     * @param serverId 服务器 id
     * @param factory  怎么建连接（由调用方注入，HTTP / stdio 各一套）
     * @return 可用连接
     * @throws Exception 重连次数用尽
     */
    @NonNull
    public static Connection acquire(@NonNull String serverId,
                                     @NonNull Factory factory) throws Exception {
        Connection existing = CONNECTIONS.get(serverId);
        if (existing != null && existing.alive()) {
            return existing;
        }
        if (existing != null) {
            try {
                existing.close();
            } catch (Throwable ignored) {
            }
            CONNECTIONS.remove(serverId);
        }

        int attempt = RESTARTS.getOrDefault(serverId, 0);
        if (attempt >= MAX_RESTARTS) {
            throw new Exception("连接失败（已重试 " + MAX_RESTARTS + " 次）");
        }

        try {
            Connection fresh = factory.create();
            CONNECTIONS.put(serverId, fresh);
            // 建成功就清零重连计数
            RESTARTS.remove(serverId);
            return fresh;
        } catch (Exception startFailure) {
            RESTARTS.put(serverId, attempt + 1);
            throw startFailure;
        }
    }

    /** 主动断开一个。 */
    public static void release(@NonNull String serverId) {
        Connection c = CONNECTIONS.remove(serverId);
        if (c != null) {
            try {
                c.close();
            } catch (Throwable ignored) {
            }
        }
        RESTARTS.remove(serverId);
    }

    /** 全部断开（进程退出时调）。 */
    public static void releaseAll() {
        for (Connection c : CONNECTIONS.values()) {
            try {
                c.close();
            } catch (Throwable ignored) {
            }
        }
        CONNECTIONS.clear();
        RESTARTS.clear();
    }

    /** 某个 server 当前的重连次数。 */
    public static int restartCount(@NonNull String serverId) {
        return RESTARTS.getOrDefault(serverId, 0);
    }

    /** 是否已有活跃连接。 */
    public static boolean isConnected(@NonNull String serverId) {
        Connection c = CONNECTIONS.get(serverId);
        return c != null && c.alive();
    }

    /** 活跃连接数。 */
    public static int activeCount() {
        int n = 0;
        for (Connection c : CONNECTIONS.values()) {
            if (c.alive()) n++;
        }
        return n;
    }

    /** 一条连接。 */
    public interface Connection {
        /** 还活着吗。 */
        boolean alive();

        /** 关掉。 */
        void close();
    }

    /** 怎么建连接。 */
    public interface Factory {
        @NonNull
        Connection create() throws Exception;
    }
}
