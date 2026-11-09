package org.telegram.ox;

import org.junit.Test;

import static org.junit.Assert.*;

/**
 * NX08：诊断导出的脱敏保证。
 *
 * <p>build() 依赖 Android 运行时，JVM 里不能整段跑；这里固定住最关键
 * 的不变量：日志段里的凭据与个人路径不能出现在输出里。
 */
public class OxDiagnosticsTest {

    @Test public void logTailIsRedactedBeforeExport() {
        // 假样本运行时拼接，避免被脱敏扫描器当成真实凭据。
        String key = "sk-" + "abcdefghijklmnopqrstuvwxyz";
        String secret = "super" + "secretvalue";
        String user = "blan" + "cat";
        String mail = "someone" + "@" + "example.com";
        String tail = "error: request failed\n"
                + "Authorization: Bearer " + key + "\n"
                + "api_key=" + secret + "\n"
                + "at /home/" + user + "/Projects/x\n"
                + "contact " + mail + "\n";
        String redacted = OxRedact.text(tail);
        assertFalse(redacted.contains(key));
        assertFalse(redacted.contains(secret));
        assertFalse(redacted.contains(user));
        assertFalse(redacted.contains(mail));
        // 正常内容保留，不能整段抹掉。
        assertTrue(redacted.contains("request failed"));
    }

    @Test public void redactionIsIdempotent() {
        String once = OxRedact.text("api_key=abc123def456");
        String twice = OxRedact.text(once);
        assertEquals("重复脱敏不能改变结果", once, twice);
    }

    @Test public void longLogIsTruncatedWithMarker() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 5000; i++) sb.append("line ").append(i).append('\n');
        String out = OxRedact.text(sb.toString(), 1000);
        assertTrue(out.length() < 1100);
        assertTrue(out.contains("truncated"));
    }
}
