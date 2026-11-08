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
