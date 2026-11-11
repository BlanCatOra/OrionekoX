package org.telegram.ox.memory;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * P2-5：DeviceProfiler。
 *
 * <p>验收：模拟器上输出 {@code DeviceProfile}，三档阈值可读。
 */
public class OxDeviceProfilerTest {

    private OxDeviceProfiler.Hardware hw(int ramGb, int storageGb, boolean accel) {
        return new OxDeviceProfiler.Hardware("test-soc", ramGb, storageGb, accel, "arm64-v8a");
    }

    // ── 1. 三档阈值常量 ──

    @Test
    public void thresholdsAreDocumented() {
        // P2-5：三档阈值集中在一个配置类。
        assertEquals("低端 RAM 上限应是 3 GB", 3, OxDeviceProfiler.LOW_RAM_MAX_GB);
        assertEquals("中端 RAM 上限应是 7 GB", 7, OxDeviceProfiler.MID_RAM_MAX_GB);
        assertEquals("高端 RAM 下限应是 8 GB", 8, OxDeviceProfiler.HIGH_RAM_MIN_GB);
        assertEquals("低端存储上限应是 4 GB", 4, OxDeviceProfiler.LOW_STORAGE_MAX_GB);
        assertEquals("中端存储上限应是 16 GB", 16, OxDeviceProfiler.MID_STORAGE_MAX_GB);
    }

    @Test
    public void thresholdsHaveRationaleInComments() {
        // P2-5：附注释说明依据。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxDeviceProfiler.java");
        assertTrue("应说明 RAM 阈值依据", src.contains("Android 系统本身占"));
        assertTrue("应说明存储阈值依据", src.contains("模型 45 MB"));
        assertTrue("应说明 ONNX 内存占用", src.contains("384 维 ONNX 模型加载"));
    }

    // ── 2. 判档 ──

    @Test
    public void lowRamIsLowTier() {
        assertEquals("2 GB RAM 应是低端", OxDeviceProfiler.Tier.LOW,
                OxDeviceProfiler.classify(hw(2, 32, true)));
        assertEquals("3 GB RAM 应是低端（边界）", OxDeviceProfiler.Tier.LOW,
                OxDeviceProfiler.classify(hw(3, 32, true)));
    }

    @Test
    public void lowStorageIsLowTier() {
        assertEquals("3 GB 存储应是低端", OxDeviceProfiler.Tier.LOW,
                OxDeviceProfiler.classify(hw(8, 3, true)));
        assertEquals("4 GB 存储应是低端（边界）", OxDeviceProfiler.Tier.LOW,
                OxDeviceProfiler.classify(hw(8, 4, true)));
    }

    @Test
    public void midRangeIsMidTier() {
        assertEquals("4 GB RAM 应是中端", OxDeviceProfiler.Tier.MID,
                OxDeviceProfiler.classify(hw(4, 32, true)));
        assertEquals("6 GB RAM 应是中端", OxDeviceProfiler.Tier.MID,
                OxDeviceProfiler.classify(hw(6, 32, true)));
        assertEquals("7 GB RAM 应是中端（边界）", OxDeviceProfiler.Tier.MID,
                OxDeviceProfiler.classify(hw(7, 32, true)));
    }

    @Test
    public void highEndIsHighTier() {
        assertEquals("8 GB RAM + 32 GB + 加速 应是高端", OxDeviceProfiler.Tier.HIGH,
                OxDeviceProfiler.classify(hw(8, 32, true)));
        assertEquals("12 GB RAM 应是高端", OxDeviceProfiler.Tier.HIGH,
                OxDeviceProfiler.classify(hw(12, 64, true)));
    }

    @Test
    public void highRamWithoutAccelIsMid() {
        // 没硬件加速，即使 RAM 够也降一档。
        assertEquals("8 GB 但无加速应是中端", OxDeviceProfiler.Tier.MID,
                OxDeviceProfiler.classify(hw(8, 32, false)));
    }

    @Test
    public void highRamWithSmallStorageIsMid() {
        // 存储不够，降一档。
        assertEquals("8 GB 但只 16 GB 存储应是中端", OxDeviceProfiler.Tier.MID,
                OxDeviceProfiler.classify(hw(8, 16, true)));
    }

    @Test
    public void emulatorIsLowTier() {
        // 模拟器实测：2.4 GB RAM / 2.4 GB 可用存储 → 低端。
        OxDeviceProfiler.Hardware emu = new OxDeviceProfiler.Hardware(
                "ranchu", 2, 2, false, "x86_64");
        assertEquals("模拟器应是低端", OxDeviceProfiler.Tier.LOW,
                OxDeviceProfiler.classify(emu));
    }

    // ── 3. 档位配置 ──

    @Test
    public void lowProfileUsesLsa() {
        OxDeviceProfiler.DeviceProfile p = OxDeviceProfiler.profile(hw(2, 2, false));
        assertEquals("低端应是低端档", OxDeviceProfiler.Tier.LOW, p.tier);
        assertEquals("低端应用 LSA", "ox-lsa-local-1", p.embeddingModel);
        assertEquals("LSA 是 48 维", 48, p.embeddingDim);
        assertEquals("低端用内存表索引", "memory-table", p.indexType);
        assertEquals("低端 L3 预算 800", 800, p.l3TokenBudget);
        assertEquals("低端 Dreaming 5 分钟", 5, p.dreamingMaxMinutes);
        assertFalse("低端不能跑 ONNX", p.canUseOnnx());
        assertFalse("低端不能用 sqlite-vec", p.canUseSqliteVec());
    }

    @Test
    public void midProfileUsesOnnx() {
        OxDeviceProfiler.DeviceProfile p = OxDeviceProfiler.profile(hw(6, 32, true));
        assertEquals("应是中端", OxDeviceProfiler.Tier.MID, p.tier);
        assertEquals("中端用 BGE small", "bge-small-zh", p.embeddingModel);
        assertEquals("384 维", 384, p.embeddingDim);
        assertEquals("中端仍用内存表", "memory-table", p.indexType);
        assertEquals("中端 L3 预算 2000", 2000, p.l3TokenBudget);
        assertEquals("中端 Dreaming 15 分钟", 15, p.dreamingMaxMinutes);
        assertTrue("中端能跑 ONNX", p.canUseOnnx());
        assertFalse("中端不用 sqlite-vec", p.canUseSqliteVec());
    }

    @Test
    public void highProfileUsesSqliteVec() {
        OxDeviceProfiler.DeviceProfile p = OxDeviceProfiler.profile(hw(12, 64, true));
        assertEquals("应是高端", OxDeviceProfiler.Tier.HIGH, p.tier);
        assertEquals("高端用 BGE small", "bge-small-zh", p.embeddingModel);
        assertEquals("384 维", 384, p.embeddingDim);
        assertEquals("高端用 sqlite-vec", "sqlite-vec", p.indexType);
        assertEquals("高端 L3 预算 4000", 4000, p.l3TokenBudget);
        assertEquals("高端 Dreaming 30 分钟", 30, p.dreamingMaxMinutes);
        assertTrue("高端能跑 ONNX", p.canUseOnnx());
        assertTrue("高端能用 sqlite-vec", p.canUseSqliteVec());
    }

    @Test
    public void profilesAreOrderedByCapability() {
        // 档位越高，预算越大。
        OxDeviceProfiler.DeviceProfile low = OxDeviceProfiler.profile(hw(2, 2, false));
        OxDeviceProfiler.DeviceProfile mid = OxDeviceProfiler.profile(hw(6, 32, true));
        OxDeviceProfiler.DeviceProfile high = OxDeviceProfiler.profile(hw(12, 64, true));
        assertTrue("L3 预算应递增", low.l3TokenBudget < mid.l3TokenBudget);
        assertTrue("L3 预算应递增", mid.l3TokenBudget < high.l3TokenBudget);
        assertTrue("Dreaming 时长应递增", low.dreamingMaxMinutes < mid.dreamingMaxMinutes);
        assertTrue("Dreaming 时长应递增", mid.dreamingMaxMinutes < high.dreamingMaxMinutes);
        assertTrue("维度应递增", low.embeddingDim < mid.embeddingDim);
    }

    // ── 4. 不可变性 ──

    @Test
    public void profileFieldsAreFinal() {
        // P2-5：输出不可变 DeviceProfile。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxDeviceProfiler.java");
        int at = src.indexOf("public static final class DeviceProfile");
        assertTrue("应有 DeviceProfile", at > 0);
        String body = src.substring(at, Math.min(at + 900, src.length()));
        assertTrue("tier 应是 final", body.contains("public final Tier tier"));
        assertTrue("embeddingModel 应是 final",
                body.contains("public final String embeddingModel"));
        assertTrue("embeddingDim 应是 final", body.contains("public final int embeddingDim"));
        assertTrue("indexType 应是 final", body.contains("public final String indexType"));
        assertTrue("l3TokenBudget 应是 final", body.contains("public final int l3TokenBudget"));
    }

    // ── 5. 用户手动覆盖 ──

    @Test
    public void userCanOverrideTier() {
        // P2-5：允许用户手动覆盖。
        OxDeviceProfiler.Hardware lowHw = hw(2, 2, false);
        OxDeviceProfiler.DeviceProfile auto = OxDeviceProfiler.profile(lowHw);
        assertEquals("自动判档应是低端", OxDeviceProfiler.Tier.LOW, auto.tier);
        assertFalse("自动判档不是覆盖", auto.overridden);

        OxDeviceProfiler.DeviceProfile forced = OxDeviceProfiler.override(
                lowHw, OxDeviceProfiler.Tier.HIGH);
        assertEquals("覆盖后应是高端", OxDeviceProfiler.Tier.HIGH, forced.tier);
        assertTrue("应标记为覆盖", forced.overridden);
        assertEquals("覆盖后应用高端模型", "bge-small-zh", forced.embeddingModel);
    }

    @Test
    public void overrideIsMarkedInSummary() {
        OxDeviceProfiler.DeviceProfile p = OxDeviceProfiler.override(
                hw(2, 2, false), OxDeviceProfiler.Tier.MID);
        assertTrue("摘要应标出覆盖", p.summary().contains("用户手动覆盖"));
    }

    @Test
    public void parseTierHandlesValidNames() {
        assertEquals("LOW 应能解析", OxDeviceProfiler.Tier.LOW,
                OxDeviceProfiler.parseTier("LOW"));
        assertEquals("小写也能解析", OxDeviceProfiler.Tier.MID,
                OxDeviceProfiler.parseTier("mid"));
        assertEquals("带空格也能解析", OxDeviceProfiler.Tier.HIGH,
                OxDeviceProfiler.parseTier("  high  "));
    }

    @Test
    public void parseTierHandlesInvalid() {
        assertNull("null 返回 null", OxDeviceProfiler.parseTier(null));
        assertNull("未知返回 null", OxDeviceProfiler.parseTier("bogus"));
        assertNull("空串返回 null", OxDeviceProfiler.parseTier(""));
    }

    // ── 6. 三档阈值表 ──

    @Test
    public void tierTableHasThreeRows() {
        // P2-5 验收：三档阈值可读。
        OxDeviceProfiler.TierRow[] rows = OxDeviceProfiler.tierTable();
        assertEquals("应有三行", 3, rows.length);
        assertEquals("第一行是低端", OxDeviceProfiler.Tier.LOW, rows[0].tier);
        assertEquals("第二行是中端", OxDeviceProfiler.Tier.MID, rows[1].tier);
        assertEquals("第三行是高端", OxDeviceProfiler.Tier.HIGH, rows[2].tier);
    }

    @Test
    public void tierTableHasAllColumns() {
        for (OxDeviceProfiler.TierRow r : OxDeviceProfiler.tierTable()) {
            assertNotNull("应有 RAM 范围", r.ramRange);
            assertFalse("RAM 范围不该为空", r.ramRange.isEmpty());
            assertNotNull("应有存储范围", r.storageRange);
            assertFalse("存储范围不该为空", r.storageRange.isEmpty());
            assertNotNull("应有模型", r.model);
            assertFalse("模型不该为空", r.model.isEmpty());
            assertNotNull("应有索引类型", r.index);
            assertFalse("索引类型不该为空", r.index.isEmpty());
            assertNotNull("应有 Dreaming", r.dreaming);
            assertFalse("Dreaming 不该为空", r.dreaming.isEmpty());
            assertTrue("应有 L3 预算", r.l3Budget > 0);
        }
    }

    @Test
    public void tierTableTextIsReadable() {
        String text = OxDeviceProfiler.tierTableText();
        assertNotNull("应有文本", text);
        assertTrue("应含表头", text.contains("档位"));
        assertTrue("应含低端", text.contains("低端"));
        assertTrue("应含中端", text.contains("中端"));
        assertTrue("应含高端", text.contains("高端"));
        assertTrue("应含 RAM 列", text.contains("RAM"));
        assertTrue("应含 L3 预算列", text.contains("L3 预算"));
        // 至少 4 行（表头 + 分隔 + 3 档）
        assertTrue("应至少 4 行", text.split("\n").length >= 4);
    }

    // ── 7. 摘要 ──

    @Test
    public void summaryIncludesAllFields() {
        OxDeviceProfiler.DeviceProfile p = OxDeviceProfiler.profile(hw(6, 32, true));
        String s = p.summary();
        assertTrue("应含档位", s.contains("中端"));
        assertTrue("应含 SoC", s.contains("test-soc"));
        assertTrue("应含 RAM", s.contains("6 GB"));
        assertTrue("应含模型", s.contains("bge-small-zh"));
        assertTrue("应含维度", s.contains("384 维"));
        assertTrue("应含索引", s.contains("memory-table"));
        assertTrue("应含 Dreaming", s.contains("standard"));
        assertTrue("应含 L3 预算", s.contains("2000"));
    }

    // ── 8. JSON 序列化 ──

    @Test
    public void profileSerializesToJson() {
        OxDeviceProfiler.DeviceProfile p = OxDeviceProfiler.profile(hw(12, 64, true));
        org.json.JSONObject o = p.toJson();
        assertNotNull("应有 JSON", o);
        assertEquals("tier 应正确", "HIGH", o.optString("tier"));
        assertEquals("model 应正确", "bge-small-zh", o.optString("embedding_model"));
        assertEquals("dim 应正确", 384, o.optInt("embedding_dim"));
        assertEquals("index 应正确", "sqlite-vec", o.optString("index_type"));
        assertEquals("L3 预算应正确", 4000, o.optInt("l3_token_budget"));
        assertNotNull("应有硬件信息", o.optJSONObject("hardware"));
    }

    @Test
    public void hardwareSerializesToJson() {
        OxDeviceProfiler.Hardware h = hw(8, 32, true);
        org.json.JSONObject o = h.toJson();
        assertEquals("soc 应正确", "test-soc", o.optString("soc"));
        assertEquals("ram 应正确", 8, o.optInt("ram_gb"));
        assertEquals("storage 应正确", 32, o.optInt("storage_free_gb"));
        assertTrue("accel 应正确", o.optBoolean("hardware_accel"));
        assertEquals("abi 应正确", "arm64-v8a", o.optString("abi"));
    }

    // ── 9. 档位中文名 ──

    @Test
    public void tierLabelsAreChinese() {
        assertEquals("LOW 应是低端", "低端", OxDeviceProfiler.tierLabel(OxDeviceProfiler.Tier.LOW));
        assertEquals("MID 应是中端", "中端", OxDeviceProfiler.tierLabel(OxDeviceProfiler.Tier.MID));
        assertEquals("HIGH 应是高端", "高端", OxDeviceProfiler.tierLabel(OxDeviceProfiler.Tier.HIGH));
    }

    // ── 10. 边界 ──

    @Test
    public void negativeValuesAreClamped() {
        OxDeviceProfiler.Hardware h = new OxDeviceProfiler.Hardware(
                "x", -5, -10, false, "arm64-v8a");
        assertEquals("负 RAM 应夹到 0", 0, h.ramGb);
        assertEquals("负存储应夹到 0", 0, h.storageFreeGb);
        assertEquals("应判低端", OxDeviceProfiler.Tier.LOW,
                OxDeviceProfiler.classify(h));
    }

    @Test
    public void zeroValuesAreLowTier() {
        assertEquals("全 0 应是低端", OxDeviceProfiler.Tier.LOW,
                OxDeviceProfiler.classify(hw(0, 0, false)));
    }

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }
}
