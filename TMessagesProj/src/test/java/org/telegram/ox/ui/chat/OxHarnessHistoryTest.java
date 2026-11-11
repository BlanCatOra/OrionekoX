package org.telegram.ox.ui.chat;
import org.json.*;
import org.junit.Test;
import org.telegram.ox.OxChatEntry;
import org.telegram.ox.OxConversation;
import java.util.*;
import static org.junit.Assert.*;
public class OxHarnessHistoryTest {
    private OxChatEntry row(String id,String turn,String role,String body){OxChatEntry e=new OxChatEntry(role,body,1);e.id=id;e.turnId=turn;return e;}
    @Test public void canonicalRawSurvivesWhileDisplaySegmentsAreSkipped()throws Exception{
        OxChatEntry u=row("u","u","user","问"),a=row("a","u","assistant","显示第一段");a.contextMessage=new JSONObject().put("role","assistant").put("content","完整\r\n```txt\na,b!\n```\n原文  ").toString();OxChatEntry segment=row("s","u","assistant","第二段");segment.contextSkip=true;
        List<OxChatEntry> source=Arrays.asList(u,a,segment);JSONArray rows=OxConversation.harnessRows(OxConversation.history(source,"u"),"u");assertEquals(2,rows.length());assertEquals(new JSONObject(a.contextMessage).getString("content"),rows.getJSONObject(1).getString("content"));assertTrue(rows.getJSONObject(1).getBoolean("final"));assertEquals("u",rows.getJSONObject(1).getString("turn"));
    }
    @Test public void nativeToolDisplayNeverBecomesAssistantProse()throws Exception{
        OxChatEntry u=row("u","u","user","问"),tool=row("t","u","assistant","工具卡");tool.kind="tool";tool.contextSkip=true;JSONArray rows=OxConversation.harnessRows(OxConversation.history(Arrays.asList(u,tool),"u"),"u");assertEquals(1,rows.length());
    }
    @Test public void currentAttachmentIsExplicitlyRejectedInsteadOfDroppingIt()throws Exception{
        OxChatEntry u=row("u","u","user","看附件");u.filePath="/owned/test.txt";
        try{OxConversation.harnessRows(Arrays.asList(u),"u");fail();}catch(java.io.IOException expected){assertTrue(expected.getMessage().contains("正文与附件已保留"));}
        assertEquals("/owned/test.txt",u.filePath);assertEquals("看附件",u.content);
    }
    @Test public void quotedTextAndHistoricalAttachmentAreHonestRemoteContext()throws Exception{
        OxChatEntry old=row("old","old","user","旧正文"),u=row("u","u","user","新正文");old.imagePath="/owned/local.png";old.fileName="旧图.png";u.replyToText="引用内容";u.replyToSender="自己";
        JSONArray rows=OxConversation.harnessRows(Arrays.asList(old,u),"u");String text=rows.toString();assertTrue(text.contains("旧图.png"));assertFalse(rows.getJSONObject(0).has("attachment"));assertFalse(text.contains("/owned"));assertTrue(rows.getJSONObject(1).getString("content").contains("引用内容"));
    }
    @Test public void actualManifestResolverKeepsAttachmentIdentityStableAcrossCurrentAndHistoricalRows()throws Exception{
        OxChatEntry old=row("old","old","user","原图附言"),next=row("next","next","user","下一句");old.imagePath="/owned/local.png";old.fileName="原图.png";
        JSONObject manifest=new JSONObject().put("id","remote-id").put("sha256","a".repeat(64)).put("source","b".repeat(64)).put("bytes",12).put("name","原图.png").put("mime","image/png").put("kind","image");
        JSONArray first=OxConversation.harnessRows(Arrays.asList(old),"old",e->manifest),later=OxConversation.harnessRows(Arrays.asList(old,next),"next",e->manifest);
        assertEquals(first.getJSONObject(0).getString("content"),later.getJSONObject(0).getString("content"));assertEquals("remote-id",first.getJSONObject(0).getJSONObject("attachment").getString("id"));assertTrue(first.getJSONObject(0).getString("content").startsWith("原图附言"));assertFalse(first.toString().contains("/owned"));
    }

}
