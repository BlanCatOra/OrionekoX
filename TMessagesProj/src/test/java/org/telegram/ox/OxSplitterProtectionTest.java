package org.telegram.ox;

import org.junit.Test;
import java.util.*;
import static org.junit.Assert.*;

/** Public delivery contract: formatting bytes survive, protected constructs stay in one bubble. */
public class OxSplitterProtectionTest {
    private static final String[] MODES={"short","longform","auto"};
    private static List<OxSplitter.Segment> split(String text,String mode,boolean preserve){return OxSplitter.splitForSending(text,mode,null,new Random(13),preserve);}
    private static String joined(List<OxSplitter.Segment> parts){StringBuilder s=new StringBuilder();for(OxSplitter.Segment p:parts)s.append(p.text);return s.toString();}
    private static void lossless(String text){for(String mode:MODES)assertEquals(mode,text,joined(split(text,mode,true)));}
    private static void atomic(String text,String token){for(String mode:MODES)for(boolean preserve:new boolean[]{false,true}){List<OxSplitter.Segment> parts=split(text,mode,preserve);assertTrue(mode+" protected bytes missing or split: "+parts,parts.stream().anyMatch(p->p.text.contains(token)));}}
    @Test public void shortModeKeepsCommasEnumerationAndExactWhitespace(){lossless("  第一部分需要说明，第二部分继续补充、第三部分也不能丢, fourth part stays.\t 下一行\r\n末尾。  ");}
    @Test public void sentenceBoundariesKeepOriginalSpacingAndLineEndings(){lossless("第一句。\r\n\r\n第二句？！\t  Third sentence.\n尾行。\n");}
    @Test public void ellipsisNeverDropsOneOfItsCharacters(){lossless("我想想……然后继续……好吧。Wait... still thinking……再见。");}
    @Test public void literalPrivateUseMarkersAreUserContent(){lossless("保留 \uE000P0\uE001 和 \uE000P999999999999999999999999999\uE001。链接 https://example.org?q=1 也保留。");}
    @Test public void repeatedInlineCodeAndLiteralMarkersCannotAlias(){lossless("字面 \uE000P0\uE001。执行 `a,b!`。再执行 `a,b!`。");}
    @Test public void multipleBacktickInlineCodeIsAtomic(){String code="``printf(`x, y!`); value?``";atomic("先解释。使用 "+code+" 再继续。",code);lossless("先解释。使用 "+code+" 再继续。");}
    @Test public void backtickBlockDoesNotDisableSplittingOfSurroundingProse(){String code="```js\nconst x = 'a,b!';\nconsole.log(x);\n```";String text="前面第一句。\n"+code+"\n后面第二句。";atomic(text,code);for(String mode:MODES)assertTrue(mode,split(text,mode,true).size()>=3);lossless(text);}
    @Test public void tildeFenceWithLongerMatchingCloseIsAtomic(){String code="~~~~python\nprint('a, b!')\n``` not a closer\n~~~~~";atomic("前面。\n"+code+"\n后面。",code);lossless("前面。\n"+code+"\n后面。");}
    @Test public void shorterFenceInsideLongFenceCannotCloseIt(){String code="````text\n```\nnot done!\n````";atomic("先说。\n"+code+"\n再说。",code);}
    @Test public void unclosedCodeFenceProtectsRemainingTail(){String tail="~~~js\nconst x = 'a,b!';\nunfinished?\n";String text="说明已经结束。\n"+tail;atomic(text,tail);lossless(text);}
    @Test public void indentedCodeKeepsIndentAndInternalBlankLines(){String code="    if (x) {\n        y('a,b!');\n\n        z();\n    }\n";atomic("说明。\n\n"+code+"\n结束。",code);lossless("说明。\n\n"+code+"\n结束。");}
    @Test public void tableWithoutOuterPipesKeepsHeaderDelimiterAndRows(){String table="Name | Value\n:--- | ---:\na,b! | `x|y`\nsecond | 2";atomic("表格如下。\n"+table+"\n\n表格结束。",table);lossless("表格如下。\n"+table+"\n\n表格结束。");}
    @Test public void tableEscapedPipesDoNotBecomeColumnBoundaries(){String table="| Name | Value |\n| --- | --- |\n| a\\|b | x,y! |";atomic("开始。\n"+table+"\n结束。",table);}
    @Test public void dollarDisplayFormulaIsAtomic(){String math="$$\na_{i,j} = f(x,y)!\n+ g(z)?\n$$";atomic("推导如下。\n"+math+"\n结论如下。",math);lossless("推导如下。\n"+math+"\n结论如下。");}
    @Test public void bracketDisplayFormulaIsAtomic(){String math="\\[\nf(x,y) = \\frac{a,b}{c!}\n\\]";atomic("推导。\n"+math+"\n完成。",math);}
    @Test public void inlineMathKeepsPunctuationInOneBubble(){for(String math:new String[]{"$f(x,y)! + g(z)?$","\\(a,b! + c?\\)"}){String text="这个式子比较长，但 "+math+" 应该一起显示。然后结束。";atomic(text,math);lossless(text);}}
    @Test public void unclosedDisplayFormulaIsOneTail(){String tail="$$\nf(x,y)!\n+ unfinished?";atomic("说明。\n"+tail,tail);lossless("说明。\n"+tail);}
    @Test public void nestedLinkLabelAndBalancedDestinationAreAtomic(){String link="[带[嵌套]的说明，注意！](https://example.org/a_(b)?q=x,y \"a title!\")";atomic("参见 "+link+"。下一句。",link);lossless("参见 "+link+"。下一句。");}
    @Test public void imageAndReferenceLinksAreAtomic(){for(String link:new String[]{"![图，像！](https://example.org/a_(b).png)","[说明，注意！][reference-id]"})atomic("开始。使用 "+link+" 然后结束。",link);}
    @Test public void bareUrlLeavesFollowingChineseSentencesSplittable(){String url="https://example.org/a_(b)?q=x,y";String text="看 "+url+"。然后继续。最后完成。";atomic(text,url);lossless(text);assertTrue(split(text,"longform",true).size()>=3);}
    @Test public void escapedDelimitersAndCurrencyRemainExact(){lossless("价格 $10 和 $20，字面 \\$x 与 \\`code\\`。原样保留。\\[未闭合也要保留!");}
    @Test public void emojiCombiningAndFlagsStayIntactAcrossShortCuts(){String token="👩🏽‍💻e\u0301🇨🇳";String text="这是很长很长的一段普通中文，用来触发短句分割，"+token+"，后面还有很长很长的一段中文。";lossless(text);atomic(text,token);}
    @Test public void headingAndListMarkersRemainExact(){lossless("# 标题。\n\n- 第一项，注意！\n  续行。\n- 第二项。\n\n收尾。\n");}
    @Test public void preservedTextMayDiscussApiErrorNames(){lossless("文档解释 API key 的配置。quota exceeded 是错误名。然后说明恢复办法。");}
    @Test public void bubbleCapDoesNotInsertOrDropFormatting(){String text="  第一段。\n第二段。\n\n```txt\na,b!\n```\n结尾。  ";for(int cap:new int[]{1,2,3}){OxWaifuConfig cfg=OxWaifuConfig.parse("```ox-waifu\n{\"version\":1,\"mode\":\"longform\",\"max_segments\":"+cap+"}\n```");List<OxSplitter.Segment> out=cfg.split(text,"off",new Random(1));assertTrue(out.size()<=cap);assertEquals(text,joined(out));}}
    @Test public void leadingBlankLinesNeverCreateAnEmptyBubble(){String text="\n\n```txt\nx\n```\n结束。";lossless(text);for(String mode:MODES)for(OxSplitter.Segment part:split(text,mode,true))assertFalse(part.text.trim().isEmpty());}
    @Test(timeout=3000) public void repeatedUnmatchedDelimitersAndEscapesAreBounded(){for(String prefix:new String[]{"\\".repeat(30000),"[".repeat(30000),"$a ".repeat(10000),"[a](".repeat(5000)})lossless(prefix+"。末尾。 ");}

    @Test public void punctuationCannotDetachCombiningOrJoinedCharacters(){for(String token:new String[]{"!\u0301","!\u200d👩🏽‍💻","。\uFE0F"}){String text="第一句"+token+" 第二句。";lossless(text);for(String mode:MODES)assertTrue(split(text,mode,true).stream().anyMatch(p->p.text.contains(token)));}}
    @Test public void generatedFormattingRemainsLosslessWithoutBlankBubbles(){String[] pieces={"中文。 ","x,y!\t", "[a](https://x.org/a_(b))", "`a,b!`", "$a,b!$", "\r\n", "👩🏽‍💻e\u0301🇨🇳", "\uE000P99\uE001", "\n~~~js\nx,y!\n~~~\n", "\n| a | b |\n| --- | --- |\n| x | y |\n"};Random random=new Random(91);for(int i=0;i<120;i++){StringBuilder text=new StringBuilder();for(int n=0;n<16;n++)text.append(pieces[random.nextInt(pieces.length)]);String body=text.toString();lossless(body);for(String mode:MODES)for(OxSplitter.Segment part:split(body,mode,true))assertFalse(part.text.trim().isEmpty());}}

    @Test public void singleColumnGfmTableIsAtomic(){String table="| f\\|oo |\n| ------ |\n| b `\\|` az |\n| b **\\|** im |";atomic("说明。\n"+table+"\n\n后文。",table);lossless("说明。\n"+table+"\n\n后文。");}
    @Test public void shortGfmSeparatorAndPipeFreeBodyRowsStayTogether(){String table="| abc | defghi |\n:-: | -:\nbar | baz\nbody without pipes!\nsecond body?";atomic("说明。\n"+table+"\n\n后文。",table);}
    @Test public void carriageReturnOnlyTableAndMathStayAtomic(){String table="| Name | Value |\r| --- | --- |\r| a,b! | x? |";String body="说明。\r"+table+"\r\r$$\ra,b! + c?\r$$\r结尾。";atomic(body,table);atomic(body,"$$\ra,b! + c?\r$$");lossless(body);}
    @Test public void whitespaceOnlyPreserveStillRetainsExactSource(){for(String body:new String[]{"  ","\r\n\t  ","\u2003\n"})lossless(body);}
    @Test public void unequalHeaderAndDelimiterDoNotDisableProseSplitting(){String body="alpha | beta\n| --- |\n第一句。第二句。第三句。";lossless(body);assertTrue(split(body,"longform",true).size()>=4);}

}
