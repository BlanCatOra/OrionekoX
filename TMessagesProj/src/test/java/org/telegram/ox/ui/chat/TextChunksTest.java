package org.telegram.ox.ui.chat;

import org.junit.Test;
import static org.junit.Assert.*;

public class TextChunksTest {
    private void roundTrip(String source,int limit){
        int[] ends=TextChunks.ends(source,limit);int begin=0;StringBuilder rebuilt=new StringBuilder();
        for(int end:ends){
            assertTrue(end>begin);assertTrue(end-begin<=limit);
            if(end<source.length()){
                assertFalse(Character.isHighSurrogate(source.charAt(end-1))&&Character.isLowSurrogate(source.charAt(end)));
                assertFalse(source.charAt(end-1)=='\r'&&source.charAt(end)=='\n');
            }
            rebuilt.append(source,begin,end);begin=end;
        }
        assertEquals(source,rebuilt.toString());
    }
    @Test public void emptyOutputIsEmpty(){assertEquals(0,TextChunks.ends("",2048).length);}
    @Test public void whitespaceAndFinalNewlinesAreNeverTrimmed(){roundTrip(" \t\r\n\n  A\r\n\n",4);}
    @Test public void surrogatePairsAndCrLfStayWholeAtEveryBoundary(){
        for(int limit=2;limit<32;limit++)roundTrip("🙂🙂A\r\n🙂\r\n中🙂\r\n",limit);
    }
    @Test public void longLinesAreBoundedWithoutLosingCharacters(){
        char[] values=new char[100001];java.util.Arrays.fill(values,'x');roundTrip(new String(values),2048);
    }
    @Test public void randomUnicodeSourceRoundTrips(){
        java.util.Random r=new java.util.Random(4701);StringBuilder source=new StringBuilder();
        for(int i=0;i<10000;i++)source.append(new String[]{"中","🙂","\r\n","\n","\t","x"}[r.nextInt(6)]);
        roundTrip(source.toString(),2048);
    }
    @Test public void lineBoundariesArePreferredWhenNearEnd(){assertArrayEquals(new int[]{7,13},TextChunks.ends("abcdef\nghijkl",8));}
    @Test(expected=IllegalArgumentException.class) public void impossibleChunkSizeIsRejected(){TextChunks.ends("🙂",1);}
}
