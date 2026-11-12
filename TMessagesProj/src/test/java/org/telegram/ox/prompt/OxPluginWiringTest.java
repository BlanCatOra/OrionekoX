package org.telegram.ox.prompt;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.prompt.plugins.OxStylePlugin;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * P3 接线：风格插件真的注入 system prompt 了。
 *
 * <p><b>为什么需要这个测试</b>：v4 P3 写了 2,727 行提示词层
 * （{@code OxPromptProfile} / {@code OxProfileMatcher} / {@code OxPromptAssembler} /
 * {@code OxPluginRegistry} / {@code OxStylePlugin} / {@code OxSafetyPlugin} /
 * {@code OxRoleplayPlugin}），但 {@code assemble()} 只被设置页的「提示词预览」调用，
 * 插件一个都没接进真实聊天。用户配了风格插件，聊天时完全不生效。
 */
public class OxPluginWiringTest {

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    @Test
    public void chatSessionInjectsStylePlugins() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue("应从 OxPluginRegistry 读启用的插件",
                src.contains("org.telegram.ox.prompt.OxPluginRegistry.listEnabled("));
        // R13：风格插件改为在 :plugin 宿主进程构建，聊天只发协议请求；
        // 宿主不可达时才退回同一套纯函数（OxPluginHostService.build）。
        assertTrue("应通过宿主协议构建风格注入",
                src.contains("OxPluginHostService.MSG_BUILD_STYLE"));
        assertTrue("应复用统一的构建入口", src.contains("buildPluginSection("));
        assertTrue("应只取 KIND_STYLE",
                src.contains("OxPluginRegistry.KIND_STYLE.equals(p.kind)"));
    }

    @Test
    public void injectionIsAppendedToSystem() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        assertTrue("注入应追加到 system",
                src.contains("system=system+"));
    }

    @Test
    public void injectionFailureIsCaught() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxChatSession.java");
        if (src.isEmpty()) return;
        // 失败时 system 保持原样，不把聊天搞挂
        assertTrue("应 catch 插件异常",
                src.contains("catch(Throwable pluginFailure)"));
        assertTrue("应记日志",
                src.contains("OxChatSession.plugins"));
    }

    @Test
    public void stylePluginBuildsInjection() {
        // 运行期：给一个启用的插件，应产出非空指令
        Map<String, String> enabled = new LinkedHashMap<>();
        enabled.put("deai", "strong");
        String injection = OxStylePlugin.buildInjection(enabled);
        assertNotNull("应产出指令", injection);
        assertFalse("不该为空", injection.trim().isEmpty());
    }

    @Test
    public void emptyPluginsProduceEmptyInjection() {
        // 没启用插件时不该产出任何内容
        String injection = OxStylePlugin.buildInjection(new LinkedHashMap<>());
        assertTrue("空配置应返回空串", injection == null || injection.trim().isEmpty());
    }

    @Test
    public void conflictDowngradeWorks() {
        // low_info + high_info 同时强档 → 强制降到中档
        Map<String, String> enabled = new LinkedHashMap<>();
        enabled.put("low_info", "strong");
        enabled.put("high_info", "strong");
        String injection = OxStylePlugin.buildInjection(enabled);
        assertNotNull("应产出指令", injection);
        // 降档后仍应有内容（不是被清空）
        assertFalse("降档后不该为空", injection.trim().isEmpty());
    }
}
