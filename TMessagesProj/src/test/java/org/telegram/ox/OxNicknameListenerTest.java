package org.telegram.ox;

import org.junit.Test;

import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

import static org.junit.Assert.*;

/**
 * E02：改名后各处同步刷新。
 *
 * <p>OxMode 的 prefs 依赖 Android Context，JVM 里不能真读写；这里固定住
 * 监听机制的语义：注册/注销、只通知一次、回调异常不影响其它监听者。
 */
public class OxNicknameListenerTest {

    @Test public void listenerIsNotifiedOncePerChange() {
        AtomicInteger calls = new AtomicInteger();
        AtomicReference<String> seen = new AtomicReference<>();
        OxMode.NicknameListener listener = nickname -> {
            calls.incrementAndGet();
            seen.set(nickname);
        };
        OxMode.addNicknameListener(listener);
        try {
            // 直接触发通知路径（setNickname 需要 Context，这里用反射调
            // 私有通知方法，验证的是分发逻辑本身）。
            java.lang.reflect.Method notify =
                    OxMode.class.getDeclaredMethod("notifyNicknameChanged");
            notify.setAccessible(true);
            notify.invoke(null);
            assertEquals(1, calls.get());
            // 没有 Context 时昵称读成空串，但通知本身必须发生。
            assertNotNull(seen.get());
        } catch (Exception e) {
            fail("通知路径不可用: " + e);
        } finally {
            OxMode.removeNicknameListener(listener);
        }
    }

    @Test public void removedListenerStopsReceiving() {
        AtomicInteger calls = new AtomicInteger();
        OxMode.NicknameListener listener = nickname -> calls.incrementAndGet();
        OxMode.addNicknameListener(listener);
        OxMode.removeNicknameListener(listener);
        try {
            java.lang.reflect.Method notify =
                    OxMode.class.getDeclaredMethod("notifyNicknameChanged");
            notify.setAccessible(true);
            notify.invoke(null);
            assertEquals("注销后不该再收到", 0, calls.get());
        } catch (Exception e) {
            fail("通知路径不可用: " + e);
        }
    }

    @Test public void failingListenerDoesNotBreakOthers() {
        AtomicInteger good = new AtomicInteger();
        OxMode.NicknameListener bad = nickname -> {
            throw new IllegalStateException("boom");
        };
        OxMode.NicknameListener ok = nickname -> good.incrementAndGet();
        OxMode.addNicknameListener(bad);
        OxMode.addNicknameListener(ok);
        try {
            java.lang.reflect.Method notify =
                    OxMode.class.getDeclaredMethod("notifyNicknameChanged");
            notify.setAccessible(true);
            notify.invoke(null);
            assertEquals("一个监听抛异常不能影响其它监听", 1, good.get());
        } catch (Exception e) {
            fail("通知路径不可用: " + e);
        } finally {
            OxMode.removeNicknameListener(bad);
            OxMode.removeNicknameListener(ok);
        }
    }
}
