package org.telegram.ox.ui.chat;

import org.junit.Test;
import org.telegram.ox.OxChatEntry;
import static org.junit.Assert.*;

public class ChatMessageKindTest {
    private ChatMessage.Kind kind(String role,String text,String declared,String payload,String wire){
        OxChatEntry row=new OxChatEntry(role,text,1);row.id="kind-test";row.kind=declared;row.payload=payload;row.contextMessage=wire;
        return ChatMessage.of(row,"kind-fixture").kind;
    }
    @Test public void userPunctuationCannotEraseBody(){
        for(String text:new String[]{"好的…","thinking about it","✓ 已完成","✗ 这只是引文","说明 tool_calling 的含义"})
            assertEquals(text,ChatMessage.Kind.TEXT,kind("user",text,"text",null,null));
    }
    @Test public void untypedAssistantTextIsNotAStatusProtocol(){
        for(String text:new String[]{"稍等…","thinking is a word","✓ 这是一段列表","tool_calling appears in docs"})
            assertEquals(ChatMessage.Kind.TEXT,kind("assistant",text,null,null,null));
    }
    @Test public void actualTypedToolNeedsNoMagicBodyPrefix(){
        assertEquals(ChatMessage.Kind.TOOL,kind("assistant","原始记录","tool",null,null));
    }
    @Test public void declaredWorkingStateRemainsAvailable(){
        assertEquals(ChatMessage.Kind.WORKING,kind("assistant","正在处理","working",null,null));
    }
    @Test public void canonicalReplyDoesNotBecomeToolEvenWithPayload(){
        assertEquals(ChatMessage.Kind.TEXT,kind("assistant","tool_calling", "reply","{\"t\":\"x\",\"b\":\"y\",\"e\":false}",null));
    }
    @Test public void legacyWireCallAndResultStillDisplayAsTools(){
        assertEquals(ChatMessage.Kind.TOOL,kind("assistant","legacy","text",null,"{\"role\":\"assistant\",\"tool_calls\":[{\"id\":\"call-1\",\"function\":{\"name\":\"read_file\",\"arguments\":\"{}\"}}]}"));
        assertEquals(ChatMessage.Kind.TOOL,kind("assistant","legacy","text",null,"{\"role\":\"tool\",\"content\":\"result\"}"));
    }
    @Test public void legacyTypedPayloadIsRecognizedWithoutRewriting(){
        assertEquals(ChatMessage.Kind.TOOL,kind("assistant","legacy",null,"{\"t\":\"read_file\",\"b\":\"result\",\"e\":false}",null));
        assertEquals(ChatMessage.Kind.TOOL,kind("assistant","legacy",null,"{\"harness_event\":{\"type\":\"tool_result\"}}",null));
    }
    @Test public void ordinaryMetadataDoesNotImplyTool(){
        assertEquals(ChatMessage.Kind.TEXT,kind("assistant","memo",null,"{\"t\":\"title\",\"b\":\"body\"}",null));
    }
    @Test public void userLiteralMetadataCannotHideUserBody(){
        assertEquals(ChatMessage.Kind.TEXT,kind("user","source text","text","{\"t\":\"x\",\"b\":\"y\",\"e\":false}","{\"role\":\"tool\"}"));
    }
    @Test public void brokenOptionalMetadataKeepsReadableBody(){
        assertEquals(ChatMessage.Kind.TEXT,kind("assistant","visible","text","{broken",null));
    }
    @Test public void emptyToolListDoesNotHideOrdinaryAssistantText(){
        assertEquals(ChatMessage.Kind.TEXT,kind("assistant","visible","text",null,"{\"role\":\"assistant\",\"tool_calls\":[]}"));
    }
    @Test public void malformedWireDoesNotMaskValidLegacyPayload(){
        assertEquals(ChatMessage.Kind.TOOL,kind("assistant","visible",null,"{\"t\":\"x\",\"b\":\"y\",\"e\":false}","{broken"));
    }
}
