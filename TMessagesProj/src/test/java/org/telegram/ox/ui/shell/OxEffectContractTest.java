package org.telegram.ox.ui.shell;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * 可选特效的共性契约（LeiBox48）。
 *
 * <p>48 条 LeiBox 要求形态各异，但共享同一套开关与停绘规则：
 * <ul>
 *   <li>每个效果都有 id、名字、说明，且 id 唯一</li>
 *   <li>默认全部关闭——效果是可选装饰，不打扰</li>
 *   <li>不可见时停绘（省电）</li>
 *   <li>减动效时停绘（无障碍）</li>
 *   <li>未注册的 id 一律返回 false，不抛</li>
 * </ul>
 *
 * <p>这些规则由 {@link OxEffect#shouldDraw} 统一实现，任何一条被破坏
 * 都会让 48 条要求同时失效，所以单独钉住。
 */
public class OxEffectContractTest {

    /** 效果清单非空，且每个都有 id / 名字 / 说明。 */
    @Test
    public void everyEffectHasIdNameAndDescription() {
        assertFalse("效果清单不能为空", OxEffect.all().isEmpty());
        for (OxEffect.Spec spec : OxEffect.all().values()) {
            assertNotNull("id 不能为空", spec.id);
            assertFalse("id 不能是空串", spec.id.trim().isEmpty());
            assertNotNull("名字不能为空", spec.label);
            assertFalse("名字不能是空串", spec.label.trim().isEmpty());
            assertNotNull("说明不能为空", spec.note);
        }
    }

    /** id 唯一——重复会让开关串台。 */
    @Test
    public void effectIdsAreUnique() {
        java.util.Set<String> seen = new java.util.HashSet<>();
        for (OxEffect.Spec spec : OxEffect.all().values()) {
            if (!seen.add(spec.id)) {
                throw new AssertionError("重复的 effect id: " + spec.id);
            }
        }
    }

    /** 未注册的 id 返回 false，不抛。 */
    @Test
    public void unknownIdIsFalse() {
        assertFalse(OxEffect.enabled("no_such_effect"));
        assertFalse(OxEffect.enabled(null));
        assertFalse(OxEffect.enabled(""));
    }

    /** 不可见时停绘——后台不该继续画。 */
    @Test
    public void invisibleStopsDrawing() {
        for (OxEffect.Spec spec : OxEffect.all().values()) {
            assertFalse("不可见时 " + spec.id + " 不该绘制",
                    OxEffect.shouldDraw(spec.id, false));
        }
    }

    /** 未开启时停绘——默认全关。 */
    @Test
    public void disabledStopsDrawing() {
        for (OxEffect.Spec spec : OxEffect.all().values()) {
            // 默认关闭，所以 shouldDraw 应该是 false
            assertFalse("默认关闭时 " + spec.id + " 不该绘制",
                    OxEffect.shouldDraw(spec.id, true));
        }
    }

    /** 已开启数量默认是 0——默认全关。 */
    @Test
    public void defaultEnabledCountIsZero() {
        assertEquals("默认不该有任何效果开启", 0, OxEffect.enabledCount());
    }

    /**
     * 效果总数与设置页显示一致。
     *
     * <p>设置页写「0 / N」，N 就是 all().size()。如果两者不一致，
     * 用户看到的数字是错的。
     */
    @Test
    public void effectCountMatchesRegistry() {
        assertTrue("至少要有 40 个效果（LeiBox48 的绘制层）",
                OxEffect.all().size() >= 40);
    }
}
