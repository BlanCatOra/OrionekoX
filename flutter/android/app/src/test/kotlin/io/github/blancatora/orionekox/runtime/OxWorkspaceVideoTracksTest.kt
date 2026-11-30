package io.github.blancatora.orionekox.runtime

import java.nio.ByteBuffer
import java.nio.charset.StandardCharsets
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class OxWorkspaceVideoTracksTest {
    @Test
    fun parsesTextWithoutReadingFollowingStyleData() {
        val sample = packet("兰花路口\r\n渡船到岸".toByteArray(), trailing = byteArrayOf(0, 1, 2, 3))
        assertEquals("兰花路口\n渡船到岸", OxWorkspaceVideoTracks.parseTx3g(sample))
        assertNull(OxWorkspaceVideoTracks.parseTx3g(packet(byteArrayOf())))
    }

    @Test
    fun decodesUtf16TextWithBom() {
        val value = "Harbor clock 🌊"
        val text = value.toByteArray(StandardCharsets.UTF_16)
        assertEquals(value, OxWorkspaceVideoTracks.parseTx3g(packet(text)))
    }

    @Test
    fun rejectsWrongLengthMalformedTextAndExcessLength() {
        val packets = listOf(
            ByteBuffer.wrap(byteArrayOf(0, 15, 65)),
            packet(byteArrayOf(0xc3.toByte(), 0x28)),
        )
        for (sample in packets) {
            val failure = assertThrows(OxWorkspaceVideoTracks.Failed::class.java) {
                OxWorkspaceVideoTracks.parseTx3g(sample)
            }
            assertEquals(OxWorkspaceVideoTracks.Issue.SUBTITLES, failure.issue)
        }
        val budget = assertThrows(OxWorkspaceVideoTracks.Failed::class.java) {
            OxWorkspaceVideoTracks.parseTx3g(packet("a".repeat(4097).toByteArray()))
        }
        assertEquals(OxWorkspaceVideoTracks.Issue.LIMIT, budget.issue)
    }

    @Test
    fun usesClearSamplesAndTrackEndToPreserveSubtitleGaps() {
        val timeline = OxWorkspaceVideoTracks.Timeline(16_000)
        timeline.append(0, null)
        timeline.append(1_460_000, "湾区钟声")
        timeline.append(3_490_000, null)
        timeline.append(7_240_000, "兰花路口")
        assertEquals(
            listOf(
                OxWorkspaceVideoTracks.Cue(1460, 3490, "湾区钟声"),
                OxWorkspaceVideoTracks.Cue(7240, 9870, "兰花路口"),
            ),
            timeline.finish(9_870_000),
        )
    }

    @Test
    fun rejectsMissingFinalBoundaryAndRegressingTimestamps() {
        val timeline = OxWorkspaceVideoTracks.Timeline(16_000)
        timeline.append(7_240_000, "兰花路口")
        assertThrows(OxWorkspaceVideoTracks.Failed::class.java) { timeline.finish(null) }
        assertThrows(OxWorkspaceVideoTracks.Failed::class.java) { timeline.append(7_238_000, null) }
    }

    @Test
    fun clipsExactTrackCuesToTheAvailableVideoTimeline() {
        val timeline = OxWorkspaceVideoTracks.Timeline(16_000)
        timeline.append(-500_000, "开场")
        timeline.append(75_000, null)
        timeline.append(15_010_000, "末尾")
        timeline.append(16_205_000, null)
        assertEquals(
            listOf(
                OxWorkspaceVideoTracks.Cue(0, 75, "开场"),
                OxWorkspaceVideoTracks.Cue(15_010, 16_000, "末尾"),
            ),
            timeline.finish(null),
        )
    }

    @Test
    fun displayDimensionsRespectQuarterTurnAndFrameBudget() {
        val rotated = OxWorkspaceVideoTracks.Picture(480, 270, 90)
        assertEquals(270, rotated.displayWidth)
        assertEquals(480, rotated.displayHeight)
        assertTrue(rotated.playable)
        assertTrue(OxWorkspaceVideoTracks.Picture(4096, 2160, 0).playable)
        assertFalse(OxWorkspaceVideoTracks.Picture(8192, 8192, 0).playable)
    }

    private fun packet(text: ByteArray, trailing: ByteArray = byteArrayOf()): ByteBuffer =
        ByteBuffer.allocate(2 + text.size + trailing.size).apply {
            putShort(text.size.toShort())
            put(text)
            put(trailing)
            flip()
        }
}
