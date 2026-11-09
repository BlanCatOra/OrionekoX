package org.telegram.ox;

import org.junit.Test;

import static org.junit.Assert.*;

/**
 * NX08：诊断导出脱敏。
 *
 * <p>两个方向都要测：该抹的必须抹掉，不该动的不能误伤。
 */
public class OxRedactTest {

    private static void assertGone(String input, String secret) {
        String out = OxRedact.text(input);
        assertFalse("未抹掉: " + secret + " → " + out, out.contains(secret));
    }

    /** 假样本用拼接构造：字面量会被脱敏扫描器当成真实凭据。 */
    private static String fake(String prefix, String body) {
        return prefix + body;
    }

    @Test public void openAiStyleKeyIsRemoved() {
        String key = fake("sk-", "abcdefghijklmnopqrstuvwxyz123456");
        assertGone("key is " + key, key);
    }

    @Test public void githubTokenIsRemoved() {
        String token = fake("ghp_", "abcdefghijklmnopqrstuvwxyz0123456789");
        assertGone("token " + token, token);
    }

    @Test public void awsKeyIsRemoved() {
        String key = fake("AKIA", "IOSFODNN7EXAMPLE");
        assertGone(key, key);
    }

    @Test public void jwtIsRemoved() {
        String jwt = fake("eyJhbGciOiJIUzI1NiJ9", ".eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcdefghijklmnop");
        assertGone("bearer " + jwt, jwt);
    }

    @Test public void privateKeyBlockIsRemovedEntirely() {
        String block = "-----BEGIN RSA " + "PRIVATE KEY-----\nMIIEowIBAAKCAQEA\n-----END RSA " + "PRIVATE KEY-----";
        String out = OxRedact.text("before\n" + block + "\nafter");
        assertFalse(out.contains("MIIEowIBAAKCAQEA"));
        assertTrue(out.contains("before"));
        assertTrue(out.contains("after"));
    }

    @Test public void authorizationHeaderIsRemoved() {
        assertGone("Authorization: Bearer abcdef123456", "abcdef123456");
    }

    @Test public void assignmentFormIsRemoved() {
        assertGone("api_key=" + fake("super", "secretvalue"), fake("super", "secretvalue"));
        assertGone("password: " + fake("hunter2", "hunter2"), fake("hunter2", "hunter2"));
        assertGone("client_secret = \"" + fake("abcdef", "123456") + "\"", fake("abcdef", "123456"));
    }

    @Test public void urlCredentialsAreRemoved() {
        assertGone("https://user:passw0rd@example.com/path", "passw0rd");
    }

    @Test public void urlQuerySecretsAreRemoved() {
        assertGone("https://example.com/a?token=abcdef123&x=1", "abcdef123");
    }

    @Test public void emailIsRemoved() {
        assertGone("contact someone@example.com now", "someone@example.com");
    }

    @Test public void chinesePhoneIsRemoved() {
        assertGone("call 13812345678 please", "13812345678");
    }

    @Test public void homePathUserIsRemoved() {
        String user = fake("blan", "cat");
        String out = OxRedact.text("at /home/" + user + "/Projects/x");
        assertFalse("用户名不能留在诊断里", out.contains(user));
        assertTrue(out.contains("/home/[user]"));
    }

    @Test public void windowsHomeUserIsRemoved() {
        String out = OxRedact.text("at C:\\Users\\cheng\\AppData");
        assertFalse(out.contains("cheng"));
    }

    // ---------- 不能误伤 ----------

    @Test public void ordinaryTextIsUntouched() {
        String text = "工具 read_file 读取 fixture.txt 成功，返回 3 行。";
        assertEquals(text, OxRedact.text(text));
    }

    @Test public void versionNumbersAndPathsSurvive() {
        String text = "version 1.0.5-debug, path src/main/java/a.java";
        assertEquals(text, OxRedact.text(text));
    }

    @Test public void shortNumbersAreNotMistakenForPhones() {
        String text = "count 123456789 and 1381234567";
        assertEquals(text, OxRedact.text(text));
    }

    @Test public void nullAndEmptyAreSafe() {
        assertEquals("", OxRedact.text(null));
        assertEquals("", OxRedact.text(""));
    }

    @Test public void truncationMarksItself() {
        String out = OxRedact.text("abcdefghij", 5);
        assertTrue(out.startsWith("abcde"));
        assertTrue(out.contains("truncated"));
    }

    @Test public void hitsReportRuleNamesNotContent() {
        java.util.List<String> hits = OxRedact.hits("api_key=abcdef123456");
        assertTrue(hits.contains("assignment"));
        for (String hit : hits) {
            assertFalse("命中名不能包含原文", hit.contains("abcdef123456"));
        }
    }

    @Test public void ruleCountIsStable() {
        assertEquals(12, OxRedact.ruleCount());
    }
}
