package org.telegram.ox.ui.skin;

import org.junit.Test;
import static org.junit.Assert.*;

/** M3.2：系统栏/手势条深浅按实际背景亮度判定。 */
public class OxSystemBarContrastTest {

    @Test public void darkBackgroundKeepsWhiteGesturalBar() {
        // 深色皮肤页面底色：不能要求深色手势条，否则白条压成和背景同色。
        assertFalse(Contrast.needsDarkSystemBars(0xFF111315));
        assertFalse(Contrast.needsDarkSystemBars(0xFF000000));
        assertFalse(Contrast.needsDarkSystemBars(0xFF1C1F22));
    }

    @Test public void lightBackgroundUsesDarkGesturalBar() {
        assertTrue(Contrast.needsDarkSystemBars(0xFFF6F2E9));
        assertTrue(Contrast.needsDarkSystemBars(0xFFFFFFFF));
        assertTrue(Contrast.needsDarkSystemBars(0xFFEDEAE0));
    }

    @Test public void midToneBoundaryIsExplicit() {
        // 阈值是 WCAG 相对亮度 0.5（已做 gamma 线性化，不是 sRGB 中灰 0x80）。
        assertFalse(Contrast.needsDarkSystemBars(0xFFB4B4B4));
        assertTrue(Contrast.needsDarkSystemBars(0xFFBCBCBC));
    }
}
