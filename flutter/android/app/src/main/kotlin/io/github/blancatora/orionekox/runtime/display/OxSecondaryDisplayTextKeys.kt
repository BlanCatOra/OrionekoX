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
    val hasControl = value?.any { it.isISOControl() || it == '\u2028' || it == '\u2029' } == true
    if (value.isNullOrEmpty() || value.length > MaxInputLength || hasControl ||
        !Charsets.UTF_8.newEncoder().canEncode(value)
    ) {
        OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "请输入 1 到 512 个 UTF-16 代码单元的单行可打印文本。")
    }
    return value
}

internal fun secondaryDisplayTextKeys(text: String): List<KeyEvent> {
    val keyboard = KeyCharacterMap.load(KeyCharacterMap.VIRTUAL_KEYBOARD)
    val mapped = keyboard.getEvents(text.toCharArray()) ?: unmappable()
    // 字符按键已携带修饰状态。仅成对发送字符按键，可以在接管时直接停止。
    val keys = mapped.filterNot { KeyEvent.isModifierKey(it.keyCode) }
    if (keys.size != text.length * 2) unmappable()
    return text.indices.map { index ->
        val down = keys[index * 2]
        val up = keys[index * 2 + 1]
        if (down.action != KeyEvent.ACTION_DOWN || up.action != KeyEvent.ACTION_UP ||
            down.keyCode != up.keyCode || down.isSystem || down.metaState and TypingModifiers.inv() != 0 ||
            down.unicodeChar != text[index].code
        ) {
            unmappable()
        }
        down
    }
}

private fun unmappable(): Nothing = OxSecondaryDisplayError.fail(
    OxSecondaryDisplayError.TEXT_UNMAPPABLE, "手机的虚拟键盘无法映射输入中的部分字符。",
)
