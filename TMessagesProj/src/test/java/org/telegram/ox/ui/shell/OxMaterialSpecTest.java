package org.telegram.ox.ui.shell;

import org.junit.Test;
import static org.junit.Assert.*;

public class OxMaterialSpecTest {
    @Test public void wallpaperStrengthIsMonotonicAndBounded() {
        assertEquals(1f, OxMaterial.wallpaperReadingAlpha(-20), 0f);
        assertEquals(0f, OxMaterial.wallpaperReadingAlpha(120), 0f);
        float previous = 1f;
        for (int i = 0; i <= 100; i++) {
            float opacity = OxMaterial.wallpaperReadingAlpha(i);
            assertTrue(opacity <= previous);
            previous = opacity;
        }
    }

    @Test public void wallpaperDefaultsUseFullStrengthWhileReadingPagesStayScattered() {
        for (String scene : new String[]{"chat", "settings", "terminal"}) {
            int strength = OxMaterial.defaultWallpaperStrength(scene);
            assertEquals(100, strength);
            assertTrue(OxMaterial.wallpaperBlur(scene) > 0);
        }
        assertEquals(100, OxMaterial.defaultWallpaperStrength("home"));
    }

    @Test public void contentIsGlassButUnrefractedInEveryStudy() {
        for (OxMaterial.Study study : OxMaterial.Study.values()) {
            OxMaterial.Spec content = OxMaterial.resolve(OxMaterial.Layer.CONTENT, study, 18);
            assertEquals("E-01：内容层必须是玻璃，不是 STANDARD",
                    OxMaterial.Kind.GLASS, content.kind);
            assertEquals("内容层不做折射（大面积折射会晕）", 0f, content.strength, 0f);
            assertTrue("E-01：模糊要 > 0", content.blur > 0);
            assertTrue("E-01：填充要在 8-15% 之间，不能像透明框框",
                    content.alpha >= .08f && content.alpha <= .15f);
            assertTrue("E-01：要有边缘高光", content.rim > 0f);
            assertEquals(18f, content.radius, 0f);
            assertTrue(OxMaterial.readingAlpha(study) >= .8f);
        }
    }

    @Test public void textControlsDefaultToRegularAndHaveRealOpticalParameters() {
        for (OxMaterial.Study study : OxMaterial.Study.values()) {
            OxMaterial.Spec control = OxMaterial.resolve(OxMaterial.Layer.CONTROL, study, 22);
            assertEquals(OxMaterial.Kind.GLASS, control.kind);
            assertTrue(control.blur > 0);
            assertTrue(control.strength > 0 && control.edge > 0);
            assertEquals(22f, control.radius, 0f);
        }
    }

    @Test public void clearAndSettingsHaveDistinctMaterialRoles() {
        OxMaterial.Spec clear = OxMaterial.clearSpec(22);
        assertEquals(OxMaterial.Kind.CLEAR_GLASS, clear.kind);
        assertTrue(clear.alpha < .1f && clear.strength > 0);
        for (OxMaterial.Study study : OxMaterial.Study.values()) {
            OxMaterial.Spec group = OxMaterial.settingsGroup(study);
            assertEquals(OxMaterial.Kind.STANDARD, group.kind);
            assertEquals(0f, group.strength, 0f);
            assertTrue(group.alpha > .3f && group.alpha < .5f);
        }
    }
    @Test public void opaqueActionFillsAlwaysKeepReadableInk() {
        assertEquals(0xFF000000, OxMaterial.legibleOn(0xFFC8EF6A));
        assertEquals(0xFFFFFFFF, OxMaterial.legibleOn(0xFF111315));
        for (int r=0;r<=255;r+=17) for(int g=0;g<=255;g+=17) for(int b=0;b<=255;b+=17) {
            int fill=0xFF000000|(r<<16)|(g<<8)|b;
            double y=.2126*channel(r)+.7152*channel(g)+.0722*channel(b);
            double ink=OxMaterial.legibleOn(fill)==0xFF000000?0:1;
            assertTrue((Math.max(y,ink)+.05)/(Math.min(y,ink)+.05)>=4.5);
        }
    }
    private static double channel(int value){double c=value/255.0;return c<=.04045?c/12.92:Math.pow((c+.055)/1.055,2.4);}

    @Test public void reducedTransparencyFrostsEveryRoleIncludingClearAndSettings() {
        for(OxMaterial.Study study:OxMaterial.Study.values()) {
            OxMaterial.Spec[] bases={OxMaterial.resolve(OxMaterial.Layer.CONTENT,study,18),
                    OxMaterial.resolve(OxMaterial.Layer.CONTROL,study,22),
                    OxMaterial.clearSpec(24),OxMaterial.settingsGroup(study)};
            for(OxMaterial.Spec base:bases) {
                OxMaterial.Spec result=OxMaterial.accessible(base,-1,true,false,false);
                assertTrue(result.alpha>=.88f);assertTrue(result.blur>=24);
                assertEquals(0,result.strength,0);assertTrue(result.rim<=.08f);
                assertEquals(base.radius,result.radius,0);
            }
        }
    }
    @Test public void contrastRaisesOpacityAndOutlineForEveryMaterialRole() {
        for(OxMaterial.Study study:OxMaterial.Study.values())for(OxMaterial.Layer layer:OxMaterial.Layer.values()) {
            OxMaterial.Spec base=OxMaterial.resolve(layer,study,18);
            OxMaterial.Spec result=OxMaterial.accessible(base,-1,false,true,false);
            assertTrue(result.alpha>=.7f);assertTrue(result.border>=1);
            assertEquals(base.kind,result.kind);assertEquals(base.strength,result.strength,0);
        }
    }
    @Test public void combinedModifiersKeepTheirStrongerRequirementsAndAreIdempotent() {
        OxMaterial.Spec base=OxMaterial.clearSpec(24);
        OxMaterial.Spec once=OxMaterial.accessible(base,28,true,true,true);
        OxMaterial.Spec twice=OxMaterial.accessible(once,-1,true,true,true);
        assertEquals(.88f,once.alpha,0);assertEquals(0,once.elastic,0);assertEquals(28,once.radius,0);
        assertTrue(once.border>=1);assertTrue(once.blur>=24);
        assertEquals(once.alpha,twice.alpha,0);assertEquals(once.blur,twice.blur,0);
        assertEquals(once.border,twice.border,0);assertEquals(once.radius,twice.radius,0);
    }
    @Test public void presentationTintNeverUndoesAReadabilityRequirement() {
        OxMaterial.Spec base=OxMaterial.clearSpec(20);
        for(boolean reduce:new boolean[]{false,true})for(boolean contrast:new boolean[]{false,true}) {
            OxMaterial.Spec result=OxMaterial.accessible(base,-1,reduce,contrast,false);
            assertTrue(OxMaterial.presentationAlpha(result)>=result.alpha);
            assertTrue(OxMaterial.presentationAlpha(result)<=1);
        }
    }
    @Test public void normalAppearanceReturnsAfterTheModifiersAreDisabled() {
        for(OxMaterial.Study study:OxMaterial.Study.values()) {
            OxMaterial.Spec base=OxMaterial.resolve(OxMaterial.Layer.CONTROL,study,20);
            OxMaterial.accessible(base,-1,true,true,true);
            OxMaterial.Spec normal=OxMaterial.accessible(base,-1,false,false,false);
            assertEquals(base.alpha,normal.alpha,0);assertEquals(base.blur,normal.blur,0);
            assertEquals(base.strength,normal.strength,0);assertEquals(base.rim,normal.rim,0);
            assertEquals(base.elastic,normal.elastic,0);assertEquals(base.border,normal.border,0);
        }
    }
    @Test public void semanticActionsPreserveReadabilityAcrossEveryRole() {
        for(OxMaterial.Study study:OxMaterial.Study.values())for(OxAction.Role role:OxAction.Role.values()) {
            OxMaterial.Spec base=OxMaterial.resolve(OxMaterial.Layer.CONTROL,study,22);
            for(boolean reduce:new boolean[]{false,true}) {
                OxMaterial.Spec accessible=OxMaterial.accessible(base,-1,reduce,true,true);
                OxMaterial.Spec action=OxAction.spec(accessible,role,22,true);
                assertTrue(action.alpha>=.70f);assertTrue(action.border>=1);
                assertEquals(accessible.alpha,action.alpha,0);
                assertEquals(accessible.blur,action.blur,0);assertEquals(0,action.elastic,0);
                if(reduce){assertTrue(action.alpha>=.88f);assertEquals(0,action.strength,0);}
            }
        }
    }

}
