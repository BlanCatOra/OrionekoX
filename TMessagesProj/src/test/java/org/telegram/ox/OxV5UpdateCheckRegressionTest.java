package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * M5.8：检查更新的四种状态。
 *
 * <p>验收要求「检查更新有进行中 / 失败 / 无更新 / 可更新」，且「版本取实际安装元信息」。
 * 进行中由界面进度弹窗负责；这里钉住版本比较、响应解析与失败原因分类。
 */
public class OxV5UpdateCheckRegressionTest {

    @Test
    public void versionComparisonIgnoresPrefixAndSuffix() {
        assertTrue(OxUpdateChecker.compareVersions("2.6.0", "2.5.3") > 0);
        assertTrue(OxUpdateChecker.compareVersions("v2.6.0", "2.6.0") == 0);
        assertTrue(OxUpdateChecker.compareVersions("2.6.0-debug", "2.6.0") == 0);
        assertTrue(OxUpdateChecker.compareVersions("2.6", "2.6.0") == 0);
        assertTrue(OxUpdateChecker.compareVersions("1.10.0", "1.9.9") > 0);
        assertTrue(OxUpdateChecker.compareVersions("2.6.0", "2.6.1") < 0);
        assertTrue(OxUpdateChecker.compareVersions("", "0.0.1") < 0);
    }

    @Test
    public void newerTagReportsUpdateAvailable() {
        OxUpdateChecker.Result r = OxUpdateChecker.parseLatestRelease(200,
                "{\"tag_name\":\"v2.6.0\",\"html_url\":\"https://github.com/BlanCatOra/OrionekoX/releases/tag/v2.6.0\"}",
                "2.5.3");
        assertEquals(OxUpdateChecker.State.UPDATE_AVAILABLE, r.state);
        assertEquals("v2.6.0", r.latestTag);
        assertTrue(r.message.contains("v2.6.0"));
        assertEquals("https://github.com/BlanCatOra/OrionekoX/releases/tag/v2.6.0", r.pageUrl);
    }

    @Test
    public void sameOrOlderTagReportsUpToDate() {
        OxUpdateChecker.Result same = OxUpdateChecker.parseLatestRelease(200,
                "{\"tag_name\":\"v2.6.0\"}", "2.6.0");
        assertEquals(OxUpdateChecker.State.UP_TO_DATE, same.state);
        assertTrue(same.message.contains("最新"));
        OxUpdateChecker.Result older = OxUpdateChecker.parseLatestRelease(200,
                "{\"tag_name\":\"v2.0.0\"}", "2.6.0");
        assertEquals(OxUpdateChecker.State.UP_TO_DATE, older.state);
    }

    @Test
    public void privateRepositoryIsExplainedNotSwallowed() {
        OxUpdateChecker.Result r = OxUpdateChecker.parseLatestRelease(404, "", "2.6.0");
        assertEquals(OxUpdateChecker.State.FAILED, r.state);
        assertTrue("私有仓库要说明无法匿名访问", r.message.contains("不可匿名访问"));
        assertEquals(OxUpdateChecker.RELEASES_PAGE, r.pageUrl);
    }

    @Test
    public void rateLimitAndNetworkFailuresHaveDistinctMessages() {
        assertTrue(OxUpdateChecker.httpFailure(403).message.contains("限流"));
        assertTrue(OxUpdateChecker.httpFailure(429).message.contains("限流"));
        assertTrue(OxUpdateChecker.httpFailure(0).message.contains("网络"));
        assertTrue(OxUpdateChecker.httpFailure(500).message.contains("500"));
    }

    @Test
    public void malformedPayloadFailsWithoutClaimingUpToDate() {
        OxUpdateChecker.Result noTag = OxUpdateChecker.parseLatestRelease(200, "{}", "2.6.0");
        assertEquals(OxUpdateChecker.State.FAILED, noTag.state);
        OxUpdateChecker.Result broken = OxUpdateChecker.parseLatestRelease(200, "not json", "2.6.0");
        assertEquals(OxUpdateChecker.State.FAILED, broken.state);
    }
}
