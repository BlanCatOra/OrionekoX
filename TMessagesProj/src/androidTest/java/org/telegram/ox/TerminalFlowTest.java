package org.telegram.ox;

import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import android.content.Context;
import android.content.Intent;
import android.content.pm.ResolveInfo;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;

import org.junit.Test;
import org.junit.runner.RunWith;

import org.telegram.ox.ui.terminal.TerminalEngine;

import java.util.List;

/**
 * N-01：关键流程 3 —— 终端页能起来，且 JNI 库加载不崩。
 *
 * <p>终端是 OxUI 最重的一块：native 库（liboxterminal.so）四个 ABI，
 * JNI 入口有 handle 校验。这条链路断了 app 直接闪退。
 *
 * <p>X-04 修过 JNI 的 handle 校验——这里验「加载 + 注册」这一段没退化。
 */
@RunWith(AndroidJUnit4.class)
public class TerminalFlowTest {

    @Test
    public void terminalActivityIsDeclared() {
        Context ctx = InstrumentationRegistry.getInstrumentation().getTargetContext();
        Intent intent = new Intent()
                .setClassName(ctx.getPackageName(),
                        "org.telegram.ox.ui.terminal.OxTerminalActivity");
        List<ResolveInfo> resolved = ctx.getPackageManager()
                .queryIntentActivities(intent, 0);
        assertNotNull(resolved);
        assertTrue("终端页没注册", resolved.size() > 0);
    }

    @Test
    public void nativeLibraryLoads() {
        // X-04：oxterminal.cpp 的 JNI 入口。加载失败会抛 UnsatisfiedLinkError。
        // 这里只验「能加载」，不验具体功能——功能要真机交互，不是 instrumented
        // 测试能覆盖的。
        boolean loaded;
        try {
            System.loadLibrary("oxterminal");
            loaded = true;
        } catch (UnsatisfiedLinkError e) {
            loaded = false;
        }
        assertTrue("liboxterminal.so 加载失败：" + System.getProperty("os.arch"),
                loaded);
    }

    @Test
    public void terminalEngineConstructs() {
        // 引擎构造能走通说明类初始化没崩（静态块、枚举、默认会话都在
        // 构造函数里初始化）。
        TerminalEngine engine = new TerminalEngine(1);
        assertNotNull("TerminalEngine 构造失败", engine);
        assertNotNull("默认会话为空", engine.current());
    }
}
