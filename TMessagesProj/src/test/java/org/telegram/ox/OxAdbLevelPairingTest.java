package org.telegram.ox;

import org.junit.Test;

import static org.junit.Assert.*;

/**
 * 无线调试配对的能力判据（LB38）。
 *
 * <p>「真实校验」在模拟器上不可实现——镜像里没有 {@code AdbPairingClient}，
 * 也没有 {@code WirelessDebuggingActivity}。但<b>判断本机能不能校验</b>
 * 这条逻辑是纯函数，可以钉住：真机上必须走「支持但 app 内校验不了」
 * 那条分支，模拟器上必须走「本机不支持」那条。走错分支，用户会看到
 * 错误的提示——以为是自己输错了配对码。
 *
 * <p>判据三条，缺一不可：
 * <ul>
 *   <li>Android 11（SDK 30）起才有无线调试</li>
 *   <li>模拟器（{@code ro.kernel.qemu=1}）没有无线调试能力</li>
 *   <li>{@code adb_wifi_enabled} 必须读得到（-1 表示系统没这个键）</li>
 * </ul>
 */
public class OxAdbLevelPairingTest {

    // ---------- SDK 门槛 ----------

    /** Android 11（SDK 30）起才支持。 */
    @Test public void sdk30IsTheFloor() {
        assertTrue("SDK 30 应支持", OxAdbLevel.supportsWirelessPairing(30, "", 1));
        assertFalse("SDK 29 不该支持", OxAdbLevel.supportsWirelessPairing(29, "", 1));
    }

    /** 低于 30 的一律不支持，即使其他条件都满足。 */
    @Test public void oldSdkNeverSupports() {
        for (int sdk : new int[]{21, 23, 26, 28, 29}) {
            assertFalse("SDK " + sdk + " 不该支持",
                    OxAdbLevel.supportsWirelessPairing(sdk, "", 1));
        }
    }

    /** 高于 30 的都支持（前提是其他条件满足）。 */
    @Test public void newerSdkSupports() {
        for (int sdk : new int[]{30, 31, 32, 33, 34, 35, 36}) {
            assertTrue("SDK " + sdk + " 应支持",
                    OxAdbLevel.supportsWirelessPairing(sdk, "", 1));
        }
    }

    // ---------- 模拟器 ----------

    /** 模拟器（ro.kernel.qemu=1）没有无线调试能力。 */
    @Test public void emulatorNeverSupports() {
        assertFalse("模拟器不该支持",
                OxAdbLevel.supportsWirelessPairing(34, "1", 1));
    }

    /** 真机（qemu 属性为空或 0）不受这条限制。 */
    @Test public void realDevicePassesQemuCheck() {
        assertTrue("空 qemu 属性应通过", OxAdbLevel.supportsWirelessPairing(34, "", 1));
        assertTrue("qemu=0 应通过", OxAdbLevel.supportsWirelessPairing(34, "0", 1));
    }

    // ---------- adb_wifi_enabled 可读性 ----------

    /** 读不到（-1）说明系统没这个键，不支持。 */
    @Test public void unreadableWifiFlagMeansUnsupported() {
        assertFalse("读不到 adb_wifi_enabled 不该支持",
                OxAdbLevel.supportsWirelessPairing(34, "", -1));
    }

    /** 读到 0（关）也算支持——开关关着不等于设备不支持。 */
    @Test public void readableButOffStillSupports() {
        assertTrue("开关关着但读得到，应算支持",
                OxAdbLevel.supportsWirelessPairing(34, "", 0));
    }

    /** 读到 1（开）当然支持。 */
    @Test public void readableAndOnSupports() {
        assertTrue(OxAdbLevel.supportsWirelessPairing(34, "", 1));
    }

    // ---------- 组合 ----------

    /** 三条全满足才支持。 */
    @Test public void allThreeConditionsRequired() {
        assertTrue("三条全满足", OxAdbLevel.supportsWirelessPairing(34, "", 1));

        assertFalse("SDK 不够", OxAdbLevel.supportsWirelessPairing(29, "", 1));
        assertFalse("模拟器", OxAdbLevel.supportsWirelessPairing(34, "1", 1));
        assertFalse("读不到开关", OxAdbLevel.supportsWirelessPairing(34, "", -1));
    }

    /**
     * 本机（模拟器 Android 14 / SDK 34）的实际组合必须判为不支持。
     *
     * <p>这是真机实测的读数：SDK 34、ro.kernel.qemu=1、adb_wifi_enabled 读得到但为 0。
     * 如果这条判成支持，用户会看到「本机支持但 app 内无法校验」——那是错的，
     * 模拟器根本没有配对服务。
     */
    @Test public void thisEmulatorIsCorrectlyJudgedUnsupported() {
        assertFalse("模拟器 Android 14 应判为不支持",
                OxAdbLevel.supportsWirelessPairing(34, "1", 0));
    }

    /**
     * 真机（小米 HyperOS / SDK 34）的组合必须判为支持。
     *
     * <p>真机上 ro.kernel.qemu 为空、adb_wifi_enabled 读得到。这时应该走
     * 「支持但 app 内校验不了」分支，提示用户去系统开发者选项完成配对。
     */
    @Test public void realHyperOsDeviceIsCorrectlyJudgedSupported() {
        assertTrue("真机 HyperOS 应判为支持",
                OxAdbLevel.supportsWirelessPairing(34, "", 0));
        assertTrue("开关打开时也应支持",
                OxAdbLevel.supportsWirelessPairing(34, "", 1));
    }
}
