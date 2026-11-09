package org.telegram.ox.ui.shell;

import org.junit.Test;

import java.util.Map;

import static org.junit.Assert.*;

/**
 * LeiBox：可选特效的统一约束。
 *
 * <p>这批装饰必须同时满足四条：默认关闭、减少动态时停、不可见时停、
 * 永不作用于正文。这里把四条固定住，避免以后新增特效漏掉其中一条。
 */
public class OxEffectTest {

    @Test public void registryIsNotEmpty() {
        assertTrue(OxEffect.all().size() >= 40);
    }

    @Test public void everyEffectHasIdentityAndNote() {
        for (Map.Entry<String, OxEffect.Spec> e : OxEffect.all().entrySet()) {
            OxEffect.Spec spec = e.getValue();
            assertEquals("注册表键必须等于 id", e.getKey(), spec.id);
            assertFalse("空名字: " + spec.id, spec.label.isEmpty());
            assertFalse("缺说明: " + spec.id, spec.note.isEmpty());
        }
    }

    @Test public void noEffectTouchesContent() {
        for (OxEffect.Spec spec : OxEffect.all().values()) {
            assertFalse("特效不能作用于正文: " + spec.id, spec.touchesContent);
        }
    }

    @Test public void unknownEffectIsNeverEnabled() {
        assertFalse(OxEffect.enabled(null));
        assertFalse(OxEffect.enabled(""));
        assertFalse(OxEffect.enabled("no_such_effect"));
        assertNull(OxEffect.get("no_such_effect"));
    }

    @Test public void invisibleMeansNotDrawn() {
        // 不管开关状态，不可见一律不画。
        assertFalse(OxEffect.shouldDraw("char_rain", false));
        assertFalse(OxEffect.shouldDraw(null, true));
    }

    @Test public void disabledEffectIsNotDrawn() {
        // 默认关闭：没有用户设置时不画。
        assertFalse(OxEffect.shouldDraw("char_rain", true));
    }

    @Test public void settingUnknownEffectIsIgnored() {
        // 不认识的 id 不能写进设置，避免脏键堆积。
        OxEffect.setEnabled("no_such_effect", true);
        assertFalse(OxEffect.enabled("no_such_effect"));
    }

    @Test public void continuousFlagIsDeclaredForAnimatedEffects() {
        // 需要持续重绘的特效必须标出来，后台停绘才有依据。
        OxEffect.Spec rain = OxEffect.get("char_rain");
        assertNotNull(rain);
        assertTrue("字符雨是持续动画", rain.continuous);
        OxEffect.Spec line = OxEffect.get("ox_line");
        assertNotNull(line);
        assertFalse("线条感应是静态样本", line.continuous);
    }

    @Test public void enabledCountIsZeroByDefault() {
        // JVM 里没有 Context，读不到设置，按默认关闭处理。
        assertEquals(0, OxEffect.enabledCount());
    }
}
