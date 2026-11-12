package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Calendar;
import java.util.Collections;

/**
 * v5 M6（M6.1–M6.8 / Q9=A / Q10=A / D07 / D08）安全门、Skill 校验、信件闭环、邮件审批哈希与自动唤醒回归测试。
 */
public class OxV5M6SecurityWakeRegressionTest {

    @Rule
    public TemporaryFolder tmp = new TemporaryFolder();

    @Before
    public void setUp() throws Exception {
        OxLetterBox.setTestCardsDir(tmp.newFolder("oxcards"));
        OxEmailApprovalGate.clearApprovalsForTest();
        OxAutoWakePolicy.resetAllForTest();
        OxMode.setAutoWakeEnabled(false);
        OxMode.setAutoWakeQuietStart(23);
        OxMode.setAutoWakeQuietEnd(8);
        OxMode.setAutoWakeDailyCap(5);
        OxMode.setAutoWakeMinIntervalHours(2);
        OxMode.setAutoWakeUnansweredLimit(3);
        OxMode.setAutoWakeAllowDrafts(true);
        OxMode.setAutoWakeAllowChatMessage(true);
        OxMode.setAutoWakeState("ox", "", 0);
    }

    @After
    public void tearDown() {
        OxLetterBox.setTestCardsDir(null);
        OxEmailApprovalGate.clearApprovalsForTest();
        OxAutoWakePolicy.resetAllForTest();
        OxMode.setAutoWakeEnabled(false);
        OxMode.setAutoWakeState("ox", "", 0);
    }

    @Test
    public void codeLayerSecurityGateBlocksUnattendedCrossAppEvenWhenPolicyAuto() throws Exception {
        OxAgent agent = new OxAgent();
        agent.id = "ox";
        // 故意模拟用户此前把所有高危工具设成了 auto
        agent.toolsPolicy.put("ui_tap", OxTool.POLICY_AUTO);
        agent.toolsPolicy.put("app_open", OxTool.POLICY_AUTO);
        agent.toolsPolicy.put("shell", OxTool.POLICY_AUTO);
        agent.toolsPolicy.put("email_send_external", OxTool.POLICY_AUTO);

        for (String forbidden : new String[]{
                "ui_tap", "ui_dump", "ui_input_text", "ui_screenshot",
                "app_open", "shell", "email_send_external", "write_file", "delete_file"}) {
            OxToolResult blocked = OxToolSecurityGate.checkBeforeExecute(
                    forbidden, new JSONObject(), agent, true);
            assertNotNull(forbidden + " 在后台 unattended 下必须被执行层硬拦截", blocked);
            assertTrue(blocked.failed());
        }

        // 受控只读工具 weather_get 在后台允许
        assertNull(OxToolSecurityGate.checkBeforeExecute(
                "weather_get", new JSONObject(), agent, true));

        // 故意注入越界路径 ../ 与空字节，即使在前台也必须被安全门拒绝
        OxToolResult traversal = OxToolSecurityGate.checkBeforeExecute(
                "read_file", new JSONObject().put("path", "../../shared_prefs/orioneko_config.xml"),
                agent, false);
        assertNotNull(traversal);
        assertTrue(traversal.failed());

        OxToolResult nulInject = OxToolSecurityGate.checkBeforeExecute(
                "read_file", new JSONObject().put("path", "notes.md\0.png"),
                agent, false);
        assertNotNull(nulInject);
        assertTrue(nulInject.failed());
    }

    @Test
    public void externalEmailApprovalRequiresExactDigestAndSingleUseAndBlocksHeaderInjection() {
        assertNotNull("空收件人应拒绝", OxEmailApprovalGate.validateDraft("", "Sub", "Body"));
        assertNotNull("CRLF 邮件头注入应拒绝",
                OxEmailApprovalGate.validateDraft("a@b.com\r\nBcc:evil@x.com", "Sub", "Body"));
        assertNotNull("主题 CRLF 注入应拒绝",
                OxEmailApprovalGate.validateDraft("user@example.com", "Hi\nBcc:x@y.com", "Body"));
        assertNull("合法草稿应通过校验",
                OxEmailApprovalGate.validateDraft("user@example.com", "周报", "这是正文"));

        String digest = OxEmailApprovalGate.computeDigest(
                "user@example.com", "周报", "原始审批正文", Collections.singletonList("a.pdf"));
        OxEmailApprovalGate.recordApproval(digest);

        // 审批后模型若篡改正文一字或改收件人，摘要失配必须拒绝（M6.3：审批后内容变化需重审）
        assertFalse("篡改正文后不得通过消费校验",
                OxEmailApprovalGate.consumeApproval(
                        "user@example.com", "周报", "被篡改的正文", Collections.singletonList("a.pdf")));

        // 原始未改动内容首次核销通过
        assertTrue(OxEmailApprovalGate.consumeApproval(
                "user@example.com", "周报", "原始审批正文", Collections.singletonList("a.pdf")));

        // 重试再次调用同一摘要必须失败（单次核销，防止重试导致重复外发）
        assertFalse("同一审批不可重复消费外发",
                OxEmailApprovalGate.consumeApproval(
                        "user@example.com", "周报", "原始审批正文", Collections.singletonList("a.pdf")));
    }

    @Test
    public void letterBoxDraftScheduledDeliveryAndAgentReplyLoop() throws Exception {
        String draftId = OxLetterBox.createDraft("周末计划", "想去海边散步", true);
        assertFalse(draftId.isEmpty());
        assertEquals(1, OxLetterBox.countByStatus(OxLetterBox.STATUS_DRAFT));

        // 模拟一封已到期的 queued 信件，验证 promoteDueQueuedLetters 原子送达为 sent
        File lf = new File(tmp.getRoot(), "oxcards/letter.json");
        JSONArray arr = new JSONArray(new String(java.nio.file.Files.readAllBytes(lf.toPath()), StandardCharsets.UTF_8));
        assertTrue("后台自动草稿标题应显著标注", arr.getJSONObject(0).getString("t").startsWith("[自动草稿]"));

        long past = System.currentTimeMillis() - 60_000L;
        arr.put(new JSONObject()
                .put("id", "ltr_due_1")
                .put("t", "定时信件")
                .put("s", "准点送达")
                .put("st", OxLetterBox.STATUS_QUEUED)
                .put("at", past));
        try (FileOutputStream fos = new FileOutputStream(lf)) {
            fos.write(arr.toString().getBytes(StandardCharsets.UTF_8));
        }

        assertEquals(1, OxLetterBox.promoteDueQueuedLetters(System.currentTimeMillis()));
        assertEquals(1, OxLetterBox.countByStatus(OxLetterBox.STATUS_SENT));

        // Agent 回信真实写入收件箱（received）
        String rxId = OxLetterBox.appendReceivedReply("Ox 助手", "周末计划", "祝你旅途愉快！");
        assertFalse(rxId.isEmpty());
        assertEquals(1, OxLetterBox.countByStatus(OxLetterBox.STATUS_RECEIVED));
    }

    @Test
    public void autoWakeDefaultOffQuietHoursFrequencyCapAndUserReplyReset() {
        Calendar cal = Calendar.getInstance();
        cal.set(2026, Calendar.NOVEMBER, 12, 10, 0, 0);
        cal.set(Calendar.MILLISECOND, 0);
        long t10am = cal.getTimeInMillis();

        // 1. 默认总开关关闭：后台唤醒必须拒绝，但用户在页面手动点「立即运行一次」允许
        assertFalse(OxMode.isAutoWakeEnabled());
        assertFalse(OxAutoWakePolicy.evaluate("ox", t10am, false).allowed);
        assertTrue(OxAutoWakePolicy.evaluate("ox", t10am, true).allowed);

        // 2. 开启总开关后：夜间 23:30 与 03:00 处于 23:00-08:00 安静时段必须拒绝
        OxMode.setAutoWakeEnabled(true);
        cal.set(Calendar.HOUR_OF_DAY, 23);
        cal.set(Calendar.MINUTE, 30);
        assertFalse("23:30 属于免打扰时段应拒绝",
                OxAutoWakePolicy.evaluate("ox", cal.getTimeInMillis(), false).allowed);

        // 3. 10:00 允许发送第 1 次；10:30 因未满 2 小时最小间隔被拒绝
        assertTrue(OxAutoWakePolicy.evaluate("ox", t10am, false).allowed);
        OxAutoWakePolicy.recordAutoWakeSent("ox", t10am);
        assertFalse("未满 2 小时最小间隔应拒绝",
                OxAutoWakePolicy.evaluate("ox", t10am + 30 * 60_000L, false).allowed);

        // 4. 连续 3 次未获用户回复后自动暂停；用户回一条消息后立即恢复
        OxAutoWakePolicy.recordAutoWakeSent("ox", t10am + 3 * 3600_000L);
        OxAutoWakePolicy.recordAutoWakeSent("ox", t10am + 6 * 3600_000L);
        OxRhythm.Decision paused = OxAutoWakePolicy.evaluate("ox", t10am + 9 * 3600_000L, false);
        assertFalse("连续 3 次未回必须自动暂停", paused.allowed);

        OxAutoWakePolicy.onUserReplied("ox");
        assertTrue("用户回复后应解除暂停（当日已发 3 < 5）",
                OxAutoWakePolicy.evaluate("ox", t10am + 9 * 3600_000L, false).allowed);
    }

    @Test
    public void skillValidationRejectsBadSchemaAndNullBytesAndPathTraversal() {
        OxSkillStore.Validation ok = OxSkillStore.validateSkillBytes(
                "---\nname: weather-helper\ndescription: Read weather\n---\n# Body\n".getBytes(StandardCharsets.UTF_8));
        assertTrue(ok.valid);
        assertFalse(ok.overRecommendedLines);

        OxSkillStore.Validation badVer = OxSkillStore.validateSkillBytes(
                "---\nname: future\nschema: 2.0\n---\n# Body\n".getBytes(StandardCharsets.UTF_8));
        assertFalse("不支持的主版本应明确失败", badVer.valid);

        OxSkillStore.Validation bin = OxSkillStore.validateSkillBytes(new byte[]{'#', ' ', 0, 'x'});
        assertFalse("含空字节二进制内容应拒绝", bin.valid);

        assertTrue("references 路径越界必须被拒绝",
                OxSkillStore.readReference("any", "../../secret.txt").startsWith("error:"));
    }
}
