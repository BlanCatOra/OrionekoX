package io.github.blancatora.orionekox.runtime

import android.media.AudioFormat
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.roundToInt
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class OxWorkspaceAudioRuntimeTest {
    @Test
    fun resamplesSeekedStereoAcrossTimestampRounding() {
        val rate = 44100
        val origin = 1_200_000L
        val boundary = 1001
        val format = requireNotNull(OxAudioPcmFormat.create(rate, 2, AudioFormat.ENCODING_PCM_16BIT))
        val slice = OxAudioPcmSlice(1220, 1230)
        fun stereo(first: Int, end: Int): ByteBuffer =
            ByteBuffer.allocate((end - first) * 4).order(ByteOrder.LITTLE_ENDIAN).apply {
                for (frame in first until end) {
                    putShort((frame * 2).toShort())
                    putShort((frame * 4).toShort())
                }
                flip()
            }
        slice.append(stereo(0, boundary), format, origin)
        slice.append(stereo(boundary, 1420), format, origin + boundary * 1_000_000L / rate)
        val expected = ShortArray(160) { frame ->
            ((20.0 / 1000 + frame / 16000.0) * rate * 3).roundToInt().toShort()
        }
        val actual = samples(slice)
        assertEquals(expected.size, actual.size)
        for (index in expected.indices) {
            assertTrue(abs(expected[index] - actual[index]) <= 1)
        }
    }

    @Test
    fun preservesIntentionalTimestampGaps() {
        val format = requireNotNull(OxAudioPcmFormat.create(16000, 1, AudioFormat.ENCODING_PCM_16BIT))
        val slice = OxAudioPcmSlice(10, 17)
        slice.append(constant(32, 3000), format, 10_000)
        slice.append(constant(32, -6000), format, 15_000)
        val expected = ShortArray(112)
        expected.fill(3000, 0, 32)
        expected.fill(-6000, 80, 112)
        assertArrayEquals(expected, samples(slice))
    }

    @Test
    fun preservesLowRateSampleUntilItsEndAndClampsFloat() {
        val format = requireNotNull(OxAudioPcmFormat.create(8000, 1, AudioFormat.ENCODING_PCM_FLOAT))
        val buffer = ByteBuffer.allocate(8 * 4).order(ByteOrder.LITTLE_ENDIAN).apply {
            repeat(7) { putFloat(Float.NaN) }
            putFloat(1.5f)
            flip()
        }
        val slice = OxAudioPcmSlice(0, 1)
        slice.append(buffer, format, 0)
        val result = samples(slice)
        assertEquals(16, result.size)
        assertArrayEquals(ShortArray(13), result.copyOfRange(0, 13))
        assertArrayEquals(shortArrayOf(16384, 32767, 32767), result.copyOfRange(13, 16))
    }

    @Test
    fun permitsShortContainerPaddingAndRejectsMissingPcm() {
        val format = requireNotNull(OxAudioPcmFormat.create(16000, 1, AudioFormat.ENCODING_PCM_16BIT))
        val padded = OxAudioPcmSlice(0, 20)
        padded.append(constant(16, 32000), format, 0)
        val expected = ShortArray(320)
        expected.fill(32000, 0, 16)
        assertArrayEquals(expected, samples(padded))

        val missing = OxAudioPcmSlice(0, 200)
        missing.append(constant(16, 32000), format, 0)
        assertNull(missing.finish())
    }

    private fun constant(frames: Int, value: Int): ByteBuffer =
        ByteBuffer.allocate(frames * 2).order(ByteOrder.LITTLE_ENDIAN).apply {
            repeat(frames) { putShort(value.toShort()) }
            flip()
        }

    private fun samples(slice: OxAudioPcmSlice): ShortArray {
        val shortBuffer = ByteBuffer.wrap(requireNotNull(slice.finish())).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        return ShortArray(shortBuffer.remaining()).also { shortBuffer.get(it) }
    }
}
