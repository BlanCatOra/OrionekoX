package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/** D-03：启动页应用列表的定义与查找。 */
public class OxSplashAppsTest {

    @Test
    public void hasFourAppsAfterRemovingFakeTogetherEntry() {
        // M2.10：「一起听」原来拿「在一起的起始日」当歌曲名，属伪造内容，已移除。
        assertEquals(4, OxSplashApps.ALL.length);
        assertNull("不该再有假曲目入口", OxSplashApps.byId("together"));
    }

    @Test
    public void idsAreUnique() {
        java.util.Set<String> seen = new java.util.HashSet<>();
        for (OxSplashApps.App a : OxSplashApps.ALL) {
            assertTrue("id 重复：" + a.id, seen.add(a.id));
        }
    }

    @Test
    public void everyAppHasLabel() {
        for (OxSplashApps.App a : OxSplashApps.ALL) {
            assertNotNull(a.label);
            assertFalse("应用 " + a.id + " 没有名称", a.label.trim().isEmpty());
        }
    }

    @Test
    public void byIdFindsEveryApp() {
        for (OxSplashApps.App a : OxSplashApps.ALL) {
            assertNotNull("byId 找不到 " + a.id, OxSplashApps.byId(a.id));
            assertEquals(a.id, OxSplashApps.byId(a.id).id);
        }
    }

    @Test
    public void byIdReturnsNullForUnknown() {
        assertNull(OxSplashApps.byId(null));
        assertNull(OxSplashApps.byId(""));
        assertNull(OxSplashApps.byId("not-an-app"));
    }

    @Test
    public void expectedAppsPresent() {
        // 真实可展示的四个模块（日记固定展示在下方，不在此列）。
        String[] expected = {"recent", "days", "notes", "todo"};
        for (String id : expected) {
            assertNotNull("缺少应用：" + id, OxSplashApps.byId(id));
        }
    }

    @Test
    public void labelsMatchSpec() {
        assertEquals("最近在听", OxSplashApps.byId("recent").label);
        assertEquals("在一起多少天", OxSplashApps.byId("days").label);
        assertEquals("便签", OxSplashApps.byId("notes").label);
        assertEquals("待办", OxSplashApps.byId("todo").label);
    }
}
