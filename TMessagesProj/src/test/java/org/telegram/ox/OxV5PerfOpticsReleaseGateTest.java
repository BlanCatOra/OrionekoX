package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.telegram.ox.perf.OxPerformanceProfile;
import org.telegram.ox.ui.shell.OxEffect;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.shell.OxOpticsPolicy;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;

/**
 * v5 性能四档光学联动（Q4 / M7.1 / M2.13）与发布脚本四包防覆盖硬闸（S10 / D11 / FLOW01）回归测试。
 */
public class OxV5PerfOpticsReleaseGateTest {

    @Before
    public void setUp() {
        OxMode.setModernMaterialEnabled(true);
        OxMode.setMaterialRefractionEnabled(true);
        OxMode.setHighQualityOptics(false);
        OxMode.setReducedTransparency(false);
        OxMode.setIncreasedContrast(false);
        OxMode.setReducedMotion(false);
        OxMode.setPerfTier(OxPerformanceProfile.TIER_BALANCED);
        OxMode.setPerfTierLocked("");
    }

    @After
    public void tearDown() {
        OxMode.setModernMaterialEnabled(true);
        OxMode.setMaterialRefractionEnabled(true);
        OxMode.setHighQualityOptics(false);
        OxMode.setReducedTransparency(false);
        OxMode.setIncreasedContrast(false);
        OxMode.setReducedMotion(false);
        OxMode.setPerfTier(OxPerformanceProfile.TIER_BALANCED);
        OxMode.setPerfTierLocked("");
        OxMode.setEffectEnabled("char_rain", false);
        OxMode.setEffectEnabled("ox_line", false);
    }

    @Test
    public void fourPerformanceTiersCoordinateOpticsAndLockOverride() {
        // 1. 均衡档（默认）：允许局部实时模糊与基础单次折射，不开启多重追踪
        assertEquals(OxPerformanceProfile.TIER_BALANCED, OxOpticsPolicy.effectiveTier());
        assertTrue(OxOpticsPolicy.allowLiveBackdropBlur(null));
        assertTrue(OxOpticsPolicy.allowRealtimeRefraction(null));
        assertFalse(OxOpticsPolicy.allowRaymarchTrace(null));
        assertTrue(OxOpticsPolicy.allowContinuousEffects());

        // 2. 省电档：回退预模糊静态采样，停用实时着色器与持续重绘装饰特效
        OxMode.setPerfTier(OxPerformanceProfile.TIER_SAVER);
        assertFalse(OxOpticsPolicy.allowLiveBackdropBlur(null));
        assertFalse(OxOpticsPolicy.allowRealtimeRefraction(null));
        assertFalse(OxOpticsPolicy.allowRaymarchTrace(null));
        assertFalse(OxOpticsPolicy.allowContinuousEffects());

        // 持续重绘装饰特效（char_rain）在省电档下停绘，非持续静态特效（ox_line）仍可按需绘制
        OxMode.setEffectEnabled("char_rain", true);
        OxMode.setEffectEnabled("ox_line", true);
        assertFalse("省电档应停用持续重绘装饰层", OxEffect.shouldDraw("char_rain", true));
        assertTrue("非持续装饰层不受持续重绘门控误伤", OxEffect.shouldDraw("ox_line", true));

        // 3. 锁定「极速」档后，即便底层 perfTier 仍是 saver，effectiveTier 仍以锁档为准并开启多重追踪
        OxMode.setPerfTierLocked(OxPerformanceProfile.TIER_EXTREME);
        assertEquals(OxPerformanceProfile.TIER_EXTREME, OxOpticsPolicy.effectiveTier());
        assertTrue(OxOpticsPolicy.allowLiveBackdropBlur(null));
        assertTrue(OxOpticsPolicy.allowRealtimeRefraction(null));
        assertTrue(OxOpticsPolicy.allowRaymarchTrace(null));

        // 4. 开启「减少透明」时强制关闭实时模糊采样（无障碍优先于高档位）
        OxMode.setReducedTransparency(true);
        assertFalse(OxOpticsPolicy.allowLiveBackdropBlur(null));
        assertFalse(OxOpticsPolicy.allowRealtimeRefraction(null));
    }

    @Test
    public void balancedKeepsLiveBlurLocalWhilePerformanceCoversLargeSurfaces() {
        // 均衡：局部控件实时，大面积卡片/面板回退预模糊采样
        assertFalse(OxOpticsPolicy.isLargeSurface(OxMaterial.Layer.CONTROL));
        assertFalse(OxOpticsPolicy.isLargeSurface(OxMaterial.Layer.CHILD));
        assertTrue(OxOpticsPolicy.isLargeSurface(OxMaterial.Layer.CONTENT));
        assertTrue(OxOpticsPolicy.isLargeSurface(OxMaterial.Layer.PRESENTATION));
        assertTrue(OxOpticsPolicy.isLargeSurface(OxMaterial.Layer.CONTAINER));
        assertTrue("控件层实时模糊", OxOpticsPolicy.allowLiveBackdropBlur(null, OxMaterial.Layer.CONTROL));
        assertFalse("均衡档不给整块面板铺实时模糊",
                OxOpticsPolicy.allowLiveBackdropBlur(null, OxMaterial.Layer.CONTENT));
        assertFalse(OxOpticsPolicy.allowLiveBlurForLargeSurface(null));

        // 性能：大面积也实时
        OxMode.setPerfTier(OxPerformanceProfile.TIER_PERFORMANCE);
        assertTrue(OxOpticsPolicy.allowLiveBlurForLargeSurface(null));
        assertTrue(OxOpticsPolicy.allowLiveBackdropBlur(null, OxMaterial.Layer.CONTENT));
        assertTrue(OxOpticsPolicy.allowLiveBackdropBlur(null, OxMaterial.Layer.PRESENTATION));

        // 极速：同样铺满，并开多重追踪
        OxMode.setPerfTier(OxPerformanceProfile.TIER_EXTREME);
        assertTrue(OxOpticsPolicy.allowLiveBackdropBlur(null, OxMaterial.Layer.CONTAINER));
        assertTrue(OxOpticsPolicy.allowRaymarchTrace(null));

        // 省电：两层都退回静态采样
        OxMode.setPerfTier(OxPerformanceProfile.TIER_SAVER);
        assertFalse(OxOpticsPolicy.allowLiveBackdropBlur(null, OxMaterial.Layer.CONTROL));
        assertFalse(OxOpticsPolicy.allowLiveBackdropBlur(null, OxMaterial.Layer.CONTENT));

        // 无障碍优先级高于档位
        OxMode.setPerfTier(OxPerformanceProfile.TIER_PERFORMANCE);
        OxMode.setReducedTransparency(true);
        assertFalse(OxOpticsPolicy.allowLiveBackdropBlur(null, OxMaterial.Layer.CONTROL));
        assertFalse(OxOpticsPolicy.allowLiveBackdropBlur(null, OxMaterial.Layer.CONTENT));
    }

    @Test
    public void lockedPerformanceOverridesSaverForLargeSurfaces() {
        OxMode.setPerfTier(OxPerformanceProfile.TIER_SAVER);
        OxMode.setPerfTierLocked(OxPerformanceProfile.TIER_PERFORMANCE);
        assertEquals(OxPerformanceProfile.TIER_PERFORMANCE, OxOpticsPolicy.effectiveTier());
        assertTrue(OxOpticsPolicy.allowLiveBackdropBlur(null, OxMaterial.Layer.CONTENT));
        OxMode.setPerfTierLocked("");
    }

    @Test
    public void surfaceDrawableConsumesLayerAwareBlurPolicy() throws Exception {
        String drawable = readRepoFile(
                "TMessagesProj/src/main/java/org/telegram/ox/ui/shell/OxSurfaceDrawable.java");
        assertTrue("绘制时必须按层判断实时模糊",
                drawable.contains("allowLiveBackdropBlur(view.getContext(), spec.layer)"));
        String material = readRepoFile(
                "TMessagesProj/src/main/java/org/telegram/ox/ui/shell/OxMaterial.java");
        assertTrue("Spec 必须携带所属层", material.contains("public final Layer layer;"));
        assertTrue("resolve 必须把请求层写进 Spec", material.contains(".withLayer(layer)"));
    }

    private static String stripComments(String raw) {
        StringBuilder sb = new StringBuilder();
        for (String line : raw.split("\n")) {
            String t = line.trim();
            if (t.startsWith("#")) continue;
            sb.append(line).append('\n');
        }
        return sb.toString();
    }

    @Test
    public void releaseScriptsEnforceFourApkMatrixNoSwallowedErrorsAndNoClobber() throws Exception {
        String releaseSh = stripComments(readRepoFile("tools/release.sh"));
        String publishPy = stripComments(readRepoFile("tools/publish-release.py"));

        assertFalse("release.sh 严禁再用 || true 吞掉校验错误", releaseSh.contains("|| true"));
        assertFalse("release.sh 严禁再用 --clobber 覆盖已发布资产", releaseSh.contains("--clobber"));
        assertFalse("release.sh 严禁自动猜测首个在线设备", releaseSh.contains("awk 'NR>1"));

        for (String step : new String[]{
                "build apk --release",
                "build apk --debug",
                "--target-platform android-arm64",
                "--target-platform android-arm64,android-x64",
                "-PrequireReleaseSigning=true"}) {
            assertTrue("release.sh 必须包含构建参数 " + step, releaseSh.contains(step));
        }

        assertFalse("publish-release.py 严禁含 --clobber", publishPy.contains("--clobber"));
        assertTrue("publish-release.py 必须校验全部四包（含 debug 与 standalone）",
                publishPy.contains("dual_standalone_apk")
                        && publishPy.contains("arm64_standalone_apk")
                        && publishPy.contains("dual_debug_apk")
                        && publishPy.contains("arm64_debug_apk")
                        && publishPy.contains("parse_checksums"));
    }

    private static String readRepoFile(String rel) throws Exception {
        for (String prefix : new String[]{"", "../", "../../"}) {
            Path p = Paths.get(prefix + rel);
            if (Files.isRegularFile(p)) {
                return new String(Files.readAllBytes(p), StandardCharsets.UTF_8);
            }
        }
        throw new IllegalStateException("missing repo file: " + rel);
    }
}
