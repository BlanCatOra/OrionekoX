package org.telegram.ox.ui.home;
import org.junit.Test;
import static org.junit.Assert.*;
import java.util.*;
public class OxCardLayoutTest {
 @Test public void mixedSizesNeverOverlapAndStayInsideTwoColumns(){
  Random random=new Random(96);
  for(int run=0;run<250;run++){
   List<OxCardSize> sizes=new ArrayList<>();for(int i=0;i<60;i++)sizes.add(OxCardSize.values()[random.nextInt(4)]);
   List<OxCardLayout.Cell> cells=OxCardLayout.pack(sizes);Set<Integer> occupied=new HashSet<>();
   assertEquals(sizes.size(),cells.size());
   for(int i=0;i<cells.size();i++){OxCardLayout.Cell c=cells.get(i);assertTrue(c.column>=0&&c.column+c.columns<=2);
    assertEquals(sizes.get(i).cols,c.columns);assertEquals(sizes.get(i).rows,c.rows);
    for(int y=c.row;y<c.row+c.rows;y++)for(int x=c.column;x<c.column+c.columns;x++)assertTrue(occupied.add(y*2+x));}
  }
 }
 @Test public void tallCardAllowsNeighbourToStackInsteadOfWastingWholeRow(){
  List<OxCardLayout.Cell> c=OxCardLayout.pack(Arrays.asList(OxCardSize.S1x2,OxCardSize.S1x1,OxCardSize.S1x1,OxCardSize.S2x1));
  assertEquals(0,c.get(0).column);assertEquals(1,c.get(1).column);assertEquals(0,c.get(1).row);
  assertEquals(1,c.get(2).column);assertEquals(1,c.get(2).row);assertEquals(2,c.get(3).row);
 }
 @Test public void instanceIdentityKeepsTemplateSourceAndIndependentLayout(){
  OxCardData t=new OxCardData("todo","待办","真实内容",null,null,"cardSurface",false,OxCardSize.S1x1);
  OxCardData a=t.copy("todo@one"),b=t.copy("todo@two");a.size=OxCardSize.S2x2;a.hidden=true;
  assertEquals("todo",a.kind());assertEquals("todo",b.kind());assertNotEquals(a.id,b.id);
  assertEquals(OxCardSize.S1x1,b.size);assertFalse(b.hidden);assertFalse(t.hidden);
 }
 @Test public void accessibleSingleColumnPreservesEveryItemAndItsHeight(){
  List<OxCardSize> sizes=Arrays.asList(OxCardSize.S2x2,OxCardSize.S1x1,OxCardSize.S1x2,OxCardSize.S2x1);
  List<OxCardLayout.Cell> cells=OxCardLayout.pack(sizes,1);int nextRow=0;
  for(int i=0;i<cells.size();i++){OxCardLayout.Cell c=cells.get(i);assertEquals(0,c.column);assertEquals(1,c.columns);assertEquals(nextRow,c.row);assertEquals(sizes.get(i).rows,c.rows);nextRow+=c.rows;}
 }
 @Test public void storedInstancesKeepIndependentVisibilityAndIgnoreDuplicateIds(){
  OxCardData template=new OxCardData("todo","待办","内容",null,null,"cardSurface",false,OxCardSize.S1x1);
  List<OxCardStore.Entry> saved=Arrays.asList(new OxCardStore.Entry("todo",OxCardSize.S1x2,true),
   new OxCardStore.Entry("todo@one",OxCardSize.S2x1,false),new OxCardStore.Entry("todo@one",OxCardSize.S2x2,true));
  List<OxCardData> loaded=OxCardStore.apply(new ArrayList<>(Arrays.asList(template)),saved);
  assertEquals(2,loaded.size());assertTrue(loaded.get(0).hidden);assertFalse(loaded.get(1).hidden);
  assertEquals("todo@one",loaded.get(1).id);assertEquals(OxCardSize.S2x1,loaded.get(1).size);
 }
}
