package org.telegram.ox.ui.chat;

import org.json.*;
import org.junit.Test;
import org.telegram.ox.*;
import org.telegram.ox.OxGroupConversation;
import org.telegram.ox.OxConversation;
import java.util.*;
import static org.junit.Assert.*;

public class OxGroupConversationTest {
    private static OxAgent agent(String id){OxAgent a=new OxAgent();a.id=id;a.name="成员"+id;return a;}
    private static OxChatEntry prompt(String id,String body)throws Exception{OxChatEntry u=new OxChatEntry("user",body,1);u.id=id;u.turnId=id;OxGroupConversation.prepare(u,Arrays.asList(agent("A"),agent("B")));return u;}
    private static List<OxGroupConversation.Job> jobs(OxChatEntry user)throws Exception{return OxGroupConversation.jobs(Collections.singletonList(user));}
    private static OxChatEntry reply(OxGroupConversation.Job job,String body)throws Exception{
        OxChatEntry row=new OxChatEntry("assistant",body,2);row.id=UUID.randomUUID().toString();row.turnId=job.id;row.ownerId=job.agentId;row.sender=job.name;row.kind="reply";row.contextMessage=new JSONObject().put("role","assistant").put("content",body).toString();return row;
    }
    private static final OxConversation.Attachments NO_MEDIA=new OxConversation.Attachments(){public String image(OxChatEntry e){return "image";}public String filePath(OxChatEntry e){return "attachments/file";}};
    private static JSONArray messages(List<OxChatEntry> source,OxGroupConversation.Job job)throws Exception{return OxConversation.messages(OxGroupConversation.history(source,job),0,job.userId,NO_MEDIA);}
    @Test public void memberSnapshotUsesUniqueStableJobsAndDoesNotFollowLaterMemberEdits()throws Exception{
        OxAgent a=agent("A"),b=agent("B");OxChatEntry u=new OxChatEntry("user","one",1);u.id="u";OxGroupConversation.prepare(u,Arrays.asList(a,b,a));
        List<OxGroupConversation.Job> slots=jobs(u);assertEquals(2,slots.size());assertNotEquals(slots.get(0).id,slots.get(1).id);a.name="renamed";assertEquals("成员A",jobs(u).get(0).name);assertEquals("u",slots.get(0).userId);
    }
    @Test public void completingOneMemberKeepsOtherMemberQueuedAndThenCompletesWholePrompt()throws Exception{
        OxChatEntry u=prompt("u","one");List<OxChatEntry> rows=Collections.singletonList(u);List<OxGroupConversation.Job> slots=jobs(u);
        OxGroupConversation.status(rows,slots.get(0).id,"sending",null);assertEquals("sending",u.delivery);
        OxGroupConversation.status(rows,slots.get(0).id,"complete",null);assertEquals("queued",u.delivery);
        OxGroupConversation.status(rows,slots.get(1).id,"complete",null);assertEquals("complete",u.delivery);
    }
    @Test public void failedMemberRetainsItsOwnErrorAndPartialAggregate()throws Exception{
        OxChatEntry u=prompt("u","one");List<OxChatEntry> rows=Collections.singletonList(u);List<OxGroupConversation.Job> slots=jobs(u);
        OxGroupConversation.status(rows,slots.get(0).id,"complete",null);OxGroupConversation.status(rows,slots.get(1).id,"failed","HTTP 503");
        assertEquals("partial",u.delivery);assertEquals("HTTP 503",jobs(u).get(1).error);assertEquals("",jobs(u).get(0).error);
    }
    @Test public void retryOnlyRestartsIncompleteMembersWithSameIdentities()throws Exception{
        OxChatEntry u=prompt("u","one");List<OxChatEntry> rows=Collections.singletonList(u);List<OxGroupConversation.Job> slots=jobs(u);
        OxGroupConversation.status(rows,slots.get(0).id,"complete",null);OxGroupConversation.status(rows,slots.get(1).id,"failed","error");OxGroupConversation.retry(rows,"u");
        assertEquals("complete",jobs(u).get(0).delivery);assertEquals("queued",jobs(u).get(1).delivery);assertEquals(slots.get(1).id,jobs(u).get(1).id);
    }
    @Test public void savedCanonicalReplyPreventsAnUncertainAckFromDuplicatingMemberRequest()throws Exception{
        OxChatEntry u=prompt("u","one");List<OxGroupConversation.Job> slots=jobs(u);List<OxChatEntry> rows=new ArrayList<>(Arrays.asList(u,reply(slots.get(0),"done")));
        OxGroupConversation.status(rows,slots.get(0).id,"interrupted","error");OxGroupConversation.retry(rows,slots.get(0).id);assertEquals("complete",jobs(u).get(0).delivery);
    }
    @Test public void cancellationIsScopedToOneParentOrOneMember()throws Exception{
        OxChatEntry a=prompt("a","one"),b=prompt("b","two");List<OxChatEntry> rows=Arrays.asList(a,b);String id=jobs(a).get(0).id;OxGroupConversation.cancel(rows,id);
        assertEquals("cancelled",jobs(a).get(0).delivery);assertEquals("queued",jobs(a).get(1).delivery);assertEquals("queued",b.delivery);
        OxGroupConversation.cancel(rows,"a");assertEquals("cancelled",a.delivery);assertEquals("queued",b.delivery);
    }
    @Test public void processRecoveryDoesNotRerunCompletedOrPendingMembers()throws Exception{
        OxChatEntry u=prompt("u","one");List<OxChatEntry> rows=Collections.singletonList(u);List<OxGroupConversation.Job> slots=jobs(u);
        OxGroupConversation.status(rows,slots.get(0).id,"complete",null);OxGroupConversation.recover(rows);
        assertEquals("complete",jobs(u).get(0).delivery);assertEquals("interrupted",jobs(u).get(1).delivery);assertEquals(slots.get(1).id,jobs(u).get(1).id);
    }
    @Test public void nextTurnContainsOwnHistoryAndAttributedPeersButOnlyOneCurrentPrompt()throws Exception{
        OxChatEntry a=prompt("a","one"),b=prompt("b","two");List<OxGroupConversation.Job> old=jobs(a),now=jobs(b);
        List<OxChatEntry> rows=Arrays.asList(a,reply(old.get(0),"A old"),reply(old.get(1),"B old"),b);
        JSONArray m=messages(rows,now.get(0));assertEquals(4,m.length());assertEquals("one",m.getJSONObject(0).getString("content"));assertEquals("assistant",m.getJSONObject(1).getString("role"));assertEquals("A old",m.getJSONObject(1).getString("content"));assertEquals("user",m.getJSONObject(2).getString("role"));assertTrue(m.getJSONObject(2).getString("content").contains("成员B"));assertTrue(m.getJSONObject(2).getString("content").endsWith("B old"));assertEquals("two",m.getJSONObject(3).getString("content"));
    }
    @Test public void laterMemberCannotSeeAnEarlierMembersAnswerToCurrentPrompt()throws Exception{
        OxChatEntry u=prompt("u","one");List<OxGroupConversation.Job> slots=jobs(u);JSONArray m=messages(Arrays.asList(u,reply(slots.get(0),"CURRENT_SECRET")),slots.get(1));assertEquals(1,m.length());assertFalse(m.toString().contains("CURRENT_SECRET"));
    }
    @Test public void ownToolsKeepWireIdsAndPeersToolsNeverLeakIntoOwnProtocol()throws Exception{
        OxChatEntry u=prompt("u","one");List<OxGroupConversation.Job> slots=jobs(u);OxChatEntry call=reply(slots.get(0),"call");call.kind="tool";call.contextMessage=new JSONObject().put("role","assistant").put("tool_calls",new JSONArray().put(new JSONObject().put("id","own-call").put("type","function").put("function",new JSONObject().put("name","read_file").put("arguments","{}")))).toString();
        OxChatEntry result=reply(slots.get(0),"tool");result.kind="tool";result.contextMessage=new JSONObject().put("role","tool").put("tool_call_id","own-call").put("content","real result").toString();List<OxChatEntry> rows=Arrays.asList(u,call,result);
        JSONArray own=messages(rows,slots.get(0));assertEquals(3,own.length());assertEquals("own-call",own.getJSONObject(2).getString("tool_call_id"));assertEquals(1,messages(rows,slots.get(1)).length());
    }
    @Test public void splitProjectionsUseOneRawMemberReplyWithNoRepeatedHistory()throws Exception{
        OxChatEntry a=prompt("a","one"),b=prompt("b","two");OxChatEntry raw=reply(jobs(a).get(0),"exact raw answer");raw.content="first";raw.kind="reply_segment";
        OxChatEntry piece=reply(jobs(a).get(0),"second");piece.contextMessage=null;piece.contextSkip=true;piece.kind="reply_segment";
        JSONArray m=messages(Arrays.asList(a,raw,piece,b),jobs(b).get(0));assertEquals(3,m.length());assertEquals("exact raw answer",m.getJSONObject(1).getString("content"));
    }
    @Test public void legacyGroupHistoryKeepsAttributionAndExactWhitespace()throws Exception{
        OxChatEntry old=new OxChatEntry("user"," old ",1);old.id="old";OxChatEntry own=new OxChatEntry("assistant","own",2);own.id="own";own.sender="成员A";OxChatEntry peer=new OxChatEntry("assistant","peer",3);peer.id="peer";peer.sender="成员B";OxChatEntry now=prompt("now"," next ");
        JSONArray m=messages(Arrays.asList(old,own,peer,now),jobs(now).get(0));assertEquals(4,m.length());assertEquals(" old ",m.getJSONObject(0).getString("content"));assertEquals("assistant",m.getJSONObject(1).getString("role"));assertTrue(m.getJSONObject(2).getString("content").contains("成员B"));assertEquals(" next ",m.getJSONObject(3).getString("content"));
    }
    @Test public void backgroundOwnershipFieldsAndWorkflowPendingReceiptRoundTrip()throws Exception{
        OxChatEntry e=new OxChatEntry("user","prompt",1);e.ownerId="A";e.unattended=true;e.origin="workflow:w";e.deliveryError="failure";OxChatEntry x=OxChatEntry.fromJsonArray(OxChatEntry.toJsonArray(Collections.singletonList(e))).get(0);
        assertEquals("A",x.ownerId);assertTrue(x.unattended);assertEquals("workflow:w",x.origin);assertEquals("failure",x.deliveryError);
        OxWorkflow w=new OxWorkflow("w","name","A","prompt");w.activeRunId="turn";w.activeAgentId="original-agent";assertEquals("turn",OxWorkflow.fromJson(w.toJson()).activeRunId);assertEquals("original-agent",OxWorkflow.fromJson(w.toJson()).activeAgentId);
    }
    @Test public void invalidMemberStateFailsRatherThanCreatingAnEmptyHistory()throws Exception{
        OxChatEntry e=prompt("u","one");e.payload="{invalid";try{OxGroupConversation.jobs(Collections.singletonList(e));fail();}catch(JSONException expected){}
    }
}
