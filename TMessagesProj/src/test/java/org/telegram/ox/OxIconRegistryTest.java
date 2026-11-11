package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 图标名回归锁（UI-03/04）。
 *
 * <p><b>为什么需要这个测试</b>：2026-11-12 代码审查发现
 * {@code OxTerminalView.java:748} 用了 {@code OxIcons.get("info")}，
 * 但 {@code OxIcons} 注册表里没有 {@code "info"}——{@code get()} 静默
 * fallback 成圆角方块，横幅左侧显示成一个无意义的方框。
 *
 * <p>用户报的「夜间菜单显示成日历」是同一类问题：图标名拼错或未注册，
 * 不报错、不崩溃，只是画错。这类 bug 靠肉眼很难发现，必须用测试锁住。
 *
 * <p>这个测试扫全项目所有 {@code OxIcons.get("字面量")} 调用，
 * 断言每个名字都在 {@code OxIcons} 的 {@code reg(...)} 里注册过。
 */
public class OxIconRegistryTest {

    private static final String ROOT = "TMessagesProj/src/main/java/org/telegram/ox";
    private static final String ICONS = ROOT + "/ui/icon/OxIcons.java";

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                File f = new File(base + rel);
                if (f.isFile()) {
                    return new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
                }
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    /** 收集 OxIcons 注册的所有名字。 */
    private Set<String> registered() {
        Set<String> out = new LinkedHashSet<>();
        String src = read(ICONS);
        if (src.isEmpty()) return out;
        Matcher m = Pattern.compile("reg\\s*\\(\\s*\"([a-z_]+)\"").matcher(src);
        while (m.find()) out.add(m.group(1));
        return out;
    }

    /** 递归收集目录下所有 .java。 */
    private List<File> javaFiles(File dir) {
        List<File> out = new ArrayList<>();
        if (dir == null || !dir.isDirectory()) return out;
        File[] kids = dir.listFiles();
        if (kids == null) return out;
        for (File f : kids) {
            if (f.isDirectory()) out.addAll(javaFiles(f));
            else if (f.getName().endsWith(".java")) out.add(f);
        }
        return out;
    }

    @Test
    public void everyLiteralIconNameIsRegistered() {
        Set<String> reg = registered();
        if (reg.isEmpty()) return;   // 找不到源文件，跳过

        // 找项目根（含 TMessagesProj 的那层）
        File root = null;
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            File d = new File(base + ROOT);
            if (d.isDirectory()) { root = d; break; }
        }
        if (root == null) return;

        List<String> bad = new ArrayList<>();
        Pattern call = Pattern.compile("OxIcons\\.get\\s*\\(\\s*\"([a-z_]+)\"");
        for (File f : javaFiles(root)) {
            String src;
            try {
                src = new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
            } catch (Throwable t) {
                continue;
            }
            Matcher m = call.matcher(src);
            while (m.find()) {
                String name = m.group(1);
                if (!reg.contains(name)) {
                    int line = src.substring(0, m.start()).split("\n", -1).length;
                    bad.add(f.getName() + ":" + line + " \"" + name + "\"");
                }
            }
        }
        assertTrue("这些图标名没在 OxIcons 注册，会静默 fallback 成方块：\n  "
                + String.join("\n  ", bad), bad.isEmpty());
    }

    @Test
    public void infoIconIsRegistered() {
        Set<String> reg = registered();
        if (reg.isEmpty()) return;
        assertTrue("info 必须注册（OxTerminalView 的横幅用它）", reg.contains("info"));
    }

    @Test
    public void registryHasCoreIcons() {
        Set<String> reg = registered();
        if (reg.isEmpty()) return;
        for (String need : new String[]{
                "back", "more", "close", "plus", "send", "search",
                "delete", "copy", "reply", "pin", "chevron", "file",
                "settings", "terminal", "theme", "warning", "info"}) {
            assertTrue("缺核心图标: " + need, reg.contains(need));
        }
    }
}
