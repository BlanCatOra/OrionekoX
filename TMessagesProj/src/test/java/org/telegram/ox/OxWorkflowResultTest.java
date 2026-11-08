package org.telegram.ox;

import org.junit.Test;
import static org.junit.Assert.*;

public class OxWorkflowResultTest {
    @Test public void completeLongFormattedRunSurvivesSerialization() throws Exception {
        String body="  开头。\r\n~~~txt\na,b!\n~~~\n"+"长正文👩🏽‍💻。\n".repeat(80)+"结尾。  ";
        OxWorkflow workflow=new OxWorkflow("qa","test","agent","prompt");workflow.lastResult=OxWorkflow.previewResult(body,300);workflow.addRun(1,true,body);
        OxWorkflow restored=OxWorkflow.fromJson(workflow.toJson());assertEquals(body,restored.runs.getJSONObject(0).getString("text"));assertTrue(restored.runs.getJSONObject(0).getBoolean("ok"));assertNotEquals(body,restored.lastResult);assertFalse(restored.lastResult.contains("\n"));
    }
    @Test public void notificationPreviewDoesNotCutASupplementaryCharacter(){
        String body="a".repeat(159)+"🙂"+"z".repeat(40);String preview=OxWorkflow.previewResult(body,160);assertEquals("a".repeat(159)+"🙂…",preview);assertEquals(body,"a".repeat(159)+"🙂"+"z".repeat(40));
    }
    @Test public void emptyResultAndRecentRunLimitDoNotLoseTheLatestBody() throws Exception {
        assertEquals("",OxWorkflow.previewResult(null,160));assertEquals("",OxWorkflow.previewResult(" \r\n ",160));OxWorkflow workflow=new OxWorkflow();for(int i=0;i<14;i++)workflow.addRun(i,i%2==0,"原文 "+i+"\n");assertEquals(10,workflow.runs.length());assertEquals("原文 13\n",OxWorkflow.fromJson(workflow.toJson()).runs.getJSONObject(9).getString("text"));
    }
}
