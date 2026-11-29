package io.github.blancatora.orionekox.runtime.display

import android.view.KeyCharacterMap
import android.view.KeyEvent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import org.mockito.Mockito.mock
import org.mockito.Mockito.mockStatic
import org.mockito.Mockito.`when`
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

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
        val value = " A1-# 中文😀 "
        assertEquals(value, requireSecondaryDisplayText(value))
        assertEquals(512, requireSecondaryDisplayText("a".repeat(512)).length)
        assertEquals(1024, requireSecondaryDisplayText("😀".repeat(512)).length)
    }

    @Test
    fun mapsPrintableKeysAndIdentifiesTheFirstUnmappableCodePoint() {
        val keyboard = mock(KeyCharacterMap::class.java)
        val down = keyEvent(KeyEvent.KEYCODE_A, KeyEvent.ACTION_DOWN, 'A', KeyEvent.META_SHIFT_ON)
        val up = keyEvent(KeyEvent.KEYCODE_A, KeyEvent.ACTION_UP, 'A', KeyEvent.META_SHIFT_ON)
        val shift = keyEvent(KeyEvent.KEYCODE_SHIFT_LEFT, KeyEvent.ACTION_DOWN, '\u0000')
        `when`(keyboard.getEvents(charArrayOf('A'))).thenReturn(arrayOf(shift, down, up))
        mockStatic(KeyEvent::class.java).use { keys ->
            keys.`when`<Boolean> { KeyEvent.isModifierKey(KeyEvent.KEYCODE_SHIFT_LEFT) }.thenReturn(true)
            assertEquals(listOf(down, down), secondaryDisplayTextKeys("AA", keyboard))
            for ((input, hex) in listOf("A中文" to "4E2D", "A😀B" to "1F600")) {
                val failure = assertThrows(OxSecondaryDisplayFailure::class.java) {
                    secondaryDisplayTextKeys(input, keyboard)
                }
                assertEquals(OxSecondaryDisplayError.TEXT_UNMAPPABLE, failure.errorCode)
                assertEquals("副屏键盘无法映射第 2 个 Unicode 码点 U+$hex。整段文字未派发。", failure.message)
            }
        }
    }

    @Test
    fun failedCharacterDoesNotDispatchLaterKeysAndKeepsConfirmedProgress() {
        for (started in listOf(false, true)) {
            val keys = List(3) { mock(KeyEvent::class.java) }
            val attempted = mutableListOf<KeyEvent>()
            val cause = if (started) {
                OxSecondaryDisplayFailure(OxSecondaryDisplayError.TEXT_INPUT_FAILED, "系统未确认副屏按键派发。")
            } else secondaryDisplayInputCancelled()
            val failure = assertThrows(OxSecondaryDisplayFailure::class.java) {
                dispatchSecondaryDisplayTextKeys(keys, checkCurrent = {}) { key, onDispatch ->
                    attempted.add(key)
                    if (key != keys[1] || started) onDispatch()
                    if (key == keys[1]) throw cause
                }
            }
            assertEquals(keys.take(2), attempted)
            assertEquals(cause.errorCode, failure.errorCode)
            assertTrue(failure.message.orEmpty().contains("确认 1/3 个字符的按键派发请求"))
            assertEquals(started, failure.message.orEmpty().contains("第 2 个字符的按键派发状态未确认"))
        }
    }

    @Test
    fun stopsAtTakeoverBeforeTheNativeOwnerUpdateArrives() {
        val actor = OxSecondaryDisplayActor("reader", "authorized-chat")
        val nativeControl = OxSecondaryDisplayControl(null, 0).changeOwner(actor, false, false)
        val appControl = AtomicReference(nativeControl)
        val keys = List(3) { mock(KeyEvent::class.java) }
        val attempted = mutableListOf<KeyEvent>()
        val firstKey = CountDownLatch(1)
        val finishFirstKey = CountDownLatch(1)
        val worker = Executors.newSingleThreadExecutor()
        try {
            val stopped = worker.submit<OxSecondaryDisplayFailure> {
                assertThrows(OxSecondaryDisplayFailure::class.java) {
                    dispatchSecondaryDisplayTextKeys(keys, checkCurrent = {
                        appControl.get().requireMatch(actor.agentId, nativeControl.epoch, actor.chatSessionId)
                    }) { key, onDispatch ->
                        nativeControl.requireMatch(actor.agentId, nativeControl.epoch, actor.chatSessionId)
                        onDispatch()
                        attempted.add(key)
                        if (key == keys.first()) {
                            firstKey.countDown()
                            assertTrue(finishFirstKey.await(5, TimeUnit.SECONDS))
                        }
                    }
                }
            }
            assertTrue(firstKey.await(5, TimeUnit.SECONDS))
            appControl.set(nativeControl.changeOwner(null, false, false))
            finishFirstKey.countDown()
            val failure = stopped.get(5, TimeUnit.SECONDS)
            assertEquals(listOf(keys.first()), attempted)
            assertEquals(OxSecondaryDisplayError.OWNER_CHANGED, failure.errorCode)
            assertTrue(failure.message.orEmpty().contains("确认 1/3 个字符的按键派发请求"))
            assertFalse(failure.message.orEmpty().contains("派发状态未确认"))
        } finally {
            finishFirstKey.countDown()
            worker.shutdownNow()
        }
    }

    @Test
    fun rejectsInputThatCanMoveFocusOrTriggerAnAction() {
        for (value in listOf("next\t", "send\n", "send\r", "a\u0000b", "a\u2028b", "a\u2029b")) {
            assertInvalid(value)
        }
    }

    @Test
    fun rejectsMissingOversizedOrMalformedText() {
        for (value in listOf(null, "", "a".repeat(513), "😀".repeat(512) + "a", "\uD800")) assertInvalid(value)
    }

    private fun keyEvent(code: Int, action: Int, char: Char, metaState: Int = 0): KeyEvent {
        val event = mock(KeyEvent::class.java)
        `when`(event.keyCode).thenReturn(code)
        `when`(event.action).thenReturn(action)
        `when`(event.unicodeChar).thenReturn(char.code)
        `when`(event.metaState).thenReturn(metaState)
        return event
    }

    private fun assertInvalid(value: String?) {
        val failure = assertThrows(OxSecondaryDisplayFailure::class.java) { requireSecondaryDisplayText(value) }
        assertEquals(OxSecondaryDisplayError.INVALID_ARGUMENT, failure.errorCode)
    }
}
