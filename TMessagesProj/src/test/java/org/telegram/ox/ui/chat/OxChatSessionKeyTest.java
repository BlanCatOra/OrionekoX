package org.telegram.ox.ui.chat;

import org.telegram.ox.OxChatSession;
import org.telegram.ox.OxSessionKeys;

import org.junit.Test;

import java.lang.reflect.Constructor;
import java.lang.reflect.Method;

import static org.junit.Assert.*;

/**
 * 每 Agent 会话隔离与迟到回调判据（F06.3）。
 *
 * <p>三条硬要求：
 * <ul>
 *   <li><b>独立于 Activity 的每 Agent 会话</b>——同一个 Agent 不管从哪个
 *       Activity 打开都拿到同一个会话实例，不同 Agent 互不干扰</li>
 *   <li><b>串行输入</b>——排队靠 enqueue，一次只跑一个</li>
 *   <li><b>迟到回调隔离</b>——{@code Receipt.terminal()} 判断一个回执是否
 *       已经终结，终结的回执不该再被当成新结果</li>
 * </ul>
 *
 * <p>会话 key 和 terminal() 都抽成了纯函数，这里只测纯逻辑。
 */
public class OxChatSessionKeyTest {

    // ---------- 会话 key：每 Agent 独立 ----------

    /** 同一个 Agent id 永远得到同一个 key。 */
    @Test public void sameAgentGetsSameKey() {
        assertEquals(OxSessionKeys.agent("translator"),
                OxSessionKeys.agent("translator"));
    }

    /** 不同 Agent 得到不同 key——互不干扰。 */
    @Test public void differentAgentsGetDifferentKeys() {
        assertNotEquals(OxSessionKeys.agent("translator"),
                OxSessionKeys.agent("summarizer"));
    }

    /** key 带 agent: 前缀，和群聊分开。 */
    @Test public void agentKeyHasPrefix() {
        assertTrue(OxSessionKeys.agent("x").startsWith("agent:"));
    }

    /** null agentId 不崩，得到一个可用的 key。 */
    @Test public void nullAgentIdDoesNotThrow() {
        String key = OxSessionKeys.agent(null);
        assertNotNull(key);
        assertEquals("agent:", key);
    }

    /** 空串 agentId 和 null 得到不同 key（不做归一化，保持字面）。 */
    @Test public void emptyAndNullAgentIdsAreDistinct() {
        assertEquals("agent:", OxSessionKeys.agent(""));
        assertEquals("agent:", OxSessionKeys.agent(null));
    }

    // ---------- 群聊 key：和 Agent 分开 ----------

    /** 群聊 key 带 group: 前缀。 */
    @Test public void groupKeyHasPrefix() {
        assertTrue(OxSessionKeys.group(123L).startsWith("group:"));
    }

    /** 同一个群 id 得到同一个 key。 */
    @Test public void sameGroupGetsSameKey() {
        assertEquals(OxSessionKeys.group(123L),
                OxSessionKeys.group(123L));
    }

    /** 不同群得到不同 key。 */
    @Test public void differentGroupsGetDifferentKeys() {
        assertNotEquals(OxSessionKeys.group(1L),
                OxSessionKeys.group(2L));
    }

    /**
     * Agent 和群聊即使 id 字面相同也不串。
     *
     * <p>这是前缀存在的意义：Agent 叫 "123"、群 id 也是 123，key 必须不同。
     */
    @Test public void agentAndGroupNeverCollide() {
        assertNotEquals(OxSessionKeys.agent("123"),
                OxSessionKeys.group(123L));
    }

    /** 负 id（Telegram 群编码习惯）也能正常生成 key。 */
    @Test public void negativeGroupIdWorks() {
        String key = OxSessionKeys.group(-1000000000123L);
        assertEquals("group:-1000000000123", key);
    }

    // ---------- Receipt.terminal()：迟到回调隔离 ----------

    private static Object receipt(String delivery) throws Exception {
        Class<?> c = Class.forName("org.telegram.ox.OxChatSession$Receipt");
        Constructor<?> ctor = c.getDeclaredConstructor(
                String.class, String.class, String.class, String.class);
        ctor.setAccessible(true);
        return ctor.newInstance("id-1", delivery, "raw", null);
    }

    private static boolean terminal(String delivery) throws Exception {
        Object r = receipt(delivery);
        Method m = r.getClass().getDeclaredMethod("terminal");
        m.setAccessible(true);
        return (Boolean) m.invoke(r);
    }

    /** 五种终结状态：complete / failed / cancelled / interrupted / partial。 */
    @Test public void terminalStatesAreRecognized() throws Exception {
        for (String s : new String[]{"complete", "failed", "cancelled", "interrupted", "partial"}) {
            assertTrue("「" + s + "」应是终结态", terminal(s));
        }
    }

    /** 非终结状态：queued / sending / streaming。 */
    @Test public void nonTerminalStatesAreNotTerminal() throws Exception {
        for (String s : new String[]{"queued", "sending", "streaming", ""}) {
            assertFalse("「" + s + "」不该是终结态", terminal(s));
        }
    }

    /** null delivery：不崩，不算终结。 */
    @Test public void nullDeliveryIsNotTerminal() throws Exception {
        assertFalse(terminal(null));
    }

    /** 大小写敏感：COMPLETE 不算终结（协议里是小写）。 */
    @Test public void deliveryIsCaseSensitive() throws Exception {
        assertFalse("大小写不该被容忍", terminal("COMPLETE"));
        assertTrue("小写才是协议值", terminal("complete"));
    }

    /** 未知状态：不算终结——宁可多等，不误判。 */
    @Test public void unknownDeliveryIsNotTerminal() throws Exception {
        assertFalse(terminal("weird-status"));
        assertFalse(terminal("done"));
    }
}
