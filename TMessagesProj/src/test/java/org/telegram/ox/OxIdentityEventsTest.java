package org.telegram.ox;

import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

import static org.junit.Assert.*;

/** M3.5：身份事件与缓存键。 */
public class OxIdentityEventsTest {

    private static OxAgent agent(String id, String name, String avatar) {
        OxAgent a = new OxAgent();
        a.id = id;
        a.name = name;
        a.avatarPath = avatar;
        return a;
    }

    @Test public void publishReachesEveryListener() {
        OxIdentityEvents.clearForTest();
        List<String> got = new ArrayList<>();
        OxIdentityEvents.Listener first = c -> got.add("A:" + c.agentId + ":" + c.name);
        OxIdentityEvents.Listener second = c -> got.add("B:" + c.name);
        OxIdentityEvents.addListener(first);
        OxIdentityEvents.addListener(second);

        OxIdentityEvents.publishAgent(agent("ox", "Nova", ""));

        assertEquals(2, got.size());
        assertTrue(got.contains("A:ox:Nova"));
        assertTrue(got.contains("B:Nova"));
        OxIdentityEvents.clearForTest();
    }

    @Test public void removedListenerStopsReceiving() {
        OxIdentityEvents.clearForTest();
        int[] count = {0};
        OxIdentityEvents.Listener l = c -> count[0]++;
        OxIdentityEvents.addListener(l);
        OxIdentityEvents.publishAgent(agent("ox", "Nova", ""));
        assertEquals(1, count[0]);

        OxIdentityEvents.removeListener(l);
        OxIdentityEvents.publishAgent(agent("ox", "Other", ""));
        assertEquals("注销后不该再收到通知", 1, count[0]);
        OxIdentityEvents.clearForTest();
    }

    @Test public void duplicateRegistrationIsIgnored() {
        OxIdentityEvents.clearForTest();
        int[] count = {0};
        OxIdentityEvents.Listener l = c -> count[0]++;
        OxIdentityEvents.addListener(l);
        OxIdentityEvents.addListener(l);
        OxIdentityEvents.publishAgent(agent("ox", "Nova", ""));
        assertEquals("同一个侦听者不该被通知两次", 1, count[0]);
        OxIdentityEvents.clearForTest();
    }

    @Test public void agentChangeCarriesIdNameAndPath() {
        OxIdentityEvents.clearForTest();
        final OxIdentityEvents.Change[] seen = new OxIdentityEvents.Change[1];
        OxIdentityEvents.addListener(c -> seen[0] = c);

        OxIdentityEvents.publishAgent(agent("agent-7", "凛", "/tmp/avatar.png"));

        assertNotNull(seen[0]);
        assertEquals("agent-7", seen[0].agentId);
        assertEquals("凛", seen[0].name);
        assertEquals("/tmp/avatar.png", seen[0].avatarPath);
        OxIdentityEvents.clearForTest();
    }

    @Test public void userChangeHasNullAgentId() {
        OxIdentityEvents.clearForTest();
        final OxIdentityEvents.Change[] seen = new OxIdentityEvents.Change[1];
        OxIdentityEvents.addListener(c -> seen[0] = c);
        OxIdentityEvents.publish(new OxIdentityEvents.Change(null, "Cheng", "", 0));
        assertNull("本机资料用 null agentId 区分", seen[0].agentId);
        assertEquals("Cheng", seen[0].name);
        OxIdentityEvents.clearForTest();
    }

    @Test public void throwingListenerDoesNotBlockOthers() {
        OxIdentityEvents.clearForTest();
        int[] reached = {0};
        OxIdentityEvents.addListener(c -> {
            throw new IllegalStateException("boom");
        });
        OxIdentityEvents.addListener(c -> reached[0]++);
        OxIdentityEvents.publishAgent(agent("ox", "Nova", ""));
        assertEquals("一个侦听者抛错不能中断其它页面刷新", 1, reached[0]);
        OxIdentityEvents.clearForTest();
    }

    @Test public void stampTracksFileChanges() throws Exception {
        java.io.File f = java.io.File.createTempFile("oxavatar", ".png");
        assertEquals(0, OxIdentityEvents.stampOf(""));
        assertEquals(0, OxIdentityEvents.stampOf(null));
        assertEquals(0, OxIdentityEvents.stampOf("/no/such/file.png"));
        f.setLastModified(1_700_000_000_000L);
        assertEquals(1_700_000_000_000L, OxIdentityEvents.stampOf(f.getAbsolutePath()));
        f.delete();
    }

    @Test public void cacheKeyChangesWhenFileRevisionChanges() {
        // 同一路径重新裁剪（文件被覆盖）后，键必须变化——这是「只失效这张头像」
        // 又不误伤其它图的前提。
        String before = OxAvatar.cacheKey("/a/avatar.png", 1000L, 500L);
        String after = OxAvatar.cacheKey("/a/avatar.png", 2000L, 500L);
        assertNotEquals(before, after);
        assertEquals(before, OxAvatar.cacheKey("/a/avatar.png", 1000L, 500L));
    }
}
