package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * L-05：JNI 不依赖上层类名，.so 归位。
 *
 * <p>问题：JNI 函数名写死成上层模块的类名；proot 的 .so 没放在终端模块里。
 * 要求：解耦。
 *
 * <p>做法：把 TerminalPty 从 TMessagesProj 移进 TMessagesProj_Terminal，
 * 包名改 org.telegram.ox.terminalnative，JNI 函数名跟着改。
 */
public class OxJniDecouplingTest {

    /** 文件是否存在（试多个 base，因为单测工作目录是 TMessagesProj/）。 */
    private boolean exists(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            if (new java.io.File(base + rel).exists()) return true;
        }
        return false;
    }

    private String read(String rel) {
        // 单测工作目录是 TMessagesProj/，仓库根在上一级。
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }

    @Test
    public void terminalPtyLivesInTerminalModule() {
        // L-05：.so 和它的 Java 绑定应该同一个模块。
        assertTrue("TerminalPty 应在 TMessagesProj_Terminal 模块里",
                exists("TMessagesProj_Terminal/src/main/java/org/telegram/ox/terminalnative/TerminalPty.java"));
    }

    @Test
    public void terminalPtyRemovedFromMainModule() {
        assertFalse("TerminalPty 不该还在 TMessagesProj 里",
                exists("TMessagesProj/src/main/java/org/telegram/ox/ui/terminal/TerminalPty.java"));
    }

    @Test
    public void terminalPtyUsesModulePackage() {
        String s = read("TMessagesProj_Terminal/src/main/java/org/telegram/ox/terminalnative/TerminalPty.java");
        assertTrue("包名应是 terminalnative",
                s.contains("package org.telegram.ox.terminalnative;"));
        assertFalse("不该还是 ui.terminal 包",
                s.contains("package org.telegram.ox.ui.terminal;"));
    }

    @Test
    public void jniNamesMatchNewPackage() {
        // L-05：JNI 函数名 = Java_ + 包名 + 类名，包改了名字也要改。
        String s = read("TMessagesProj_Terminal/src/main/cpp/oxterminal.cpp");
        assertTrue("JNI 名应用新包名",
                s.contains("Java_org_telegram_ox_terminalnative_TerminalPty_"));
        assertFalse("不该还有旧包名",
                s.contains("Java_org_telegram_ox_ui_terminal_TerminalPty_"));
    }

    @Test
    public void jniDoesNotReferenceActivity() {
        // L-05 反例：Java_org_telegram_ox_OxTerminalActivity_nativeInit。
        String s = read("TMessagesProj_Terminal/src/main/cpp/oxterminal.cpp");
        assertFalse("JNI 不该写死 Activity 名",
                s.contains("OxTerminalActivity"));
        assertFalse("JNI 不该写死 Screen 名",
                s.contains("OxTerminalScreen"));
    }

    @Test
    public void allNativeMethodsRenamed() {
        // 15 个 native 方法全部改名。
        String s = read("TMessagesProj_Terminal/src/main/cpp/oxterminal.cpp");
        int count = 0, i = 0;
        String needle = "Java_org_telegram_ox_terminalnative_TerminalPty_";
        while ((i = s.indexOf(needle, i)) >= 0) { count++; i++; }
        assertTrue("应有 15 个 native 方法，实际 " + count, count >= 15);
    }

    @Test
    public void consumersImportNewPackage() {
        // 5 个调用方都要 import 新包。
        String[] files = {
                "TMessagesProj/src/main/java/org/telegram/ox/ui/terminal/OxTerminalActivity.java",
                "TMessagesProj/src/main/java/org/telegram/ox/ui/terminal/OxTerminalScreen.java",
                "TMessagesProj/src/main/java/org/telegram/ox/ui/terminal/OxTerminalView.java",
                "TMessagesProj/src/main/java/org/telegram/ox/ui/terminal/TerminalEngine.java",
                "TMessagesProj/src/main/java/org/telegram/ox/ui/terminal/TerminalRuntime.java",
        };
        for (String f : files) {
            String s = read(f);
            assertTrue(f + " 应 import 新包",
                    s.contains("import org.telegram.ox.terminalnative.TerminalPty;"));
        }
    }

    @Test
    public void debugConsumerAlsoImports() {
        String s = read("TMessagesProj/src/debug/java/org/telegram/ox/ui/terminal/OxTerminalInputQaActivity.java");
        assertTrue("debug 源集也要 import",
                s.contains("import org.telegram.ox.terminalnative.TerminalPty;"));
    }

    @Test
    public void scalarIsPublicForCrossPackage() {
        // OxTerminalScreen 跨包调 scalar()，必须 public。
        String s = read("TMessagesProj_Terminal/src/main/java/org/telegram/ox/terminalnative/TerminalPty.java");
        assertTrue("scalar 应 public", s.contains("public static int scalar(int cp)"));
    }

    @Test
    public void soBuiltInTerminalModule() {
        // L-05：.so 归位——由 TMessagesProj_Terminal 的 CMake 构建。
        String g = read("TMessagesProj_Terminal/build.gradle");
        assertTrue("应有 externalNativeBuild",
                g.contains("externalNativeBuild"));
        assertTrue("应指向 src/main/cpp/CMakeLists.txt",
                g.contains("path 'src/main/cpp/CMakeLists.txt'"));
    }

    @Test
    public void mainModuleDependsOnTerminal() {
        String g = read("TMessagesProj/build.gradle");
        assertTrue("主模块应依赖 Terminal 模块",
                g.contains("implementation project(':TMessagesProj_Terminal')"));
    }
}
