package org.telegram.ox.ui.chat;

import org.json.*;
import org.junit.Test;
import org.telegram.ox.OxChatEntry;
import org.telegram.ox.OxConversation;
import java.io.IOException;
import java.util.*;
import static org.junit.Assert.*;

public class OxConversationTest {
    private static OxChatEntry user(String id,String text){OxChatEntry e=new OxChatEntry("user",text,1);e.id=id;e.turnId=id;return e;}
    private static OxChatEntry answer(String id,String turn,String text)throws Exception{
        OxChatEntry e=new OxChatEntry("assistant",text,2);e.id=id;e.turnId=turn;
        e.contextMessage=new JSONObject().put("role","assistant").put("content",text).toString();return e;
    }
    private static OxChatEntry wire(String id,String turn,JSONObject message){OxChatEntry e=new OxChatEntry("assistant","tool display",2);e.id=id;e.turnId=turn;e.kind="tool";e.contextMessage=message.toString();return e;}
    private static JSONObject call()throws Exception{return new JSONObject().put("role","assistant").put("tool_calls",new JSONArray().put(new JSONObject().put("id","call-a").put("type","function").put("function",new JSONObject().put("name","read_file").put("arguments","{\"path\":\"a.txt\"}"))));}
    private static final OxConversation.Attachments FILES=new OxConversation.Attachments(){
        public String image(OxChatEntry e)throws IOException{if(e.imagePath.contains("missing"))throw new IOException("missing");return "data:image/png;base64,AQID";}
        public String filePath(OxChatEntry e){return e.filePath.contains("outside")?null:"attachments/sample.txt";}
    };
    private static JSONArray prepare(List<OxChatEntry> entries,String current,int from)throws Exception{return OxConversation.messages(OxConversation.history(entries,current),from,current,FILES);}

    @Test public void coldHistoryRestoresBothSidesAndAppendsCurrentUserOnce()throws Exception{
        JSONArray messages=prepare(Arrays.asList(user("a","one"),answer("reply","a","answer"),user("b","two")),"b",0);
        assertEquals(3,messages.length());assertEquals("one",messages.getJSONObject(0).getString("content"));
        assertEquals("assistant",messages.getJSONObject(1).getString("role"));assertEquals("answer",messages.getJSONObject(1).getString("content"));
        assertEquals("two",messages.getJSONObject(2).getString("content"));
    }
    @Test public void responseStoredAfterQueuedUserStillBelongsBeforeThatUsersRequest()throws Exception{
        JSONArray messages=prepare(Arrays.asList(user("a","one"),user("b","two"),answer("reply","a","answer")),"b",0);
        assertEquals("answer",messages.getJSONObject(1).getString("content"));assertEquals("two",messages.getJSONObject(2).getString("content"));
    }
    @Test public void futureQueuedInputCannotLeakIntoTheActiveTurn()throws Exception{
        JSONArray messages=prepare(Arrays.asList(user("a","one"),user("b","FUTURE")),"a",0);
        assertEquals(1,messages.length());assertFalse(messages.toString().contains("FUTURE"));
    }
    @Test public void splitProjectionUsesOneExactRawReplyAndRetainsStableRows()throws Exception{
        String raw="  first\n\n```java\nx();\n```\n尾部🙂  ";OxChatEntry first=answer("first","a",raw);first.content="first";first.availableAt=200;
        OxChatEntry second=answer("second","a","second");second.contextMessage=null;second.contextSkip=true;second.availableAt=500;
        List<OxChatEntry> source=Arrays.asList(user("a","one"),first,second,user("b","two"));
        JSONArray messages=prepare(source,"b",0);assertEquals(3,messages.length());assertEquals(raw,messages.getJSONObject(1).getString("content"));
        assertEquals(2,OxConversation.visible(source,100).size());assertEquals(3,OxConversation.visible(source,250).size());
        assertEquals(4,OxConversation.visible(source,600).size());assertEquals("second",second.id);
    }
    @Test public void contextWindowCannotStartInsideAToolExchange()throws Exception{
        JSONObject result=new JSONObject().put("role","tool").put("tool_call_id","call-a").put("content","real result");
        List<OxChatEntry> source=Arrays.asList(user("a","one"),wire("call","a",call()),wire("result","a",result),answer("reply","a","done"),user("b","two"));
        JSONArray messages=prepare(source,"b",2);assertEquals(5,messages.length());
        assertEquals("call-a",messages.getJSONObject(1).getJSONArray("tool_calls").getJSONObject(0).getString("id"));
        assertEquals("real result",messages.getJSONObject(2).getString("content"));assertEquals("two",messages.getJSONObject(4).getString("content"));
    }
    @Test public void interruptedToolGetsAnExplicitUnknownOutcomeWithoutReexecutingIt()throws Exception{
        List<OxChatEntry> source=Arrays.asList(user("a","one"),wire("call","a",call()),user("b","two"));
        JSONArray first=prepare(source,"b",0),again=prepare(source,"b",0);
        assertEquals(first.toString(),again.toString());assertEquals(4,first.length());
        JSONObject recovery=first.getJSONObject(2);assertEquals("tool",recovery.getString("role"));assertEquals("call-a",recovery.getString("tool_call_id"));
        assertTrue(recovery.getString("content").contains("Execution outcome is unknown"));assertEquals(3,source.size());
    }
    /**
     * A tool-produced image is appended as a user message with image_url parts,
     * because OpenAI tool messages can only carry text. That message must be
     * replayable: rejecting it used to kill the whole conversation on the next
     * turn with "历史模型消息类型无效".
     */
    @Test public void toolProducedImageMessageSurvivesHistoryReplay()throws Exception{
        JSONObject callMsg=call();
        JSONObject result=new JSONObject().put("role","tool").put("tool_call_id","call-a")
                .put("content","image a.png (10x10, 200 bytes, image/jpeg)");
        JSONArray parts=new JSONArray()
                .put(new JSONObject().put("type","text").put("text","（工具返回的图片，供你查看。）"))
                .put(new JSONObject().put("type","image_url")
                        .put("image_url",new JSONObject().put("url","data:image/jpeg;base64,AQID")));
        OxChatEntry image=new OxChatEntry("user","",3);
        image.id="img";image.turnId="a";image.kind="tool_image";
        image.contextMessage=new JSONObject().put("role","user").put("content",parts).toString();

        List<OxChatEntry> source=Arrays.asList(user("a","看这张图"),wire("call","a",callMsg),
                wire("result","a",result),image,answer("reply","a","看到了"),user("b","下一句"));

        // Must not throw.
        JSONArray messages=prepare(source,"b",0);
        StringBuilder dump=new StringBuilder();
        for(int i=0;i<messages.length();i++)dump.append(i).append(':').append(messages.getJSONObject(i).getString("role")).append(' ');
        assertEquals(dump.toString(),6,messages.length());
        // Order: user, assistant(tool_calls), tool(result), assistant(reply), user(image), user(next)
        JSONObject replayed=messages.getJSONObject(4);
        assertEquals(dump.toString(),"user",replayed.getString("role"));
        assertEquals("image_url",replayed.getJSONArray("content").getJSONObject(1).getString("type"));
        assertEquals("下一句",messages.getJSONObject(5).getString("content"));
    }

    @Test public void orphanToolResultsFailInsteadOfProducingInvalidProtocol()throws Exception{
        JSONObject result=new JSONObject().put("role","tool").put("tool_call_id","orphan").put("content","value");
        try{prepare(Arrays.asList(user("a","one"),wire("result","a",result)),"a",0);fail();}catch(IOException expected){}
    }
    @Test public void quotedTextAndWhitespaceSurviveProjection()throws Exception{
        OxChatEntry entry=user("a","  code\nline\n");entry.replyToSender="栖栖";entry.replyToText="引用🙂";
        String text=prepare(Collections.singletonList(entry),"a",0).getJSONObject(0).getString("content");
        assertTrue(text.startsWith("（回复 栖栖：「引用🙂」）\n"));assertTrue(text.endsWith(entry.content));
    }
    @Test public void imagesAreRebuiltFromDurableDescriptors()throws Exception{
        OxChatEntry entry=user("a","caption");entry.imagePath="/owned/photo.png";
        JSONArray parts=prepare(Collections.singletonList(entry),"a",0).getJSONObject(0).getJSONArray("content");
        assertEquals("caption",parts.getJSONObject(0).getString("text"));assertEquals("data:image/png;base64,AQID",parts.getJSONObject(1).getJSONObject("image_url").getString("url"));
    }
    @Test public void missingCurrentImageBlocksSendButMissingOldImageIsExplicit()throws Exception{
        OxChatEntry image=user("a","photo");image.imagePath="/missing/photo.png";image.fileName="photo.png";
        try{prepare(Collections.singletonList(image),"a",0);fail();}catch(IOException expected){}
        String text=prepare(Arrays.asList(image,user("b","next")),"b",0).getJSONObject(0).getString("content");assertTrue(text.contains("photo.png"));assertTrue(text.contains("不可读取"));
    }
    @Test public void filePromptUsesVerifiedWorkspacePath()throws Exception{
        OxChatEntry file=user("a","caption");file.fileName="sample.txt";file.filePath="/owned/sample.txt";
        String text=prepare(Collections.singletonList(file),"a",0).getJSONObject(0).getString("content");assertTrue(text.contains("attachments/sample.txt"));
        file.filePath="/outside/sample.txt";text=prepare(Collections.singletonList(file),"a",0).getJSONObject(0).getString("content");assertFalse(text.contains("attachments/"));assertTrue(text.contains("不可读取"));
    }
    @Test public void newQueueAndContextFieldsRoundTripWithoutChangingLegacyDefaults()throws Exception{
        OxChatEntry entry=answer("reply","a","raw");entry.contextSkip=true;entry.availableAt=55;entry.delivery="complete";entry.attachmentMime="image/png";
        OxChatEntry restored=OxChatEntry.fromJsonArray(OxChatEntry.toJsonArray(Collections.singletonList(entry))).get(0);
        assertEquals(entry.contextMessage,restored.contextMessage);assertEquals("a",restored.turnId);assertTrue(restored.contextSkip);assertEquals(55,restored.availableAt);assertEquals("complete",restored.delivery);assertEquals("image/png",restored.attachmentMime);
        OxChatEntry legacy=OxChatEntry.fromJsonArray(new JSONArray("[{\"role\":\"user\",\"content\":\"old\",\"ts\":1}]")).get(0);assertNull(legacy.turnId);assertFalse(legacy.contextSkip);assertEquals(0,legacy.availableAt);
    }
    @Test public void deletingSplitProjectionRemovesItsCanonicalReplyButPreservesOtherTurns()throws Exception{
        OxChatEntry first=answer("r1","a","raw");first.kind="reply_segment";
        OxChatEntry second=answer("r2","a","piece");second.kind="reply_segment";second.contextSkip=true;
        List<OxChatEntry> rows=new ArrayList<>(Arrays.asList(user("a","one"),first,second,user("b","two")));
        OxConversation.delete(rows,second);assertEquals(2,rows.size());assertEquals("a",rows.get(0).id);assertEquals("b",rows.get(1).id);
    }
    @Test public void deletingToolTraceRemovesCallAndResultAndDeletingUserRemovesWholeTurn()throws Exception{
        OxChatEntry u=user("a","one"),c=wire("call","a",call()),r=wire("result","a",new JSONObject().put("role","tool").put("tool_call_id","call-a").put("content","ok")),a=answer("answer","a","done"),b=user("b","two");
        List<OxChatEntry> rows=new ArrayList<>(Arrays.asList(u,c,r,a,b));OxConversation.delete(rows,r);
        assertEquals(3,rows.size());assertEquals("answer",rows.get(1).id);
        OxConversation.delete(rows,u);assertEquals(1,rows.size());assertEquals("b",rows.get(0).id);
    }
    @Test public void starUsesStableIdAndOnlyUpdatesLatestStoredMetadata()throws Exception{
        OxChatEntry entry=user("stable","edited content");entry.tags="custom,★";
        List<OxChatEntry> rows=Collections.singletonList(entry);OxConversation.toggleStar(rows,"stable");assertEquals("custom",entry.tags);
        entry.tags="new";OxConversation.toggleStar(rows,"stable");assertEquals("new,★",entry.tags);assertEquals("stable",entry.id);
    }

    @Test public void cancelledQueuedPromptDoesNotBecomeLaterModelContext()throws Exception{
        OxChatEntry cancelled=user("b","NEVER_DELIVERED");cancelled.delivery="cancelled";
        JSONArray messages=prepare(Arrays.asList(user("a","one"),answer("r","a","done"),cancelled,user("c","next")),"c",0);
        assertEquals(3,messages.length());assertFalse(messages.toString().contains("NEVER_DELIVERED"));
    }

}
