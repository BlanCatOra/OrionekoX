package io.github.blancatora.orionekox.runtime

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.EOFException
import java.nio.charset.CharacterCodingException

class OxOperitHookFilesTest {
    @Test fun multibyteMessagesRoundTripAcrossBinderSizedBoundary() {
        val value = """{"content":"${"山猫🐈风🍃".repeat(100_000)}"}"""
        val bytes = ByteArrayOutputStream().also { OxOperitHookFiles.encode(value, it) }.toByteArray()
        assertArrayEquals(value.toByteArray(), bytes)
        assertEquals(value, OxOperitHookFiles.decode(ByteArrayInputStream(bytes), bytes.size.toLong()))
    }

    @Test fun enforcesUtf8LimitWithoutWritingBeyondIt() {
        val max = OxOperitHookFiles.MAX_BYTES
        val exact = "🌱".repeat(max / 4)
        assertEquals(max, ByteArrayOutputStream().also { OxOperitHookFiles.encode(exact, it) }.size())
        val output = ByteArrayOutputStream()
        assertThrows(IllegalArgumentException::class.java) { OxOperitHookFiles.encode(exact + "a", output) }
        assertTrue(output.size() <= max)
        assertThrows(IllegalArgumentException::class.java) {
            OxOperitHookFiles.decode(ByteArrayInputStream(byteArrayOf()), max.toLong() + 1)
        }
    }

    @Test fun rejectsIncompleteOrCorruptResults() {
        val bytes = byteArrayOf(1, 2)
        assertThrows(IllegalArgumentException::class.java) {
            OxOperitHookFiles.decode(ByteArrayInputStream(bytes), 1)
        }
        assertThrows(EOFException::class.java) {
            OxOperitHookFiles.decode(ByteArrayInputStream(bytes), 3)
        }
        assertThrows(CharacterCodingException::class.java) {
            OxOperitHookFiles.decode(ByteArrayInputStream(byteArrayOf(0xc0.toByte())), 1)
        }
    }
}
