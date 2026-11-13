package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * minSdk 23 + core library desugaring 下 {@code Collection.removeIf} 会在
 * {@code CopyOnWriteArrayList} 上走接口默认实现并抛 {@code UnsupportedOperationException}。
 * 2026-11-13 模拟器实测：Agent 列表点头像进资料页，列表视图注销身份监听时必崩。
 *
 * <p>本测试钉住 {@link OxSafeRemove} 的行为，以及身份事件源在增删/分发上的契约；
 * 真机上的 desugaring 差异由模拟器实操覆盖。
 */
public class OxSafeRemoveTest {

    @Test
    public void removesFromCopyOnWriteListWithoutThrowing() {
        List<String> list = new CopyOnWriteArrayList<>(new String[]{"a", "b", "c", "b"});
        int removed = OxSafeRemove.removeIf(list, "b"::equals);
        assertEquals("应删掉两个 b", 2, removed);
        assertEquals(2, list.size());
        assertTrue(list.contains("a"));
        assertTrue(list.contains("c"));
        assertFalse(list.contains("b"));
    }

    @Test
    public void removesFromArrayListToo() {
        List<Integer> list = new ArrayList<>();
        for (int i = 0; i < 10; i++) list.add(i);
        int removed = OxSafeRemove.removeIf(list, v -> v % 2 == 0);
        assertEquals(5, removed);
        assertEquals(5, list.size());
        assertEquals(Integer.valueOf(1), list.get(0));
    }

    @Test
    public void keepsEverythingWhenNothingMatches() {
        List<String> list = new CopyOnWriteArrayList<>(new String[]{"x", "y"});
        assertEquals(0, OxSafeRemove.removeIf(list, "z"::equals));
        assertEquals(2, list.size());
    }

    @Test
    public void identityListenersCanBeRemovedAndAreNotCalledAfterwards() {
        final AtomicInteger called = new AtomicInteger();
        OxIdentityEvents.Listener listener = change -> called.incrementAndGet();

        OxIdentityEvents.addListener(listener);
        OxIdentityEvents.addListener(listener); // 重复注册不应变成两个
        OxIdentityEvents.publish(new OxIdentityEvents.Change("agent", "n", "", 0));
        assertEquals("重复注册只应分发一次", 1, called.get());

        OxIdentityEvents.removeListener(listener);
        OxIdentityEvents.publish(new OxIdentityEvents.Change("agent", "n", "", 0));
        assertEquals("注销后不应再收到事件", 1, called.get());
    }

    @Test
    public void oneThrowingListenerDoesNotBreakTheOthers() {
        final AtomicInteger ok = new AtomicInteger();
        OxIdentityEvents.Listener bad = change -> {
            throw new IllegalStateException("boom");
        };
        OxIdentityEvents.Listener good = change -> ok.incrementAndGet();
        OxIdentityEvents.addListener(bad);
        OxIdentityEvents.addListener(good);
        try {
            OxIdentityEvents.publish(new OxIdentityEvents.Change(null, "n", "", 0));
            assertEquals("抛错的订阅者不应阻断其它订阅者", 1, ok.get());
        } finally {
            OxIdentityEvents.removeListener(bad);
            OxIdentityEvents.removeListener(good);
        }
    }

    @Test
    public void clearedWeakReferencesAreDroppedOnPublish() {
        List<WeakReference<Object>> list = new CopyOnWriteArrayList<>();
        Object live = new Object();
        list.add(new WeakReference<>(live));
        list.add(new WeakReference<>(new Object()));
        System.gc();
        int removed = OxSafeRemove.removeIf(list, ref -> ref.get() == null);
        assertTrue("失效的弱引用应被清掉", removed >= 1);
        assertEquals(1, list.size());
    }
}
