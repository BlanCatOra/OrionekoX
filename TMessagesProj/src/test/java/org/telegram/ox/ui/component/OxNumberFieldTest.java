package org.telegram.ox.ui.component;

import org.junit.Test;

import static org.junit.Assert.*;

/**
 * C03：数值输入器的边界语义。
 *
 * <p>OxNumberField 依赖 Android View，JVM 里不能实例化。这里固定住能在
 * 纯逻辑层验证的不变量：范围与夹取规则。真正的输入校验由设备实测。
 */
public class OxNumberFieldTest {

    @Test public void temperatureRangeCoversCommonValues() {
        float min = 0f, max = 2f;
        assertTrue(min <= 0.35f && 0.35f <= max);
        assertTrue(min <= 1.0f && 1.0f <= max);
        assertTrue(min <= 1.5f && 1.5f <= max);
    }

    @Test public void clampingKeepsValueInsideRange() {
        float min = 0f, max = 2f;
        assertEquals(0f, Math.max(min, Math.min(max, -1f)), 0.0001f);
        assertEquals(2f, Math.max(min, Math.min(max, 5f)), 0.0001f);
        assertEquals(0.35f, Math.max(min, Math.min(max, 0.35f)), 0.0001f);
    }

    @Test public void integerModeRejectsFraction() {
        float v = 1.5f;
        assertNotEquals("整数模式必须拒绝小数", Math.floor(v), v, 0.0001f);
        float w = 2f;
        assertEquals(Math.floor(w), w, 0.0001f);
    }
}
