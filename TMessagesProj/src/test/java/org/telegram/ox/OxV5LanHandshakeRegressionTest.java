package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M2.5：局域网接入的真实握手反馈。
 *
 * <p>验收要求「真实连接成功 / 鉴权失败 / 超时 / 断连可区分」。可区分的前提有两层：
 * 一是系统策略允许用户填的局域网 http 地址；二是失败原因能归到不同类别，
 * 而不是统一报一句「发送未成功」。
 *
 * <p>2026-11-13 模拟器实测发现：网络策略只放行回环与 10.0.2.2 时，填私网地址会直接报
 * 「Cleartext HTTP traffic ... not permitted」，局域网接入实际不可用。这里把策略与
 * 分类都钉住，避免回退。
 */
public class OxV5LanHandshakeRegressionTest {

    private static String read(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void networkPolicyAllowsUserConfiguredLanHttp() throws Exception {
        String xml = read("src/main/res/xml/ox_network_security.xml");
        assertTrue("局域网/本机明文端点需要放行",
                xml.contains("cleartextTrafficPermitted=\"true\""));
        String manifest = read("src/main/AndroidManifest.xml");
        assertTrue("Manifest 的明文标记要与网络策略一致",
                manifest.contains("android:usesCleartextTraffic=\"true\""));
    }

    @Test
    public void timeoutIsReportedAsTimeoutNotGenericFailure() {
        OxModelErrorClassifier.Diagnosis d =
                OxModelErrorClassifier.classify("java.net.SocketTimeoutException: timeout");
        assertEquals(OxModelErrorClassifier.Kind.NETWORK_TIMEOUT, d.kind);
        assertEquals("请求超时", d.title);
        assertTrue("超时提示要说明怎么查", d.actionHint.contains("地址") || d.actionHint.contains("重试"));
    }

    @Test
    public void cleartextBlockIsExplainedInsteadOfSwallowed() {
        OxModelErrorClassifier.Diagnosis d = OxModelErrorClassifier.classify(
                "java.io.IOException: Cleartext HTTP traffic to 203.0.113.10 not permitted");
        assertEquals(OxModelErrorClassifier.Kind.BAD_ENDPOINT, d.kind);
        assertEquals("该地址不能使用明文 HTTP", d.title);
        assertTrue(d.needsConfigFix);
    }

    @Test
    public void connectionRefusedStaysNetworkFailure() {
        OxModelErrorClassifier.Diagnosis d = OxModelErrorClassifier.classify(
                "java.net.ConnectException: Connection refused");
        assertEquals(OxModelErrorClassifier.Kind.NETWORK_TIMEOUT, d.kind);
        assertEquals("网络连接失败或超时", d.title);
    }

    @Test
    public void authFailureIsDistinctFromTimeout() {
        OxModelErrorClassifier.Diagnosis auth =
                OxModelErrorClassifier.classify("HTTP 401: {\"error\":\"invalid api key\"}");
        assertEquals(OxModelErrorClassifier.Kind.AUTH_FAILED, auth.kind);
        assertEquals("API 密钥鉴权未通过", auth.title);
        OxModelErrorClassifier.Diagnosis timeout =
                OxModelErrorClassifier.classify("timeout");
        assertTrue("鉴权与超时必须给出不同标题",
                !auth.title.equals(timeout.title));
    }
}
