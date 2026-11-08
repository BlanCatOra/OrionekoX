package org.telegram.ox.ui.home;

import org.junit.Test;
import static org.junit.Assert.*;

public class OxDragAutoScrollTest {
    private int travel(int hz, float pointer) {
        OxDragAutoScroll scroll = new OxDragAutoScroll();
        scroll.reset(0);
        int pixels = 0;
        for (int frame = 1; frame <= hz; frame++)
            pixels += scroll.step(pointer, 0, 1000, 64, 720, Math.round(frame * 1000f / hz));
        return pixels;
    }

    @Test public void fullEdgeSpeedIsStableAcrossRefreshRates() {
        for (int hz : new int[]{30, 60, 90, 120, 144, 240}) {
            assertEquals("down at " + hz, 720, travel(hz, 1000), 1);
            assertEquals("up at " + hz, -720, travel(hz, 0), 1);
        }
    }
    @Test public void shallowEdgeKeepsSubpixelTravelAtHighRefreshRates() {
        for (int hz : new int[]{30, 60, 90, 120, 144, 240})
            assertEquals("shallow edge at " + hz, 22.5f, travel(hz, 938), 1);
    }
    @Test public void frameStallIsCappedWithoutAFollowingCatchupJump() {
        OxDragAutoScroll scroll = new OxDragAutoScroll();scroll.reset(0);
        assertEquals(36, scroll.step(1000, 0, 1000, 64, 720, 5000));
        assertEquals(7, scroll.step(1000, 0, 1000, 64, 720, 5010));
    }
    @Test public void returningToCentreClearsSubpixelTravel() {
        OxDragAutoScroll scroll = new OxDragAutoScroll();scroll.reset(0);
        assertEquals(0, scroll.step(1000, 0, 1000, 64, 60, 10));
        assertEquals(0, scroll.step(500, 0, 1000, 64, 60, 20));
        assertEquals(0, scroll.step(1000, 0, 1000, 64, 60, 30));
    }
    @Test public void reversingDirectionDoesNotInheritOldFraction() {
        OxDragAutoScroll scroll = new OxDragAutoScroll();scroll.reset(0);
        assertEquals(0, scroll.step(1000, 0, 1000, 64, 60, 10));
        assertEquals(0, scroll.step(0, 0, 1000, 64, 60, 20));
        assertEquals(-1, scroll.step(0, 0, 1000, 64, 60, 30));
    }
    @Test public void boundaryAndNewGestureClearFraction() {
        OxDragAutoScroll scroll = new OxDragAutoScroll();scroll.reset(0);
        scroll.step(1000, 0, 1000, 64, 60, 10);scroll.reachedBoundary();
        assertEquals(0, scroll.step(1000, 0, 1000, 64, 60, 20));
        scroll.reset(10000);
        assertEquals(0, scroll.step(1000, 0, 1000, 64, 60, 10010));
    }
    @Test public void duplicateOrBackwardsTimestampsDoNotAddTravel() {
        OxDragAutoScroll scroll = new OxDragAutoScroll();scroll.reset(100);
        assertEquals(0, scroll.step(1000, 0, 1000, 64, 720, 100));
        assertEquals(0, scroll.step(1000, 0, 1000, 64, 720, 90));
        assertEquals(7, scroll.step(1000, 0, 1000, 64, 720, 110));
    }
    @Test public void smallViewportClampsZonesAndOutsidePointerClampsSpeed() {
        OxDragAutoScroll scroll = new OxDragAutoScroll();scroll.reset(0);
        assertEquals(36, scroll.step(10000, 0, 80, 64, 720, 50));
        assertEquals(0, scroll.step(40, 0, 80, 64, 720, 100));
        assertEquals(-36, scroll.step(-10000, 0, 80, 64, 720, 150));
    }
}
