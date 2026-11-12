package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;
import org.telegram.ox.memory.OxMemoryLayers;
import org.telegram.ox.memory.OxPromotedStore;

import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.List;

/**
 * v5 记忆与人设专项回归测试（R01 / D04 / D05 / M5.1–M5.3 / Q8=A+简版测评问卷）。
 */
public class OxV5MemoryPersonaRegressionTest {

    @Rule
    public TemporaryFolder tmp = new TemporaryFolder();

    @Before
    public void setUp() throws Exception {
        File agentsDir = tmp.newFolder("oxagents");
        OxAgentStore.setTestRoot(agentsDir);
        OxMemoryStore.resetMigrationCacheForTest();
    }

    @After
    public void tearDown() {
        OxAgentStore.setTestRoot(null);
        OxMemoryStore.resetMigrationCacheForTest();
    }

    @Test
    public void legacyMemoryTxtMigratesWithoutDuplicationAndEliminatesFork() throws Exception {
        String agentId = "ox";
        File dir = new File(OxAgentStore.root(), agentId);
        dir.mkdirs();
        File legacyTxt = new File(dir, "memory.txt");
        String raw = "2026-11-11 20:30  示例设备采用深色主题\n2026-11-11 20:35  示例文档采用 UTF-8 编码\n";
        try (FileOutputStream fos = new FileOutputStream(legacyTxt)) {
            fos.write(raw.getBytes(StandardCharsets.UTF_8));
        }

        List<OxMemoryOntology.Entry> notes = OxMemoryLayers.listActiveNotes(agentId);
        assertEquals("旧 memory.txt 两行应无损并入 memory.md", 2, notes.size());
        assertFalse("旧 memory.txt 应重命名归档不再残留分叉", legacyTxt.exists());
        assertTrue("应生成 memory.txt.migrated 备份", new File(dir, "memory.txt.migrated").isFile());

        // 再次触发迁移不应产生重复项
        OxMemoryStore.resetMigrationCacheForTest();
        assertEquals(2, OxMemoryLayers.listActiveNotes(agentId).size());
    }

    @Test
    public void l2EditHistoryRollbackAndL3PromotionBudgetAndL0Invalidation() throws Exception {
        String agentId = "ox";

        // 1. 新增带 L0 来源 turnId 的 L2 记忆并晋级到 L3
        String id1 = OxMemoryLayers.addNoteWithBarrier(
                agentId, "首选 JDK 17 构建 Android 工程", "CURRENT", "tool:remember", "turn_1001", true);
        assertFalse("持久化成功后应返回非空 ID", id1.isEmpty());
        assertEquals(1, OxMemoryLayers.listPromotedL3(agentId).size());
        assertTrue(OxMemoryLayers.buildL3PromptBlock(agentId).contains("首选 JDK 17"));
        assertTrue("core.md 应同步 PROMOTED_L3 节",
                OxMemoryOntology.readSection(agentId, "PROMOTED_L3").contains("首选 JDK 17"));

        // 2. 编辑记忆：版本号升至 v2，保留 v1 历史，且可回滚到 v1
        assertTrue(OxMemoryLayers.editNoteWithBarrier(
                agentId, id1, "首选 Temurin JDK 17 构建 Android 工程", "CURRENT"));
        OxMemoryOntology.Entry edited = OxMemoryLayers.listPromotedL3(agentId).get(0);
        assertEquals(2, edited.version);
        assertEquals(1, edited.history.length());
        assertEquals("首选 Temurin JDK 17 构建 Android 工程", edited.content);

        assertTrue("应支持回滚到 v1", OxMemoryLayers.rollbackNoteWithBarrier(agentId, id1, 1));
        OxMemoryOntology.Entry rolled = OxMemoryLayers.listPromotedL3(agentId).get(0);
        assertEquals("首选 JDK 17 构建 Android 工程", rolled.content);
        assertEquals(3, rolled.version);

        // 3. R01：当 L0 原始对话 turn_1001 被用户删除，派生条目置 sourceDeleted=true 且暂停自动注入 L3，但不丢失正文
        assertEquals(1, OxMemoryLayers.onL0Deleted(agentId, "turn_1001"));
        OxMemoryOntology.Entry invalidated = OxMemoryLayers.listPromotedL3(agentId).get(0);
        assertTrue(invalidated.sourceDeleted);
        assertEquals("已删原始来源的条目暂停自动注入 L3", "", OxMemoryLayers.buildL3PromptBlock(agentId));

        // 用户人工编辑核实后恢复有效注入
        assertTrue(OxMemoryLayers.editNoteWithBarrier(
                agentId, id1, "已人工核实：使用 JDK 17 构建", "CURRENT"));
        assertFalse(OxMemoryLayers.listPromotedL3(agentId).get(0).sourceDeleted);
        assertTrue(OxMemoryLayers.buildL3PromptBlock(agentId).contains("已人工核实"));

        // 4. L3 20 条上限预算校验：塞入 22 条晋级项，L3 保持 <=20 条，被挤出的退回 L2 而不丢失
        for (int i = 0; i < 22; i++) {
            String nid = OxMemoryLayers.addNoteWithBarrier(
                    agentId, "偏好条目 #" + i, "ABOUT_USER", "user:manual", "", true);
            assertFalse(nid.isEmpty());
        }
        assertEquals("L3 常驻最多保留 20 条", OxPromotedStore.MAX_ENTRIES,
                OxMemoryLayers.listPromotedL3(agentId).size());
        assertEquals("总有效记忆应保留全部 23 条（3 条自动退回 L2，不删数据）",
                23, OxMemoryLayers.countActiveNotes(agentId));
    }

    @Test
    public void persistenceBarrierRejectsBadInputsAndUnwritableTarget() throws Exception {
        // 故意注入空内容 / 空 agentId
        assertEquals("", OxMemoryLayers.addNoteWithBarrier("", "valid", "ABOUT_USER", "user", "", false));
        assertEquals("", OxMemoryLayers.addNoteWithBarrier("ox", "   ", "ABOUT_USER", "user", "", false));
        assertFalse(OxMemoryLayers.editNoteWithBarrier("ox", "nonexistent", "text", "ABOUT_USER"));

        // 故意制造不可写故障（把 memory.md 建成非空子目录导致原子替换失败），验证返回失败而非假成功
        File agentDir = new File(OxAgentStore.root(), "broken_agent");
        File blockedMd = new File(agentDir, "memory.md");
        File child = new File(blockedMd, "lock");
        assertTrue(child.mkdirs());
        Files.write(new File(child, "keep").toPath(), "x".getBytes(StandardCharsets.UTF_8));

        String failedId = OxMemoryLayers.addNoteWithBarrier(
                "broken_agent", "这条写不进目录", "ABOUT_USER", "user:manual", "", false);
        assertEquals("磁盘原子替换失败时必须返回空串拒绝伪成功", "", failedId);
    }

    @Test
    public void briefPersonaQuizDeterministicAndPreservesOtherModules() throws Exception {
        assertEquals("简版测评应有 12 题", 12, OxPersonaQuiz.QUESTIONS.size());

        // 全 0 默认倾向 -> INFJ（确定性）
        OxPersonaQuiz.Result neutral = OxPersonaQuiz.evaluate(new int[12]);
        assertEquals("INFJ", neutral.mbtiType);
        assertTrue(neutral.rationale.contains("INFJ"));

        // 外向(+2,+2)=E, 实感(-2,-2)=S, 逻辑(-2,-2)=T, 灵活(+2,+2)=P -> ESTP；开放性(+2)、尽责性(+2) 突出
        int[] custom = new int[]{2, 2, -2, -2, -2, -2, 2, 2, 2, 2, -1, 0};
        OxPersonaQuiz.Result estp = OxPersonaQuiz.evaluate(custom);
        assertEquals("ESTP", estp.mbtiType);
        assertTrue(estp.prominentBigFive.contains("openness"));
        assertTrue(estp.prominentBigFive.contains("conscientiousness"));
        assertTrue(estp.prominentBigFive.contains("extraversion"));
        assertFalse(estp.prominentBigFive.contains("agreeableness"));

        // 故意注入越界脏分值（-999 / +999），验证安全夹取不崩
        OxPersonaQuiz.Result clamped = OxPersonaQuiz.evaluate(new int[]{-999, 999});
        assertNotNull(clamped.mbtiType);
        assertEquals(4, clamped.mbtiType.length());

        // 应用到已有包含说话风格（terse）的 persona JSON：只更新 mbti 与 bigfive，保留 style，不碰 AGENTS.md
        JSONObject existing = org.telegram.ox.ui.settings.OxPersonaSettingsPage
                .toggleSlot(null, OxPersonaModule.STYLE, "terse", true);
        JSONObject merged = estp.applyToPersona(existing);
        assertEquals("ESTP", OxPersonaModule.enabledOf(merged, OxPersonaModule.MBTI).get(0));
        assertTrue(OxPersonaModule.enabledOf(merged, OxPersonaModule.STYLE).contains("terse"));

        String composed = OxPersonaModule.compose("# 原始设定", merged);
        assertTrue(composed.startsWith("# 原始设定\n\n"));
        assertTrue(composed.contains("ESTP"));
        assertTrue(composed.contains("简洁"));
    }
}
