package io.github.blancatora.orionekox.runtime.display

import android.view.KeyCharacterMap
import android.view.KeyEvent

private const val MaxInputLength = 512
private const val TypingModifiers = KeyEvent.META_SHIFT_MASK or KeyEvent.META_CAPS_LOCK_ON

internal fun requireSecondaryDisplayKey(key: String?): Int = when (key) {
    "left" -> KeyEvent.KEYCODE_DPAD_LEFT
    "right" -> KeyEvent.KEYCODE_DPAD_RIGHT
    "up" -> KeyEvent.KEYCODE_DPAD_UP
    "down" -> KeyEvent.KEYCODE_DPAD_DOWN
    "backspace" -> KeyEvent.KEYCODE_DEL
    "enter" -> KeyEvent.KEYCODE_ENTER
    else -> OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "请选择可用的副屏按键。")
}

internal fun requireSecondaryDisplayText(value: String?): String {
    if (value.isNullOrEmpty()) {
        OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "请输入要送到副屏的文字。")
    }
    if (value.length > MaxInputLength * 2 || value.codePointCount(0, value.length) > MaxInputLength) {
        OxSecondaryDisplayError.fail(
            OxSecondaryDisplayError.INVALID_ARGUMENT, "一次最多输入 $MaxInputLength 个 Unicode 码点。请分段输入。",
        )
    }
    if (!Charsets.UTF_8.newEncoder().canEncode(value)) {
        OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "文字包含无效的 Unicode 字符。")
    }
    if (value.any { it.isISOControl() || it == '\u2028' || it == '\u2029' }) {
        OxSecondaryDisplayError.fail(
            OxSecondaryDisplayError.INVALID_ARGUMENT, "请输入单行文字。换行或确认可使用副屏回车键。",
        )
    }
    return value
}

internal fun secondaryDisplayTextKeys(
    text: String,
    keyboard: KeyCharacterMap = KeyCharacterMap.load(KeyCharacterMap.VIRTUAL_KEYBOARD),
): List<KeyEvent> = buildList {
    var offset = 0
    while (offset < text.length) {
        val codePoint = text.codePointAt(offset)
        val key = keyForCodePoint(keyboard, codePoint) ?: unmappable(size + 1, codePoint)
        add(key)
        offset += Character.charCount(codePoint)
    }
}

internal fun dispatchSecondaryDisplayTextKeys(
    keys: List<KeyEvent>,
    checkCurrent: () -> Unit,
    dispatch: (KeyEvent, onDispatch: () -> Unit) -> Unit,
) {
    var confirmed = 0
    var sending = false
    try {
        for (key in keys) {
            checkCurrent()
            dispatch(key) { sending = true }
            confirmed++
            sending = false
        }
    } catch (error: OxSecondaryDisplayFailure) {
        throw error.withTextDispatch(confirmed, keys.size, sending)
    }
}

private fun keyForCodePoint(keyboard: KeyCharacterMap, codePoint: Int): KeyEvent? {
    if (!Character.isBmpCodePoint(codePoint)) return null
    val events = keyboard.getEvents(charArrayOf(codePoint.toChar())) ?: return null
    // 字符事件已携带修饰状态，派发时只发送这个字符的按下和抬起。
    val keys = events.filterNot { KeyEvent.isModifierKey(it.keyCode) }
    if (keys.size != 2) return null
    val (down, up) = keys
    return down.takeIf {
        down.action == KeyEvent.ACTION_DOWN && up.action == KeyEvent.ACTION_UP &&
            down.keyCode == up.keyCode && !down.isSystem && down.metaState and TypingModifiers.inv() == 0 &&
            down.unicodeChar == codePoint
    }
}

private fun unmappable(position: Int, codePoint: Int): Nothing {
    val hex = codePoint.toString(16).uppercase().padStart(4, '0')
    OxSecondaryDisplayError.fail(
        OxSecondaryDisplayError.TEXT_UNMAPPABLE,
        "副屏键盘无法映射第 ${position} 个 Unicode 码点 U+${hex}。整段文字未派发。",
    )
}
