package org.telegram.ox;

import org.json.JSONTokener;
import java.nio.charset.*;
import java.nio.CharBuffer;
import java.util.*;
import java.util.regex.*;

/** Versioned host-side delivery rules. Prose is documentation, never a model instruction. */
public final class OxWaifuConfig {
    public static final int MAX_BYTES=32768;
    private static final Set<String> MODES=new HashSet<>(Arrays.asList("off","short","longform","auto"));
    private static final Set<String> KEYS=new HashSet<>(Arrays.asList("version","mode","punctuation","timing","typing_ms_per_char","min_delay_ms","max_delay_ms","max_segments"));
    private static final Pattern FENCE=Pattern.compile("(?m)^ {0,3}(`{3,}|~{3,})[ \\t]*ox-waifu[ \\t]*\\r?$");
    public final String mode,timing,punctuation;
    public final int typingMsPerChar,minDelayMs,maxDelayMs,maxSegments;
    private final boolean legacy;
    private OxWaifuConfig(String mode,String punctuation,String timing,int chars,int min,int max,int segments,boolean legacy){
        this.mode=mode;this.punctuation=punctuation;this.timing=timing;typingMsPerChar=chars;minDelayMs=min;maxDelayMs=max;maxSegments=segments;this.legacy=legacy;
    }
    public static OxWaifuConfig legacy(){return new OxWaifuConfig("inherit","legacy","calibrated",40,250,3000,0,true);}
    public static String template(){return "# 宿主切句规则\n\n本文件管理一次完整回复如何拆成气泡，不是人格文件，也不要求 Agent 自主连续生成多条消息。\n\nmode 可选 inherit（沿用全局）、off、short、longform、auto。\npunctuation 可选 preserve（保留标点）或 legacy（现有短句规则）。\ntiming 可选 typing（按本段字数计算，第一段立即显示）或 calibrated（现有校准间隔）。\ntyping_ms_per_char、min_delay_ms、max_delay_ms 仅在 typing 生效；calibrated 使用原有间隔。\nmax_segments 达到上限后合并剩余正文，不截断内容。\n仅下方 ox-waifu 围栏中的字段生效；修改在下一任务开始时读取。\n\n```ox-waifu\n{\n  \"version\": 1,\n  \"mode\": \"inherit\",\n  \"punctuation\": \"preserve\",\n  \"timing\": \"typing\",\n  \"typing_ms_per_char\": 40,\n  \"min_delay_ms\": 250,\n  \"max_delay_ms\": 3000,\n  \"max_segments\": 64\n}\n```\n";}
    public static OxWaifuConfig parse(String markdown){
        if(markdown==null||markdown.length()>MAX_BYTES)throw invalid("文件不能超过32KB");
        try{if(StandardCharsets.UTF_8.newEncoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT).encode(CharBuffer.wrap(markdown)).remaining()>MAX_BYTES)throw invalid("文件不能超过32KB");}
        catch(CharacterCodingException malformed){throw invalid("包含不完整的Unicode字符，请修正后保存");}
        Matcher opens=FENCE.matcher(markdown);if(!opens.find())throw invalid("需要一个 ox-waifu 配置围栏");
        String marker=opens.group(1);int start=opens.end();if(opens.find())throw invalid("只能有一个 ox-waifu 配置围栏");
        Pattern close=Pattern.compile("(?m)^ {0,3}"+Pattern.quote(marker.substring(0,1))+"{"+marker.length()+",}[ \\t]*\\r?$");Matcher end=close.matcher(markdown);end.region(start,markdown.length());
        if(!end.find())throw invalid("ox-waifu 围栏尚未闭合");
        Map<String,Object> values=flatObject(markdown.substring(start,end.start()));
        for(String key:values.keySet())if(!KEYS.contains(key))throw invalid("未知字段："+key);
        if(integer(values,"version",-1,1,1)!=1)throw invalid("version 必须为1");
        String mode=choice(values,"mode","inherit","inherit","off","short","longform","auto");
        String punctuation=choice(values,"punctuation","preserve","preserve","legacy");
        String timing=choice(values,"timing","typing","typing","calibrated");
        int chars=integer(values,"typing_ms_per_char",40,0,200),min=integer(values,"min_delay_ms",250,0,30000),max=integer(values,"max_delay_ms",3000,0,30000);
        if(min>max)throw invalid("min_delay_ms 不能大于 max_delay_ms");
        return new OxWaifuConfig(mode,punctuation,timing,chars,min,max,integer(values,"max_segments",64,1,128),false);
    }
    public String effectiveMode(String global){return "inherit".equals(mode)?(MODES.contains(global)?global:"off"):mode;}
    public boolean enabled(String global){return !"off".equals(effectiveMode(global));}
    public List<OxSplitter.Segment> split(String body,String global,Random random){
        if(!enabled(global))return Collections.emptyList();
        List<OxSplitter.Segment> input=OxSplitter.splitForSending(body,effectiveMode(global),null,random,!legacy&&"preserve".equals(punctuation));
        if(legacy)return input;
        List<OxSplitter.Segment> output=new ArrayList<>();
        for(int i=0;i<input.size();i++){
            OxSplitter.Segment segment=input.get(i);String text=segment.text;
            if(i==maxSegments-1&&input.size()>maxSegments){StringBuilder remaining=new StringBuilder(text);for(int j=i+1;j<input.size();j++)remaining.append("preserve".equals(punctuation)?"":"\n").append(input.get(j).text);text=remaining.toString();}
            int delay=segment.delayMs;
            if("typing".equals(timing))delay=i==0?0:(int)Math.min(maxDelayMs,Math.max((long)minDelayMs,(long)text.codePointCount(0,text.length())*typingMsPerChar));
            output.add(new OxSplitter.Segment(text,delay,segment.hesitate));if(output.size()==maxSegments)break;
        }
        return output;
    }
    private static IllegalArgumentException invalid(String detail){return new IllegalArgumentException("waifu.md："+detail);}
    private static String choice(Map<String,Object> values,String key,String fallback,String...allowed){
        Object value=values.get(key);if(value==null)return fallback;
        if(!(value instanceof String)||!Arrays.asList(allowed).contains(value))throw invalid(key+" 可选 "+String.join(" / ",allowed));return (String)value;
    }
    private static int integer(Map<String,Object> values,String key,int fallback,int min,int max){
        Object value=values.get(key);if(value==null){if(fallback<min||fallback>max)throw invalid(key+" 必须为"+min);return fallback;}
        if(!(value instanceof Long)||((Long)value)<min||((Long)value)>max)throw invalid(key+" 需为 "+min+"–"+max+" 的整数");return ((Long)value).intValue();
    }
    /** Flat scalar schema avoids platform differences in duplicate-key JSON parsing. */
    private static Map<String,Object> flatObject(String raw){
        Map<String,Object> fields=new LinkedHashMap<>();JSONTokener input=new JSONTokener(raw);
        try{
            if(input.nextClean()!='{')throw invalid("配置需要一个JSON对象");char ch=input.nextClean();if(ch=='}'){if(input.nextClean()!=0)throw invalid("JSON对象后有多余内容");return fields;}input.back();
            while(true){
                if(input.nextClean()!='\"')throw invalid("字段名必须用双引号包围");String key=input.nextString('\"');if(fields.containsKey(key))throw invalid("重复字段："+key);
                if(input.nextClean()!=':')throw invalid("字段后缺少冒号");ch=input.nextClean();Object value;
                if(ch=='\"')value=input.nextString('\"');else{
                    StringBuilder token=new StringBuilder();while(ch!=0&&ch!=','&&ch!='}'){token.append(ch);ch=input.next();}if(ch!=0)input.back();String scalar=token.toString().trim();
                    if(!scalar.matches("-?(0|[1-9][0-9]*)"))throw invalid(key+" 只接受字符串或整数");try{value=Long.parseLong(scalar);}catch(NumberFormatException e){throw invalid(key+" 数值越界");}
                }
                fields.put(key,value);ch=input.nextClean();if(ch=='}')break;if(ch!=',')throw invalid("字段间缺少逗号");
            }
            if(input.nextClean()!=0)throw invalid("JSON对象后有多余内容");return fields;
        }catch(IllegalArgumentException e){throw e;}catch(Exception e){throw invalid("JSON格式错误："+e.getMessage());}
    }
}
