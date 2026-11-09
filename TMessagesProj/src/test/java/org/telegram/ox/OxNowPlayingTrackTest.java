package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * 媒体会话到曲目的构造（N04）。
 *
 * <p>N04 要求「最近在听读取实际播放信息，授权、无播放和来源不可用有
 * 明确状态」。
 *
 * <p>模拟器上造不出「有在播」的媒体会话：YouTube Music 要登录、
 * PodcastPlayer 有会话但 metadata size=0、系统没有独立播放器。
 * 所以把构造逻辑抽成纯函数 buildTrack，用单测钉住判定规则。
 */
public class OxNowPlayingTrackTest {

    /** 标题、艺人、应用、播放中 → 完整曲目。 */
    @Test
    public void fullMetadataBuildsTrack() {
        OxNowPlaying.Track t = OxNowPlaying.buildTrack(
                "夜航", "某人", "YouTube Music", true);
        assertNotNull("有标题就该构造出曲目", t);
        assertEquals("标题", "夜航", t.title);
        assertEquals("艺人", "某人", t.artist);
        assertEquals("来源应用", "YouTube Music", t.app);
        assertTrue("播放中", t.playing);
    }

    /** 暂停状态也构造曲目，但 playing 为 false。 */
    @Test
    public void pausedStillBuildsTrack() {
        OxNowPlaying.Track t = OxNowPlaying.buildTrack("夜航", "某人", "播放器", false);
        assertNotNull("暂停也是「有内容」", t);
        assertEquals("夜航", t.title);
        assertTrue("playing 应为 false", !t.playing);
    }

    /** 没有标题 → null（空壳会话不算在播）。 */
    @Test
    public void nullTitleReturnsNull() {
        assertNull(OxNowPlaying.buildTrack(null, "某人", "播放器", true));
    }

    /** 空标题 → null。 */
    @Test
    public void emptyTitleReturnsNull() {
        assertNull(OxNowPlaying.buildTrack("", "某人", "播放器", true));
    }

    /** 全空白标题 → null（不是「有内容」）。 */
    @Test
    public void blankTitleReturnsNull() {
        assertNull(OxNowPlaying.buildTrack("   ", "某人", "播放器", true));
    }

    /** 艺人缺失用空串，不编造。 */
    @Test
    public void missingArtistBecomesEmpty() {
        OxNowPlaying.Track t = OxNowPlaying.buildTrack("夜航", null, "播放器", true);
        assertNotNull(t);
        assertEquals("艺人应为空串", "", t.artist);
    }

    /** 标题首尾空白保留（用户看到的就是元数据原文）。 */
    @Test
    public void titleWhitespacePreserved() {
        OxNowPlaying.Track t = OxNowPlaying.buildTrack(" 夜航 ", null, "播放器", true);
        assertNotNull(t);
        assertEquals(" 夜航 ", t.title);
    }

    /** 来源应用名原样保留。 */
    @Test
    public void appLabelPreserved() {
        OxNowPlaying.Track t = OxNowPlaying.buildTrack("x", null, "com.example.player", true);
        assertNotNull(t);
        assertEquals("com.example.app 之类转不到名字时用包名", "com.example.player", t.app);
    }
}
