package org.telegram.ox;

import org.json.JSONObject;
import org.junit.Test;
import static org.junit.Assert.*;

public class OxToolResultTest {
    @Test public void literalFailureWordsAreNotOutcomeTags()throws Exception{
        for(String output:new String[]{"error: 文件原文\r\n\n","denied is a word","✓","✗","timeout"}){
            OxToolResult r=OxToolResult.succeeded(output);assertFalse(r.failed());assertEquals(output,r.output);
            assertEquals(OxToolResult.State.SUCCEEDED,OxToolResult.fromMetadata(r.metadata("read_file","actual-1"),"actual-1",output,r.modelContent()).state);
        }
    }
    @Test public void everyStateRoundTripsWithoutChangingOutput()throws Exception{
        for(OxToolResult.State state:OxToolResult.State.values()){
            String body="  中文🙂\r\n\n";OxToolResult r=OxToolResult.of(state,body,"test_contract");
            OxToolResult read=OxToolResult.fromMetadata(r.metadata("actual_tool","actual-id"),"actual-id",body,r.modelContent());
            assertNotNull(read);assertEquals(state,read.state);assertEquals(body,read.output);
        }
    }
    @Test public void differentCallCannotBorrowStatus()throws Exception{
        JSONObject m=OxToolResult.succeeded("body").metadata("file","id-a");assertNull(OxToolResult.fromMetadata(m,"id-b","body",OxToolResult.succeeded("body").modelContent()));
    }
    @Test public void modifiedOutputCannotBorrowStatus()throws Exception{
        JSONObject m=OxToolResult.succeeded("body\r\n").metadata("file","id-a");assertNull(OxToolResult.fromMetadata(m,"id-a","body\n",OxToolResult.succeeded("body\r\n").modelContent()));
    }
    @Test public void unsupportedMetadataStaysUnknown()throws Exception{
        JSONObject m=OxToolResult.succeeded("body").metadata("file","id-a");m.put("version",2);assertNull(OxToolResult.fromMetadata(m,"id-a","body",OxToolResult.succeeded("body").modelContent()));
    }
    @Test public void unknownStateIsNotReinterpretedAsSuccess()throws Exception{
        JSONObject m=OxToolResult.succeeded("body").metadata("file","id-a");m.put("status","complete_maybe");assertNull(OxToolResult.fromMetadata(m,"id-a","body",OxToolResult.succeeded("body").modelContent()));
    }
    @Test public void missingFieldsDoNotCertifyAnOutcome()throws Exception{
        for(String field:new String[]{"tool","source","call_id","output_sha256","model_content_sha256","status"}){
            JSONObject m=OxToolResult.succeeded("body").metadata("file","id-a");m.remove(field);assertNull(field,OxToolResult.fromMetadata(m,"id-a","body",OxToolResult.succeeded("body").modelContent()));
        }
    }
    @Test public void failureFlagComesFromExplicitOutcome(){
        assertTrue(OxToolResult.failed("plain output","exception").failed());
        assertTrue(OxToolResult.denied("not executed","policy").failed());
        assertTrue(OxToolResult.of(OxToolResult.State.TIMED_OUT,"still running?","deadline").failed());
        assertFalse(OxToolResult.unknown("error: not a protocol").failed());
        assertFalse(OxToolResult.of(OxToolResult.State.ACCEPTED,"submitted","dispatch").failed());
    }
    @Test public void exceptionTextRetainsOldModelFacingFormat(){
        OxToolResult r=OxToolResult.thrown(new java.io.IOException("not found"));assertEquals("error: not found",r.output);assertTrue(r.failed());
    }
    @Test(expected=IllegalArgumentException.class) public void missingIdentityCannotBeFabricated()throws Exception{
        OxToolResult.succeeded("body").metadata("file","");
    }
    @Test public void metadataDoesNotPretendToBeACanonicalToolMessage()throws Exception{
        JSONObject m=OxToolResult.succeeded("body").metadata("file","actual");assertFalse(m.has("role"));assertFalse(m.has("content"));assertFalse(m.has("tool_calls"));
    }
    private OxTool legacy(String output,boolean completing){
        if(completing)return new OxTool.Completing(){
            public String name(){return "source";}public String description(){return "source";}public String defaultPolicy(){return POLICY_AUTO;}
            public JSONObject parameters(){return new JSONObject();}public String execute(JSONObject args){return output;}
        };
        return new OxTool(){
            public String name(){return "legacy";}public String description(){return "legacy";}public String defaultPolicy(){return POLICY_AUTO;}
            public JSONObject parameters(){return new JSONObject();}public String execute(JSONObject args){return output;}
        };
    }
    @Test public void legacyAdapterDoesNotCertifyAStringReturn()throws Exception{
        assertEquals(OxToolResult.State.UNKNOWN,legacy("error: literal",false).executeResultWithAgent(new JSONObject(),null).state);
    }
    @Test public void completingContractDoesNotClassifyLiteralBody()throws Exception{
        assertEquals(OxToolResult.State.SUCCEEDED,legacy("error: literal",true).executeResultWithAgent(new JSONObject(),null).state);
    }
    @Test public void nullReturnIsAnExplicitFailure()throws Exception{
        assertTrue(legacy(null,false).executeResultWithAgent(new JSONObject(),null).failed());assertTrue(legacy(null,true).executeResultWithAgent(new JSONObject(),null).failed());
    }
    @Test public void modelReceivesStatusAlongsideExactLiteralOutput()throws Exception{
        String raw="error: \r\n {\"status\":\"failed\",\"output\":\"literal file content\"}\n";
        OxToolResult r=OxToolResult.succeeded(raw);JSONObject model=new JSONObject(r.modelContent());
        assertEquals("succeeded",model.getString("status"));assertEquals(raw,model.getString("output"));assertTrue(r.matchesModelContent(r.modelContent()));
    }
    @Test public void metadataBindsBothOriginalAndModelContent()throws Exception{
        OxToolResult r=OxToolResult.succeeded("data");String model=r.modelContent();JSONObject m=r.metadata("read_file","actual",model);
        assertNotNull(OxToolResult.fromMetadata(m,"actual","data",model));assertNull(OxToolResult.fromMetadata(m,"actual","data","modified"));
        assertNull(OxToolResult.fromMetadata(m,"actual","changed",model));
    }
    @Test public void mismatchedStatusCannotDescribeSameCanonicalContent()throws Exception{
        OxToolResult a=OxToolResult.succeeded("text"),b=OxToolResult.failed("text","exception");assertFalse(a.matchesModelContent(b.modelContent()));
    }
    @Test public void validStatusTamperingCannotBorrowAnOriginalCanonicalMessage()throws Exception{
        OxToolResult r=OxToolResult.succeeded("data");String wire=r.modelContent();JSONObject meta=r.metadata("read_file","actual",wire);meta.put("status","failed");
        assertNull(OxToolResult.fromMetadata(meta,"actual","data",wire));
    }
    @Test public void processDetailsRoundTripWithBothContentHashes()throws Exception{
        OxToolResult r=OxToolResult.failed("stdout\r\n","process_exit").processDetails(7,true,null);String model=r.modelContent();
        OxToolResult read=OxToolResult.fromMetadata(r.metadata("shell","actual",model),"actual",r.output,model);
        assertNotNull(read);assertEquals(Integer.valueOf(7),read.exitCode);assertTrue(read.outputTruncated);assertEquals(r.output,read.output);
    }
    @Test public void diagnosticDoesNotReplaceOriginalPartialOutput()throws Exception{
        OxToolResult r=OxToolResult.failed("partial\n","process_io").processDetails(null,false,"pipe failed");String model=r.modelContent();
        assertEquals("partial\n",new JSONObject(model).getString("output"));assertEquals("pipe failed",new JSONObject(model).getJSONObject("details").getString("diagnostic"));
    }
    @Test public void unexpectedProviderErrorBecomesARealFailure(){
        OxTool tool=new OxTool.Completing(){
            public String name(){return "fault";}public String description(){return "fault";}public String defaultPolicy(){return POLICY_AUTO;}
            public JSONObject parameters(){return new JSONObject();}public String execute(JSONObject args){throw new AssertionError("controlled provider error");}
        };
        OxToolResult r=tool.invoke(new JSONObject(),null);assertEquals(OxToolResult.State.FAILED,r.state);assertEquals("error: controlled provider error",r.output);
    }
}
