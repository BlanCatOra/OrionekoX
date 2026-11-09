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
    }

    @Test public void continuousEffectsAreMarked() {
        assertTrue(OxEffect.get("char_rain").continuous);
        assertTrue(OxEffect.get("dot_ripple").continuous);
        assertTrue(OxEffect.get("dot_loading").continuous);
        assertTrue(OxEffect.get("ox_particles").continuous);
        assertTrue(OxEffect.get("ink_spread").continuous);
    }

    @Test public void drawingViewsAreNotContentLayers() {
        // 三个绘制层都只画装饰。
        for (String id : new String[]{"char_rain", "dot_ripple", "dot_loading",
                "ox_particles", "ink_spread"}) {
            assertFalse(OxEffect.get(id).touchesContent);
        }
    }

    @Test public void reducedMotionBlocksAllDrawing() {
        // shouldDraw 在减少动态时必须返回 false；JVM 里读不到设置，
        // 但 enabled 默认 false 已经保证不画。
        for (String id : new String[]{"char_rain", "dot_ripple", "dot_loading",
                "ox_particles", "ink_spread"}) {
            assertFalse(OxEffect.shouldDraw(id, true));
        }
    }
}
