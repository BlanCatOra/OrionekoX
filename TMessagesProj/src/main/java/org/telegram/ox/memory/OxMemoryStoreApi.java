package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.List;

/**
 * P1-2：memory 数据层接口。
 *
 * <p>调用方依赖这个接口，不依赖 {@code OxMemoryStore} 实现——
 * 这样换实现（比如从 SQLite 换到 VelesDB）不用改调用方。
 *
 * <p>四个核心方法（P1-2 点名）：
 * <ul>
 *   <li>{@link #append} —— 写一条 L0 事件</li>
 *   <li>{@link #readBySession} —— 按会话读</li>
 *   <li>{@link #readByTurn} —— 按轮次读</li>
 *   <li>{@link #search} —— 检索</li>
 * </ul>
 *
 * <p>其余方法保留在 {@code OxMemoryStore} 里做兼容，逐步迁到接口。
 */
public interface OxMemoryStoreApi {

    /** 记忆模式：关闭。 */
    String MODE_OFF = "off";
    /** 记忆模式：普通（全文检索）。 */
    String MODE_NORMAL = "normal";
    /** 记忆模式：向量。 */
    String MODE_VECTOR = "vector";
    /** 记忆模式：语义。 */
    String MODE_SEMANTIC = "semantic";

    // ---------- 四个核心方法 ----------

    /**
     * 写一条 L0 事件。
     *
     * <p><b>只追加</b>：这个方法只做 INSERT，不 UPDATE 不 DELETE。
     *
     * @param agentId   agent id
     * @param sessionId 会话 id
     * @param turnId    轮次 id
     * @param role      user / assistant / tool
     * @param content   原文
     * @param tokens    token 数（0 表示未统计）
     * @return 新行 id；失败返回 -1
     */
    long append(@NonNull String agentId,
                @NonNull String sessionId,
                @NonNull String turnId,
                @NonNull String role,
                @NonNull String content,
                int tokens);

    /**
     * 按会话读 L0 事件。
     *
     * @param agentId   agent id
     * @param sessionId 会话 id
     * @param limit     最多几条；≤0 用默认（100）
     * @return 事件列表，按 created_at 升序
     */
    @NonNull
    List<Turn> readBySession(@NonNull String agentId,
                             @NonNull String sessionId,
                             int limit);

    /**
     * 按轮次读 L0 事件。
     *
     * @param agentId agent id
     * @param turnId  轮次 id
     * @return 事件列表，按 created_at 升序
     */
    @NonNull
    List<Turn> readByTurn(@NonNull String agentId, @NonNull String turnId);

    /**
     * 检索。
     *
     * @param agentId agent id
     * @param query   查询文本
     * @param limit   最多几条
     * @param mode    检索模式（MODE_*）
     * @return 检索结果文本；空表示没命中
     */
    @NonNull
    String search(@NonNull String agentId,
                  @NonNull String query,
                  int limit,
                  @NonNull String mode);

    // ---------- 兼容方法（逐步迁到接口）----------

    /** 检索（{@link #search} 的别名，调用方用得多）。 */
    @NonNull
    String recall(@NonNull String agentId, @NonNull String query, int limit, @NonNull String mode);

    /** 记一条事实。 */
    @NonNull
    String rememberFact(@NonNull String agentId, @NonNull String text);

    /** 统计。 */
    @NonNull
    String stats(@NonNull String agentId);

    /** 最近几条。 */
    @NonNull
    String recent(@NonNull String agentId, int maxResults);

    /** 清空某个 agent 的记忆。 */
    void clear(@NonNull String agentId);

    /** 总条数。 */
    int count();

    // ---------- 内部工具（调用方也要用，一并进接口）----------

    /** 分词（检索和压缩都用）。 */
    @NonNull
    List<String> tokenize(@NonNull String text);

    /** 校验一条记忆是否在库里。 */
    @NonNull
    String verify(@NonNull String agentId, @NonNull String query);

    /** 摘要（给 prompt 用）。 */
    @NonNull
    String digest(@NonNull String agentId, int maxChars);

    /** 压缩历史。 */
    @NonNull
    Object compressHistory(@NonNull String agentId, @NonNull List<org.telegram.ox.OxChatEntry> history, int keep);

    /** 最近一条摘要。 */
    @NonNull
    String latestSummary(@NonNull String agentId);

    /** 指标 JSON。 */
    @NonNull
    String metricsJson();

    /** 从模型输出吸收记忆。 */
    int ingestModelMemory(@NonNull String agentId, @NonNull JSONObject result);

    /** 从 harness 镜像吸收。 */
    int ingestHarnessMirror(@NonNull String agentId, @NonNull String userText, @NonNull String assistantText, @NonNull List<String> tools, long ts);

    /** 确保本体存在。 */
    void ensureOntology(@NonNull String agentId);

    /** 核心段落（给 prompt 用）。 */
    @NonNull
    String coreSection(@NonNull String agentId, @NonNull String section);

    /** 从 markdown 重建。 */
    void rebuildFromMarkdown(@NonNull String agentId);

    /** 导出 JSON。 */
    @NonNull
    String exportJson();

    /** 导入 JSON。 */
    int importJson(@NonNull String json);

    /** 启动预热。 */
    void warmUp();

    /** 拿数据库连接（内部工具用）。 */
    android.database.sqlite.SQLiteDatabase database();

    /** 从本体 upsert。 */
    void upsertFromOntology(@NonNull String agentId, @NonNull List<org.telegram.ox.OxMemoryOntology.Entry> entries);

    /** 导出旧格式行。 */
    @NonNull
    List<org.telegram.ox.OxMemoryOntology.LegacyRow> exportLegacyRows(@NonNull String agentId);

    // ---------- 数据类 ----------

    /** 一条 L0 事件。 */
    final class Turn {
        public long id;
        @NonNull public String agentId = "";
        @NonNull public String sessionId = "";
        @NonNull public String turnId = "";
        @NonNull public String role = "";
        @NonNull public String content = "";
        public int tokens;
        public long createdAt;
        public boolean sealed;

        /** 转 JSON（给 UI / 日志用）。 */
        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("id", id);
                o.put("agent_id", agentId);
                o.put("session_id", sessionId);
                o.put("turn_id", turnId);
                o.put("role", role);
                o.put("content", content);
                o.put("tokens", tokens);
                o.put("created_at", createdAt);
                o.put("sealed", sealed);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }
}
