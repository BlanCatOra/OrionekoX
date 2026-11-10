package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.shell.OxMaterial;

public class OxMaterialGlassTest {

    /** E-01：模糊半径下限，dp。 */
    private static final float MIN_BLUR = 20f;
    /** E-01：模糊半径上限，dp。 */
    private static final float MAX_BLUR = 30f;
    /** E-01：半透明填充下限（低于 0.05 看起来像框框）。 */
    private static final float MIN_ALPHA = 0.08f;
    /** E-01：半透明填充上限。 */
    private static final float MAX_ALPHA = 0.15f;

    @Test
    public void everyStudyHasBlurInRange() {
        // 三套（A/B/C）的 content blur 都必须在 20-30dp 之间。
        for (OxMaterial.Study study : OxMaterial.Study.values()) {
            OxMaterial.Spec spec = OxMaterial.resolve(OxMaterial.Layer.CONTENT, study, 16f);
            assertTrue("套系 " + study + " 的 blur=" + spec.blur
                            + "dp 低于 E-01 下限 " + MIN_BLUR + "dp",
                    spec.blur >= MIN_BLUR);
            assertTrue("套系 " + study + " 的 blur=" + spec.blur
                            + "dp 高于 E-01 上限 " + MAX_BLUR + "dp",
                    spec.blur <= MAX_BLUR);
        }
    }

    @Test
    public void everyStudyHasAlphaInRange() {
        // 三套的 content alpha 都必须在 8-15% 之间。
        //
        // 关键：不能低于 0.05——那是用户说的「透明框框」。
        for (OxMaterial.Study study : OxMaterial.Study.values()) {
            OxMaterial.Spec spec = OxMaterial.resolve(OxMaterial.Layer.CONTENT, study, 16f);
            assertTrue("套系 " + study + " 的 alpha=" + spec.alpha
                            + " 低于 E-01 下限 " + MIN_ALPHA,
                    spec.alpha >= MIN_ALPHA);
            assertTrue("套系 " + study + " 的 alpha=" + spec.alpha
                            + " 高于 E-01 上限 " + MAX_ALPHA,
                    spec.alpha <= MAX_ALPHA);
        }
    }

    @Test
    public void noStudyIsTransparentFrame() {
        // E-01 明确说「不要用纯透明（alpha < 0.05 会看起来像框框）」。
        for (OxMaterial.Study study : OxMaterial.Study.values()) {
            OxMaterial.Spec spec = OxMaterial.resolve(OxMaterial.Layer.CONTENT, study, 16f);
            assertTrue("套系 " + study + " 的 alpha=" + spec.alpha
                            + " 低于 0.05，会看起来像透明框框",
                    spec.alpha >= 0.05f);
        }
    }

    @Test
    public void everyStudyHasRimHighlight() {
        // E-01 第三要素：边缘高光。rim > 0 才会画那圈 1dp 白色渐变。
        for (OxMaterial.Study study : OxMaterial.Study.values()) {
            OxMaterial.Spec spec = OxMaterial.resolve(OxMaterial.Layer.CONTENT, study, 16f);
            assertTrue("套系 " + study + " 的 rim=" + spec.rim
                            + " 为 0，没有边缘高光",
                    spec.rim > 0f);
        }
    }

    @Test
    public void everyStudyHasBorder() {
        // 边缘高光之外还要有基础描边，否则玻璃边界不清。
        for (OxMaterial.Study study : OxMaterial.Study.values()) {
            OxMaterial.Spec spec = OxMaterial.resolve(OxMaterial.Layer.CONTENT, study, 16f);
            assertTrue("套系 " + study + " 没有 border",
                    spec.border > 0f);
        }
    }

    @Test
    public void studiesAreDistinct() {
        // 三套参数不能完全一样——否则「套系」这个选择没意义。
        OxMaterial.Spec a = OxMaterial.resolve(OxMaterial.Layer.CONTENT, OxMaterial.Study.A, 16f);
        OxMaterial.Spec b = OxMaterial.resolve(OxMaterial.Layer.CONTENT, OxMaterial.Study.B, 16f);
        OxMaterial.Spec c = OxMaterial.resolve(OxMaterial.Layer.CONTENT, OxMaterial.Study.C, 16f);
        assertTrue("A 和 B 的 blur 相同", a.blur != b.blur);
        assertTrue("B 和 C 的 blur 相同", b.blur != c.blur);
        assertTrue("A 和 C 的 blur 相同", a.blur != c.blur);
    }

    @Test
    public void higherStudyHasMoreBlur() {
        // B（柔雾）应该比 A（标准）更糊，A 应该比 C（通透）更糊。
        // 这是三套的设计意图，改参数时不能破坏。
        OxMaterial.Spec a = OxMaterial.resolve(OxMaterial.Layer.CONTENT, OxMaterial.Study.A, 16f);
        OxMaterial.Spec b = OxMaterial.resolve(OxMaterial.Layer.CONTENT, OxMaterial.Study.B, 16f);
        OxMaterial.Spec c = OxMaterial.resolve(OxMaterial.Layer.CONTENT, OxMaterial.Study.C, 16f);
        assertTrue("B 应该比 A 更糊（B=" + b.blur + " A=" + a.blur + "）",
                b.blur > a.blur);
        assertTrue("A 应该比 C 更糊（A=" + a.blur + " C=" + c.blur + "）",
                a.blur > c.blur);
    }

    @Test
    public void radiusIsSixteenOrTwentyEight() {
        // E-01：圆角统一 16dp（卡片）/ 28dp（胶囊）。
        // preferences() 传进去的 radius 要原样保留。
        assertEquals(16f, OxMaterial.resolve(OxMaterial.Layer.CONTENT, OxMaterial.Study.A, 16f).radius, 0.01f);
        assertEquals(28f, OxMaterial.resolve(OxMaterial.Layer.CONTENT, OxMaterial.Study.A, 28f).radius, 0.01f);
    }
}
