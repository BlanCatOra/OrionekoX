package io.github.blancatora.orionekox.runtime;

import static org.junit.Assert.*;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import org.junit.Test;

public class OxUbuntuReleaseTest {
    @Test public void selectsPinnedReleaseForSupportedDeviceAbis() {
        assertSame(OxUbuntuRelease.AMD64, OxUbuntuRelease.Companion.forAbi("x86_64"));
        assertSame(OxUbuntuRelease.ARM64, OxUbuntuRelease.Companion.forAbi("arm64-v8a"));
        assertEquals("ubuntu-base-22.04.5-base-arm64.tar.gz", OxUbuntuRelease.ARM64.getFilename());
        assertThrows(IllegalArgumentException.class, () -> OxUbuntuRelease.Companion.forAbi("armeabi-v7a"));
    }

    @Test public void boundsStreamingInputAndRejectsUnknownContents() {
        final long[] read = {0};
        InputStream oversized = new InputStream() {
            @Override public int read() { throw new AssertionError(); }
            @Override public int read(byte[] buffer) {
                assertTrue(buffer.length <= 65536);
                read[0] += buffer.length;
                return buffer.length;
            }
        };
        IllegalArgumentException limit = assertThrows(IllegalArgumentException.class, () ->
            OxUbuntuRelease.AMD64.verifyStream(oversized, OutputStream.nullOutputStream(), () -> false));
        assertTrue(limit.getMessage().contains("64 MiB"));
        assertTrue(read[0] <= 64L * 1024 * 1024 + 65536);
        byte[] bytes = {31, -117, 8};
        ByteArrayOutputStream staged = new ByteArrayOutputStream();
        IllegalArgumentException mismatch = assertThrows(IllegalArgumentException.class, () ->
            OxUbuntuRelease.AMD64.verifyStream(new ByteArrayInputStream(bytes), staged, () -> false));
        assertTrue(mismatch.getMessage().contains("SHA-256"));
        assertArrayEquals(bytes, staged.toByteArray());
        assertThrows(InterruptedException.class, () ->
            OxUbuntuRelease.ARM64.verifyStream(oversized, null, () -> true));
    }
}
