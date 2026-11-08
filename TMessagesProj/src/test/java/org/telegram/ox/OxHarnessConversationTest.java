package org.telegram.ox;

import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class OxHarnessConversationTest {
    private JSONObject row(String id,String turn,String role,String text,boolean done)throws Exception{
        return new JSONObject().put("id",id).put("turn",turn).put("role",role).put("content",text).put("final",done);
    }
    private JSONArray first()throws Exception{return new JSONArray().put(row("u1","u1","user","第一句",false));}
    private JSONArray second()throws Exception{return first().put(row("a1","u1","assistant","第一轮原文\n",true)).put(row("u2","u2","user","第二句",false));}
    private OxHarnessConversation conversation(){return new OxHarnessConversation("agent:one",OxHarnessConversation.hash("config"));}
    private void start(OxHarnessConversation c)throws Exception{assertEquals("第一句",c.prepare(first(),"u1","system"));c.bridge="oxs_bridge";c.nativeSession="native-id";c.pending.put("generated",OxHarnessConversation.hash("assistant\0第一轮原文\n"));}
    @Test public void warmTurnReconcilesCanonicalFinalAndDoesNotReplayOwnAnswer()throws Exception{
        OxHarnessConversation c=conversation();start(c);assertEquals("第二句",c.prepare(second(),"u2","system"));assertEquals("oxs_bridge",c.bridge);assertEquals(2,c.acknowledged.length());assertNull(c.pending.opt("native"));
    }
    @Test public void coldMetadataRestoresBridgeAndNativeAsDifferentIds()throws Exception{
        OxHarnessConversation c=conversation();start(c);OxHarnessConversation cold=OxHarnessConversation.fromJson(new JSONObject(c.toJson().toString()),c.owner,c.binding);
        assertEquals("第二句",cold.prepare(second(),"u2","system"));assertEquals("oxs_bridge",cold.bridge);assertEquals("native-id",cold.nativeSession);
    }
    @Test public void latePeerRowIsFedOnceEvenWhenInsertedBeforeOwnReply()throws Exception{
        OxHarnessConversation c=conversation();start(c);
        JSONArray group=first().put(row("peer1","u1","user","[群成员B] 旧轮回答",false)).put(second().getJSONObject(1)).put(second().getJSONObject(2));
        String prompt=c.prepare(group,"u2","system");assertTrue(prompt.contains("旧轮回答"));assertFalse(prompt.contains("第一轮原文"));assertEquals("oxs_bridge",c.bridge);
        c.pending.put("generated",OxHarnessConversation.hash("assistant\0第二轮回答"));group.put(row("a2","u2","assistant","第二轮回答",true)).put(row("u3","u3","user","第三句",false));assertEquals("第三句",c.prepare(group,"u3","system"));
    }
    @Test public void freshBridgeReconstructsFullCanonicalHistory()throws Exception{
        OxHarnessConversation c=conversation();String prompt=c.prepare(second(),"u2","system");assertTrue(prompt.contains("第一句"));assertTrue(prompt.contains("第一轮原文\\n"));assertTrue(prompt.contains("第二句"));assertEquals("",c.bridge);
    }
    @Test public void changedAcknowledgedTextRotatesButKeepsOldReference()throws Exception{
        OxHarnessConversation c=conversation();start(c);c.prepare(second(),"u2","system");JSONArray changed=second();changed.getJSONObject(0).put("content","改过的首句");c.prepare(changed,"u2","system");assertEquals("",c.bridge);assertEquals("oxs_bridge",c.previous.getJSONObject(0).getString("bridge"));assertEquals("native-id",c.previous.getJSONObject(0).getString("native"));
    }
    @Test public void deletedAcknowledgedAnswerRotatesRatherThanContinuingInvisibleContext()throws Exception{
        OxHarnessConversation c=conversation();start(c);c.prepare(second(),"u2","system");JSONArray deleted=first().put(row("u2","u2","user","第二句",false));assertTrue(c.prepare(deleted,"u2","system").contains("recovery_notice"));assertEquals("",c.bridge);
    }
    @Test public void interruptedRetryWarnsAboutUnknownExternalOutcome()throws Exception{
        OxHarnessConversation c=conversation();start(c);String retry=c.prepare(first(),"u1","system");assertTrue(retry.contains("recovery_notice"));assertTrue(retry.contains("可能已经执行工具"));assertEquals(0,c.acknowledged.length());
    }
    @Test public void unfinishedAssistantDoesNotAcknowledgePendingTurn()throws Exception{
        OxHarnessConversation c=conversation();start(c);JSONArray rows=first().put(row("partial","u1","assistant","部分",false)).put(row("u2","u2","user","继续",false));assertTrue(c.prepare(rows,"u2","system").contains("recovery_notice"));assertEquals(0,c.acknowledged.length());
    }
    @Test public void changedSystemIsUpdatedWithoutReplacingNativeSession()throws Exception{
        OxHarnessConversation c=conversation();start(c);String prompt=c.prepare(second(),"u2","changed system");assertTrue(prompt.contains("host_context_update"));assertTrue(prompt.contains("changed system"));assertEquals("oxs_bridge",c.bridge);
    }
    @Test public void connectionFingerprintSeparatesConfigurationAndDoesNotPersistToken()throws Exception{
        OxAgent a=new OxAgent();a.harness="claude";a.harnessEndpoint="http://example.invalid/";a.harnessToken="test-secret";String hash=OxHarnessConversation.binding(a);assertEquals(64,hash.length());a.harnessEndpoint="http://example.invalid";assertEquals(hash,OxHarnessConversation.binding(a));a.harnessModel="other";assertNotEquals(hash,OxHarnessConversation.binding(a));assertFalse(new OxHarnessConversation("agent:a",hash).toJson().toString().contains("test-secret"));
    }
    @Test public void differentOwnerOrConfigCannotReadMetadata()throws Exception{
        OxHarnessConversation c=conversation();for(String[] target:new String[][]{{"group:1:agent:one",c.binding},{c.owner,OxHarnessConversation.hash("changed")}}){try{OxHarnessConversation.fromJson(c.toJson(),target[0],target[1]);fail();}catch(IllegalArgumentException expected){}}
    }
    @Test public void duplicateRowOrMissingUserIsRejectedBeforeSending()throws Exception{
        OxHarnessConversation c=conversation();for(JSONArray rows:new JSONArray[]{first().put(first().getJSONObject(0)),new JSONArray()}){try{c.prepare(rows,"u1","system");fail();}catch(IllegalArgumentException expected){}}
    }
    @Test public void privateAndGroupsUseIndependentPendingCursors()throws Exception{
        OxHarnessConversation privateChat=conversation(),group=new OxHarnessConversation("group:4:agent:one",privateChat.binding);start(privateChat);assertEquals("第一句",group.prepare(first(),"u1","system"));assertEquals("",group.bridge);assertEquals("oxs_bridge",privateChat.bridge);
    }
    @Test public void editedPendingInputRotatesRemoteContextEvenWithoutAnyFinal()throws Exception{
        OxHarnessConversation c=conversation();start(c);JSONArray edited=first();edited.getJSONObject(0).put("content","编辑后的输入");String prompt=c.prepare(edited,"u1","system");assertEquals("",c.bridge);assertTrue(prompt.contains("recovery_notice"));assertTrue(prompt.contains("编辑后的输入"));assertEquals("oxs_bridge",c.previous.getJSONObject(0).getString("bridge"));
    }
    @Test public void newAttemptHasDistinctIdentityEvenForSameUserRetry()throws Exception{
        OxHarnessConversation c=conversation();start(c);String prior=c.pending.getString("attempt");c.prepare(first(),"u1","system");assertNotEquals(prior,c.pending.getString("attempt"));
    }

    @Test public void switchingBackAlsoIncludesAnAnswerProducedOnAnotherBackend()throws Exception{
        OxHarnessConversation c=conversation();start(c);c.pending.put("generated",OxHarnessConversation.hash("assistant\0第一轮原文\n"));JSONArray rows=second().put(row("otherAnswer","u2","assistant","另一后端回答",true)).put(row("u3","u3","user","回来继续",false));String prompt=c.prepare(rows,"u3","system");assertTrue(prompt.contains("另一后端回答"));assertFalse(prompt.contains("第一轮原文"));
    }
    @Test public void sameUserFinalFromAnotherBackendCannotAcknowledgeAnUnknownNativeOutcome()throws Exception{
        OxHarnessConversation c=conversation();start(c);c.pending.put("generated",OxHarnessConversation.hash("assistant\0原生真正返回的正文"));String prompt=c.prepare(second(),"u2","system");assertTrue(prompt.contains("recovery_notice"));assertTrue(prompt.contains("第一轮原文"));assertEquals(0,c.acknowledged.length());
    }

    @Test public void inputSelectionIncludesCurrentAndNewPeerButNotAcknowledgedOwnAnswer()throws Exception{
        OxHarnessConversation c=conversation();start(c);JSONArray rows=first().put(row("peer","u1","user","上一轮对方",false)).put(second().getJSONObject(1)).put(second().getJSONObject(2));c.prepare(rows,"u2","system");
        assertEquals(2,c.inputRows.length());assertEquals("peer",c.inputRows.getString(0));assertEquals("u2",c.inputRows.getString(1));assertFalse(c.toJson().has("inputRows"));
    }

}
