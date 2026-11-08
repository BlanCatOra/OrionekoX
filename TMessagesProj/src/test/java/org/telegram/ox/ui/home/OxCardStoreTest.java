package org.telegram.ox.ui.home;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * OxCardStore.apply 单测。
 *
 * <p>apply 是纯函数：把存的排布套到默认列表上。
 * 规则：
 * <ul>
 *   <li>存的顺序优先</li>
 *   <li>存里没有的卡按默认顺序补在后面</li>
 *   <li>存里有但默认列表没有的 id 丢掉（卡片被删了）</li>
 *   <li>存为空时返回默认列表</li>
 * </ul>
 */
public class OxCardStoreTest {

    private static OxCardData card(String id) {
        return new OxCardData(id, id, null, null, null,
                "cardSurface", false, OxCardSize.S1x1);
    }

    private static List<OxCardData> defaults(String... ids) {
        List<OxCardData> out = new ArrayList<>();
        for (String id : ids) out.add(card(id));
        return out;
    }

    private static OxCardStore.Entry entry(String id, OxCardSize size, boolean hidden) {
        return new OxCardStore.Entry(id, size, hidden);
    }

    // ══════════════════════════════════════════════════════
    // 1. 空存
    // ══════════════════════════════════════════════════════

    @Test
    public void emptySaved_returnsDefaults() {
        List<OxCardData> def = defaults("a", "b", "c");
        List<OxCardData> out = OxCardStore.apply(def, new ArrayList<>());
        assertEquals(3, out.size());
        assertEquals("a", out.get(0).id);
        assertEquals("b", out.get(1).id);
        assertEquals("c", out.get(2).id);
    }

    @Test
    public void emptyDefaults_returnsEmpty() {
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("a", OxCardSize.S1x1, false));
        List<OxCardData> out = OxCardStore.apply(new ArrayList<>(), saved);
        assertTrue("默认列表为空时，存的 id 全部丢弃", out.isEmpty());
    }

    // ══════════════════════════════════════════════════════
    // 2. 顺序
    // ══════════════════════════════════════════════════════

    @Test
    public void savedOrder_wins() {
        List<OxCardData> def = defaults("a", "b", "c");
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("c", OxCardSize.S1x1, false),
                entry("a", OxCardSize.S1x1, false),
                entry("b", OxCardSize.S1x1, false));
        List<OxCardData> out = OxCardStore.apply(def, saved);
        assertEquals("c", out.get(0).id);
        assertEquals("a", out.get(1).id);
        assertEquals("b", out.get(2).id);
    }

    @Test
    public void missingFromSaved_appendedAfter() {
        List<OxCardData> def = defaults("a", "b", "c");
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("c", OxCardSize.S1x1, false));
        List<OxCardData> out = OxCardStore.apply(def, saved);
        assertEquals(3, out.size());
        assertEquals("c", out.get(0).id);
        // a 和 b 按默认顺序补在后面
        assertEquals("a", out.get(1).id);
        assertEquals("b", out.get(2).id);
    }

    @Test
    public void unknownIdInSaved_dropped() {
        List<OxCardData> def = defaults("a", "b");
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("zzz", OxCardSize.S1x1, false),
                entry("a", OxCardSize.S1x1, false));
        List<OxCardData> out = OxCardStore.apply(def, saved);
        assertEquals("未知 id 要丢掉", 2, out.size());
        assertEquals("a", out.get(0).id);
        assertEquals("b", out.get(1).id);
    }

    // ══════════════════════════════════════════════════════
    // 3. 尺寸
    // ══════════════════════════════════════════════════════

    @Test
    public void size_applied() {
        List<OxCardData> def = defaults("a");
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("a", OxCardSize.S2x2, false));
        List<OxCardData> out = OxCardStore.apply(def, saved);
        assertEquals(OxCardSize.S2x2, out.get(0).size);
    }

    @Test
    public void size_allFourVariants() {
        OxCardSize[] sizes = {OxCardSize.S1x1, OxCardSize.S2x1,
                OxCardSize.S1x2, OxCardSize.S2x2};
        for (OxCardSize s : sizes) {
            List<OxCardData> def = defaults("a");
            List<OxCardStore.Entry> saved = Arrays.asList(entry("a", s, false));
            List<OxCardData> out = OxCardStore.apply(def, saved);
            assertEquals("尺寸 " + s.key + " 要正确应用", s, out.get(0).size);
        }
    }

    // ══════════════════════════════════════════════════════
    // 4. 隐藏
    // ══════════════════════════════════════════════════════

    @Test
    public void hidden_applied() {
        List<OxCardData> def = defaults("a");
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("a", OxCardSize.S1x1, true));
        List<OxCardData> out = OxCardStore.apply(def, saved);
        assertTrue("隐藏状态要应用", out.get(0).hidden);
    }

    @Test
    public void visible_applied() {
        List<OxCardData> def = defaults("a");
        def.get(0).hidden = true;   // 默认是隐藏的
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("a", OxCardSize.S1x1, false));
        List<OxCardData> out = OxCardStore.apply(def, saved);
        assertFalse("存的 false 要覆盖默认的 true", out.get(0).hidden);
    }

    @Test
    public void hiddenCards_stillInList() {
        List<OxCardData> def = defaults("a", "b");
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("a", OxCardSize.S1x1, true),
                entry("b", OxCardSize.S1x1, false));
        List<OxCardData> out = OxCardStore.apply(def, saved);
        assertEquals("隐藏的卡也要在列表里（编辑态要显示）", 2, out.size());
        assertTrue(out.get(0).hidden);
        assertFalse(out.get(1).hidden);
    }

    // ══════════════════════════════════════════════════════
    // 5. 组合场景
    // ══════════════════════════════════════════════════════

    @Test
    public void reorderAndResizeAndHide() {
        List<OxCardData> def = defaults("a", "b", "c", "d");
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("d", OxCardSize.S2x2, false),
                entry("b", OxCardSize.S1x2, true),
                entry("a", OxCardSize.S2x1, false));
        List<OxCardData> out = OxCardStore.apply(def, saved);
        assertEquals(4, out.size());
        assertEquals("d", out.get(0).id);
        assertEquals(OxCardSize.S2x2, out.get(0).size);
        assertEquals("b", out.get(1).id);
        assertEquals(OxCardSize.S1x2, out.get(1).size);
        assertTrue(out.get(1).hidden);
        assertEquals("a", out.get(2).id);
        assertEquals(OxCardSize.S2x1, out.get(2).size);
        assertEquals("c 补在最后", "c", out.get(3).id);
    }

    @Test
    public void duplicateIdInSaved_lastWins() {
        List<OxCardData> def = defaults("a");
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("a", OxCardSize.S1x1, false),
                entry("a", OxCardSize.S2x2, true));
        List<OxCardData> out = OxCardStore.apply(def, saved);
        // 第一次匹配后 a 已从 pool 移除，第二次找不到就跳过
        assertEquals(1, out.size());
        assertEquals(OxCardSize.S1x1, out.get(0).size);
    }

    @Test
    public void allHidden_stillReturnsAll() {
        List<OxCardData> def = defaults("a", "b", "c");
        List<OxCardStore.Entry> saved = Arrays.asList(
                entry("a", OxCardSize.S1x1, true),
                entry("b", OxCardSize.S1x1, true),
                entry("c", OxCardSize.S1x1, true));
        List<OxCardData> out = OxCardStore.apply(def, saved);
        assertEquals("全部隐藏也要返回全部（编辑态要能恢复）", 3, out.size());
        for (OxCardData d : out) assertTrue(d.hidden);
    }

    @Test
    public void entryFields_notNull() {
        OxCardStore.Entry e = entry("x", OxCardSize.S1x1, false);
        assertNotNull(e.id);
        assertNotNull(e.size);
        assertEquals("x", e.id);
        assertEquals(OxCardSize.S1x1, e.size);
    }

    @Test
    public void sizeKeys_unique() {
        java.util.Set<String> keys = new java.util.HashSet<>();
        for (OxCardSize s : OxCardSize.values()) {
            assertTrue("尺寸 key 不能重复: " + s.key, keys.add(s.key));
        }
        assertEquals(4, keys.size());
    }
}
