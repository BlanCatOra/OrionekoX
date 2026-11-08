package org.telegram.ox.ui.chat;
import org.telegram.ox.OxChatEntry;
import org.json.*;
import org.junit.Test;
import java.util.*;
import static org.junit.Assert.*;
public class OxAttachmentDigestTest {
    @Test public void originalDigestAndAttachmentMetadataSurviveJournalRoundTrip()throws Exception{
        OxChatEntry original=new OxChatEntry("user","原始附言",42);original.id="stable-message";original.filePath="/owned/附件.bin";original.fileName="原附件.bin";original.attachmentMime="application/octet-stream";original.attachmentSha256="a".repeat(64);original.attachmentBytes=42;
        OxChatEntry restored=OxChatEntry.fromJsonArray(OxChatEntry.toJsonArray(Collections.singletonList(original))).get(0);assertEquals(original.attachmentSha256,restored.attachmentSha256);assertEquals(42,restored.attachmentBytes);assertEquals(original.filePath,restored.filePath);assertEquals(original.fileName,restored.fileName);assertEquals(original.id,restored.id);assertEquals(original.content,restored.content);
    }
    @Test public void legacyMessageDoesNotInventAnOriginalDigest()throws Exception{
        JSONArray legacy=new JSONArray().put(new JSONObject().put("role","user").put("content","旧附件").put("ts",1).put("file_path","/owned/old.txt"));OxChatEntry restored=OxChatEntry.fromJsonArray(legacy).get(0);assertNull(restored.attachmentSha256);assertEquals(-1,restored.attachmentBytes);assertFalse(OxChatEntry.toJsonArray(Collections.singletonList(restored)).getJSONObject(0).has("attachment_sha256"));
    }
}
