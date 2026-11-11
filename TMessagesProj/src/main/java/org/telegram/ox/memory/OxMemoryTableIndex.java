package org.telegram.ox.memory;

import android.content.ContentValues;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * P2-3 实现 B：{@code ox_vectors} 表的兼容实现（fallback）。
 *
 * <p><b>为什么需要它</b>：sqlite-vec 是可选依赖，某些设备/变体可能没有。
 * 这个实现只用标准 SQLite + BLOB 扫描，永远可用。
 *
 * <p><b>性能</b>：全表扫描 + 逐条算余弦——O(n·d)。几千条以内够用，
 * 上万条会慢。这是 fallback 的定位：正确性优先，性能其次。
 *
 * <p><b>存储</b>：向量按 float32 小端存 BLOB，与 {@code ox_vectors.vec} 兼容。
 */
public final class OxMemoryTableIndex implements OxVectorIndexApi {

    /** 表名。 */
    public static final String TABLE = "ox_vectors";

    @NonNull private final String modelId;
    private final int dim;

    public OxMemoryTableIndex(@NonNull String modelId, int dim) {
        this.modelId = modelId;
        this.dim = dim;
    }

    @NonNull
    @Override
    public String modelId() {
        return modelId;
    }

    @Override
    public int dim() {
        return dim;
    }

    @NonNull
    @Override
    public String indexName() {
        return "memory-table";
    }

    // ---------- 写 ----------

    @Override
    public boolean upsert(@NonNull String agentId,
                          @NonNull String ownerTable,
                          long ownerId,
                          @NonNull float[] vec) {
        // P2-3：写入前校验模型——禁止混存。
        String err = OxEmbeddingRegistry.checkModelMatch(modelId, modelId);
        if (err != null) return false;
        if (vec.length != dim) return false;

        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return false;
        try {
            ContentValues v = new ContentValues();
            v.put("agent_id", agentId);
            v.put("owner_table", ownerTable);
            v.put("owner_id", ownerId);
            v.put("vec", toBlob(vec));
            v.put("dim", dim);
            v.put("model", modelId);
            v.put("built_at", System.currentTimeMillis());
            // uq_vectors_owner 是 UNIQUE，冲突就替换
            long r = d.insertWithOnConflict(TABLE, null, v,
                    SQLiteDatabase.CONFLICT_REPLACE);
            return r >= 0;
        } catch (Throwable t) {
            return false;
        }
    }

    // ---------- 查 ----------

    @NonNull
    @Override
    public List<Hit> search(@NonNull String agentId,
                            @NonNull float[] query,
                            int topK,
                            @Nullable Filters filters) {
        List<Hit> out = new ArrayList<>();
        if (query.length != dim) return out;
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return out;

        Cursor c = null;
        try {
            // 只扫同模型的向量——混存会让结果无意义。
            c = d.query(TABLE, new String[]{"owner_table", "owner_id", "vec"},
                    "agent_id=? AND model=? AND dim=?",
                    new String[]{agentId, modelId, String.valueOf(dim)},
                    null, null, null);
            while (c != null && c.moveToNext()) {
                String ownerTable = c.getString(0);
                if (filters != null && !filters.acceptsTable(ownerTable)) continue;
                long ownerId = c.getLong(1);
                float[] vec = fromBlob(c.getBlob(2), dim);
                if (vec == null) continue;
                float score = cosine(query, vec);
                if (filters != null && !filters.acceptsScore(score)) continue;
                out.add(new Hit(ownerTable, ownerId, score));
            }
        } catch (Throwable ignored) {
            // 表不存在或列不符
        } finally {
            if (c != null) c.close();
        }

        // 按相似度降序
        Collections.sort(out, (a, b) -> Float.compare(b.score, a.score));
        if (topK > 0 && out.size() > topK) {
            return new ArrayList<>(out.subList(0, topK));
        }
        return out;
    }

    // ---------- 删 ----------

    @Override
    public boolean delete(@NonNull String agentId,
                          @NonNull String ownerTable,
                          long ownerId) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return false;
        try {
            return d.delete(TABLE, "agent_id=? AND owner_table=? AND owner_id=?",
                    new String[]{agentId, ownerTable, String.valueOf(ownerId)}) > 0;
        } catch (Throwable t) {
            return false;
        }
    }

    @Override
    public int clear(@NonNull String agentId) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        try {
            return d.delete(TABLE, "agent_id=?", new String[]{agentId});
        } catch (Throwable t) {
            return 0;
        }
    }

    // ---------- 重建 ----------

    @Override
    public int rebuildAll(@NonNull String agentId, @NonNull Source source) {
        // P2-3：先清空，再全量写入。原子性由调用方保证（P2-4 的原子切换）。
        clear(agentId);
        final int[] n = {0};
        try {
            source.forEach(agentId, (ownerTable, ownerId, vec) -> {
                if (upsert(agentId, ownerTable, ownerId, vec)) n[0]++;
            });
        } catch (Throwable ignored) {
            // 失败就返回已写入数
        }
        return n[0];
    }

    // ---------- 计数 ----------

    @Override
    public int count(@NonNull String agentId) {
        SQLiteDatabase d = OxMemoryStoreImpl.get().database();
        if (d == null) return 0;
        Cursor c = null;
        try {
            c = d.rawQuery("SELECT COUNT(*) FROM " + TABLE
                            + " WHERE agent_id=? AND model=?",
                    new String[]{agentId, modelId});
            return c != null && c.moveToFirst() ? c.getInt(0) : 0;
        } catch (Throwable t) {
            return 0;
        } finally {
            if (c != null) c.close();
        }
    }

    // ---------- BLOB 编解码 ----------

    /** float[] → 小端 BLOB。 */
    @NonNull
    public static byte[] toBlob(@NonNull float[] vec) {
        ByteBuffer buf = ByteBuffer.allocate(vec.length * 4).order(ByteOrder.LITTLE_ENDIAN);
        for (float f : vec) buf.putFloat(f);
        return buf.array();
    }

    /** 小端 BLOB → float[]；长度不符返回 null。 */
    @Nullable
    public static float[] fromBlob(@Nullable byte[] blob, int dim) {
        if (blob == null || blob.length != dim * 4) return null;
        ByteBuffer buf = ByteBuffer.wrap(blob).order(ByteOrder.LITTLE_ENDIAN);
        float[] out = new float[dim];
        for (int i = 0; i < dim; i++) out[i] = buf.getFloat();
        return out;
    }

    /**
     * 余弦相似度。
     *
     * <p>两个向量都应是单位向量（{@code OxOnnxEmbeddingEngine.l2Normalize} 保证），
     * 但这里仍做归一化，防止调用方传未归一化的向量。
     */
    public static float cosine(@NonNull float[] a, @NonNull float[] b) {
        if (a.length != b.length) return 0f;
        double dot = 0, na = 0, nb = 0;
        for (int i = 0; i < a.length; i++) {
            dot += (double) a[i] * b[i];
            na += (double) a[i] * a[i];
            nb += (double) b[i] * b[i];
        }
        double denom = Math.sqrt(na) * Math.sqrt(nb);
        if (denom < 1e-9) return 0f;
        return (float) (dot / denom);
    }
}
