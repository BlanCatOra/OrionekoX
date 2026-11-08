package org.telegram.ox.ui.chat;

import org.junit.Test;
import org.telegram.ox.OxChatEntry;
import java.util.Collections;
import static org.junit.Assert.*;

public class OxAttachmentHistoryTest {
    @Test public void imageNameAndStableIdSurviveJsonRoundTrip()throws Exception{
        OxChatEntry entry=new OxChatEntry("user","",123,"/owned/photo.jpeg");
        entry.fileName="相机照片🙂.jpeg";entry.id="attachment-id";
        OxChatEntry restored=OxChatEntry.fromJsonArray(OxChatEntry.toJsonArray(Collections.singletonList(entry))).get(0);
        assertEquals(entry.fileName,restored.fileName);assertEquals(entry.id,restored.id);
        assertEquals(entry.imagePath,restored.imagePath);assertNull(restored.filePath);
    }
    @Test public void oldImageWithoutFileNameIsStillReadable()throws Exception{
        OxChatEntry entry=new OxChatEntry("user","caption",123,"/owned/legacy.png");
        OxChatEntry restored=OxChatEntry.fromJsonArray(OxChatEntry.toJsonArray(Collections.singletonList(entry))).get(0);
        assertNull(restored.fileName);assertEquals(ChatMessage.Kind.IMAGE,ChatMessage.of(restored,"dialog").kind);
    }
    @Test public void captionCannotTurnAttachmentIntoAWorkingOrToolRow(){
        for(String caption:new String[]{"thinking", "✓ tool_calling", "待发送…"}){
            OxChatEntry image=new OxChatEntry("user",caption,123,"/owned/photo.png");
            OxChatEntry file=new OxChatEntry("user",caption,124);file.filePath="/owned/file.txt";
            assertEquals(ChatMessage.Kind.IMAGE,ChatMessage.of(image,"dialog").kind);
            assertEquals(ChatMessage.Kind.FILE,ChatMessage.of(file,"dialog").kind);
        }
    }
}
