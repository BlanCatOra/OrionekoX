package org.telegram.ox;

import org.junit.Test;

import static org.junit.Assert.*;

/**
 * LB38 无线调试配对能力判据。
 *
 * <p>三条规则：SDK >= 30、非模拟器、adb_wifi_enabled 读得到。
 * 缺一不可——任何一条不满足就该提示「本机不支持」，而不是「配对失败」。
 *
 * <p>测的是纯函数版本：{@code Build.VERSION} 和 {@code Context} 在 JVM
 * 单测里是 stub，直接测 Context 版本测不了。
 */
public class WirelessPairingCapabilityTest {

    /** 真机、Android 14、开关读得到（值 0 = 关，但能力在）。 */
    @Test public void realDeviceOnAndroid14Supports() {
        assertTrue(OxAdbLevel.supportsWirelessPairing(34, "", 0));
    }

    /** 真机、开关开着。 */
    @Test public void realDeviceWithWifiOnSupports() {
        assertTrue(OxAdbLevel.supportsWirelessPairing(34, "", 1));
    }

    /** 模拟器：ro.kernel.qemu=1，即使 SDK 够、开关读得到，也不支持。 */
    @Test public void emulatorDoesNotSupport() {
        assertFalse(OxAdbLevel.supportsWirelessPairing(34, "1", 0));
    }

    /** Android 10（SDK 29）没有无线调试。 */
    @Test public void android10DoesNotSupport() {
        assertFalse(OxAdbLevel.supportsWirelessPairing(29, "", 0));
    }

    /** SDK 30 是分界线，刚好支持。 */
    @Test public void sdk30IsTheBoundary() {
        assertFalse(OxAdbLevel.supportsWirelessPairing(29, "", 0));
        assertTrue(OxAdbLevel.supportsWirelessPairing(30, "", 0));
    }

    /** 读不到 adb_wifi_enabled（-1）：系统没这个键，不支持。 */
    @Test public void unreadableSwitchMeansNoCapability() {
        assertFalse(OxAdbLevel.supportsWirelessPairing(34, "", -1));
    }

    /** 模拟器 + 老系统 + 读不到，三条全不满足。 */
    @Test public void allThreeFail() {
        assertFalse(OxAdbLevel.supportsWirelessPairing(28, "1", -1));
    }

    /** 模拟器属性是空串（真机常见）不算模拟器。 */
    @Test public void emptyQemuPropIsNotEmulator() {
        assertTrue(OxAdbLevel.supportsWirelessPairing(34, "", 0));
    }

    /** 模拟器属性是 "0" 也不算模拟器。 */
    @Test public void zeroQemuPropIsNotEmulator() {
        assertTrue(OxAdbLevel.supportsWirelessPairing(34, "0", 0));
    }
}
