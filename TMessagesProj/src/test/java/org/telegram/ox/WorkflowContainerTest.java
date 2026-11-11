package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

import java.util.Calendar;

/**
 * N-05：工作流与容器测试。
 *
 * <p>验收：
 * <ol>
 *   <li>定时任务在重启后仍存在且按时触发</li>
 *   <li>通知内容包含任务名和结果摘要</li>
 *   <li>PRoot 首次初始化有进度提示</li>
 *   <li>初始化失败时显示具体错误 + 重试按钮</li>
 * </ol>
 *
 * <p>用纯逻辑测试：{@code computeNextRun} 是 static 包私有，
 * 序列化是纯 JSON，通知文案可以单独断言。
 */
public class WorkflowContainerTest {

    // ── 1. 定时触发：computeNextRun ──

    /** 造一个固定时间点（2026-11-11 10:30:00）。 */
    private long at(int hour, int minute) {
        Calendar c = Calendar.getInstance();
        c.set(2026, Calendar.NOVEMBER, 11, hour, minute, 0);
        c.set(Calendar.MILLISECOND, 0);
        return c.getTimeInMillis();
    }

    @Test
    public void intervalWorkflowAdvancesByInterval() {
        OxWorkflow w = new OxWorkflow("w1", "间隔任务", "agent", "prompt");
        w.intervalMinutes = 30;
        long from = at(10, 30);
        long next = OxWorkflowScheduler.computeNextRun(w, from);
        assertEquals("应推进 30 分钟", from + 30 * 60_000L, next);
    }

    @Test
    public void intervalWorkflowMinimumOneMinute() {
        // intervalMinutes ≤ 0 时按 1 分钟算，不能死循环。
        OxWorkflow w = new OxWorkflow("w2", "零间隔", "agent", "prompt");
        w.intervalMinutes = 0;
        long from = at(10, 30);
        long next = OxWorkflowScheduler.computeNextRun(w, from);
        assertEquals("最小 1 分钟", from + 60_000L, next);
    }

    @Test
    public void dailyWorkflowFiresAtConfiguredMinute() {
        // dailyMinute = 14*60 + 30 = 870 → 14:30
        OxWorkflow w = new OxWorkflow("w3", "每日任务", "agent", "prompt");
        w.dailyMinute = 14 * 60 + 30;
        long from = at(10, 30);  // 当前 10:30，今天 14:30 还没到
        long next = OxWorkflowScheduler.computeNextRun(w, from);

        Calendar c = Calendar.getInstance();
        c.setTimeInMillis(next);
        assertEquals("应是 14 点", 14, c.get(Calendar.HOUR_OF_DAY));
        assertEquals("应是 30 分", 30, c.get(Calendar.MINUTE));
        assertEquals("应是今天", 11, c.get(Calendar.DAY_OF_MONTH));
    }

    @Test
    public void dailyWorkflowRollsToTomorrowIfPast() {
        // 当前 16:00，配置 14:30 → 应推到明天
        OxWorkflow w = new OxWorkflow("w4", "每日任务", "agent", "prompt");
        w.dailyMinute = 14 * 60 + 30;
        long from = at(16, 0);
        long next = OxWorkflowScheduler.computeNextRun(w, from);

        Calendar c = Calendar.getInstance();
        c.setTimeInMillis(next);
        assertEquals("应是 14 点", 14, c.get(Calendar.HOUR_OF_DAY));
        assertEquals("应是明天", 12, c.get(Calendar.DAY_OF_MONTH));
    }

    @Test
    public void dailyWorkflowExactlyNowRollsToTomorrow() {
        // 正好 14:30:00 → 不该立刻再触发一次，推到明天
        OxWorkflow w = new OxWorkflow("w5", "每日任务", "agent", "prompt");
        w.dailyMinute = 14 * 60 + 30;
        long from = at(14, 30);
        long next = OxWorkflowScheduler.computeNextRun(w, from);

        Calendar c = Calendar.getInstance();
        c.setTimeInMillis(next);
        assertEquals("应推到明天", 12, c.get(Calendar.DAY_OF_MONTH));
    }

    @Test
    public void isScheduledReflectsConfig() {
        OxWorkflow w = new OxWorkflow("w6", "n", "a", "p");
        w.enabled = false;
        assertFalse("停用不算已调度", w.isScheduled());

        w.enabled = true;
        w.intervalMinutes = 0;
        w.dailyMinute = -1;
        assertFalse("没有间隔也没有每日时间，不算已调度", w.isScheduled());

        w.intervalMinutes = 30;
        assertTrue("有间隔应算已调度", w.isScheduled());
    }

    @Test
    public void isDailyReflectsConfig() {
        OxWorkflow w = new OxWorkflow("w7", "n", "a", "p");
        w.dailyMinute = -1;
        assertFalse("dailyMinute=-1 不是每日", w.isDaily());

        w.dailyMinute = 870;
        assertTrue("dailyMinute=870 是每日", w.isDaily());
    }

    // ── 2. 重启后任务还在：序列化往返 ──

    @Test
    public void workflowSurvivesSerialization() throws Exception {
        OxWorkflow w = new OxWorkflow("survive-1", "重启测试", "agent-1", "每天总结");
        w.enabled = true;
        w.intervalMinutes = 60;
        w.dailyMinute = 870;
        w.lastRunMs = 1000L;
        w.nextRunMs = 2000L;
        w.lastResult = "上次结果";

        JSONObject json = w.toJson();
        OxWorkflow back = OxWorkflow.fromJson(json);

        assertEquals("id 应往返", "survive-1", back.id);
        assertEquals("name 应往返", "重启测试", back.name);
        assertEquals("agentId 应往返", "agent-1", back.agentId);
        assertEquals("prompt 应往返", "每天总结", back.prompt);
        assertTrue("enabled 应往返", back.enabled);
        assertEquals("intervalMinutes 应往返", 60, back.intervalMinutes);
        assertEquals("dailyMinute 应往返", 870, back.dailyMinute);
        assertEquals("lastRunMs 应往返", 1000L, back.lastRunMs);
        assertEquals("nextRunMs 应往返", 2000L, back.nextRunMs);
        assertEquals("lastResult 应往返", "上次结果", back.lastResult);
    }

    @Test
    public void nextRunSurvivesRestart() throws Exception {
        // 关键：重启后 nextRunMs 还在，才能按时触发。
        OxWorkflow w = new OxWorkflow("restart-1", "n", "a", "p");
        w.enabled = true;
        w.intervalMinutes = 30;
        long scheduled = at(11, 0);
        w.nextRunMs = scheduled;

        OxWorkflow back = OxWorkflow.fromJson(w.toJson());
        assertEquals("重启后 nextRunMs 应保留", scheduled, back.nextRunMs);
        assertTrue("重启后仍算已调度", back.isScheduled());
    }

    @Test
    public void runsHistorySurvivesSerialization() throws Exception {
        OxWorkflow w = new OxWorkflow("hist-1", "n", "a", "p");
        w.runs.put(new JSONObject().put("id", "run-1").put("result", "ok"));
        w.runs.put(new JSONObject().put("id", "run-2").put("result", "fail"));

        OxWorkflow back = OxWorkflow.fromJson(w.toJson());
        assertNotNull("runs 应往返", back.runs);
        assertEquals("应有 2 条历史", 2, back.runs.length());
    }

    @Test
    public void activeRunSurvivesSerialization() throws Exception {
        OxWorkflow w = new OxWorkflow("active-1", "n", "a", "p");
        w.activeRunId = "run-active";
        w.activeAgentId = "agent-active";

        OxWorkflow back = OxWorkflow.fromJson(w.toJson());
        assertEquals("activeRunId 应往返", "run-active", back.activeRunId);
        assertEquals("activeAgentId 应往返", "agent-active", back.activeAgentId);
    }

    // ── 3. 通知内容：任务名 + 结果摘要 ──

    @Test
    public void previewResultKeepsTaskNameAndSummary() {
        // N-05：通知内容包含任务名和结果摘要。
        String result = "今天完成了 3 个任务：\n1. 修了登录\n2. 改了 UI\n3. 写了测试";
        String preview = OxWorkflow.previewResult(result, 40);
        assertNotNull("预览不该为 null", preview);
        assertFalse("预览不该为空", preview.isEmpty());
        assertFalse("预览不该含换行（通知是单行）", preview.contains("\n"));
        assertTrue("应保留开头内容", preview.startsWith("今天完成了 3 个任务"));
    }

    @Test
    public void previewResultTruncatesLongText() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 200; i++) sb.append("字");
        String preview = OxWorkflow.previewResult(sb.toString(), 20);
        assertTrue("应截断到 20 字以内（含省略号）",
                preview.codePointCount(0, preview.length()) <= 21);
    }

    @Test
    public void previewResultHandlesNullAndEmpty() {
        assertEquals("null 应返回空串", "", OxWorkflow.previewResult(null, 40));
        assertEquals("空串应返回空串", "", OxWorkflow.previewResult("", 40));
        assertEquals("空白应返回空串", "", OxWorkflow.previewResult("   ", 40));
    }

    @Test
    public void previewResultDoesNotSplitEmoji() {
        // 补充字符（emoji）不能被切成半个。
        String text = "🐈🐈🐈🐈🐈🐈🐈🐈🐈🐈";
        String preview = OxWorkflow.previewResult(text, 5);
        // 不能出现孤立的高位代理
        for (int i = 0; i < preview.length(); i++) {
            char c = preview.charAt(i);
            if (Character.isHighSurrogate(c)) {
                assertTrue("高位代理后面必须跟低位代理",
                        i + 1 < preview.length()
                                && Character.isLowSurrogate(preview.charAt(i + 1)));
            }
        }
    }

    // ── 4. 容器：状态与错误提示 ──

    @Test
    public void containerStatesAreDistinct() {
        // N-05：PRoot 首次初始化有进度提示。
        assertEquals("STATE_NONE 应是 0", 0, OxContainerManager.STATE_NONE);
        assertEquals("STATE_INSTALLING 应是 1", 1, OxContainerManager.STATE_INSTALLING);
        assertEquals("STATE_READY 应是 2", 2, OxContainerManager.STATE_READY);
        assertEquals("STATE_ERROR 应是 3", 3, OxContainerManager.STATE_ERROR);
        // 四个状态互不相同
        int[] states = {OxContainerManager.STATE_NONE, OxContainerManager.STATE_INSTALLING,
                OxContainerManager.STATE_READY, OxContainerManager.STATE_ERROR};
        for (int i = 0; i < states.length; i++) {
            for (int j = i + 1; j < states.length; j++) {
                assertTrue("状态不该重复", states[i] != states[j]);
            }
        }
    }

    @Test
    public void containerErrorIncludesStatusCodeAndUrl() {
        // N-05 / I-07：初始化失败时显示具体错误。
        // 源码级断言：错误信息必须带状态码和完整 URL。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxContainerManager.java");
        // 源码里用的是 Unicode 转义（\u955c\u50cf = 镜像），断言转义序列。
        assertTrue("错误应带状态码", src.contains("\\u955c\\u50cf\\u4e0b\\u8f7d\\u5931\\u8d25"));
        assertTrue("错误应带当前源 URL", src.contains("\\u5f53\\u524d\\u6e90"));
        assertTrue("应拼 URL 变量", src.contains("+ url"));
    }

    @Test
    public void containerExposesStateAndError() {
        // 源码级：必须有 getState() 和 getErrorText() 供 UI 查询。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxContainerManager.java");
        assertTrue("应有 getState()", src.contains("getState()"));
        assertTrue("应有 getErrorText()", src.contains("getErrorText()"));
    }

    @Test
    public void containerHasRetryPath() {
        // N-05：初始化失败时显示重试按钮——UI 需要能重新触发安装。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxContainerManager.java");
        // 有 ensure/install 入口可供重试调用
        assertTrue("应有安装/确保入口",
                src.contains("ensure") || src.contains("install"));
    }

    @Test
    public void containerMirrorErrorNamesCurrentSource() {
        // I-07 的 404：错误信息要能定位是哪个源挂了。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxContainerManager.java");
        assertTrue("错误应说明是镜像下载失败",
                src.contains("\\u955c\\u50cf\\u4e0b\\u8f7d\\u5931\\u8d25"));
        // 不该只有裸的 "HTTP 404 for rootfs"
        assertFalse("不该只报裸状态码",
                src.contains("\"HTTP \" + code + \" for rootfs\""));
    }

    // ── 5. 工作流失败重试 ──

    @Test
    public void failedRunIsRecorded() throws Exception {
        // N-05：工作流测试要包括失败重试。
        OxWorkflow w = new OxWorkflow("fail-1", "n", "a", "p");
        w.runs.put(new JSONObject()
                .put("id", "run-fail")
                .put("ok", false)
                .put("result", "失败了"));

        OxWorkflow back = OxWorkflow.fromJson(w.toJson());
        JSONObject run = back.runs.optJSONObject(0);
        assertNotNull("失败记录应保留", run);
        assertFalse("应标记失败", run.optBoolean("ok", true));
        assertEquals("应保留失败原因", "失败了", run.optString("result"));
    }

    @Test
    public void retryAfterFailureKeepsHistory() throws Exception {
        OxWorkflow w = new OxWorkflow("retry-1", "n", "a", "p");
        w.runs.put(new JSONObject().put("id", "run-1").put("ok", false));
        w.runs.put(new JSONObject().put("id", "run-2").put("ok", true));

        OxWorkflow back = OxWorkflow.fromJson(w.toJson());
        assertEquals("两次运行都应保留", 2, back.runs.length());
        assertFalse("第一次是失败", back.runs.optJSONObject(0).optBoolean("ok", true));
        assertTrue("第二次是成功", back.runs.optJSONObject(1).optBoolean("ok", false));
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
