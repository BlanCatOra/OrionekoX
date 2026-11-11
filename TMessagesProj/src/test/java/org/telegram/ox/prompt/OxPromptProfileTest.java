package org.telegram.ox.prompt;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

/**
 * P3-1：Profile 数据结构。
 *
 * <p>验收：导出 JSON → 导入 → 内容一致。
 */
public class OxPromptProfileTest {

    private OxPromptProfile sample() {
        OxPromptProfile p = new OxPromptProfile("my-profile", "我的配置");
        p.version = 3;
        p.setBlock("system", "你是 {{char}}。");
        p.setBlock("persona", "温和、直接。");
        p.setBlock("world", "现代都市。");
        p.setBlock("memory_core", "用户叫小明。");
        p.setBlock("memory_top", "{{memory_top}}");
        p.setBlock("tools", "可用工具：read_file。");
        p.setBlock("examples", "示例对话。");
        p.setBlock("style", "少用形容词。");
        p.setBlock("guard", "不输出违法内容。");
        p.setBlock("post_world", "当前时间 {{date}}。");
        p.setBlock("user", "{{user}}：你好");
        p.params.put("temperature", "0.8");
        p.params.put("top_p", "0.9");
        p.memoryBinding = "vector:10";
        p.toolBinding = "read_file,write_file";
        p.guardBinding = "safety";
        p.injectionPosition = OxPromptProfile.INJECT_BEFORE_USER;
        p.plugins.add("deai");
        p.plugins.add("defensive");
        return p;
    }

    // ── 1. 十个字段 ──

    @Test
    public void profileHasTenFields() {
        // P3-1：字段按 v4 需求 5.2 的 10 个。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/prompt/OxPromptProfile.java");
        assertTrue("应有 id", src.contains("public String id"));
        assertTrue("应有 name", src.contains("public String name"));
        assertTrue("应有 version", src.contains("public int version"));
        assertTrue("应有 blocks", src.contains("Map<String, Block> blocks"));
        assertTrue("应有 params", src.contains("Map<String, String> params"));
        assertTrue("应有 memoryBinding", src.contains("public String memoryBinding"));
        assertTrue("应有 toolBinding", src.contains("public String toolBinding"));
        assertTrue("应有 guardBinding", src.contains("public String guardBinding"));
        assertTrue("应有 injectionPosition", src.contains("public String injectionPosition"));
        assertTrue("应有 plugins", src.contains("List<String> plugins"));
    }

    @Test
    public void blockOrderHasElevenEntries() {
        // P3-3：11 个块按固定顺序。
        assertEquals("应有 11 个块", 11, OxPromptProfile.BLOCK_ORDER.size());
        assertEquals("第一个是 system", "system", OxPromptProfile.BLOCK_ORDER.get(0));
        assertEquals("最后一个是 user", "user", OxPromptProfile.BLOCK_ORDER.get(10));
    }

    @Test
    public void neverTruncateBlocksAreMarked() {
        // P3-3：永不截主系统提示与记忆核心。
        assertTrue("system 永不截", OxPromptProfile.NEVER_TRUNCATE.contains("system"));
        assertTrue("memory_core 永不截",
                OxPromptProfile.NEVER_TRUNCATE.contains("memory_core"));
        assertTrue("user 永不截", OxPromptProfile.NEVER_TRUNCATE.contains("user"));
    }

    @Test
    public void truncateOrderIsCorrect() {
        // P3-3：先截示例，再截后置世界信息。
        assertTrue("examples 先截",
                OxPromptProfile.TRUNCATE_FIRST.contains("examples"));
        assertTrue("post_world 第二个截",
                OxPromptProfile.TRUNCATE_SECOND.contains("post_world"));
    }

    // ── 2. 核心验收：导出 → 导入 → 一致 ──

    @Test
    public void exportImportRoundTrips() {
        // P3-1 核心验收。
        OxPromptProfile original = sample();
        String json = original.toJsonString();
        assertFalse("JSON 不该为空", json.isEmpty());

        OxPromptProfile back = OxPromptProfile.fromJsonString(json);
        assertNotNull("应能导入", back);
        assertTrue("内容应一致", original.contentEquals(back));
    }

    @Test
    public void roundTripPreservesAllFields() {
        OxPromptProfile original = sample();
        OxPromptProfile back = OxPromptProfile.fromJsonString(original.toJsonString());
        assertNotNull("应能导入", back);

        assertEquals("id 应一致", original.id, back.id);
        assertEquals("name 应一致", original.name, back.name);
        assertEquals("version 应一致", original.version, back.version);
        assertEquals("blocks 数应一致", original.blocks.size(), back.blocks.size());
        assertEquals("params 数应一致", original.params.size(), back.params.size());
        assertEquals("memoryBinding 应一致", original.memoryBinding, back.memoryBinding);
        assertEquals("toolBinding 应一致", original.toolBinding, back.toolBinding);
        assertEquals("guardBinding 应一致", original.guardBinding, back.guardBinding);
        assertEquals("injectionPosition 应一致",
                original.injectionPosition, back.injectionPosition);
        assertEquals("plugins 数应一致", original.plugins.size(), back.plugins.size());
    }

    @Test
    public void roundTripPreservesBlockContent() {
        OxPromptProfile original = sample();
        OxPromptProfile back = OxPromptProfile.fromJsonString(original.toJsonString());
        assertNotNull(back);
        for (String key : OxPromptProfile.BLOCK_ORDER) {
            assertEquals(key + " 内容应一致",
                    original.blockContent(key), back.blockContent(key));
        }
    }

    @Test
    public void roundTripPreservesParams() {
        OxPromptProfile original = sample();
        OxPromptProfile back = OxPromptProfile.fromJsonString(original.toJsonString());
        assertNotNull(back);
        assertEquals("temperature 应一致", "0.8", back.params.get("temperature"));
        assertEquals("top_p 应一致", "0.9", back.params.get("top_p"));
    }

    @Test
    public void roundTripPreservesPlugins() {
        OxPromptProfile original = sample();
        OxPromptProfile back = OxPromptProfile.fromJsonString(original.toJsonString());
        assertNotNull(back);
        assertEquals("应有 2 个插件", 2, back.plugins.size());
        assertTrue("应有 deai", back.plugins.contains("deai"));
        assertTrue("应有 defensive", back.plugins.contains("defensive"));
    }

    @Test
    public void roundTripIsStable() {
        // 导出两次应完全一致（顺序稳定）。
        OxPromptProfile p = sample();
        String a = p.toJsonString();
        String b = p.toJsonString();
        assertEquals("两次导出应一致", a, b);
    }

    @Test
    public void doubleRoundTripIsStable() {
        // 导出 → 导入 → 导出，两次 JSON 应一致。
        OxPromptProfile p = sample();
        String json1 = p.toJsonString();
        OxPromptProfile back = OxPromptProfile.fromJsonString(json1);
        assertNotNull(back);
        String json2 = back.toJsonString();
        assertEquals("二次导出应一致", json1, json2);
    }

    // ── 3. 块操作 ──

    @Test
    public void setBlockOverwrites() {
        OxPromptProfile p = new OxPromptProfile("t", "t");
        p.setBlock("system", "A");
        p.setBlock("system", "B");
        assertEquals("应覆盖", "B", p.blockContent("system"));
        assertEquals("应只有 1 个块", 1, p.blocks.size());
    }

    @Test
    public void blockContentReturnsEmptyForMissing() {
        OxPromptProfile p = new OxPromptProfile("t", "t");
        assertEquals("缺块应返回空串", "", p.blockContent("nonexistent"));
    }

    @Test
    public void orderedBlocksFollowFixedOrder() {
        OxPromptProfile p = new OxPromptProfile("t", "t");
        // 乱序插入
        p.setBlock("user", "U");
        p.setBlock("system", "S");
        p.setBlock("examples", "E");
        java.util.List<OxPromptProfile.Block> ordered = p.orderedBlocks();
        assertEquals("应有 3 个", 3, ordered.size());
        assertEquals("第一个应是 system", "system", ordered.get(0).key);
        assertEquals("第二个应是 examples", "examples", ordered.get(1).key);
        assertEquals("第三个应是 user", "user", ordered.get(2).key);
    }

    @Test
    public void disabledBlocksAreSkipped() {
        OxPromptProfile p = new OxPromptProfile("t", "t");
        p.setBlock("system", "S");
        p.setBlock("persona", "P");
        p.blocks.get("persona").enabled = false;
        java.util.List<OxPromptProfile.Block> ordered = p.orderedBlocks();
        assertEquals("应只 1 个", 1, ordered.size());
        assertEquals("应是 system", "system", ordered.get(0).key);
    }

    @Test
    public void missingBlocksAreReported() {
        OxPromptProfile p = new OxPromptProfile("t", "t");
        p.setBlock("system", "S");
        java.util.List<String> missing = p.missingBlocks();
        assertEquals("应缺 10 个", 10, missing.size());
        assertFalse("system 不该在缺失列表", missing.contains("system"));
        assertTrue("persona 应在缺失列表", missing.contains("persona"));
    }

    // ── 4. 校验 ──

    @Test
    public void validateRejectsEmptyId() {
        OxPromptProfile p = new OxPromptProfile();
        p.name = "n";
        String err = p.validate();
        assertNotNull("空 id 应报错", err);
        assertTrue("错误应提到 id", err.contains("id"));
    }

    @Test
    public void validateRejectsEmptyName() {
        OxPromptProfile p = new OxPromptProfile();
        p.id = "i";
        String err = p.validate();
        assertNotNull("空 name 应报错", err);
        assertTrue("错误应提到 name", err.contains("name"));
    }

    @Test
    public void validateRejectsBadInjectionPosition() {
        OxPromptProfile p = new OxPromptProfile("i", "n");
        p.injectionPosition = "bogus";
        String err = p.validate();
        assertNotNull("非法注入位置应报错", err);
        assertTrue("错误应提到 injectionPosition", err.contains("injectionPosition"));
    }

    @Test
    public void validateRejectsUnknownBlockKey() {
        OxPromptProfile p = new OxPromptProfile("i", "n");
        p.setBlock("nonexistent_block", "x");
        String err = p.validate();
        assertNotNull("未知块 key 应报错", err);
        assertTrue("错误应提到块 key", err.contains("块 key"));
    }

    @Test
    public void validateAcceptsValidProfile() {
        assertNull("完整 Profile 应通过", sample().validate());
    }

    @Test
    public void injectionPositionsAreValid() {
        assertTrue("before_system 合法",
                OxPromptProfile.isValidInjectionPosition(OxPromptProfile.INJECT_BEFORE_SYSTEM));
        assertTrue("after_system 合法",
                OxPromptProfile.isValidInjectionPosition(OxPromptProfile.INJECT_AFTER_SYSTEM));
        assertTrue("before_user 合法",
                OxPromptProfile.isValidInjectionPosition(OxPromptProfile.INJECT_BEFORE_USER));
        assertFalse("未知非法", OxPromptProfile.isValidInjectionPosition("bogus"));
        assertFalse("null 非法", OxPromptProfile.isValidInjectionPosition(null));
    }

    // ── 5. 导入容错 ──

    @Test
    public void fromJsonHandlesInvalid() {
        assertNull("null 返回 null", OxPromptProfile.fromJson(null));
        assertNull("空串返回 null", OxPromptProfile.fromJsonString(""));
        assertNull("非法 JSON 返回 null", OxPromptProfile.fromJsonString("not json"));
        assertNull("缺 id 返回 null",
                OxPromptProfile.fromJsonString("{\"name\":\"x\"}"));
    }

    @Test
    public void fromJsonDefaultsBadInjectionPosition() {
        OxPromptProfile p = OxPromptProfile.fromJsonString(
                "{\"id\":\"i\",\"name\":\"n\",\"injection_position\":\"bogus\"}");
        assertNotNull("应能导入", p);
        assertEquals("非法值应回默认", OxPromptProfile.INJECT_AFTER_SYSTEM,
                p.injectionPosition);
    }

    @Test
    public void fromJsonDefaultsVersionToOne() {
        OxPromptProfile p = OxPromptProfile.fromJsonString(
                "{\"id\":\"i\",\"name\":\"n\",\"version\":0}");
        assertNotNull("应能导入", p);
        assertEquals("version 应至少 1", 1, p.version);
    }

    // ── 6. 复制 ──

    @Test
    public void copyIsDeep() {
        OxPromptProfile original = sample();
        OxPromptProfile copy = original.copy();
        assertTrue("内容应一致", original.contentEquals(copy));

        // 改副本不该影响原件
        copy.setBlock("system", "改了");
        copy.params.put("temperature", "0.1");
        copy.plugins.add("extra");

        assertEquals("原件 system 不该变", "你是 {{char}}。",
                original.blockContent("system"));
        assertEquals("原件 temperature 不该变", "0.8", original.params.get("temperature"));
        assertEquals("原件插件数不该变", 2, original.plugins.size());
    }

    // ── 7. 红线：不写进仓库或 APK ──

    @Test
    public void profileDoesNotTouchAssetsOrSource() {
        // P3-1 红线：不得把用户自建 Profile 写进仓库或 APK 资源。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/prompt/OxPromptProfile.java");
        assertFalse("不该读 assets", src.contains("getAssets()"));
        assertFalse("不该写文件", src.contains("FileOutputStream"));
        assertFalse("不该写源码目录", src.contains("src/main"));
        assertFalse("不该有硬编码的默认 Profile",
                src.contains("DEFAULT_PROFILE_CONTENT"));
    }

    @Test
    public void profileIsPureDataStructure() {
        // 纯数据结构：不该有 IO、不该有 Android 依赖。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/prompt/OxPromptProfile.java");
        assertFalse("不该 import android", src.contains("import android."));
        assertFalse("不该 import java.io", src.contains("import java.io."));
    }

    // ── 8. JSON 结构 ──

    @Test
    public void jsonHasFormatVersion() {
        JSONObject o = sample().toJson();
        assertEquals("应有 format_version", OxPromptProfile.FORMAT_VERSION,
                o.optInt("format_version"));
    }

    @Test
    public void jsonBlocksAreOrdered() {
        JSONObject o = sample().toJson();
        org.json.JSONArray arr = o.optJSONArray("blocks");
        assertNotNull("应有 blocks", arr);
        assertEquals("应有 11 个", 11, arr.length());
        assertEquals("第一个应是 system", "system",
                arr.optJSONObject(0).optString("key"));
        assertEquals("最后一个是 user", "user",
                arr.optJSONObject(10).optString("key"));
    }

    @Test
    public void jsonParamsAreObject() {
        JSONObject o = sample().toJson();
        JSONObject params = o.optJSONObject("params");
        assertNotNull("params 应是对象", params);
        assertEquals("temperature 应正确", "0.8", params.optString("temperature"));
    }

    // ── 辅助 ──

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
