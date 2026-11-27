package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import io.github.blancatora.orionekox.runtime.OxDeviceTier;

import org.json.JSONObject;

/**
 * P2-5：设备档位配置——三档阈值集中在这里，附依据。
 *
 * <p><b>为什么集中</b>：阈值散落在各处会导致「低端机跑高端配置」这种事故。
 * 全部放这一个类，改一处就生效。
 *
 * <p><b>三档依据</b>：
 * <ul>
 *   <li><b>低端</b>：RAM ≤ 3 GB 或 可用存储 ≤ 4 GB。这类机器跑 384 维 ONNX
 *       会频繁 OOM，用 48 维 LSA + 内存表索引 + 保守的 Dreaming。</li>
 *   <li><b>中端</b>：RAM 4-7 GB。能跑 384 维 ONNX，但 L3 预算要收着，
 *       Dreaming 只在充电时跑。</li>
 *   <li><b>高端</b>：RAM ≥ 8 GB。全开——384 维 ONNX + sqlite-vec + 完整 Dreaming。</li>
 * </ul>
 *
 * <p><b>RAM 阈值为什么是 3/4/8</b>：
 * <ul>
 *   <li>Android 系统本身占 1.5-2 GB，2 GB 机器剩不到 500 MB 给应用</li>
 *   <li>384 维 ONNX 模型加载要 ~200 MB 常驻 + 推理峰值 ~300 MB</li>
 *   <li>3 GB 是「跑得动但很勉强」的分界，4 GB 是「能跑」的分界，
 *       8 GB 是「能同时跑别的应用」的分界</li>
 * </ul>
 *
 * <p><b>存储阈值为什么是 4/16</b>：
 * <ul>
 *   <li>模型 45 MB + 向量索引（1 万条 × 384 维 × 4 字节 ≈ 15 MB）+ 日志</li>
 *   <li>4 GB 以下连模型都下不了，只能用 LSA</li>
 *   <li>16 GB 以上才敢开完整 Dreaming（它要写临时文件）</li>
 * </ul>
 */
public final class OxDeviceProfiler {

    private OxDeviceProfiler() {}

    /** 档位。 */
    public enum Tier {
        /** 低端：RAM ≤ 3 GB 或 存储 ≤ 4 GB。 */
        LOW,
        /** 中端：RAM 4-7 GB。 */
        MID,
        /** 高端：RAM ≥ 8 GB。 */
        HIGH
    }

    // ---------- 三档阈值（集中配置）----------

    /** 低端 RAM 上限（GB，含）。 */
    public static final int LOW_RAM_MAX_GB = OxDeviceTier.LOW_RAM_MAX_GB;
    /** 中端 RAM 上限（GB，含）。 */
    public static final int MID_RAM_MAX_GB = OxDeviceTier.HIGH_RAM_MIN_GB - 1;
    /** 高端 RAM 下限（GB，含）。 */
    public static final int HIGH_RAM_MIN_GB = OxDeviceTier.HIGH_RAM_MIN_GB;

    /** 低端可用存储上限（GB，含）。 */
    public static final int LOW_STORAGE_MAX_GB = OxDeviceTier.LOW_STORAGE_MAX_GB;
    /** 中端可用存储上限（GB，含）。 */
    public static final int MID_STORAGE_MAX_GB = OxDeviceTier.MID_STORAGE_MAX_GB;

    // ---------- 每档的配置 ----------

    /** 低端：48 维 LSA + 内存表索引。 */
    public static final String LOW_EMBEDDING_MODEL = "ox-lsa-local-1";
    public static final int LOW_EMBEDDING_DIM = 48;
    public static final String LOW_INDEX_TYPE = "memory-table";
    public static final int LOW_L3_TOKEN_BUDGET = 800;
    public static final int LOW_DREAMING_MAX_MINUTES = OxDeviceTier.LOW.dreamingMaxMinutes;
    public static final String LOW_DREAMING_TIER = OxDeviceTier.LOW.dreamingTier;

    /** 中端：384 维 ONNX + 内存表索引。 */
    public static final String MID_EMBEDDING_MODEL = "bge-small-zh";
    public static final int MID_EMBEDDING_DIM = 384;
    public static final String MID_INDEX_TYPE = "memory-table";
    public static final int MID_L3_TOKEN_BUDGET = 2000;
    public static final int MID_DREAMING_MAX_MINUTES = OxDeviceTier.MID.dreamingMaxMinutes;
    public static final String MID_DREAMING_TIER = OxDeviceTier.MID.dreamingTier;

    /** 高端：384 维 ONNX + sqlite-vec。 */
    public static final String HIGH_EMBEDDING_MODEL = "bge-small-zh";
    public static final int HIGH_EMBEDDING_DIM = 384;
    public static final String HIGH_INDEX_TYPE = "sqlite-vec";
    public static final int HIGH_L3_TOKEN_BUDGET = 4000;
    public static final int HIGH_DREAMING_MAX_MINUTES = OxDeviceTier.HIGH.dreamingMaxMinutes;
    public static final String HIGH_DREAMING_TIER = OxDeviceTier.HIGH.dreamingTier;

    // ---------- 输入 ----------

    /** 设备硬件信息（不可变）。 */
    public static final class Hardware {
        @NonNull public final String soc;
        public final int ramGb;
        public final int storageFreeGb;
        /** 支持硬件加速吗（NEON / NNAPI）。 */
        public final boolean hardwareAccel;
        @NonNull public final String abi;

        public Hardware(@NonNull String soc, int ramGb, int storageFreeGb,
                        boolean hardwareAccel, @NonNull String abi) {
            this.soc = soc;
            this.ramGb = Math.max(0, ramGb);
            this.storageFreeGb = Math.max(0, storageFreeGb);
            this.hardwareAccel = hardwareAccel;
            this.abi = abi;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("soc", soc);
                o.put("ram_gb", ramGb);
                o.put("storage_free_gb", storageFreeGb);
                o.put("hardware_accel", hardwareAccel);
                o.put("abi", abi);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    // ---------- 输出 ----------

    /** 设备档位结果（不可变）。 */
    public static final class DeviceProfile {
        @NonNull public final Tier tier;
        @NonNull public final String embeddingModel;
        public final int embeddingDim;
        @NonNull public final String indexType;
        @NonNull public final String dreamingTier;
        public final int dreamingMaxMinutes;
        public final int l3TokenBudget;
        /** 用户手动覆盖过吗。 */
        public final boolean overridden;
        @NonNull public final Hardware hardware;

        DeviceProfile(@NonNull Tier tier,
                      @NonNull String embeddingModel, int embeddingDim,
                      @NonNull String indexType,
                      @NonNull String dreamingTier, int dreamingMaxMinutes,
                      int l3TokenBudget, boolean overridden,
                      @NonNull Hardware hardware) {
            this.tier = tier;
            this.embeddingModel = embeddingModel;
            this.embeddingDim = embeddingDim;
            this.indexType = indexType;
            this.dreamingTier = dreamingTier;
            this.dreamingMaxMinutes = dreamingMaxMinutes;
            this.l3TokenBudget = l3TokenBudget;
            this.overridden = overridden;
            this.hardware = hardware;
        }

        /** 能跑 ONNX 吗。 */
        public boolean canUseOnnx() {
            return !LOW_EMBEDDING_MODEL.equals(embeddingModel);
        }

        /** 能用 sqlite-vec 吗。 */
        public boolean canUseSqliteVec() {
            return "sqlite-vec".equals(indexType);
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("tier", tier.name());
                o.put("embedding_model", embeddingModel);
                o.put("embedding_dim", embeddingDim);
                o.put("index_type", indexType);
                o.put("dreaming_tier", dreamingTier);
                o.put("dreaming_max_minutes", dreamingMaxMinutes);
                o.put("l3_token_budget", l3TokenBudget);
                o.put("overridden", overridden);
                o.put("hardware", hardware.toJson());
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        /** 人话摘要（给设置页显示）。 */
        @NonNull
        public String summary() {
            StringBuilder sb = new StringBuilder();
            sb.append("档位：").append(tierLabel(tier));
            sb.append("（").append(hardware.soc).append(" / ")
                    .append(hardware.ramGb).append(" GB RAM / ")
                    .append(hardware.storageFreeGb).append(" GB 可用）");
            sb.append("\n向量：").append(embeddingModel).append("（")
                    .append(embeddingDim).append(" 维）");
            sb.append("\n索引：").append(indexType);
            sb.append("\nDreaming：").append(dreamingTier)
                    .append("（上限 ").append(dreamingMaxMinutes).append(" 分钟）");
            sb.append("\nL3 预算：").append(l3TokenBudget).append(" token");
            if (overridden) sb.append("\n（用户手动覆盖）");
            return sb.toString();
        }
    }

    /** 档位的中文名。 */
    @NonNull
    public static String tierLabel(@NonNull Tier t) {
        switch (t) {
            case LOW: return "低端";
            case MID: return "中端";
            case HIGH: return "高端";
            default: return t.name();
        }
    }

    // ---------- 判定 ----------

    /**
     * 按硬件判档。
     *
     * <p>规则（自上而下，先命中先返回）：
     * <ol>
     *   <li>RAM ≤ 3 GB 或 存储 ≤ 4 GB → 低端</li>
     *   <li>RAM ≥ 8 GB 且 存储 &gt; 16 GB 且 有硬件加速 → 高端</li>
     *   <li>其余 → 中端</li>
     * </ol>
     */
    @NonNull
    public static Tier classify(@NonNull Hardware hw) {
        return Tier.valueOf(OxDeviceTier.classify(hw.ramGb, hw.storageFreeGb, hw.hardwareAccel).name());
    }

    /**
     * 按硬件生成档位配置。
     *
     * @param hw 硬件信息
     * @return 不可变档位结果
     */
    @NonNull
    public static DeviceProfile profile(@NonNull Hardware hw) {
        return profileFor(classify(hw), hw, false);
    }

    /** 按指定档位生成配置（用户手动覆盖时用）。 */
    @NonNull
    public static DeviceProfile profileFor(@NonNull Tier tier,
                                           @NonNull Hardware hw,
                                           boolean overridden) {
        switch (tier) {
            case LOW:
                return new DeviceProfile(Tier.LOW,
                        LOW_EMBEDDING_MODEL, LOW_EMBEDDING_DIM,
                        LOW_INDEX_TYPE,
                        LOW_DREAMING_TIER, LOW_DREAMING_MAX_MINUTES,
                        LOW_L3_TOKEN_BUDGET, overridden, hw);
            case HIGH:
                return new DeviceProfile(Tier.HIGH,
                        HIGH_EMBEDDING_MODEL, HIGH_EMBEDDING_DIM,
                        HIGH_INDEX_TYPE,
                        HIGH_DREAMING_TIER, HIGH_DREAMING_MAX_MINUTES,
                        HIGH_L3_TOKEN_BUDGET, overridden, hw);
            case MID:
            default:
                return new DeviceProfile(Tier.MID,
                        MID_EMBEDDING_MODEL, MID_EMBEDDING_DIM,
                        MID_INDEX_TYPE,
                        MID_DREAMING_TIER, MID_DREAMING_MAX_MINUTES,
                        MID_L3_TOKEN_BUDGET, overridden, hw);
        }
    }

    /**
     * 用户手动覆盖档位。
     *
     * <p>P2-5：允许用户手动覆盖。覆盖后 {@code overridden=true}，
     * UI 上要显示「用户手动覆盖」。
     */
    @NonNull
    public static DeviceProfile override(@NonNull Hardware hw, @NonNull Tier tier) {
        return profileFor(tier, hw, true);
    }

    /** 从档位名解析（用户配置里存的是字符串）。 */
    @Nullable
    public static Tier parseTier(@Nullable String name) {
        if (name == null) return null;
        try {
            return Tier.valueOf(name.trim().toUpperCase(java.util.Locale.US));
        } catch (Throwable t) {
            return null;
        }
    }

    // ---------- 三档阈值表（给 UI 显示）----------

    /** 一行阈值说明。 */
    public static final class TierRow {
        @NonNull public final Tier tier;
        @NonNull public final String ramRange;
        @NonNull public final String storageRange;
        @NonNull public final String model;
        @NonNull public final String index;
        @NonNull public final String dreaming;
        public final int l3Budget;

        TierRow(@NonNull Tier tier, @NonNull String ramRange, @NonNull String storageRange,
                @NonNull String model, @NonNull String index,
                @NonNull String dreaming, int l3Budget) {
            this.tier = tier;
            this.ramRange = ramRange;
            this.storageRange = storageRange;
            this.model = model;
            this.index = index;
            this.dreaming = dreaming;
            this.l3Budget = l3Budget;
        }
    }

    /** 三档阈值表（P2-5 验收：三档阈值可读）。 */
    @NonNull
    public static TierRow[] tierTable() {
        return new TierRow[]{
                new TierRow(Tier.LOW,
                        "≤ " + LOW_RAM_MAX_GB + " GB",
                        "≤ " + LOW_STORAGE_MAX_GB + " GB",
                        LOW_EMBEDDING_MODEL + "（" + LOW_EMBEDDING_DIM + " 维）",
                        LOW_INDEX_TYPE,
                        LOW_DREAMING_TIER + "（" + LOW_DREAMING_MAX_MINUTES + " 分钟）",
                        LOW_L3_TOKEN_BUDGET),
                new TierRow(Tier.MID,
                        (LOW_RAM_MAX_GB + 1) + "–" + MID_RAM_MAX_GB + " GB",
                        (LOW_STORAGE_MAX_GB + 1) + "–" + MID_STORAGE_MAX_GB + " GB",
                        MID_EMBEDDING_MODEL + "（" + MID_EMBEDDING_DIM + " 维）",
                        MID_INDEX_TYPE,
                        MID_DREAMING_TIER + "（" + MID_DREAMING_MAX_MINUTES + " 分钟）",
                        MID_L3_TOKEN_BUDGET),
                new TierRow(Tier.HIGH,
                        "≥ " + HIGH_RAM_MIN_GB + " GB",
                        "> " + MID_STORAGE_MAX_GB + " GB",
                        HIGH_EMBEDDING_MODEL + "（" + HIGH_EMBEDDING_DIM + " 维）",
                        HIGH_INDEX_TYPE,
                        HIGH_DREAMING_TIER + "（" + HIGH_DREAMING_MAX_MINUTES + " 分钟）",
                        HIGH_L3_TOKEN_BUDGET),
        };
    }

    /** 三档阈值表的文本形式（日志 / 设置页用）。 */
    @NonNull
    public static String tierTableText() {
        StringBuilder sb = new StringBuilder();
        sb.append("档位  RAM        存储       模型                  索引           Dreaming            L3 预算\n");
        sb.append("----  ---------  ---------  --------------------  ------------  ------------------  -------\n");
        for (TierRow r : tierTable()) {
            sb.append(String.format(java.util.Locale.US,
                    "%-4s  %-9s  %-9s  %-20s  %-12s  %-18s  %d",
                    tierLabel(r.tier), r.ramRange, r.storageRange,
                    r.model, r.index, r.dreaming, r.l3Budget));
            sb.append('\n');
        }
        return sb.toString();
    }
}
