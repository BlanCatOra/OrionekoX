package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.List;

/**
 * 端到端实测暴露的回归：一句完整的三句回复在「一行一句」模式下没有被切开。
 *
 * <p>2026-11-06 用假 OpenAI 服务（_verify/fake_openai.py）跑通整条链路后，
 * 回复 {@code 第一句是开场。第二句带一个问号？第三句收尾！} 原样整段显示成一条，
 * 而 chat_split_mode=longform。这段测试把「这种输入必须被切成三条」钉死，
 * 避免以后再出现「设置生效了但界面没变」的静默退化。
 */
public class OxSplitterIntegrationTest {

    private static final String REPLY = "第一句是开场。第二句带一个问号？第三句收尾！";

    @Test
    public void threeSentenceReplyIsSplitInLongformMode() {
        List<OxSplitter.Segment> segs =
                OxSplitter.splitForSending(REPLY, "longform", null, new java.util.Random(1));
        assertEquals("三句回复应切成三段，实际：" + segs, 3, segs.size());
        assertEquals("第一句是开场。", segs.get(0).text);
        assertEquals("第二句带一个问号？", segs.get(1).text);
        assertEquals("第三句收尾！", segs.get(2).text);
    }

    @Test
    public void sameReplyAlsoSplitsInShortMode() {
        // 「关闭」以外的两种模式都该切。短模式会把句号去掉（问号/感叹号保留）。
        List<OxSplitter.Segment> segs =
                OxSplitter.splitForSending(REPLY, "short", null, new java.util.Random(1));
        assertTrue("短模式至少要 2 段，实际 " + segs.size() + "：" + segs, segs.size() >= 2);
    }

    @Test
    public void autoModePicksLongformForThisReply() {
        // auto 会按长度/句数判定；这条 3 句、>25 字，应走 longform 分支。
        List<OxSplitter.Segment> segs =
                OxSplitter.splitForSending(REPLY, "auto", null, new java.util.Random(1));
        assertTrue("auto 模式应切开，实际 " + segs.size() + "：" + segs, segs.size() >= 2);
    }

    @Test
    public void offModeIsNotThisFunctionsJob() {
        // sendWithSplit 在 off 时根本不调本函数；这里只确认函数本身不会崩。
        List<OxSplitter.Segment> segs =
                OxSplitter.splitForSending(REPLY, "off", null, new java.util.Random(1));
        assertTrue(segs.size() >= 1);
    }

    @Test
    public void singleShortSentenceIsNotSplit() {
        List<OxSplitter.Segment> segs =
                OxSplitter.splitForSending("好的。", "longform", null, new java.util.Random(1));
        assertEquals("单句不该被切：" + segs, 1, segs.size());
    }

    /**
     * 流式增量切句：每个前缀都能切，且拼起来等于原文（F05）。
     *
     * <p>流式输出时正文是一段段到的。如果切句器对「不完整的句子」
     * 处理不当（比如把半句丢了），用户会看到内容缺失。这里逐字符
     * 取前缀，验证每个前缀都无损。
     */
    @Test
    public void everyStreamingPrefixIsLossless() {
        String full = "第一句。第二句？第三句！";
        for (int i = 1; i <= full.length(); i++) {
            String prefix = full.substring(0, i);
            for (String mode : new String[]{"short", "longform", "auto"}) {
                List<OxSplitter.Segment> segs = OxSplitter.splitForSending(
                        prefix, mode, null, new java.util.Random(11), true);
                StringBuilder joined = new StringBuilder();
                for (OxSplitter.Segment seg : segs) joined.append(seg.text);
                assertEquals("前缀长度 " + i + " 模式 " + mode + " 丢了内容",
                        prefix, joined.toString());
            }
        }
    }

    /**
     * 重试：同一段文本切两次，结果一致（F05）。
     *
     * <p>重试时如果切句结果不稳定（随机源不同），用户会看到气泡
     * 数量或内容变化。这里用同一个种子验证可复现。
     */
    @Test
    public void retryProducesSameSegments() {
        List<OxSplitter.Segment> a = OxSplitter.splitForSending(
                REPLY, "longform", null, new java.util.Random(42), true);
        List<OxSplitter.Segment> b = OxSplitter.splitForSending(
                REPLY, "longform", null, new java.util.Random(42), true);
        assertEquals("同种子切出的段数要一致", a.size(), b.size());
        for (int i = 0; i < a.size(); i++) {
            assertEquals("第 " + i + " 段文本要一致", a.get(i).text, b.get(i).text);
            assertEquals("第 " + i + " 段延迟要一致", a.get(i).delayMs, b.get(i).delayMs);
        }
    }

    /**
     * 取消：切句是纯函数，取消不留下任何状态（F05）。
     *
     * <p>切句器没有实例状态（{@code splitForSending} 是 static，
     * 只读入参）。取消一次发送后，下一次切句不受影响——这里用
     * 「切完再切，结果不变」来固定这个性质。
     */
    @Test
    public void cancelLeavesNoStateBehind() {
        List<OxSplitter.Segment> before = OxSplitter.splitForSending(
                REPLY, "longform", null, new java.util.Random(5), true);
        // 模拟「取消」：什么都不做，因为切句器没有可取消的状态。
        List<OxSplitter.Segment> after = OxSplitter.splitForSending(
                REPLY, "longform", null, new java.util.Random(5), true);
        assertEquals("取消不该影响后续切句", before.size(), after.size());
    }

    /**
     * 回滚：把分段拼回去等于原文（F05）。
     *
     * <p>回滚到「发送前」需要原文能完整还原。切句器保证无损，
     * 所以拼接结果必须逐字节等于原文——包括空白和换行。
     */
    @Test
    public void rollbackReconstructsExactOriginal() {
        String original = "  开头有空格。\r\n\r\n中间空行？\t制表符！\n末尾换行。\n";
        for (String mode : new String[]{"short", "longform", "auto"}) {
            List<OxSplitter.Segment> segs = OxSplitter.splitForSending(
                    original, mode, null, new java.util.Random(3), true);
            StringBuilder joined = new StringBuilder();
            for (OxSplitter.Segment seg : segs) joined.append(seg.text);
            assertEquals("模式 " + mode + " 回滚后原文不一致", original, joined.toString());
        }
    }

    @Test
    public void firstSegmentHasNoDelay() {
        List<OxSplitter.Segment> segs =
                OxSplitter.splitForSending(REPLY, "longform", null, new java.util.Random(7));
        assertEquals("第一条延迟必须是 0", 0, segs.get(0).delayMs);
        for (int i = 1; i < segs.size(); i++) {
            assertTrue("第 " + i + " 条应有正延迟", segs.get(i).delayMs > 0);
        }
    }
}
