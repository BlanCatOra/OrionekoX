package org.telegram.ox.ui.home;
import org.junit.Test;
import static org.junit.Assert.*;
public class OxDragCollisionTest {
    @Test public void stationaryFingerCannotSwapRepackedNeighboursRepeatedly(){
        OxDragCollision p=new OxDragCollision();assertFalse(p.ready("b",50,50,0));assertTrue(p.ready("b",50,50,85));p.swapped(0,0,100,100,85);
        for(int time=300;time<2000;time+=100)assertFalse(p.ready("new-neighbour",50,50,time));
    }
    @Test public void leavingAndReturningRequiresNewDwell(){
        OxDragCollision p=new OxDragCollision();p.swapped(0,0,100,100,0);assertFalse(p.ready(null,120,50,200));assertFalse(p.ready("b",50,50,300));assertFalse(p.ready("b",50,50,384));assertTrue(p.ready("b",50,50,385));
    }
    @Test public void autoScrollMovesTheBlockedRegionWithActualContent(){
        OxDragCollision p=new OxDragCollision();p.swapped(0,100,100,200,0);p.scroll(120);assertFalse(p.ready("next",50,150,200));assertTrue(p.ready("next",50,150,285));
    }
    @Test public void gapsAndChangedTargetsNeverReusePreviousDwell(){
        OxDragCollision p=new OxDragCollision();assertFalse(p.ready("a",50,50,0));assertFalse(p.ready(null,50,50,90));assertFalse(p.ready("b",50,50,100));assertFalse(p.ready("a",50,50,170));assertFalse(p.ready("a",50,50,254));assertTrue(p.ready("a",50,50,255));p.reset();assertFalse(p.ready("a",50,50,500));
    }
}
