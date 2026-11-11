package org.telegram.ox.memory.dreaming;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * P5-4：Dreaming 产物安全。
 *
 * <p>验收：单测覆盖「覆盖前保留旧版本」。
 */
public class OxNoteVersionStoreTest {

    private static final long NOW = 1794355200000L;

    private OxNoteVersionStore.ExistingNote existing(String publicId, String text,
                                                     String origin, double conf,
                                                     boolean userEdited) {
        return new OxNoteVersionStore.ExistingNote(publicId, text, origin, conf, userEdited);
    }

    // ══════════ 1. 不无声覆盖用户手写 note ══════════

    @Test
    public void neverOverwritesUserWrittenNote() {
        // P5-4 核心：不无声覆盖用户手写 note。
        OxNoteVersionStore.ExistingNote userNote = existing(
                "p1", "用户手写的内容", OxNoteVersionStore.ORIGIN_USER, 0.9, false);
        OxNoteVersionStore.OverwriteDecision d =
                OxNoteVersionStore.decideOverwrite(userNote, 0.95);

        assertFalse("不该覆盖用户手写", d.canOverwrite);
        assertTrue("应保留旧版本", d.keepOldVersion);
        assertEquals("产物应进待确认", OxNoteVersionStore.STATUS_PENDING, d.productStatus);
        assertTrue("说明应提到用户手写", d.reason.contains("用户手写"));
    }

    @Test
    public void neverOverwritesUserEditedNote() {
        // 即使 origin 是 dreaming，用户编辑过也不覆盖。
        OxNoteVersionStore.ExistingNote edited = existing(
                "p1", "用户改过的内容", OxNoteVersionStore.ORIGIN_DREAMING, 0.9, true);
        OxNoteVersionStore.OverwriteDecision d =
                OxNoteVersionStore.decideOverwrite(edited, 0.95);
        assertFalse("用户编辑过不该覆盖", d.canOverwrite);
    }

    @Test
    public void isUserWrittenDetectsBoth() {
        assertTrue("origin=user 应算手写",
                existing("p", "t", OxNoteVersionStore.ORIGIN_USER, 0.9, false)
                        .isUserWritten());
        assertTrue("userEdited=true 应算手写",
                existing("p", "t", OxNoteVersionStore.ORIGIN_DREAMING, 0.9, true)
                        .isUserWritten());
        assertFalse("机器写且没编辑过不算",
                existing("p", "t", OxNoteVersionStore.ORIGIN_DREAMING, 0.9, false)
                        .isUserWritten());
    }

    // ══════════ 2. 覆盖前保留旧版本 ══════════

    @Test
    public void keepsOldVersionWhenOverwriting() {
        // P5-4 核心验收：覆盖前保留旧版本。
        OxNoteVersionStore.ExistingNote machineNote = existing(
                "p1", "机器写的旧内容", OxNoteVersionStore.ORIGIN_DREAMING, 0.5, false);
        OxNoteVersionStore.OverwriteDecision d =
                OxNoteVersionStore.decideOverwrite(machineNote, 0.8);

        assertTrue("应能覆盖", d.canOverwrite);
        assertTrue("必须保留旧版本", d.keepOldVersion);
    }

    @Test
    public void alwaysKeepsOldVersionRegardlessOfConfidence() {
        // 无论置信度高低，都要保留旧版本。
        OxNoteVersionStore.ExistingNote note = existing(
                "p1", "旧", OxNoteVersionStore.ORIGIN_DREAMING, 0.5, false);

        assertTrue("高置信也要留旧版本",
                OxNoteVersionStore.decideOverwrite(note, 0.95).keepOldVersion);
        assertTrue("低置信也要留旧版本",
                OxNoteVersionStore.decideOverwrite(note, 0.1).keepOldVersion);
        assertTrue("中置信也要留旧版本",
                OxNoteVersionStore.decideOverwrite(note, 0.5).keepOldVersion);
    }

    @Test
    public void highConfidenceProductIsConfirmed() {
        OxNoteVersionStore.ExistingNote note = existing(
                "p1", "旧", OxNoteVersionStore.ORIGIN_DREAMING, 0.5, false);
        OxNoteVersionStore.OverwriteDecision d =
                OxNoteVersionStore.decideOverwrite(note, 0.8);
        assertEquals("高置信应直接确认", OxNoteVersionStore.STATUS_CONFIRMED, d.productStatus);
    }

    @Test
    public void lowConfidenceProductIsPending() {
        OxNoteVersionStore.ExistingNote note = existing(
                "p1", "旧", OxNoteVersionStore.ORIGIN_DREAMING, 0.5, false);
        OxNoteVersionStore.OverwriteDecision d =
                OxNoteVersionStore.decideOverwrite(note, 0.3);
        assertEquals("低置信应进待确认", OxNoteVersionStore.STATUS_PENDING, d.productStatus);
    }

    @Test
    public void confidenceCapIs06() {
        assertEquals("置信度上限应是 0.6", 0.6,
                OxNoteVersionStore.MACHINE_CONFIDENCE_CAP, 1e-6);

        OxNoteVersionStore.ExistingNote note = existing(
                "p1", "旧", OxNoteVersionStore.ORIGIN_DREAMING, 0.5, false);
        assertEquals("0.6 应确认", OxNoteVersionStore.STATUS_CONFIRMED,
                OxNoteVersionStore.decideOverwrite(note, 0.6).productStatus);
        assertEquals("0.59 应待确认", OxNoteVersionStore.STATUS_PENDING,
                OxNoteVersionStore.decideOverwrite(note, 0.59).productStatus);
    }

    // ══════════ 3. 版本历史与回滚 ══════════

    @Test
    public void historyTracksVersions() {
        OxNoteVersionStore.History h = new OxNoteVersionStore.History("p1");
        h.add("第一版", "user", OxNoteVersionStore.ORIGIN_USER, NOW);
        h.add("第二版", "dreaming", OxNoteVersionStore.ORIGIN_DREAMING, NOW + 1000);
        h.add("第三版", "dreaming", OxNoteVersionStore.ORIGIN_DREAMING, NOW + 2000);

        assertEquals("应有 3 版", 3, h.size());
        assertEquals("最新应是第三版", "第三版", h.latest().text);
        assertEquals("最新版本号应是 3", 3, h.latest().version);
    }

    @Test
    public void rollbackToOldVersion() {
        // P5-4：可回滚。
        OxNoteVersionStore.History h = new OxNoteVersionStore.History("p1");
        h.add("用户手写", "user", OxNoteVersionStore.ORIGIN_USER, NOW);
        h.add("机器覆盖", "dreaming", OxNoteVersionStore.ORIGIN_DREAMING, NOW + 1000);

        OxNoteVersionStore.Version v1 = h.rollbackTo(1);
        assertNotNull("应能回滚到第 1 版", v1);
        assertEquals("第 1 版应是用户手写", "用户手写", v1.text);
        assertEquals("来源应是 user", OxNoteVersionStore.ORIGIN_USER, v1.origin);
    }

    @Test
    public void rollbackToInvalidVersionReturnsNull() {
        OxNoteVersionStore.History h = new OxNoteVersionStore.History("p1");
        h.add("只有一版", "user", OxNoteVersionStore.ORIGIN_USER, NOW);
        assertNull("第 2 版不存在", h.rollbackTo(2));
        assertNull("第 0 版不存在", h.rollbackTo(0));
    }

    @Test
    public void historyIsReadOnly() {
        OxNoteVersionStore.History h = new OxNoteVersionStore.History("p1");
        h.add("一版", "user", OxNoteVersionStore.ORIGIN_USER, NOW);
        List<OxNoteVersionStore.Version> all = h.all();
        try {
            all.add(new OxNoteVersionStore.Version(9, "x", "", "", 0));
            assertTrue("应不可改", false);
        } catch (UnsupportedOperationException expected) {
            // 预期
        }
    }

    @Test
    public void versionSerializesToJson() {
        OxNoteVersionStore.Version v = new OxNoteVersionStore.Version(
                2, "内容", "prov", OxNoteVersionStore.ORIGIN_DREAMING, NOW);
        org.json.JSONObject o = v.toJson();
        assertEquals("version 应正确", 2, o.optInt("version"));
        assertEquals("text 应正确", "内容", o.optString("text"));
        assertEquals("origin 应正确", "dreaming", o.optString("origin"));
    }

    @Test
    public void versionRoundTrips() {
        OxNoteVersionStore.Version v = new OxNoteVersionStore.Version(
                3, "内容", "prov", OxNoteVersionStore.ORIGIN_USER, NOW);
        OxNoteVersionStore.Version back = OxNoteVersionStore.Version.fromJson(v.toJson());
        assertNotNull("应能导入", back);
        assertEquals("version 应一致", 3, back.version);
        assertEquals("text 应一致", "内容", back.text);
    }

    // ══════════ 4. 来源原文 ══════════

    @Test
    public void sourceRefCarriesOriginalText() {
        // P5-4：用户能看到来源原文。
        OxNoteVersionStore.SourceRef s = new OxNoteVersionStore.SourceRef(
                "ox_turns", 42, "原始对话内容");
        assertEquals("表名应正确", "ox_turns", s.table);
        assertEquals("id 应正确", 42L, s.id);
        assertEquals("原文应正确", "原始对话内容", s.text);
    }

    @Test
    public void sourceRefTruncatesLongText() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 1000; i++) sb.append("字");
        OxNoteVersionStore.SourceRef s = new OxNoteVersionStore.SourceRef(
                "ox_turns", 1, sb.toString());
        assertTrue("应截断到 500 字 + 省略号", s.text.length() <= 510);
        assertTrue("应有省略号", s.text.contains("…"));
    }

    @Test
    public void sourceRefSerializesToJson() {
        OxNoteVersionStore.SourceRef s = new OxNoteVersionStore.SourceRef(
                "ox_memory_notes", 7, "原文");
        org.json.JSONObject o = s.toJson();
        assertEquals("table 应正确", "ox_memory_notes", o.optString("table"));
        assertEquals("id 应正确", 7L, o.optLong("id"));
    }

    // ══════════ 5. 用户能查看 / 修改 / 删除 ══════════

    @Test
    public void userCanViewEditDeleteL2AndL3() {
        // P5-4：用户能查看 / 修改 / 删除任意 L2/L3。
        for (String layer : new String[]{"L2", "L3"}) {
            for (String action : OxNoteVersionStore.UserAction.all()) {
                assertTrue(layer + " 应允许 " + action,
                        OxNoteVersionStore.canUserAct(action, layer));
            }
        }
    }

    @Test
    public void userActionRejectsUnknown() {
        assertFalse("未知动作应拒绝",
                OxNoteVersionStore.canUserAct("bogus", "L2"));
        assertFalse("null 动作应拒绝",
                OxNoteVersionStore.canUserAct(null, "L2"));
    }

    @Test
    public void userActionRejectsOtherLayers() {
        assertFalse("L0 不该允许",
                OxNoteVersionStore.canUserAct("edit", "L0"));
        assertFalse("L1 不该允许",
                OxNoteVersionStore.canUserAct("edit", "L1"));
    }

    @Test
    public void threeUserActionsAreDefined() {
        assertEquals("应有 3 个动作", 3, OxNoteVersionStore.UserAction.all().size());
        assertTrue("应含 view", OxNoteVersionStore.UserAction.all().contains("view"));
        assertTrue("应含 edit", OxNoteVersionStore.UserAction.all().contains("edit"));
        assertTrue("应含 delete", OxNoteVersionStore.UserAction.all().contains("delete"));
    }

    // ══════════ 6. 待确认队列 ══════════

    @Test
    public void pendingProductCarriesSources() {
        List<OxNoteVersionStore.SourceRef> sources = Arrays.asList(
                new OxNoteVersionStore.SourceRef("ox_turns", 1, "原文1"),
                new OxNoteVersionStore.SourceRef("ox_turns", 2, "原文2"));
        OxNoteVersionStore.PendingProduct p = OxNoteVersionStore.toPending(
                "p1", "产物内容", "prov", 0.5, sources, NOW);

        assertEquals("应有 2 个来源", 2, p.sources.size());
        assertEquals("置信度应正确", 0.5, p.confidence, 1e-6);
    }

    @Test
    public void pendingQueueAddAndConfirm() {
        OxNoteVersionStore.PendingQueue q = OxNoteVersionStore.newQueue();
        q.add(OxNoteVersionStore.toPending("p1", "内容", "", 0.5,
                new ArrayList<>(), NOW));
        assertEquals("应有 1 条", 1, q.size());

        assertTrue("应能确认", q.confirm("p1"));
        assertEquals("确认后应清空", 0, q.size());
    }

    @Test
    public void pendingQueueReject() {
        OxNoteVersionStore.PendingQueue q = OxNoteVersionStore.newQueue();
        q.add(OxNoteVersionStore.toPending("p1", "内容", "", 0.5,
                new ArrayList<>(), NOW));
        assertTrue("应能拒绝", q.reject("p1"));
        assertEquals("拒绝后应清空", 0, q.size());
    }

    @Test
    public void pendingQueueFind() {
        OxNoteVersionStore.PendingQueue q = OxNoteVersionStore.newQueue();
        q.add(OxNoteVersionStore.toPending("p1", "内容", "", 0.5,
                new ArrayList<>(), NOW));
        assertNotNull("应能找到", q.find("p1"));
        assertNull("找不到应返回 null", q.find("nonexistent"));
    }

    @Test
    public void pendingProductSerializesToJson() {
        List<OxNoteVersionStore.SourceRef> sources = Arrays.asList(
                new OxNoteVersionStore.SourceRef("ox_turns", 1, "原文"));
        OxNoteVersionStore.PendingProduct p = OxNoteVersionStore.toPending(
                "p1", "内容", "prov", 0.5, sources, NOW);
        org.json.JSONObject o = p.toJson();
        assertEquals("publicId 应正确", "p1", o.optString("public_id"));
        assertEquals("应有 1 个来源", 1, o.optJSONArray("sources").length());
    }

    // ══════════ 7. 状态常量 ══════════

    @Test
    public void statusesAreDefined() {
        assertEquals("pending", OxNoteVersionStore.STATUS_PENDING);
        assertEquals("confirmed", OxNoteVersionStore.STATUS_CONFIRMED);
        assertEquals("rejected", OxNoteVersionStore.STATUS_REJECTED);
    }

    @Test
    public void originsAreDefined() {
        assertEquals("user", OxNoteVersionStore.ORIGIN_USER);
        assertEquals("dreaming", OxNoteVersionStore.ORIGIN_DREAMING);
    }

    @Test
    public void decisionToStringIsReadable() {
        OxNoteVersionStore.ExistingNote note = existing(
                "p1", "旧", OxNoteVersionStore.ORIGIN_DREAMING, 0.5, false);
        String s = OxNoteVersionStore.decideOverwrite(note, 0.8).toString();
        assertTrue("应含 OVERWRITE", s.contains("OVERWRITE"));
        assertTrue("应含 KEEP_OLD", s.contains("KEEP_OLD"));
        assertTrue("应含 status", s.contains("status="));
    }

    // ══════════ 8. 源码级 ══════════

    @Test
    public void storeIsInDreamingPackage() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/dreaming/OxNoteVersionStore.java");
        assertTrue("应在 dreaming 包",
                src.startsWith("package org.telegram.ox.memory.dreaming;"));
    }

    @Test
    public void storeIsPureLogic() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/dreaming/OxNoteVersionStore.java");
        assertFalse("不该碰数据库", src.contains("SQLiteDatabase"));
        assertFalse("不该 import java.io", src.contains("import java.io."));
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
