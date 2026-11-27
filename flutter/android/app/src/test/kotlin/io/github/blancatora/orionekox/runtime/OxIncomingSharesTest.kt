package io.github.blancatora.orionekox.runtime

import android.content.ContentResolver
import android.content.Context
import android.content.res.AssetFileDescriptor
import android.net.Uri
import android.os.CancellationSignal
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`
import java.io.File
import java.io.FileNotFoundException
import java.io.RandomAccessFile

class OxIncomingSharesTest {
    @get:Rule val folder = TemporaryFolder()

    private class ProviderFixture(val cache: File) {
        val context = mock(Context::class.java)
        val cancel = mock(CancellationSignal::class.java)
        private val resolver = mock(ContentResolver::class.java)

        init {
            `when`(context.cacheDir).thenReturn(cache)
            `when`(context.contentResolver).thenReturn(resolver)
        }

        fun uri(name: String, mime: String, source: File?): Uri {
            val uri = mock(Uri::class.java)
            `when`(uri.lastPathSegment).thenReturn(name)
            `when`(resolver.getType(uri)).thenReturn(mime)
            if (source == null) {
                `when`(resolver.openAssetFileDescriptor(uri, "r", cancel)).thenThrow(FileNotFoundException())
            } else {
                val descriptor = mock(AssetFileDescriptor::class.java)
                `when`(descriptor.createInputStream()).thenReturn(source.inputStream())
                `when`(resolver.openAssetFileDescriptor(uri, "r", cancel)).thenReturn(descriptor)
            }
            return uri
        }

        fun stage(vararg uris: Uri) = OxIncomingShares.stageFiles(context, uris.toList(), "*/*", cancel)
        fun copies() = File(cache, "picked").listFiles().orEmpty().toList()
    }

    private fun batch(files: List<JSONObject>) = JSONObject().put("id", "batch").put("batch", true)
        .put("files", JSONArray(files))

    @Test fun copiesInOrderAndDiscardsOnlyPrivateBatchFiles() {
        val provider = ProviderFixture(folder.newFolder("cache"))
        val first = folder.newFile().apply { writeText("first screenshot") }
        val second = folder.newFile().apply { writeText("second screenshot") }
        val document = folder.newFile().apply { writeText("%PDF-1.7 sample") }
        val staged = provider.stage(
            provider.uri("screen.png", "image/png", first),
            provider.uri("screen.png", "image/png", second),
            provider.uri("notes.pdf", "application/pdf", document),
        )
        val payload = batch(staged)
        val records = OxIncomingShares.channelRecord(payload)["files"] as List<*>
        assertEquals(listOf("screen.png", "screen.png", "notes.pdf"), records.map { (it as Map<*, *>)["name"] })
        val paths = staged.map { File(it.getString("path")) }
        assertEquals(3, paths.toSet().size)
        assertEquals(listOf(first, second, document).map { it.readText() }, paths.map { it.readText() })
        assertTrue(staged.all { it.getString("sha256").matches(Regex("[0-9a-f]{64}")) })

        val old = JSONObject(staged.first().toString()).put("id", "legacy")
        assertEquals(old.getString("path"), OxIncomingShares.channelRecord(old)["path"])
        assertTrue(OxIncomingShares.samePayload(old, batch(staged.take(1))))
        assertFalse(OxIncomingShares.samePayload(payload, batch(staged.reversed())))
        OxIncomingShares.discardFiles(provider.context, payload, setOf(paths.first().path))
        assertTrue(paths.first().exists())
        assertFalse(paths.last().exists())
        OxIncomingShares.discardFiles(provider.context, old)
        assertTrue(provider.copies().isEmpty())
        assertTrue(listOf(first, second, document).all(File::exists))
    }

    @Test fun rollsBackEarlierCopiesWhenLaterFileIsMissingOrTooLarge() {
        val provider = ProviderFixture(folder.newFolder("cache"))
        val first = folder.newFile().apply { writeText("still available") }
        val oversized = folder.newFile()
        RandomAccessFile(oversized, "rw").use { it.setLength(16L * 1024 * 1024 + 1) }
        assertThrows(FileNotFoundException::class.java) {
            provider.stage(provider.uri("first.png", "image/png", first), provider.uri("missing.pdf", "application/pdf", null))
        }
        assertTrue(provider.copies().isEmpty())
        assertThrows(OxPickedAttachment.TooLarge::class.java) {
            provider.stage(provider.uri("first.png", "image/png", first), provider.uri("long.pdf", "application/pdf", oversized))
        }
        assertTrue(provider.copies().isEmpty())
        assertEquals("still available", first.readText())
        assertEquals(16L * 1024 * 1024 + 1, oversized.length())
        assertThrows(IllegalArgumentException::class.java) {
            provider.stage(*Array(OxIncomingShares.MAX_FILES + 1) { mock(Uri::class.java) })
        }
    }
}
