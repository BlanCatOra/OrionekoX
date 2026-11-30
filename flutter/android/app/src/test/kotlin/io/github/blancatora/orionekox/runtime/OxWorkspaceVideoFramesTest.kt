package io.github.blancatora.orionekox.runtime

import org.junit.Assert.assertEquals
import org.junit.Test

class OxWorkspaceVideoFramesTest {
    @Test
    fun prioritizesFirstFrameAndSceneChangesOverPeriodicCoverage() {
        val samples = (0..9).map {
            val luma = when (it) {
                2, 3, 4 -> 218
                in 5..9 -> 82
                else -> 20
            }
            sample(137_000L + it * 710_000L, luma)
        }
        assertEquals(listOf(137_000L, 1_557_000L, 3_687_000L), select(samples, 7_000_000L, 3))
    }

    @Test
    fun picksStrongestCutWithinItsNeighborhoodAndDetectsChromaChanges() {
        val samples = listOf(
            sample(0, 90),
            sample(600_000, 120),
            sample(740_000, 120, u = 20, v = 244),
            sample(1_100_000, 120, u = 20, v = 244),
            sample(1_550_000, 140, u = 20, v = 244),
        )
        assertEquals(listOf(0L, 740_000L, 1_550_000L), select(samples, 1_800_000L, 3))
    }

    @Test
    fun coversStaticVideoUsingOnlyPresentationTimestamps() {
        val samples = listOf(200L, 2_200L, 3_200L, 4_850L, 6_400L, 7_650L, 9_200L).map {
            sample(it * 1000, 148)
        }
        assertEquals(listOf(200_000L, 2_200_000L, 4_850_000L, 7_650_000L), select(samples, 10_000_000L, 4))
    }

    @Test
    fun sortsOutputAndKeepsOneFramePerMillisecond() {
        val samples = listOf(sample(993_999, 70), sample(800_645, 120), sample(800_003, 90))
        assertEquals(listOf(800_003L, 993_999L), select(samples, 994_000L, 8))
        assertEquals(listOf(800_003L), select(samples, 994_000L, 1))
        assertEquals(emptyList<Long>(), select(emptyList(), 994_000L, 8))
    }

    private fun sample(us: Long, y: Int, u: Int = 128, v: Int = 128) =
        OxWorkspaceVideoFrames.Signature(us, IntArray(12) { (y shl 16) or (u shl 8) or v })

    private fun select(samples: List<OxWorkspaceVideoFrames.Signature>, endUs: Long, limit: Int) =
        OxWorkspaceVideoFrames.select(samples, endUs, limit)
}
