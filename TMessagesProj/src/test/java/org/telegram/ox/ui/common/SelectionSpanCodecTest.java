package org.telegram.ox.ui.common;

import org.junit.Test;

import java.util.List;

import static org.junit.Assert.*;

/**
 * LB22 选区颜色编解码。
 *
 * <p>Spannable 不能序列化，所以存成 {@code start:end:color} 逗号串。
 * 这组用例钉住三件事：编码跳过无效项、解码能原样还原、坏数据不炸。
 *
 * <p>测的是纯字符串函数——不碰 Spannable，因为 Android 的 Spannable
 * 在 JVM 单测里是 stub，一碰就挂。
 */
public class SelectionSpanCodecTest {

    @Test public void emptyTriplesEncodeToEmpty() {
        assertEquals("", OxListCardActivity.encodeSpanTriples(new int[0][]));
    }

    @Test public void singleTripleRoundTrips() {
        String encoded = OxListCardActivity.encodeSpanTriples(
                new int[][]{{0, 3, 0xFFC8EF6A}});
        assertEquals("0:3:" + 0xFFC8EF6A, encoded);

        List<int[]> back = OxListCardActivity.decodeSpanTriples(encoded, 10);
        assertEquals(1, back.size());
        assertArrayEquals(new int[]{0, 3, 0xFFC8EF6A}, back.get(0));
    }

    @Test public void multipleTriplesKeepOrder() {
        String encoded = OxListCardActivity.encodeSpanTriples(
                new int[][]{{0, 2, 0xFF111111}, {5, 8, 0xFF222222}});
        assertEquals(2, encoded.split(",").length);
        assertTrue(encoded, encoded.indexOf("0:2:") < encoded.indexOf("5:8:"));

        List<int[]> back = OxListCardActivity.decodeSpanTriples(encoded, 10);
        assertEquals(2, back.size());
        assertEquals(0, back.get(0)[0]);
        assertEquals(5, back.get(1)[0]);
    }

    @Test public void degenerateTripleIsSkipped() {
        // end <= start 是无效区间，编码时丢掉。
        assertEquals("", OxListCardActivity.encodeSpanTriples(new int[][]{{3, 3, 0xFF}}));
        assertEquals("", OxListCardActivity.encodeSpanTriples(new int[][]{{5, 2, 0xFF}}));
    }

    @Test public void outOfRangeOffsetIsSkipped() {
        // 正文被改短了，旧偏移不能硬套。
        assertTrue(OxListCardActivity.decodeSpanTriples("0:100:-3585", 1).isEmpty());
    }

    @Test public void malformedDataDoesNotThrow() {
        assertTrue(OxListCardActivity.decodeSpanTriples("bad,1:2,:::,0:1:notanumber", 10).isEmpty());
    }

    @Test public void emptyEncodedIsNoOp() {
        assertTrue(OxListCardActivity.decodeSpanTriples("", 10).isEmpty());
        assertTrue(OxListCardActivity.decodeSpanTriples(null, 10).isEmpty());
    }

    @Test public void negativeColorSurvives() {
        // 颜色是 int，深色主题下常是负数（ARGB 高位为 1）。
        String encoded = OxListCardActivity.encodeSpanTriples(new int[][]{{0, 1, -3585}});
        List<int[]> back = OxListCardActivity.decodeSpanTriples(encoded, 10);
        assertEquals(1, back.size());
        assertEquals(-3585, back.get(0)[2]);
    }
}
