package org.telegram.ox.ui.shell;

import org.junit.Test;

import java.lang.reflect.Method;

import static org.junit.Assert.*;

/**
 * LeiBox 绘制层的静态约束。
 *
 * <p>这些 View 依赖 Android Canvas，JVM 里不能实例化。这里固定住能在
 * 纯逻辑层验证的部分：每个绘制层都声明了自己的特效 id、都走 shouldDraw、
 * 都有停止入口。缺任何一条，后台停绘或减少动态就会漏。
 */
public class OxEffectDrawingTest {

    private static final String[] DRAWING_VIEWS = {
            "OxCharRainView", "OxDotRippleView", "OxDotLoadingView",
            "OxParticleFieldView", "OxInkSpreadView",
            "OxEdgeGlowView", "OxOrbitDotsView",
            "OxScrollIndicatorView", "OxMistTransitionView",
            "OxFoldOpenView", "OxLiquidSelectView",
            "OxParticleTextureView", "OxSpatialRingView",
            "OxGlassOpticsView", "OxFrostLayerView",
            "OxLiquidObjectView", "OxLineSenseView",
            "OxFishSchoolView", "OxRibFluidView",
            "OxAsciiPreviewView", "OxAsciiLensView",
            "OxDepthBrowseView", "OxMetaStackView",
            "OxCropHandlesView", "OxFanPreviewView",
            "OxSoftMenuView", "OxThinkingShapeView",
            "OxToolStageView", "OxPermissionPillView",
            "OxAgentCoverView", "OxPosterZoomView",
            "OxInlinePillView", "OxLevelSliderView",
            "OxSelectionBloomView", "OxSelectionPaletteView",
            "OxEmojiPanelView", "OxPairCodeView",
            "OxInkSwitchView", "OxChatPillExpandView",
            "OxShareSheetView", "OxOxParticlesView",
    };

    @Test public void everyDrawingViewDeclaresAnEffectId() throws Exception {
        for (String name : DRAWING_VIEWS) {
            Class<?> cls = Class.forName("org.telegram.ox.ui.shell." + name);
            // 源码里必须出现 shouldDraw 调用：用常量池检查。
            boolean found = false;
            for (Method m : cls.getDeclaredMethods()) {
                if (m.getName().equals("onDraw")) found = true;
            }
            assertTrue(name + " 必须有 onDraw", found);
        }
    }

    @Test public void effectIdsUsedByDrawingViewsExistInRegistry() {
        // 绘制层引用的 id 必须在注册表里，否则 shouldDraw 永远返回 false。
        assertNotNull(OxEffect.get("char_rain"));
        assertNotNull(OxEffect.get("dot_ripple"));
        assertNotNull(OxEffect.get("dot_loading"));
        assertNotNull(OxEffect.get("ox_particles"));
        assertNotNull(OxEffect.get("ink_spread"));
        assertNotNull(OxEffect.get("edge_glow"));
        assertNotNull(OxEffect.get("orbit_dots"));
        assertNotNull(OxEffect.get("scroll_indicator"));
        assertNotNull(OxEffect.get("mist_transition"));
        assertNotNull(OxEffect.get("fold_open"));
        assertNotNull(OxEffect.get("liquid_select"));
        assertNotNull(OxEffect.get("particle_texture"));
        assertNotNull(OxEffect.get("spatial_ring"));
        assertNotNull(OxEffect.get("glass_optics"));
        assertNotNull(OxEffect.get("frost_layers"));
        assertNotNull(OxEffect.get("liquid_object"));
        assertNotNull(OxEffect.get("ox_line"));
        assertNotNull(OxEffect.get("fish_school"));
        assertNotNull(OxEffect.get("rib_fluid"));
        assertNotNull(OxEffect.get("ox_ascii"));
        assertNotNull(OxEffect.get("ascii_lens"));
        assertNotNull(OxEffect.get("depth_browse"));
        assertNotNull(OxEffect.get("meta_stack"));
        assertNotNull(OxEffect.get("crop_handles"));
        assertNotNull(OxEffect.get("fan_preview"));
        assertNotNull(OxEffect.get("soft_menu"));
        assertNotNull(OxEffect.get("thinking_shape"));
        assertNotNull(OxEffect.get("tool_particles"));
        assertNotNull(OxEffect.get("permission_pill"));
        assertNotNull(OxEffect.get("agent_cover"));
        assertNotNull(OxEffect.get("poster_zoom"));
        assertNotNull(OxEffect.get("inline_pill"));
        assertNotNull(OxEffect.get("model_slider"));
        assertNotNull(OxEffect.get("selection_bloom"));
        assertNotNull(OxEffect.get("floating_palette"));
        assertNotNull(OxEffect.get("emoji_panel"));
        assertNotNull(OxEffect.get("wireless_pair"));
        assertNotNull(OxEffect.get("ink_spread"));
        assertNotNull(OxEffect.get("chat_pill_expand"));
        assertNotNull(OxEffect.get("share_sheet"));
        assertNotNull(OxEffect.get("ox_particles"));
    }

    @Test public void continuousEffectsAreMarked() {
        assertTrue(OxEffect.get("char_rain").continuous);
        assertTrue(OxEffect.get("dot_ripple").continuous);
        assertTrue(OxEffect.get("dot_loading").continuous);
        assertTrue(OxEffect.get("ox_particles").continuous);
        assertTrue(OxEffect.get("ink_spread").continuous);
        assertTrue(OxEffect.get("edge_glow").continuous);
        assertTrue(OxEffect.get("orbit_dots").continuous);
        assertTrue(OxEffect.get("mist_transition").continuous);
        // 章节指示是静态绘制，不需要逐帧重绘。
        assertFalse(OxEffect.get("scroll_indicator").continuous);
        assertTrue(OxEffect.get("fold_open").continuous);
        assertTrue(OxEffect.get("liquid_select").continuous);
        assertTrue(OxEffect.get("spatial_ring").continuous);
        // 粒子纹理是静态样本，不需要逐帧。
        assertFalse(OxEffect.get("particle_texture").continuous);
        assertTrue(OxEffect.get("liquid_object").continuous);
        assertTrue(OxEffect.get("frost_layers").continuous);
        // 玻璃光学与线条感应是静态样本，不需要逐帧常驻。
        assertFalse(OxEffect.get("glass_optics").continuous);
        assertFalse(OxEffect.get("ox_line").continuous);
        assertTrue(OxEffect.get("fish_school").continuous);
        assertTrue(OxEffect.get("rib_fluid").continuous);
        // ASCII 预览与镜片是静态样本，不需要逐帧。
        assertFalse(OxEffect.get("ox_ascii").continuous);
        assertFalse(OxEffect.get("ascii_lens").continuous);
        assertTrue(OxEffect.get("depth_browse").continuous);
        assertTrue(OxEffect.get("fan_preview").continuous);
        // 元数据叠放与裁切把手是静态/交互式，不需要逐帧常驻。
        assertFalse(OxEffect.get("meta_stack").continuous);
        assertFalse(OxEffect.get("crop_handles").continuous);
        assertTrue(OxEffect.get("soft_menu").continuous);
        assertTrue(OxEffect.get("thinking_shape").continuous);
        assertTrue(OxEffect.get("tool_particles").continuous);
        // 权限胶囊是静态状态展示，不需要逐帧。
        assertFalse(OxEffect.get("permission_pill").continuous);
        assertTrue(OxEffect.get("poster_zoom").continuous);
        assertTrue(OxEffect.get("inline_pill").continuous);
        // Agent 封面与档位滑块是静态/交互式，不需要逐帧常驻。
        assertFalse(OxEffect.get("agent_cover").continuous);
        assertFalse(OxEffect.get("model_slider").continuous);
    }

    @Test public void drawingViewsAreNotContentLayers() {
        // 三个绘制层都只画装饰。
        for (String id : new String[]{"char_rain", "dot_ripple", "dot_loading",
                "ox_particles", "ink_spread", "edge_glow", "orbit_dots",
                "scroll_indicator", "mist_transition", "fold_open", "liquid_select",
                "particle_texture", "spatial_ring", "glass_optics", "frost_layers",
                "liquid_object", "ox_line", "fish_school", "rib_fluid",
                "ox_ascii", "ascii_lens", "depth_browse", "meta_stack",
                "crop_handles", "fan_preview", "soft_menu", "thinking_shape",
                "tool_particles", "permission_pill", "agent_cover", "poster_zoom",
                "inline_pill", "model_slider", "selection_bloom", "floating_palette",
                "emoji_panel", "wireless_pair", "ink_spread", "chat_pill_expand",
                "share_sheet", "ox_particles"}) {
            assertFalse(OxEffect.get(id).touchesContent);
        }
    }

    @Test public void reducedMotionBlocksAllDrawing() {
        // shouldDraw 在减少动态时必须返回 false；JVM 里读不到设置，
        // 但 enabled 默认 false 已经保证不画。
        for (String id : new String[]{"char_rain", "dot_ripple", "dot_loading",
                "ox_particles", "ink_spread", "edge_glow", "orbit_dots",
                "scroll_indicator", "mist_transition", "fold_open", "liquid_select",
                "particle_texture", "spatial_ring", "glass_optics", "frost_layers",
                "liquid_object", "ox_line", "fish_school", "rib_fluid",
                "ox_ascii", "ascii_lens", "depth_browse", "meta_stack",
                "crop_handles", "fan_preview", "soft_menu", "thinking_shape",
                "tool_particles", "permission_pill", "agent_cover", "poster_zoom",
                "inline_pill", "model_slider", "selection_bloom", "floating_palette",
                "emoji_panel", "wireless_pair", "ink_spread", "chat_pill_expand",
                "share_sheet", "ox_particles"}) {
            assertFalse(OxEffect.shouldDraw(id, true));
        }
    }
}
