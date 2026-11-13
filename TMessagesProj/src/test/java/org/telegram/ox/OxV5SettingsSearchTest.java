package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.settings.OxSettingsView;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.List;

/**
 * M5.15：设置内搜索与搜索历史。
 *
 * <p>改前两个空转点：
 * <ul>
 *   <li>设置页的搜索条只是装饰，没有点击处理；</li>
 *   <li>「清除搜索历史」清的是一个从未写入过的偏置键。</li>
 * </ul>
 * 现在：点搜索条打开真实搜索（按设置项名与分组名过滤），选中结果跳到对应设置项，
 * 并记录搜索词；「清除」直接清掉这些真实记录，不再弹二次确认。
 */
public class OxV5SettingsSearchTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void searchBarIsClickableAndOpensRealSearch() throws Exception {
        String view = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsView.java");
        assertTrue("搜索条要可点", view.contains("searchWrap.setClickable(true)"));
        assertTrue("点击要回调出去", view.contains("onSearch.onSearch()"));
        String activity = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsActivity.java");
        assertTrue("设置页要接住搜索", activity.contains("setOnSearch"));
        assertTrue("要有真实搜索面板", activity.contains("showSettingsSearch"));
    }

    @Test
    public void searchMatchesRealRows() {
        List<String[]> privacy = OxSettingsView.searchRows("隐私");
        assertTrue("按行名能搜到", privacy.size() >= 1);
        assertEquals("account", privacy.get(0)[0]);
        assertTrue(OxSettingsView.searchRows("").isEmpty());
        assertTrue("乱码关键词没有结果", OxSettingsView.searchRows("zzzzzz").isEmpty());
        // 分组名也能命中：搜「外观」应至少命中该组里的行
        assertTrue(OxSettingsView.searchRows("外观").size() >= 1);
    }

    @Test
    public void historyIsRecordedAndDeduped() {
        // 记录 10 条，上限 8 条且最近的在最前、重复的不叠。
        for (int i = 0; i < 10; i++) OxMode.addSearchHistory("q" + i);
        OxMode.addSearchHistory("q9");
        List<String> h = OxMode.searchHistory();
        assertTrue("最多保留 8 条", h.size() <= OxMode.SEARCH_HISTORY_MAX);
        assertEquals("最近的排最前", "q9", h.get(0));
        assertEquals("重复项不叠加", 1, h.stream().filter("q9"::equals).count());
        int cleared = OxMode.clearSearchHistory();
        assertTrue("清除返回条数", cleared > 0);
        assertTrue("清完为空", OxMode.searchHistory().isEmpty());
    }

    @Test
    public void clearSearchHistoryDoesNotAskAgain() throws Exception {
        String settings = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        int at = settings.indexOf("清除搜索历史");
        assertTrue(at > 0);
        String region = settings.substring(at, Math.min(settings.length(), at + 400));
        assertFalse("搜索历史清除不该再弹确认框", region.contains("OxDialog.confirm"));
        assertTrue("要给出清了几条", region.contains("已清除"));
        // 其他破坏性删除仍保留确认
        String page = src("src/main/java/org/telegram/ox/ui/settings/OxBackupPage.java");
        assertTrue("同类破坏性动作不受影响", page.contains("OxDialog"));
    }
}
