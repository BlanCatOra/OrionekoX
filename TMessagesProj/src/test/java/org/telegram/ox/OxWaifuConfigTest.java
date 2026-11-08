package org.telegram.ox;

import org.junit.Test;
import java.util.*;
import static org.junit.Assert.*;

public class OxWaifuConfigTest {
    private static String doc(String json){return "# Rules\n\n```ox-waifu\n"+json+"\n```\n";}
    private static OxWaifuConfig config(String fields){return OxWaifuConfig.parse(doc("{\"version\":1,"+fields+"}"));}
    private static void rejects(String raw){try{OxWaifuConfig.parse(raw);fail("must reject invalid configuration");}catch(IllegalArgumentException expected){assertTrue(expected.getMessage().startsWith("waifu.md："));}}
    private static String joined(List<OxSplitter.Segment> rows){StringBuilder text=new StringBuilder();for(OxSplitter.Segment r:rows)text.append(r.text);return text.toString();}
    private static void sameSegments(List<OxSplitter.Segment> a,List<OxSplitter.Segment> b){assertEquals(a.size(),b.size());for(int i=0;i<a.size();i++){assertEquals(a.get(i).text,b.get(i).text);assertEquals(a.get(i).delayMs,b.get(i).delayMs);}}
    @Test public void templateIsValidAndExplainsHostPolicy(){OxWaifuConfig c=OxWaifuConfig.parse(OxWaifuConfig.template());assertEquals("inherit",c.mode);assertEquals("preserve",c.punctuation);assertEquals("typing",c.timing);assertEquals(64,c.maxSegments);}
    @Test public void missingFilePolicyMatchesExistingShortAndLongformForSameSeed(){for(String mode:new String[]{"short","longform"}){String body="今天先处理第一件事情。第二件事情等我一下？最后一件也完成了！";sameSegments(OxSplitter.splitForSending(body,mode,null,new Random(42)),OxWaifuConfig.legacy().split(body,mode,new Random(42)));}}
    @Test public void inheritedModeUsesProvidedGlobalSnapshot(){OxWaifuConfig c=config("\"mode\":\"inherit\"");assertEquals("short",c.effectiveMode("short"));assertEquals("off",c.effectiveMode("off"));assertEquals("off",c.effectiveMode("invalid"));}
    @Test public void explicitOffOverridesEnabledGlobal(){OxWaifuConfig c=config("\"mode\":\"off\"");assertFalse(c.enabled("longform"));assertTrue(c.split("一。二。", "longform",new Random(0)).isEmpty());}
    @Test public void explicitModeOverridesDisabledGlobal(){for(String mode:new String[]{"short","longform","auto"}){OxWaifuConfig c=config("\"mode\":\""+mode+"\"");assertEquals(mode,c.effectiveMode("off"));assertTrue(c.enabled("off"));}}
    @Test public void versionsMustBePresentSupportedIntegers(){for(String json:new String[]{"{}","{\"version\":2}","{\"version\":0}","{\"version\":1.0}","{\"version\":\"1\"}"})rejects(doc(json));}
    @Test public void unsupportedModeAndPoliciesAreRejected(){for(String field:new String[]{"\"mode\":\"ON\"","\"mode\":3","\"punctuation\":\"drop_all\"","\"timing\":\"instant\""})rejects(doc("{\"version\":1,"+field+"}"));}
    @Test public void unknownFieldsCannotPretendToTakeEffect(){rejects(doc("{\"version\":1,\"typping_ms\":40}"));}
    @Test public void duplicatedKeysAreRejectedOnAllJsonImplementations(){rejects(doc("{\"version\":1,\"mode\":\"off\",\"mode\":\"short\"}"));rejects(doc("{\"version\":1,\"mo\\u0064e\":\"off\",\"mode\":\"short\"}"));}
    @Test public void malformedJsonAndTrailingObjectsAreRejected(){for(String json:new String[]{"[]","{} {}","{\"version\":1,}","{version:1}","{'version':1}","{\"version\":true}","{\"version\":null}","{\"version\":1,\"mode\":{}}"})rejects(doc(json));}
    @Test public void exactlyOneClosedConfigurationBlockIsRequired(){rejects("# no block");rejects("```ox-waifu\n{\"version\":1}");rejects(doc("{\"version\":1}")+doc("{\"version\":1}"));rejects("```ox-waifu\n{\"version\":1}\n``\n");}
    @Test public void longerFencesTildesAndCrLfAreSupported(){assertEquals("inherit",OxWaifuConfig.parse("~~~~ox-waifu\r\n{\"version\":1}\r\n~~~~~\r\n").mode);assertEquals("inherit",OxWaifuConfig.parse("````ox-waifu\n{\"version\":1}\n````\n").mode);}
    @Test public void markdownDocumentationDoesNotBecomeConfiguration(){String text="# 不作为人格提示词\nmode: off\n```json\n{\"mode\":\"off\"}\n```\n"+doc("{\"version\":1,\"mode\":\"longform\"}");assertEquals("longform",OxWaifuConfig.parse(text).mode);}
    @Test public void oversizedUtf8AndNullFilesAreRejected(){rejects(null);rejects("a".repeat(OxWaifuConfig.MAX_BYTES+1));rejects("你".repeat(OxWaifuConfig.MAX_BYTES/3+1));}
    @Test public void typingValuesRespectIntegerBounds(){for(String field:new String[]{"\"typing_ms_per_char\":-1","\"typing_ms_per_char\":201","\"typing_ms_per_char\":1.5","\"typing_ms_per_char\":\"40\"","\"max_delay_ms\":30001","\"min_delay_ms\":-1","\"typing_ms_per_char\":999999999999999999999999999999"})rejects(doc("{\"version\":1,"+field+"}"));}
    @Test public void delayRangeCannotBeInverted(){rejects(doc("{\"version\":1,\"min_delay_ms\":1000,\"max_delay_ms\":999}"));}
    @Test public void bubbleLimitCannotBeZeroNegativeOrUnbounded(){for(int count:new int[]{-1,0,129})rejects(doc("{\"version\":1,\"max_segments\":"+count+"}"));}
    @Test public void firstSegmentIsImmediateAndSubsequentSegmentsUseDelayFloor(){OxWaifuConfig c=config("\"mode\":\"longform\",\"typing_ms_per_char\":1,\"min_delay_ms\":250");List<OxSplitter.Segment> rows=c.split("甲。乙。丙。","off",new Random(0));assertEquals(3,rows.size());assertEquals(0,rows.get(0).delayMs);assertEquals(250,rows.get(1).delayMs);}
    @Test public void typingDelayHasAnExplicitCeiling(){OxWaifuConfig c=config("\"mode\":\"longform\",\"typing_ms_per_char\":200,\"min_delay_ms\":0,\"max_delay_ms\":70");List<OxSplitter.Segment> rows=c.split("甲。接下来是一段更长的句子。","off",new Random(0));assertEquals(70,rows.get(1).delayMs);}
    @Test public void zeroDelayIsAValidInstantDeliveryConfiguration(){OxWaifuConfig c=config("\"mode\":\"longform\",\"typing_ms_per_char\":0,\"min_delay_ms\":0,\"max_delay_ms\":0");for(OxSplitter.Segment row:c.split("甲。乙。丙。","off",new Random(0)))assertEquals(0,row.delayMs);}
    @Test public void capMergesRemainderWithoutDroppingText(){String body="第一句。第二句。第三句。第四句。";OxWaifuConfig c=config("\"mode\":\"longform\",\"max_segments\":2");List<OxSplitter.Segment> rows=c.split(body,"off",new Random(0));assertEquals(2,rows.size());assertEquals(body,joined(rows).replace("\n",""));assertTrue(rows.get(1).text.contains("第四句。"));}
    @Test public void punctuationPreserveKeepsShortModeSentenceMarks(){OxWaifuConfig c=config("\"mode\":\"short\",\"punctuation\":\"preserve\"");String joined=joined(c.split("先做这一件。然后处理第二件。最后一件也好了。","off",new Random(0)));assertEquals(3,joined.chars().filter(ch->ch=='。').count());}
    @Test public void calibratedLegacyPolicyRemainsCompatible(){String body="先做第一件事情。然后第二件也完成了？最后还要收尾！";OxWaifuConfig c=config("\"mode\":\"short\",\"punctuation\":\"legacy\",\"timing\":\"calibrated\",\"max_segments\":128");sameSegments(OxSplitter.splitForSending(body,"short",null,new Random(7)),c.split(body,"off",new Random(7)));}
    @Test public void separateConfigsDoNotShareMutableGlobalState(){OxWaifuConfig a=config("\"mode\":\"longform\""),b=config("\"mode\":\"off\"");assertEquals(3,a.split("甲。乙。丙。","off",new Random(0)).size());assertTrue(b.split("甲。乙。丙。","longform",new Random(0)).isEmpty());assertTrue(a.enabled("off"));}
    @Test public void incompleteUnicodeIsRejectedBeforeAnyFileWrite(){for(String bad:new String[]{"\uD800","\uDC00"})rejects(doc("{\"version\":1}")+bad);}
    @Test public void completeSupplementaryUnicodeAndChineseRemainValid(){String document="# 你好🙂\n"+doc("{\"version\":1}");assertEquals("inherit",OxWaifuConfig.parse(document).mode);}

}
