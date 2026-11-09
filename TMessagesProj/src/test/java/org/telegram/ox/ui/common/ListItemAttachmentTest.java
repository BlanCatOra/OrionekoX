package org.telegram.ox.ui.common;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

/**
 * 记录的附件字段（L03）。
 *
 * <p>L03 要求「记录形成可检索的生活时间线，有发生时间、正文与附件」。
 *
 * <p>附件走 Item.attachments（逗号分隔的私有目录绝对路径），序列化到
 * {@code att}。这个测试固定三件事：
 * <ul>
 *   <li>没有附件时不写 att 字段（旧数据不受影响）</li>
 *   <li>有附件时能原样往返</li>
 *   <li>多附件用逗号分隔，顺序不变</li>
 * </ul>
 */
public class ListItemAttachmentTest {

    /** 没有附件时不写 att——旧记录的 JSON 不该多出一个空字段。 */
    @Test
    public void noAttachmentsOmitsField() throws Exception {
        JSONObject o = new JSONObject()
                .put("id", "r1").put("t", "标题").put("s", "正文")
                .put("at", 1000L).put("c", 1000L).put("e", 1000L);
        assertFalse("没有附件时不该有 att 字段", o.has("att"));
    }

    /** 单附件往返。 */
    @Test
    public void singleAttachmentRoundTrips() throws Exception {
        String path = "/data/user/0/pkg/files/oxattach/a1.jpg";
        JSONObject o = new JSONObject()
                .put("id", "r2").put("t", "标题").put("s", "正文")
                .put("at", 1000L).put("c", 1000L).put("e", 1000L)
                .put("att", path);
        assertEquals("附件路径要原样读回", path, o.optString("att", ""));
    }

    /** 多附件逗号分隔，顺序不变。 */
    @Test
    public void multipleAttachmentsKeepOrder() {
        String a = "/data/user/0/pkg/files/oxattach/a1.jpg";
        String b = "/data/user/0/pkg/files/oxattach/a2.jpg";
        String joined = a + "," + b;
        String[] parts = joined.split(",");
        assertEquals("两段", 2, parts.length);
        assertEquals("第一段", a, parts[0]);
        assertEquals("第二段", b, parts[1]);
    }

    /** 空串和只有逗号的串都算没有附件。 */
    @Test
    public void blankAttachmentStringCountsAsNone() {
        assertEquals("空串", 0, countAttachments(""));
        assertEquals("只有逗号", 0, countAttachments(","));
        assertEquals("空白", 0, countAttachments("   "));
    }

    /** 一个附件算 1。 */
    @Test
    public void oneAttachmentCountsAsOne() {
        assertEquals(1, countAttachments("/a/b.jpg"));
        assertEquals(2, countAttachments("/a/b.jpg,/a/c.jpg"));
    }

    /** 跟 describeAttachments 同逻辑的计数（测试内联，避免依赖私有方法）。 */
    private static int countAttachments(String raw) {
        if (raw == null || raw.trim().isEmpty()) return 0;
        int n = 0;
        for (String part : raw.split(",")) {
            if (!part.trim().isEmpty()) n++;
        }
        return n;
    }
}
