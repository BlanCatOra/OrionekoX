package org.telegram.ox.mcp;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxTool;

import java.util.Collection;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * L-07：MCP 工具注册表。
 *
 * <p>从 {@code OxMcpManager} 拆出来的单一职责类：<b>只管工具发现和注册</b>，
 * 不碰连接生命周期、不碰请求路由、不碰存储。
 *
 * <p>职责边界：
 * <ul>
 *   <li>✅ 注册/注销 MCP 工具</li>
 *   <li>✅ 按名字查找</li>
 *   <li>✅ 列出全部工具（内置 + MCP）</li>
 *   <li>❌ 连接/断开/重连 → {@code McpConnectionManager}</li>
 *   <li>❌ 发请求/超时 → {@code McpRequestRouter}</li>
 *   <li>❌ 读写 servers.json → {@code OxMcpManager}</li>
 * </ul>
 */
public final class McpToolRegistry {

    private McpToolRegistry() {}

    /** MCP 工具，按名字索引。 */
    private static final Map<String, OxTool> MCP_TOOLS = new ConcurrentHashMap<>();

    /** 注册一个 MCP 工具。同名覆盖。 */
    public static void register(@NonNull OxTool tool) {
        MCP_TOOLS.put(tool.name(), tool);
    }

    /** 批量注册。 */
    public static void registerAll(@NonNull Collection<? extends OxTool> tools) {
        for (OxTool t : tools) MCP_TOOLS.put(t.name(), t);
    }

    /** 注销一个。 */
    public static void unregister(@NonNull String name) {
        MCP_TOOLS.remove(name);
    }

    /** 注销某个服务器的全部工具（服务器停用/删除时调）。 */
    public static void unregisterServer(@NonNull String serverId) {
        MCP_TOOLS.entrySet().removeIf(e -> {
            OxTool t = e.getValue();
            return t instanceof ServerBound && serverId.equals(((ServerBound) t).serverId());
        });
    }

    /** 清空全部 MCP 工具。 */
    public static void clear() {
        MCP_TOOLS.clear();
    }

    /** MCP 工具数量。 */
    public static int mcpToolCount() {
        return MCP_TOOLS.size();
    }

    /** 按名字查 MCP 工具。 */
    @Nullable
    public static OxTool lookupMcp(@NonNull String name) {
        return MCP_TOOLS.get(name);
    }

    /**
     * 全部工具：内置 + MCP。
     *
     * <p>MCP 工具覆盖同名内置工具（MCP 是用户显式配的，优先级更高）。
     */
    @NonNull
    public static Collection<OxTool> all(@NonNull Collection<? extends OxTool> builtins) {
        Map<String, OxTool> out = new LinkedHashMap<>();
        for (OxTool t : builtins) out.put(t.name(), t);
        for (OxTool t : MCP_TOOLS.values()) out.put(t.name(), t);
        return out.values();
    }

    /** 按名字查（先 MCP 后内置）。 */
    @Nullable
    public static OxTool lookup(@NonNull String name,
                                @NonNull Collection<? extends OxTool> builtins) {
        OxTool mcp = MCP_TOOLS.get(name);
        if (mcp != null) return mcp;
        for (OxTool t : builtins) {
            if (t.name().equals(name)) return t;
        }
        return null;
    }

    /** 工具所属服务器的绑定。 */
    public interface ServerBound {
        @NonNull
        String serverId();
    }
}
