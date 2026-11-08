package org.telegram.ox.ui.chat;

/** Source offsets for a bounded native text reader; concatenating chunks is lossless. */
final class TextChunks {
    static int end(String source,int begin,int limit){
        if(limit<2)throw new IllegalArgumentException("limit");
        int end=(int)Math.min(source.length(),(long)begin+limit);
        if(end<source.length()){
            int newline=source.lastIndexOf('\n',end-1);
            if(newline>=begin+limit/2)end=newline+1;
            if(Character.isHighSurrogate(source.charAt(end-1))&&Character.isLowSurrogate(source.charAt(end)))end--;
            if(source.charAt(end-1)=='\r'&&source.charAt(end)=='\n')end--;
        }
        return end;
    }
    static int[] ends(String source,int limit){
        if(limit<2)throw new IllegalArgumentException("limit");
        java.util.ArrayList<Integer> result=new java.util.ArrayList<>();
        int begin=0;
        while(begin<source.length()){
            int end=end(source,begin,limit);
            result.add(end);begin=end;
        }
        int[] offsets=new int[result.size()];for(int i=0;i<offsets.length;i++)offsets[i]=result.get(i);return offsets;
    }
}
