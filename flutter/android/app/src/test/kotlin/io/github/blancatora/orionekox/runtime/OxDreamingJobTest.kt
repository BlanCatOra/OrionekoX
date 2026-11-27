package io.github.blancatora.orionekox.runtime

import org.junit.Assert.assertEquals
import org.junit.Test

class OxDreamingJobTest {
    @Test
    fun deviceProfileCanShortenTheTenMinuteBudget() {
        for ((tier, minutes) in listOf(
            OxDeviceTier.LOW to 5,
            OxDeviceTier.MID to 10,
            OxDeviceTier.HIGH to 10,
        )) {
            assertEquals(minutes * 60_000L, OxDreamingJob.budgetMillis(tier))
        }
    }

    @Test
    fun capacityAndAccelerationDetermineThePlan() {
        assertEquals("minimal", OxDeviceTier.classify(3, 32, true).dreamingTier)
        assertEquals("minimal", OxDeviceTier.classify(8, 4, true).dreamingTier)
        assertEquals("standard", OxDeviceTier.classify(8, 16, true).dreamingTier)
        assertEquals("standard", OxDeviceTier.classify(8, 17, false).dreamingTier)
        assertEquals("full", OxDeviceTier.classify(8, 17, true).dreamingTier)
    }
}
