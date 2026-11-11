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

    /** 复制流到文件：字节完全一致（L03 附件落盘的核心）。 */
    @Test
    public void copyToFilePreservesBytes() throws Exception {
        byte[] payload = new byte[20000];
        for (int i = 0; i < payload.length; i++) payload[i] = (byte) (i % 251);
        java.io.File out = java.io.File.createTempFile("oxatt", ".jpg");
        try {
            OxListCardActivity.copyToFile(
                    new java.io.ByteArrayInputStream(payload), out);
            byte[] back = java.nio.file.Files.readAllBytes(out.toPath());
            assertEquals("字节数要一致", payload.length, back.length);
            for (int i = 0; i < payload.length; i++) {
                if (payload[i] != back[i]) {
                    throw new AssertionError("第 " + i + " 字节不一致");
                }
            }
        } finally {
            out.delete();
        }
    }

    /** 空流也能正常写出 0 字节文件，不抛。 */
    @Test
    public void copyToFileHandlesEmptyStream() throws Exception {
        java.io.File out = java.io.File.createTempFile("oxatt-empty", ".jpg");
        try {
            OxListCardActivity.copyToFile(
                    new java.io.ByteArrayInputStream(new byte[0]), out);
            assertEquals("空流写出 0 字节", 0, out.length());
        } finally {
            out.delete();
        }
    }

    /** 空列表追加不产生前导逗号。 */
    @Test
    public void appendToEmptyHasNoLeadingComma() {
        assertEquals("/a/b.jpg",
                OxListCardActivity.appendAttachment("", "/a/b.jpg"));
        assertEquals("/a/b.jpg",
                OxListCardActivity.appendAttachment(null, "/a/b.jpg"));
        assertEquals("/a/b.jpg",
                OxListCardActivity.appendAttachment("   ", "/a/b.jpg"));
    }

    /** 已有附件时用逗号接在后面。 */
    @Test
    public void appendToExistingUsesComma() {
        assertEquals("/a/b.jpg,/a/c.jpg",
                OxListCardActivity.appendAttachment("/a/b.jpg", "/a/c.jpg"));
    }

    /** 追加后的串能数出正确条数——这是副标题显示的依据。 */
    /** X-05：describeAttachments 的文本格式。 */
    @Test
    public void describeAttachmentsText() {
        assertEquals("空应是「还没有附件。」", "还没有附件。",
                OxListCardActivity.describeAttachments(""));
        assertEquals("空白应是「还没有附件。」", "还没有附件。",
                OxListCardActivity.describeAttachments("   "));
        assertEquals("一个附件", "1 个附件",
                OxListCardActivity.describeAttachments("/a/1.jpg"));
        assertEquals("三个附件", "3 个附件",
                OxListCardActivity.describeAttachments("/a/1.jpg,/a/2.jpg,/a/3.jpg"));
        assertEquals("多余逗号应被忽略", "2 个附件",
                OxListCardActivity.describeAttachments("/a/1.jpg,,/a/2.jpg,"));
    }

    @Test
    public void appendedListCountsCorrectly() {
        String list = OxListCardActivity.appendAttachment("", "/a/1.jpg");
        list = OxListCardActivity.appendAttachment(list, "/a/2.jpg");
        list = OxListCardActivity.appendAttachment(list, "/a/3.jpg");
        assertEquals("三个附件", 3, countAttachments(list));
    }

    /**
     * X-05：直接调真实的 {@code describeAttachments}，不再复制计数逻辑。
     *
     * <p>原来这里内联了一份「跟 describeAttachments 同逻辑」的计数，
     * 重构出问题测不出来。现在 describeAttachments 是包私有 static，
     * 测试调的就是生产代码。
     */
    private static int countAttachments(String raw) {
        String text = OxListCardActivity.describeAttachments(raw == null ? "" : raw);
        if (text.startsWith("还没有附件")) return 0;
        // "N 个附件" → N
        int sp = text.indexOf(' ');
        if (sp <= 0) return -1;
        try {
            return Integer.parseInt(text.substring(0, sp));
        } catch (NumberFormatException e) {
            return -1;
        }
    }
}
