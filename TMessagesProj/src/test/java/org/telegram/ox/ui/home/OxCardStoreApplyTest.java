package org.telegram.ox.ui.home;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertSame;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * E-03 / E-04：卡片拖拽后的顺序持久化。
 *
 * <p>拖拽本身是触摸交互，JVM 单测测不到。但「拖完顺序对不对、重启后还在不在」
 * 全在 {@link OxCardStore#apply} 里，那是纯函数，可以钉死。
 *
 * <p>真机验证过：长按 400ms 进拖拽态，松手后顺序写入 prefs，重启后保持。
 * 这组用例保证「写进去的顺序」和「读出来套到默认列表上」两步不会错。
 */
public class OxCardStoreApplyTest {

    private static OxCardData card(String id) {
        return new OxCardData(id, id, null, null, null, "plain", false, OxCardSize.S1x1);
    }

    private static OxCardStore.Entry entry(String id, OxCardSize size) {
        return new OxCardStore.Entry(id, size, false);
    }

    /** 没存过排布 → 原样返回默认列表。 */
    @Test
    public void emptySavedKeepsDefaults() {
        List<OxCardData> defaults = Arrays.asList(card("files"), card("memory"), card("terminal"));
        List<OxCardData> out = OxCardStore.apply(defaults,
                new ArrayList<OxCardStore.Entry>());
        assertSame(defaults, out);
    }

    /** 存的顺序优先于默认顺序——这是拖拽能生效的前提。 */
    @Test
    public void savedOrderWins() {
        List<OxCardData> defaults = Arrays.asList(card("files"), card("memory"), card("terminal"));
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("terminal", OxCardSize.S1x1),
                entry("files", OxCardSize.S1x1),
                entry("memory", OxCardSize.S1x1));
        List<OxCardData> out = OxCardStore.apply(defaults, saved);
        assertEquals(3, out.size());
        assertEquals("terminal", out.get(0).id);
        assertEquals("files", out.get(1).id);
        assertEquals("memory", out.get(2).id);
    }

    /** 存里没有的卡补在后面，不能丢。 */
    @Test
    public void unsavedCardsAppendAtEnd() {
        List<OxCardData> defaults = Arrays.asList(card("files"), card("memory"), card("terminal"));
        List<OxCardStore.Entry> saved = Arrays.asList(entry("terminal", OxCardSize.S1x1));
        List<OxCardData> out = OxCardStore.apply(defaults, saved);
        assertEquals(3, out.size());
        assertEquals("terminal", out.get(0).id);
        assertTrue("files 应该在后面", out.get(1).id.equals("files") || out.get(1).id.equals("memory"));
    }

    /** 存里有但默认列表没有的 id 要丢掉（卡片被删了）。 */
    @Test
    public void unknownIdsAreDropped() {
        List<OxCardData> defaults = Arrays.asList(card("files"), card("memory"));
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("deleted-card", OxCardSize.S1x1),
                entry("files", OxCardSize.S1x1));
        List<OxCardData> out = OxCardStore.apply(defaults, saved);
        assertEquals(2, out.size());
        assertEquals("files", out.get(0).id);
        assertFalse("deleted-card 不该出现",
                out.get(0).id.equals("deleted-card") || out.get(1).id.equals("deleted-card"));
    }

    /** 尺寸跟着排布一起恢复——拖拽时改了尺寸也要记住。 */
    @Test
    public void sizeIsRestored() {
        List<OxCardData> defaults = Arrays.asList(card("files"), card("memory"));
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("memory", OxCardSize.S2x2),
                entry("files", OxCardSize.S1x2));
        List<OxCardData> out = OxCardStore.apply(defaults, saved);
        assertEquals(OxCardSize.S2x2, out.get(0).size);
        assertEquals(OxCardSize.S1x2, out.get(1).size);
    }

    /** 重复 id 只取第一个，不能出现两张同 id 的卡。 */
    @Test
    public void duplicateIdsKeepFirstOnly() {
        List<OxCardData> defaults = Arrays.asList(card("files"), card("memory"));
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("files", OxCardSize.S1x1),
                entry("files", OxCardSize.S2x2));
        List<OxCardData> out = OxCardStore.apply(defaults, saved);
        assertEquals(2, out.size());
        assertEquals("files", out.get(0).id);
        assertEquals("重复 id 应该只保留第一次的尺寸",
                OxCardSize.S1x1, out.get(0).size);
    }

    /** 实例卡（id 带 @）能按模板 kind 找到并保留自己的 id。 */
    @Test
    public void instanceCardResolvesByKind() {
        List<OxCardData> defaults = Arrays.asList(card("memory"), card("files"));
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("memory@abc123", OxCardSize.S1x2));
        List<OxCardData> out = OxCardStore.apply(defaults, saved);
        assertEquals(2, out.size());
        assertEquals("实例卡要保留自己的 id", "memory@abc123", out.get(0).id);
        assertEquals(OxCardSize.S1x2, out.get(0).size);
    }

    /** 拖拽后所有卡都还在——不能因为排布计算丢卡。 */
    @Test
    public void noCardIsLostAfterReorder() {
        List<OxCardData> defaults = new ArrayList<>();
        String[] ids = {"files", "memory", "terminal", "todo", "messages", "notes", "diary", "together"};
        for (String id : ids) defaults.add(card(id));

        // 模拟一次「把最后一张拖到最前」
        List<OxCardStore.Entry> saved = new ArrayList<>();
        saved.add(entry("together", OxCardSize.S1x1));
        for (int i = 0; i < ids.length - 1; i++) saved.add(entry(ids[i], OxCardSize.S1x1));

        List<OxCardData> out = OxCardStore.apply(defaults, saved);
        assertEquals("8 张卡一张都不能少", 8, out.size());
        assertEquals("together", out.get(0).id);
        assertEquals("files", out.get(1).id);
    }
}
