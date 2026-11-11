package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.List;

/**
 * P2-3：向量索引接口。
 *
 * <p>业务层只依赖这个接口——换实现（sqlite-vec / 内存表 / VelesDB）不用改调用方。
 *
 * <p><b>模型隔离</b>：每个索引绑定一个 {@code modelId}，写入前校验
 * （见 {@link OxEmbeddingRegistry#checkModelMatch}）。混存不同模型的向量
 * 会让检索结果变成垃圾。
 */
public interface OxVectorIndexApi {

    /**
     * 写入或更新一条向量。
     *
     * @param agentId    agent id
     * @param ownerTable 归属表（l1 / l2）
     * @param ownerId    归属行 id
     * @param vec        向量
     * @return 成功了吗
     */
    boolean upsert(@NonNull String agentId,
                   @NonNull String ownerTable,
                   long ownerId,
                   @NonNull float[] vec);

    /**
     * 检索 topK。
     *
     * @param agentId agent id
     * @param query   查询向量
     * @param topK    最多返回几条
     * @param filters 过滤条件（null = 不过滤）
     * @return 命中列表，按相似度降序
     */
    @NonNull
    List<Hit> search(@NonNull String agentId,
                     @NonNull float[] query,
                     int topK,
                     @Nullable Filters filters);

    /**
     * 删除一条向量。
     *
     * @return 删掉了吗
     */
    boolean delete(@NonNull String agentId,
                   @NonNull String ownerTable,
                   long ownerId);

    /**
     * 全量重建（换模型时用）。
     *
     * @param agentId agent id
     * @param source  向量来源
     * @return 重建了几条
     */
    int rebuildAll(@NonNull String agentId, @NonNull Source source);

    /** 索引里有几条。 */
    int count(@NonNull String agentId);

    /** 索引绑定的模型 id。 */
    @NonNull
    String modelId();

    /** 索引的维度。 */
    int dim();

    /** 索引实现的名字（诊断用）。 */
    @NonNull
    String indexName();

    /** 清空某个 agent 的全部向量。 */
    int clear(@NonNull String agentId);

    // ---------- 数据类 ----------

    /** 一条命中。 */
    final class Hit {
        @NonNull public final String ownerTable;
        public final long ownerId;
        /** 相似度（余弦，-1..1，越大越像）。 */
        public final float score;

        public Hit(@NonNull String ownerTable, long ownerId, float score) {
            this.ownerTable = ownerTable;
            this.ownerId = ownerId;
            this.score = score;
        }

        @NonNull
        @Override
        public String toString() {
            return ownerTable + "#" + ownerId + "@" + String.format(java.util.Locale.US, "%.4f", score);
        }
    }

    /** 检索过滤条件。 */
    final class Filters {
        /** 只看这些归属表；null 或空 = 全部。 */
        @Nullable public List<String> ownerTables;
        /** 最低相似度；null = 不限制。 */
        @Nullable public Float minScore;

        public Filters() {}

        public Filters(@Nullable List<String> ownerTables, @Nullable Float minScore) {
            this.ownerTables = ownerTables;
            this.minScore = minScore;
        }

        /** 某个归属表能通过吗。 */
        public boolean acceptsTable(@NonNull String table) {
            if (ownerTables == null || ownerTables.isEmpty()) return true;
            return ownerTables.contains(table);
        }

        /** 某个分数能通过吗。 */
        public boolean acceptsScore(float score) {
            return minScore == null || score >= minScore;
        }
    }

    /** 全量重建的向量来源。 */
    interface Source {
        /**
         * 遍历全部待重建的条目。
         *
         * @param agentId agent id
         * @param sink    每算出一条就交给它
         * @return 处理了几条
         */
        int forEach(@NonNull String agentId, @NonNull Sink sink);
    }

    /** 重建时的接收器。 */
    interface Sink {
        void accept(@NonNull String ownerTable, long ownerId, @NonNull float[] vec);
    }
}
