package org.telegram.ox;

import java.util.*;
import java.util.regex.*;

/** Source-offset segmentation. Protected text is never replaced by magic strings. */
final class OxProtectedText {
    private static final Pattern FENCE=Pattern.compile(" {0,3}(`{3,}|~{3,})(.*)");
    private static final Pattern LIST=Pattern.compile(" {0,3}(?:[-+*][ \\t]+|[0-9]{1,9}[.)][ \\t]+).*"),
            QUOTE=Pattern.compile(" {0,3}>.*"), HEADING=Pattern.compile(" {0,3}#{1,6}[ \\t]+.*");
    private static final Pattern EMAIL=Pattern.compile("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}");
    private static final class Span {
        final int start,end;final boolean block;
        Span(int start,int end,boolean block){this.start=start;this.end=end;this.block=block;}
    }
    private static final class Slice {
        int start,end;
        Slice(int start,int end){this.start=start;this.end=end;}
    }
    private static final class ScanState {
        final Map<Integer,Integer> labels=new HashMap<>(),destinations=new HashMap<>();
        int noDollarCloseAfter=-1;
    }
    private OxProtectedText(){}
    static boolean hasBlocks(String text){for(Span span:scan(text))if(span.block)return true;return false;}

    static List<String> split(String text,boolean shortMode,int target,boolean preserve){
        List<Span> spans=scan(text);List<Slice> slices=new ArrayList<>();
        int start=0,i=0,si=0,n=text.length();target=Math.max(8,target);
        while(i<n){
            Span span=si<spans.size()?spans.get(si):null;
            if(span!=null&&i==span.start){
                if(span.block){
                    if(!blank(text,start,i)){emit(slices,text,start,i);start=i;}
                    emit(slices,text,start,span.end);start=span.end;
                }else if(shortMode&&i>start&&i-start+span.end-span.start>target&&!blank(text,start,i)&&text.charAt(i-1)!='\u200d'){
                    emit(slices,text,start,i);start=i;
                }
                i=span.end;si++;continue;
            }
            int limit=span==null?n:span.start;
            int cp=text.codePointAt(i),end=i+Character.charCount(cp);
            if(sentenceEnd(text,i,limit)){
                while(end<limit&&isEndMark(text.codePointAt(end)))end+=Character.charCount(text.codePointAt(end));
                while(end<limit&&isCloser(text.codePointAt(end)))end+=Character.charCount(text.codePointAt(end));
                end=clusterEnd(text,end,limit);end=whitespaceEnd(text,end,limit);end=clusterEnd(text,end,limit);emit(slices,text,start,end);start=end;
            }else if(cp=='\n'||cp=='\r'){
                end=clusterEnd(text,end,limit);end=whitespaceEnd(text,end,limit);end=clusterEnd(text,end,limit);emit(slices,text,start,end);start=end;
            }else if(shortMode&&end-start>=target){
                if(Character.isWhitespace(cp)||cp==','||cp=='，'||cp=='、'||cp==';'||cp=='；'){
                    end=clusterEnd(text,end,limit);end=whitespaceEnd(text,end,limit);end=clusterEnd(text,end,limit);emit(slices,text,start,end);start=end;
                }else if(end<limit&&han(cp)&&han(text.codePointAt(end))){emit(slices,text,start,end);start=end;}
            }
            i=end;
        }
        emit(slices,text,start,n);
        if(slices.size()>1&&blank(text,slices.get(0).start,slices.get(0).end)){
            Slice leading=slices.remove(0);slices.get(0).start=leading.start;
        }
        List<String> out=new ArrayList<>();int next=0;
        for(Slice slice:slices){
            if(preserve||!shortMode){out.add(text.substring(slice.start,slice.end));continue;}
            while(next<spans.size()&&spans.get(next).end<=slice.start)next++;
            StringBuilder result=new StringBuilder();int cursor=slice.start;
            for(int s=next;s<spans.size()&&spans.get(s).start<slice.end;s++){
                Span protectedSpan=spans.get(s);
                appendPlain(result,text.substring(cursor,protectedSpan.start),cursor==slice.start,false);
                result.append(text,protectedSpan.start,protectedSpan.end);cursor=protectedSpan.end;
            }
            appendPlain(result,text.substring(cursor,slice.end),cursor==slice.start,true);
            if(result.length()>0)out.add(result.toString());
        }
        return out;
    }
    private static void appendPlain(StringBuilder out,String plain,boolean first,boolean last){
        String value=plain.replace('。',' ').replace('，',' ').replace('、',' ').replace(',',' ');
        if(!OxSplitter.hasEmotion(plain)&&!plain.matches("(?s).*[？?~～…]\\s*$"))value=value.replaceAll("[！!]+\\s*$","");
        value=value.replaceAll("\\s+"," ");
        if(first)value=value.replaceAll("^ +","");if(last)value=value.replaceAll(" +$","");out.append(value);
    }
    private static boolean han(int cp){
        Character.UnicodeBlock block=Character.UnicodeBlock.of(cp);
        if(block==null)return false;String name=block.toString();
        return name.startsWith("CJK_UNIFIED_IDEOGRAPHS")||name.startsWith("CJK_COMPATIBILITY_IDEOGRAPHS");
    }
    private static boolean blank(String s,int from,int to){for(int i=from;i<to;i++)if(!Character.isWhitespace(s.charAt(i)))return false;return true;}
    private static void emit(List<Slice> slices,String text,int start,int end){
        if(start>=end)return;
        if(blank(text,start,end)&&!slices.isEmpty())slices.get(slices.size()-1).end=end;
        else slices.add(new Slice(start,end));
    }
    private static int whitespaceEnd(String s,int start,int limit){int i=start;while(i<limit&&Character.isWhitespace(s.codePointAt(i)))i+=Character.charCount(s.codePointAt(i));return i;}
    private static int clusterEnd(String text,int end,int limit){
        while(end<limit){
            int cp=text.codePointAt(end),type=Character.getType(cp);
            if(type==Character.NON_SPACING_MARK||type==Character.COMBINING_SPACING_MARK||type==Character.ENCLOSING_MARK
                    ||cp>=0xFE00&&cp<=0xFE0F||cp>=0xE0100&&cp<=0xE01EF||cp>=0x1F3FB&&cp<=0x1F3FF){end+=Character.charCount(cp);continue;}
            if(cp==0x200D&&end+1<limit){end++;end+=Character.charCount(text.codePointAt(end));continue;}
            break;
        }
        return end;
    }
    private static boolean isEndMark(int cp){return "。！？!?…".indexOf(cp)>=0||cp=='.';}
    private static boolean isCloser(int cp){return "\"'”’」』）)]】》".indexOf(cp)>=0;}
    private static boolean sentenceEnd(String s,int i,int limit){
        int cp=s.codePointAt(i);if("。！？!?…".indexOf(cp)>=0)return true;if(cp!='.')return false;
        if(i+1<limit&&s.charAt(i+1)=='.')return i+2<limit&&s.charAt(i+2)=='.';
        if(i>0&&i+1<limit&&Character.isDigit(s.charAt(i-1))&&Character.isDigit(s.charAt(i+1)))return false;
        if(i+1<limit&&!Character.isWhitespace(s.charAt(i+1))&&!isCloser(s.charAt(i+1)))return false;
        String before=s.substring(Math.max(0,i-5),i+1).toLowerCase(Locale.ROOT);
        for(String abbreviation:new String[]{"e.g.","i.e.","mr.","mrs.","dr.","prof.","vs."})if(before.endsWith(abbreviation))return false;
        return true;
    }

    private static List<Span> scan(String text){
        List<Span> result=new ArrayList<>();int i=0,slashes=0;ScanState state=new ScanState();
        while(i<text.length()){
            if(i==0||text.charAt(i-1)=='\n'||text.charAt(i-1)=='\r'){
                Span block=block(text,i);
                if(block!=null){result.add(block);i=block.end;continue;}
            }
            int end=slashes%2!=0?-1:inlineEnd(text,i,state);
            if(end>i){boolean display=text.startsWith("$$",i)||text.startsWith("\\[",i);result.add(new Span(i,end,display));i=end;slashes=0;}
            else {slashes=text.charAt(i)=='\\'?slashes+1:0;i+=Character.charCount(text.codePointAt(i));}
        }
        return result;
    }
    private static int lineEnd(String text,int from){
        int at=from;while(at<text.length()&&text.charAt(at)!='\n'&&text.charAt(at)!='\r')at++;
        if(at==text.length())return at;
        return text.charAt(at)=='\r'&&at+1<text.length()&&text.charAt(at+1)=='\n'?at+2:at+1;
    }
    private static String line(String text,int start,int end){while(end>start&&(text.charAt(end-1)=='\n'||text.charAt(end-1)=='\r'))end--;return text.substring(start,end);}
    private static Span block(String text,int start){
        int end=lineEnd(text,start);String first=line(text,start,end);Matcher fence=FENCE.matcher(first);
        if(fence.matches()&&!(fence.group(1).charAt(0)=='`'&&fence.group(2).contains("`"))){
            String marker=fence.group(1);int cursor=end;
            while(cursor<text.length()){
                int last=lineEnd(text,cursor);String candidate=line(text,cursor,last);int indent=0;
                while(indent<candidate.length()&&indent<4&&candidate.charAt(indent)==' ')indent++;
                int count=run(candidate,indent,marker.charAt(0));
                if(indent<=3&&count>=marker.length()&&candidate.substring(indent+count).trim().isEmpty())return new Span(start,last,true);
                cursor=last;
            }
            return new Span(start,text.length(),true);
        }
        if(!first.trim().isEmpty()&&(first.startsWith("    ")||first.startsWith("\t"))){
            int cursor=end;
            while(cursor<text.length()){
                int last=lineEnd(text,cursor);String next=line(text,cursor,last);
                if(!next.trim().isEmpty()&&!next.startsWith("    ")&&!next.startsWith("\t"))break;cursor=last;
            }
            return new Span(start,cursor,true);
        }
        if(end<text.length()){
            int secondEnd=lineEnd(text,end);String delimiter=line(text,end,secondEnd);List<String> header=cells(first),separator=cells(delimiter);
            if((hasPipe(first)||hasPipe(delimiter))&&header.size()==separator.size()&&!separator.isEmpty()&&separator.stream().allMatch(c->c.trim().matches(":?-+:?"))){
                int cursor=secondEnd;
                while(cursor<text.length()){
                    int last=lineEnd(text,cursor);String next=line(text,cursor,last);
                    if(next.trim().isEmpty()||startsBlock(next))break;cursor=last;
                }
                return new Span(start,cursor,true);
            }
        }
        if(LIST.matcher(first).matches()||QUOTE.matcher(first).matches()){
            boolean quote=QUOTE.matcher(first).matches();int cursor=end;
            while(cursor<text.length()){
                int last=lineEnd(text,cursor);String next=line(text,cursor,last);
                if(quote?!QUOTE.matcher(next).matches():!LIST.matcher(next).matches()&&!next.startsWith("  ")&&!next.startsWith("\t")&&!next.trim().isEmpty())break;
                cursor=last;
            }
            return new Span(start,cursor,true);
        }
        if(HEADING.matcher(first).matches())return new Span(start,end,false);
        return null;
    }
    private static boolean startsBlock(String line){
        String trimmed=line.trim();
        return FENCE.matcher(line).matches()||LIST.matcher(line).matches()||QUOTE.matcher(line).matches()
                ||HEADING.matcher(line).matches()||line.startsWith("    ")||line.startsWith("\t")
                ||trimmed.startsWith("$$")||trimmed.startsWith("\\[")
                ||line.matches(" {0,3}([-*_])(?:[ \\t]*\\1){2,}[ \\t]*");
    }
    private static boolean hasPipe(String s){
        boolean escape=false;
        for(int i=0;i<s.length();i++){char c=s.charAt(i);if(escape){escape=false;continue;}if(c=='\\'){escape=true;continue;}if(c=='|')return true;}
        return false;
    }
    private static List<String> cells(String line){
        List<String> cells=new ArrayList<>();int start=0;boolean escape=false;
        for(int i=0;i<line.length();i++){
            char c=line.charAt(i);if(escape){escape=false;continue;}if(c=='\\'){escape=true;continue;}
            if(c=='|'){cells.add(line.substring(start,i));start=i+1;}
        }
        cells.add(line.substring(start));if(cells.size()>1&&cells.get(0).trim().isEmpty())cells.remove(0);if(cells.size()>1&&cells.get(cells.size()-1).trim().isEmpty())cells.remove(cells.size()-1);return cells;
    }
    private static int run(String s,int i,char marker){int end=i;while(end<s.length()&&s.charAt(end)==marker)end++;return end-i;}
    private static boolean escaped(String s,int i){int count=0;while(i>0&&s.charAt(--i)=='\\')count++;return count%2!=0;}
    private static int codeEnd(String s,int i,int length){
        int cursor=i+length;
        while(cursor<s.length()){
            int next=s.indexOf('`',cursor);if(next<0)return -1;int count=run(s,next,'`');if(count==length)return next+count;cursor=next+count;
        }
        return -1;
    }
    private static int delimiterEnd(String s,int from,String closer){
        int cursor=from;
        while(cursor<s.length()){
            int at=s.indexOf(closer,cursor);if(at<0)return -1;if(!escaped(s,at))return at+closer.length();cursor=at+closer.length();
        }
        return -1;
    }
    private static int brackets(String s,int start,Map<Integer,Integer> cache){
        Integer known=cache.get(start);if(known!=null)return known;
        ArrayDeque<Integer> stack=new ArrayDeque<>();boolean escape=false;
        for(int i=start;i<s.length();i++){
            char c=s.charAt(i);if(escape){escape=false;continue;}if(c=='\\'){escape=true;continue;}
            if(c=='`'){int end=codeEnd(s,i,run(s,i,'`'));if(end>i){i=end-1;continue;}}
            if(c=='[')stack.push(i);else if(c==']'&&!stack.isEmpty()){
                int open=stack.pop();cache.put(open,i+1);if(open==start)return i+1;
            }
        }
        for(int open:stack)cache.put(open,-1);return -1;
    }
    private static int destination(String s,int start,Map<Integer,Integer> cache){
        Integer known=cache.get(start);if(known!=null)return known;
        ArrayDeque<Integer> stack=new ArrayDeque<>();char quote=0;boolean escape=false;
        for(int i=start;i<s.length();i++){
            char c=s.charAt(i);if(escape){escape=false;continue;}if(c=='\\'){escape=true;continue;}
            if(quote!=0){if(c==quote)quote=0;continue;}
            if((c=='\"'||c=='\'')&&i>start&&Character.isWhitespace(s.charAt(i-1))){quote=c;continue;}
            if(c=='(')stack.push(i);else if(c==')'&&!stack.isEmpty()){
                int open=stack.pop();cache.put(open,i+1);if(open==start)return i+1;
            }
        }
        for(int open:stack)cache.put(open,-1);return -1;
    }
    private static int inlineEnd(String s,int i,ScanState state){
        char c=s.charAt(i);int n=s.length();
        if(c=='`'){int end=codeEnd(s,i,run(s,i,'`'));return end<0?n:end;}
        if(c=='\\'&&i+1<n&&(s.charAt(i+1)=='('||s.charAt(i+1)=='[')){int end=delimiterEnd(s,i+2,s.charAt(i+1)=='('?"\\)":"\\]");return end<0?n:end;}
        if(c=='$'){
            boolean display=s.startsWith("$$",i);String marker=display?"$$":"$";if(!display&&(state.noDollarCloseAfter>=0&&i>state.noDollarCloseAfter||i+1>=n||Character.isWhitespace(s.charAt(i+1))))return -1;
            int cursor=i+marker.length();
            while(cursor<n){int at=s.indexOf(marker,cursor);if(at<0)break;if(!escaped(s,at)&&(display||at>i+1&&!Character.isWhitespace(s.charAt(at-1))))return at+marker.length();cursor=at+marker.length();}
            if(!display)state.noDollarCloseAfter=i;return display?n:-1;
        }
        if(c=='['||c=='!'&&i+1<n&&s.charAt(i+1)=='['){
            int label=c=='!'?i+1:i,end=brackets(s,label,state.labels);
            if(end>0&&end<n){if(s.charAt(end)=='('){int dest=destination(s,end,state.destinations);return dest<0?n:dest;}if(s.charAt(end)=='['){int ref=brackets(s,end,state.labels);if(ref>0)return ref;}}
            return end;
        }
        if(c=='<'){
            int end=s.indexOf('>',i+1);
            if(end>i&&s.substring(i+1,end).matches("(?i)(?:https?://[^\\s<>]+|[^\\s<>@]+@[^\\s<>@]+)"))return end+1;
        }
        if(s.regionMatches(true,i,"https://",0,8)||s.regionMatches(true,i,"http://",0,7)){
            int end=i;
            while(end<n&&!Character.isWhitespace(s.charAt(end))&&"<>\"，。！？；、」』）》】".indexOf(s.charAt(end))<0)end++;
            while(end>i&&".,;:!?".indexOf(s.charAt(end-1))>=0)end--;
            for(char closer:new char[]{')',']','}'}){
                char opener=closer==')'?'(':closer==']'?'[':'{';int balance=0;for(int j=i;j<end;j++){if(s.charAt(j)==opener)balance++;if(s.charAt(j)==closer)balance--;}
                while(balance<0&&end>i&&s.charAt(end-1)==closer){end--;balance++;}
            }
            return end;
        }
        if((Character.isLetterOrDigit(c)||c=='_')&&(i==0||!emailChar(s.charAt(i-1)))){
            Matcher m=EMAIL.matcher(s);m.region(i,n);if(m.lookingAt())return m.end();
        }
        if(c=='@'){int end=i+1;while(end<n&&(Character.isLetterOrDigit(s.charAt(end))||s.charAt(end)=='_'||s.charAt(end)=='-'))end++;if(end>i+1)return end;}
        return -1;
    }
    private static boolean emailChar(char c){return Character.isLetterOrDigit(c)||"._%+-".indexOf(c)>=0;}
}
