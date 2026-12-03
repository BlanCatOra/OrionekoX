package io.github.blancatora.orionekox.runtime

import android.content.ContentResolver
import android.content.Context
import android.content.res.AssetFileDescriptor
import android.net.Uri
import android.os.CancellationSignal
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.mockito.Mockito.mockConstruction
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`
import java.io.File
import java.io.FileNotFoundException
import java.io.FileOutputStream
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

    @Test fun deferredAssistantTextSurvivesOtherSharesAndLeavesOnlyAReceipt() {
        val context = mock(Context::class.java)
        val root = folder.newFolder("private")
        `when`(context.noBackupFilesDir).thenReturn(root)
        mockConstruction(AtomicFile::class.java) { file, construction ->
            val path = construction.arguments().first() as File
            `when`(file.openRead()).thenAnswer { path.inputStream() }
            `when`(file.startWrite()).thenAnswer { path.outputStream() }
            org.mockito.Mockito.doAnswer { invocation ->
                invocation.getArgument<FileOutputStream>(0).close()
                null
            }.`when`(file).finishWrite(org.mockito.ArgumentMatchers.any())
        }.use {
            val draft = "  notes\nfor later  "
            val queue = OxIncomingShares
            fun add() = queue.addAssistantDraft(context, "draft", "room", draft)
            assertEquals(OxIncomingShares.Admission.Added, add())
            assertEquals(OxIncomingShares.Admission.Duplicate, add())
            assertEquals(draft, queue.next(context)?.get("text"))
            assertFalse(queue.deferAssistantDraft(context, "other"))
            assertTrue(queue.deferAssistantDraft(context, "draft"))
            assertEquals(OxIncomingShares.Admission.Duplicate, add())
            assertEquals(mapOf("deferredAssistantDrafts" to 1), queue.next(context))
            queue.add(context, JSONObject().put("id", "ordinary").put("text", "plain"))
            assertEquals("ordinary", queue.next(context)?.get("id"))
            assertFalse(queue.deferAssistantDraft(context, "ordinary"))
            assertTrue(queue.finish(context, "ordinary", false))
            val item = queue.next(context, resumeAssistantDraft = true)!!
            assertEquals("room", item["sessionId"])
            assertEquals(true, item["reviewDraft"])
            assertEquals(draft, item["text"])
            assertTrue(queue.finish(context, "draft", false))
            assertEquals(null, queue.next(context))
            assertEquals(OxIncomingShares.Admission.Duplicate, add())
            assertFalse(root.listFiles()!!.single().readText().contains("for later"))
        }
    }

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
        assertEquals(staged.first().getString("sha256"), OxIncomingShares.channelRecord(old)["sha256"])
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
