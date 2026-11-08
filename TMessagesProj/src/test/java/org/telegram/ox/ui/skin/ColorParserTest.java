package org.telegram.ox.ui.skin;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/** {@link ColorParser} 的单测。 */
public class ColorParserTest {

    private static final int FALLBACK = 0x12345678;

    @Test
    public void hexSixDigits() {
        assertEquals(0xFFF7F3E8, ColorParser.parse("#F7F3E8", FALLBACK));
    }

    @Test
    public void hexEightDigits() {
        assertEquals(0x80FF0000, ColorParser.parse("#80FF0000", FALLBACK));
    }

    @Test
    public void hexThreeDigits() {
        // #F00 → #FF0000
        assertEquals(0xFFFF0000, ColorParser.parse("#F00", FALLBACK));
    }

    @Test
    public void lowercaseHex() {
        assertEquals(0xFFAABBCC, ColorParser.parse("#aabbcc", FALLBACK));
    }

    @Test
    public void rgba() {
        int c = ColorParser.parse("rgba(0,0,0,0.42)", FALLBACK);
        assertEquals(0, (c >> 16) & 0xFF);
        assertEquals(Math.round(0.42f * 255f), (c >> 24) & 0xFF);
    }

    @Test
    public void rgbaFullAlpha() {
        assertEquals(0xFFFFFFFF, ColorParser.parse("rgba(255,255,255,1)", FALLBACK));
    }

    @Test
    public void rgbaZeroAlpha() {
        assertEquals(0x00000000, ColorParser.parse("rgba(0,0,0,0)", FALLBACK));
    }

    @Test
    public void rgb() {
        assertEquals(0xFF112233, ColorParser.parse("rgb(17,34,51)", FALLBACK));
    }

    @Test
    public void namedTransparent() {
        assertEquals(0x00000000, ColorParser.parse("transparent", FALLBACK));
    }

    @Test
    public void namedBlackWhite() {
        assertEquals(0xFF000000, ColorParser.parse("black", FALLBACK));
        assertEquals(0xFFFFFFFF, ColorParser.parse("white", FALLBACK));
    }

    @Test
    public void invalidReturnsFallback() {
        assertEquals(FALLBACK, ColorParser.parse("green", FALLBACK));
        assertEquals(FALLBACK, ColorParser.parse("#GGGGGG", FALLBACK));
        assertEquals(FALLBACK, ColorParser.parse("#12345", FALLBACK));
        assertEquals(FALLBACK, ColorParser.parse("", FALLBACK));
        assertEquals(FALLBACK, ColorParser.parse(null, FALLBACK));
    }

    @Test
    public void tokenRefIsNotColorLiteral() {
        assertFalse(ColorParser.isColorLiteral("$token.color.accent"));
        assertTrue(ColorParser.isColorLiteral("#FFFFFF"));
    }

    @Test
    public void toHexRoundTrip() {
        int c = 0xFFAABBCC;
        assertEquals(c, ColorParser.parse(ColorParser.toHex(c), FALLBACK));
    }

    @Test
    public void clampsOutOfRange() {
        // 超范围被夹到 0-255
        int c = ColorParser.parse("rgb(300,-5,128)", FALLBACK);
        assertEquals(255, (c >> 16) & 0xFF);
        assertEquals(0, (c >> 8) & 0xFF);
        assertEquals(128, c & 0xFF);
    }
}
