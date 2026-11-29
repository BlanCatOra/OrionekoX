package io.github.blancatora.orionekox.runtime.usage

import org.junit.Assert.assertEquals
import org.junit.Test

class OxForegroundUsageTest {
    @Test
    fun clipsOvernightUseAndIgnoresUnselectedApps() {
        val usage = OxForegroundUsage(setOf("test.reader"), start = 1000, end = 2000)
        usage.resume("test.reader", "Reader", 900)
        usage.resume("test.notes", "Notes", 1100)
        usage.pause("test.reader", "Reader", 1250)
        usage.pause("test.notes", "Notes", 1450)
        assertEquals(mapOf("test.reader" to 250L), usage.durations())
    }

    @Test
    fun mergesOverlappingActivitiesPerAppAndCountsEachSelectedApp() {
        val usage = OxForegroundUsage(setOf("test.reader", "test.notes"), start = 1000, end = 2000)
        usage.resume("test.reader", "Reader", 1050)
        usage.resume("test.reader", "Reader", 1100)
        usage.resume("test.reader", "Details", 1150)
        usage.resume("test.notes", "Notes", 1200)
        usage.pause("test.reader", "Reader", 1300)
        usage.pause("test.reader", "Details", 1400)
        usage.pause("test.reader", "Reader", 1450)
        usage.pause("test.notes", "Notes", 1500)
        assertEquals(mapOf("test.reader" to 400L, "test.notes" to 300L), usage.durations())
    }

    @Test
    fun endsObservedOpenSessionAtQueryTimeAndSkipsUnknownStarts() {
        val usage = OxForegroundUsage(setOf("test.reader", "test.notes"), start = 1000, end = 2000)
        usage.pause("test.reader", "Reader", 1200)
        assertEquals(emptyMap<String, Long>(), usage.durations())
        usage.resume("test.notes", "Notes", 1800)
        assertEquals(mapOf("test.notes" to 200L), usage.durations())
    }

    @Test
    fun closesSessionsAtShutdownAndClearsUnclosedSessionsOnStartup() {
        val usage = OxForegroundUsage(setOf("test.reader"), start = 1000, end = 2000)
        usage.resume("test.reader", "Reader", 1050)
        usage.shutdown(1200)
        usage.startup()
        usage.resume("test.reader", "Reader", 1400)
        usage.startup()
        usage.resume("test.reader", "Reader", 1700)
        usage.pause("test.reader", "Reader", 1800)
        assertEquals(mapOf("test.reader" to 250L), usage.durations())
    }
}
