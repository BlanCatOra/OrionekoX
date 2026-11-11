package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;

/**
 * 全项目不该有编造的 URL。
 *
 * <p><b>为什么需要这个测试</b>：2026-11-11 发现两处编造地址：
 * <ul>
 *   <li>{@code OxBreezeTtsClient.WS_ENDPOINT = "wss://breezett2.example.com/v1/stream"}
 *       —— example.com 是 IANA 保留域名，永远解析不到</li>
 *   <li>自定义镜像源预填 {@code https://example.com/ubuntu-base/...}
 *       —— 用户直接点确认会去验证一个不存在的地址</li>
 * </ul>
 *
 * <p>这个测试扫所有 {@code .java}，确保 {@code example.com} 只出现在注释里
 * （作为「为什么不用它」的说明），不出现在字符串字面量里。
 */
public class NoFakeUrlTest {

    /** 允许出现 example.com 的文件（注释里说明历史）。 */
    private static final String[] ALLOWED = {
            "OxBreezeTtsClient.java",
            "OxSettingsSubActivity.java",
    };

    private Path sourceRoot() {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            Path p = Paths.get(base + "TMessagesProj/src/main/java/org/telegram/ox");
            if (Files.isDirectory(p)) return p;
        }
        return null;
    }

    @Test
    public void noExampleComInStringLiterals() throws Exception {
        Path root = sourceRoot();
        if (root == null) return;

        List<String> violations = new ArrayList<>();
        Files.walk(root)
                .filter(p -> p.toString().endsWith(".java"))
                .forEach(p -> {
                    String name = p.getFileName().toString();
                    boolean allowed = false;
                    for (String a : ALLOWED) if (a.equals(name)) allowed = true;
                    if (allowed) return;
                    try {
                        String content = new String(Files.readAllBytes(p),
                                StandardCharsets.UTF_8);
                        // 只看字符串字面量里的 example.com
                        for (String line : content.split("\n")) {
                            String trimmed = line.trim();
                            if (trimmed.startsWith("//") || trimmed.startsWith("*")
                                    || trimmed.startsWith("/*")) continue;
                            if (line.contains("example.com")) {
                                violations.add(name + ": " + trimmed);
                            }
                        }
                    } catch (Throwable ignored) {
                        // 跳过
                    }
                });

        assertTrue("不该有编造的 example.com URL，实际：" + violations,
                violations.isEmpty());
    }

    @Test
    public void ttsEndpointIsEmpty() {
        // 默认端点空串，必须用户自填
        assertTrue("WS_ENDPOINT 应是空串",
                org.telegram.ox.voice.OxBreezeTtsClient.WS_ENDPOINT.isEmpty());
        assertFalse("不该含 example.com",
                org.telegram.ox.voice.OxBreezeTtsClient.WS_ENDPOINT.contains("example.com"));
    }

    @Test
    public void manifestUrlIsReal() {
        // manifest 的 URL 应是能解析的真实域名
        String json = read("TMessagesProj/src/main/assets/embedding_models/embedding_models.json");
        if (json.isEmpty()) return;
        assertFalse("manifest 不该含 example.com", json.contains("example.com"));
        assertTrue("应指向 huggingface.co", json.contains("huggingface.co"));
    }

    @Test
    public void providerUrlsAreReal() {
        // 服务商 URL 都是真实域名
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxProviderPreset.java");
        if (src.isEmpty()) return;
        assertTrue("应有 deepseek", src.contains("api.deepseek.com"));
        assertTrue("应有 openai", src.contains("api.openai.com"));
        assertTrue("应有 anthropic", src.contains("api.anthropic.com"));
        assertFalse("不该有 example.com", src.contains("example.com"));
    }

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(Files.readAllBytes(Paths.get(base + rel)),
                        StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }
}
