package io.github.blancatora.orionekox.runtime.display

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class OxSecondaryDisplayTextKeysTest {
    @Test
    fun preservesPrintableInputBeforeKeyboardMapping() {
        val value = " A1-# 😀 "
        assertEquals(value, requireSecondaryDisplayText(value))
        assertEquals(512, requireSecondaryDisplayText("a".repeat(512)).length)
    }

    @Test
    fun rejectsInputThatCanMoveFocusOrTriggerAnAction() {
        for (value in listOf("next\t", "send\n", "send\r", "a\u0000b", "a\u2028b", "a\u2029b")) {
            assertInvalid(value)
        }
    }

    @Test
    fun rejectsMissingOversizedOrMalformedText() {
        for (value in listOf(null, "", "a".repeat(513), "\uD800")) assertInvalid(value)
    }

    private fun assertInvalid(value: String?) {
        val failure = assertThrows(OxSecondaryDisplayFailure::class.java) { requireSecondaryDisplayText(value) }
        assertEquals(OxSecondaryDisplayError.INVALID_ARGUMENT, failure.errorCode)
    }
}
