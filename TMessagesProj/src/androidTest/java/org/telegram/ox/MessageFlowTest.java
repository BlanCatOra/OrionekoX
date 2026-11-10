package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import androidx.test.ext.junit.runners.AndroidJUnit4;

import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.ArrayList;
import java.util.List;

/**
 * N-01：关键流程 2 —— 发消息的存储链路。
 *
 * <p>真机上验 Agent 存取和会话记录能落盘。这条链路断了，用户发出去的消息
 * 重启就没了——比 UI 错位严重得多。
 */
@RunWith(AndroidJUnit4.class)
public class MessageFlowTest {

    @Test
    public void agentStoreRoundTrip() {
        OxAgent agent = new OxAgent();
        agent.id = "androidtest-agent-" + System.currentTimeMillis();
        agent.name = "AndroidTest Agent";
        agent.baseUrl = "https://example.invalid/v1";
        agent.model = "test-model";

        OxAgentStore.saveAgent(agent);
        OxAgent loaded = OxAgentStore.loadAgent(agent.id);
        assertNotNull("存进去的 Agent 读不回来", loaded);
        assertEquals(agent.name, loaded.name);
        assertEquals(agent.baseUrl, loaded.baseUrl);
        assertEquals(agent.model, loaded.model);

        OxAgentStore.deleteAgent(agent.id);
    }

    @Test
    public void modelPoolSurvivesRoundTrip() {
        OxAgent agent = new OxAgent();
        agent.id = "androidtest-pool-" + System.currentTimeMillis();
        agent.name = "Pool Test";
        List<String> pool = new ArrayList<>();
        pool.add("deepseek-v4");
        pool.add("gpt-6-sol");
        agent.modelPool = pool;

        OxAgentStore.saveAgent(agent);
        OxAgent loaded = OxAgentStore.loadAgent(agent.id);
        assertNotNull(loaded);
        assertNotNull("modelPool 没序列化", loaded.modelPool);
        assertEquals(2, loaded.modelPool.size());
        assertEquals("deepseek-v4", loaded.modelPool.get(0));

        OxAgentStore.deleteAgent(agent.id);
    }

    @Test
    public void chatEntryPersists() {
        String agentId = "androidtest-chat-" + System.currentTimeMillis();
        OxAgent agent = new OxAgent();
        agent.id = agentId;
        agent.name = "Chat Test";
        OxAgentStore.saveAgent(agent);

        OxChatEntry entry = new OxChatEntry("user", "androidTest 发一条",
                System.currentTimeMillis());
        boolean appended = OxAgentStore.appendChatChecked(agentId, entry);
        assertTrue("appendChatChecked 返回 false", appended);

        List<OxChatEntry> history = OxAgentStore.loadChat(agentId);
        assertNotNull(history);
        assertFalse("会话记录没落盘", history.isEmpty());
        boolean found = false;
        for (OxChatEntry e : history) {
            if ("androidTest 发一条".equals(e.content)) {
                found = true;
                assertEquals("user", e.role);
                break;
            }
        }
        assertTrue("写进去的消息读不回来", found);

        OxAgentStore.deleteAgent(agentId);
    }
}
