package org.telegram.ox.ui.home;

import org.junit.Test;

import java.util.List;

import static org.junit.Assert.*;

/** M3.4：首页检索的匹配规则（不依赖 Context，直接喂 JSON）。 */
public class OxHomeSearchMatchTest {

    private static String json(String... titles) {
        StringBuilder sb = new StringBuilder("[");
        for (int i = 0; i < titles.length; i++) {
            if (i > 0) sb.append(',');
            sb.append("{\"t\":\"").append(titles[i]).append("\"}");
        }
        return sb.append(']').toString();
    }

    @Test public void emptyQueryReturnsNothing() {
        // 空关键词不能把全部记录倒出来——那是列表页，不是搜索。
        assertTrue(OxHomeData.match(json("买菜", "写周报"), "todo", "待办", "").isEmpty());
        assertTrue(OxHomeData.match(json("买菜"), "todo", "待办", "   ").isEmpty());
        assertTrue(OxHomeData.match(json("买菜"), "todo", "待办", null).isEmpty());
        assertTrue(OxHomeData.match("", "todo", "待办", "买菜").isEmpty());
        assertTrue(OxHomeData.match("[bad json", "todo", "待办", "买菜").isEmpty());
    }

    @Test public void matchesTitleCaseInsensitively() {
        List<OxHomeData.Hit> hits = OxHomeData.match(json("Check Email", "写周报"), "todo", "待办", "email");
        assertEquals(1, hits.size());
        assertEquals("Check Email", hits.get(0).title);
        assertEquals("todo", hits.get(0).kind);
        assertEquals("待办", hits.get(0).label);
    }

    @Test public void matchesBodyToo() {
        String body = "[{\"t\":\"周五\",\"s\":\"记得买牛奶\"}]";
        List<OxHomeData.Hit> hits = OxHomeData.match(body, "todo", "待办", "牛奶");
        assertEquals(1, hits.size());
        assertEquals("周五", hits.get(0).title);
        assertEquals("记得买牛奶", hits.get(0).body);
    }

    @Test public void archivedEntriesAreSkipped() {
        String body = "[{\"t\":\"归档项\",\"ar\":true},{\"t\":\"活跃项\"}]";
        List<OxHomeData.Hit> hits = OxHomeData.match(body, "notes", "便签", "项");
        assertEquals(1, hits.size());
        assertEquals("活跃项", hits.get(0).title);
    }

    @Test public void doneFlagIsPreserved() {
        String body = "[{\"t\":\"已完成的事\",\"d\":true}]";
        List<OxHomeData.Hit> hits = OxHomeData.match(body, "todo", "待办", "完成");
        assertEquals(1, hits.size());
        assertTrue(hits.get(0).done);
    }

    @Test public void capsAtTwoHundredHits() {
        String[] titles = new String[260];
        for (int i = 0; i < titles.length; i++) titles[i] = "相同关键词" + i;
        assertEquals(200, OxHomeData.match(json(titles), "diary", "日记", "相同关键词").size());
    }

    @Test public void kindLabelsMatchListPages() {
        assertEquals("待办", OxHomeData.kindLabel("todo"));
        assertEquals("便签", OxHomeData.kindLabel("notes"));
        assertEquals("日记", OxHomeData.kindLabel("diary"));
        assertEquals("信件", OxHomeData.kindLabel("letter"));
        assertEquals("纪念日", OxHomeData.kindLabel("anniversary"));
        assertEquals("这周", OxHomeData.kindLabel("week"));
        assertEquals(6, OxHomeData.SEARCH_KINDS.length);
    }
}
