package io.github.blancatora.orionekox.runtime.display

import android.view.KeyEvent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class OxSecondaryDisplayTextKeysTest {
    @Test
    fun takeOverDuringAppSwitchInvalidatesBothInputEpochs() {
        val actor = OxSecondaryDisplayActor("reader", "authorized-chat")
        val handoff = OxSecondaryDisplayControl(null, 6).changeOwner(actor, false, true)
        val switched = handoff.afterDisplayChange()
        val takeover = handoff.changeOwner(null, true, false)
        assertEquals(handoff.ownerEpoch, switched.ownerEpoch)
        assertTrue(switched.canSwitchApps)
        assertFalse(takeover.canSwitchApps)
        assertTrue(takeover.epoch > switched.epoch)
        takeover.requireMatch(null, takeover.epoch)
        for (epoch in listOf(handoff.epoch, switched.epoch)) {
            val failure = assertThrows(OxSecondaryDisplayFailure::class.java) {
                takeover.requireMatch(actor.agentId, epoch, actor.chatSessionId)
            }
            assertEquals(OxSecondaryDisplayError.OWNER_CHANGED, failure.errorCode)
        }
    }

    @Test
    fun controlRequiresTheAuthorizedConversationAtTheCurrentEpoch() {
        val actor = OxSecondaryDisplayActor("reader", "authorized-chat")
        val handoff = OxSecondaryDisplayControl(null, 6).changeOwner(actor, false, true)
        handoff.requireMatch(actor.agentId, handoff.epoch, actor.chatSessionId)
        for (conversation in listOf(null, "other-chat")) {
            val failure = assertThrows(OxSecondaryDisplayFailure::class.java) {
                handoff.requireMatch(actor.agentId, handoff.epoch, conversation)
            }
            assertEquals(OxSecondaryDisplayError.OWNER_CHANGED, failure.errorCode)
        }
    }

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
