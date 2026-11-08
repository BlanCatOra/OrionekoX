package org.telegram.ox.ui.common;

import org.junit.Test;
import static org.junit.Assert.*;

public class OxImageBoundsTest {
    @Test public void cameraPhotoStaysWithinScreenAndAllocationBudget(){
        int s=OxImageBounds.sampleSize(6000,4000,1080,2400);
        assertTrue((6000L/s)*(4000L/s)<=8_000_000);
        assertTrue(6000/s<=2160);
    }
    @Test public void extremePanoramaCannotBypassHeightBasedSampling(){
        int s=OxImageBounds.sampleSize(100000,1000,320,320);
        assertTrue(100000/s<=640);
    }
    @Test public void maximumIntegerMetadataDoesNotOverflow(){
        int s=OxImageBounds.sampleSize(Integer.MAX_VALUE,Integer.MAX_VALUE,1,1);
        assertTrue(s>0);assertTrue(((long)Integer.MAX_VALUE/s)*(Integer.MAX_VALUE/(long)s)<=2);
    }
    @Test public void smallPhotosAreNotUpsampled(){assertEquals(1,OxImageBounds.sampleSize(80,60,1080,2400));}
    @Test(expected=IllegalArgumentException.class) public void corruptDimensionsAreRejected(){OxImageBounds.sampleSize(0,20,320,320);}
}
