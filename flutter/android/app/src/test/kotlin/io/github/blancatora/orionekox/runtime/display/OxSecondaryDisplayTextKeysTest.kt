package io.github.blancatora.orionekox.runtime.display

import android.view.KeyEvent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class OxSecondaryDisplayTextKeysTest {
    @Test
    fun mapsOnlyTheExposedShortcutKeys() {
        assertEquals(KeyEvent.KEYCODE_DPAD_LEFT, requireSecondaryDisplayKey("left"))
        assertEquals(KeyEvent.KEYCODE_DPAD_RIGHT, requireSecondaryDisplayKey("right"))
        assertEquals(KeyEvent.KEYCODE_DPAD_UP, requireSecondaryDisplayKey("up"))
        assertEquals(KeyEvent.KEYCODE_DPAD_DOWN, requireSecondaryDisplayKey("down"))
        assertEquals(KeyEvent.KEYCODE_DEL, requireSecondaryDisplayKey("backspace"))
        assertEquals(KeyEvent.KEYCODE_ENTER, requireSecondaryDisplayKey("enter"))
        for (key in listOf(null, "", "home", "power", "KEYCODE_ENTER", "66")) {
            val failure = assertThrows(OxSecondaryDisplayFailure::class.java) { requireSecondaryDisplayKey(key) }
            assertEquals(OxSecondaryDisplayError.INVALID_ARGUMENT, failure.errorCode)
        }
    }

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
