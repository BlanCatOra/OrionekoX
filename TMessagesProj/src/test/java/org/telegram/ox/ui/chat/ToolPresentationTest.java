package org.telegram.ox.ui.chat;

import org.junit.Test;
import org.telegram.ox.OxChatEntry;
import static org.junit.Assert.*;

public class ToolPresentationTest {
    private OxChatEntry row(String payload,String wire){
        OxChatEntry entry=new OxChatEntry("assistant","✓ tool_calling · legacy",1);
        entry.kind="tool";entry.payload=payload;entry.contextMessage=wire;return entry;
    }
    @Test public void nativeCallIsARequestRegardlessOfLegacyCheckmark(){
        OxChatEntry e=row("{\"harness_event\":{\"type\":\"tool_call\",\"id\":\"real-1\",\"name\":\"read_file\",\"arguments\":\"  { }\\n\"},\"e\":true}",null);
        ToolPresentation t=ToolPresentation.of(e);
        assertEquals(ToolPresentation.State.CALL,t.state);assertEquals("调用请求",t.label());
        assertEquals("read_file",t.name);assertEquals("real-1",t.identity);
        assertEquals("  { }\n",t.body);assertEquals(e.payload,t.source);
    }
    @Test public void nativeErrorComesFromActualResultFlag(){
        ToolPresentation t=ToolPresentation.of(row("{\"harness_event\":{\"type\":\"tool_result\",\"is_error\":true,\"content\":\"access denied\"},\"e\":false}",null));
        assertEquals(ToolPresentation.State.FAILED,t.state);assertEquals("执行失败",t.label());
    }
    @Test public void nativeResultDoesNotInheritUnrelatedLegacyErrorPrefix(){
        OxChatEntry e=row("{\"harness_event\":{\"type\":\"tool_result\",\"is_error\":false,\"content\":\"error: is literal file text\"}}",null);e.content="✗ tool_calling";
        ToolPresentation t=ToolPresentation.of(e);assertEquals(ToolPresentation.State.RESULT,t.state);assertEquals("返回结果",t.label());
    }
    @Test public void untypedNativeEventIsNotMisreportedAsToolSuccess(){
        ToolPresentation t=ToolPresentation.of(row("{\"harness_event\":{\"type\":\"permission\",\"request_id\":\"actual\"}}",null));
        assertEquals(ToolPresentation.State.EVENT,t.state);assertEquals("",t.identity);assertTrue(t.body.contains("actual"));
    }
    @Test public void apiCallKeepsActualArgumentsAndIdentity(){
        String wire="{\"role\":\"assistant\",\"content\":null,\"tool_calls\":[{\"id\":\"real-call\",\"function\":{\"name\":\"shell\",\"arguments\":\" {\\\"cmd\\\":\\\"ls\\\"} \\n\"}}]}";
        ToolPresentation t=ToolPresentation.of(row(null,wire));assertEquals(ToolPresentation.State.CALL,t.state);
        assertEquals("shell",t.name);assertEquals("real-call",t.identity);assertEquals(" {\"cmd\":\"ls\"} \n",t.body);assertEquals(wire,t.source);
    }
    @Test public void multipleApiCallsRetainAllOriginalWireRatherThanFirstOnly(){
        String wire="{\"role\":\"assistant\",\"tool_calls\":[{\"id\":\"one\"},{\"id\":\"two\"}]}";
        ToolPresentation t=ToolPresentation.of(row(null,wire));assertEquals(ToolPresentation.State.CALL,t.state);
        assertEquals("2 个工具请求",t.name);assertEquals("",t.identity);assertEquals(wire,t.source);assertEquals(wire,t.body);assertEquals("复制请求",t.copyLabel());
    }
    @Test public void apiResultIsNeutralEvenWhenOutputStartsWithError(){
        ToolPresentation t=ToolPresentation.of(row(null,"{\"role\":\"tool\",\"tool_call_id\":\"real-call\",\"content\":\"error: example\\n\"}"));
        assertEquals(ToolPresentation.State.UNVERIFIED,t.state);assertEquals("real-call",t.identity);assertEquals("error: example\n",t.body);
    }
    @Test public void legacyGuessedFailureIsPreservedWithoutCertifyingFailure(){
        ToolPresentation t=ToolPresentation.of(row("{\"t\":\"工具结果\",\"b\":\"denied\",\"e\":true}","{\"role\":\"tool\",\"content\":\"denied\"}"));
        assertEquals(ToolPresentation.State.UNVERIFIED,t.state);assertEquals("denied",t.body);assertFalse(t.failure());
    }
    @Test public void missingIdsStayMissing(){
        ToolPresentation t=ToolPresentation.of(row("{\"harness_event\":{\"type\":\"tool_call\",\"name\":\"read_file\"}}",null));assertEquals("",t.identity);
    }
    @Test public void legacyMetadataDoesNotCertifySuccess(){
        ToolPresentation t=ToolPresentation.of(row("{\"t\":\"old\",\"b\":\"output\",\"e\":false}",null));assertEquals(ToolPresentation.State.UNKNOWN,t.state);assertEquals("output",t.body);
    }
    @Test public void malformedWireStillUsesValidPayload(){
        ToolPresentation t=ToolPresentation.of(row("{\"t\":\"old\",\"b\":\"visible\",\"e\":true}","{broken"));assertEquals(ToolPresentation.State.UNKNOWN,t.state);assertEquals("visible",t.body);
    }
    @Test public void unreadableMetadataKeepsOriginalReadableAndCopyable(){
        OxChatEntry e=row("{broken","{broken");ToolPresentation t=ToolPresentation.of(e);assertEquals(ToolPresentation.State.UNKNOWN,t.state);assertEquals(e.content,t.body);assertEquals(e.payload,t.source);
    }
    @Test public void presentationCannotMutateStoredWireOrBody(){
        OxChatEntry e=row("{\"harness_event\":{\"type\":\"tool_result\",\"content\":\"  x\\n\\n\"}}",null);String before=e.payload,body=e.content;
        ToolPresentation t=ToolPresentation.of(e);assertEquals("  x\n\n",t.body);assertEquals(before,e.payload);assertEquals(body,e.content);assertNull(e.contextMessage);
    }
    @Test public void apiExplanationIsNotPartOfCopiedArguments(){
        String wire="{\"role\":\"assistant\",\"content\":\"我先读取回归工作区的文件。\",\"tool_calls\":[{\"id\":\"real-call\",\"function\":{\"name\":\"read_file\",\"arguments\":\"{\\\"path\\\":\\\"fixture.txt\\\"}\"}}]}";
        ToolPresentation t=ToolPresentation.of(row(null,wire));
        assertEquals("{\"path\":\"fixture.txt\"}",t.body);assertEquals(wire,t.source);
        assertEquals("我先读取回归工作区的文件。",t.explanation);assertEquals("复制参数",t.copyLabel());
    }
    private OxChatEntry typed(org.telegram.ox.OxToolResult.State state,String output)throws Exception{
        org.telegram.ox.OxToolResult outcome=org.telegram.ox.OxToolResult.of(state,output,"execution");String model=outcome.modelContent();
        OxChatEntry e=row(null,new org.json.JSONObject().put("role","tool").put("tool_call_id","actual-id").put("content",model).toString());
        e.payload=new org.json.JSONObject().put("t","read_file").put("b",output).put("e",true)
                .put("result",outcome.metadata("read_file","actual-id",model)).toString();return e;
    }
    @Test public void typedSuccessWinsOverLegacyFlagAndBodyPrefix()throws Exception{
        ToolPresentation t=ToolPresentation.of(typed(org.telegram.ox.OxToolResult.State.SUCCEEDED,"error: 正常文件原文"));assertEquals(ToolPresentation.State.RESULT,t.state);assertFalse(t.failure());
    }
    @Test public void typedDenialIsDifferentFromAnExecutionException()throws Exception{
        ToolPresentation t=ToolPresentation.of(typed(org.telegram.ox.OxToolResult.State.DENIED,"denied by user"));assertEquals("已拒绝",t.label());assertTrue(t.failure());
        assertEquals("执行失败",ToolPresentation.of(typed(org.telegram.ox.OxToolResult.State.FAILED,"plain message")).label());
    }
    @Test public void typedTimeoutAndAcceptedAreNotSuccess()throws Exception{
        assertEquals("执行超时",ToolPresentation.of(typed(org.telegram.ox.OxToolResult.State.TIMED_OUT,"timeout")).label());
        ToolPresentation accepted=ToolPresentation.of(typed(org.telegram.ox.OxToolResult.State.ACCEPTED,"dispatched"));assertEquals("已提交",accepted.label());assertFalse(accepted.failure());
    }
    @Test public void staleTypedMetadataCannotBorrowAPreviousOutcome()throws Exception{
        OxChatEntry e=typed(org.telegram.ox.OxToolResult.State.FAILED,"failed");e.contextMessage="{\"role\":\"tool\",\"tool_call_id\":\"different\",\"content\":\"failed\"}";
        assertEquals(ToolPresentation.State.UNVERIFIED,ToolPresentation.of(e).state);
    }
    @Test public void canonicalStructuredStatusRendersAndCopiesOnlyTheOriginalOutput()throws Exception{
        String raw="error: 只是原文\r\n";org.telegram.ox.OxToolResult result=org.telegram.ox.OxToolResult.succeeded(raw);String model=result.modelContent();
        String wire=new org.json.JSONObject().put("role","tool").put("tool_call_id","actual").put("content",model).toString();
        OxChatEntry e=row(new org.json.JSONObject().put("b",raw).put("result",result.metadata("read_file","actual",model)).toString(),wire);
        ToolPresentation p=ToolPresentation.of(e);assertEquals(ToolPresentation.State.RESULT,p.state);assertEquals(raw,p.body);assertEquals(wire,p.source);
    }
}
