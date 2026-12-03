package io.github.blancatora.orionekox.runtime

import android.app.Activity
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.content.res.AssetFileDescriptor
import android.net.Uri
import android.os.Bundle
import android.os.CancellationSignal
import android.util.AtomicFile
import android.widget.Toast
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.mockito.ArgumentMatchers.any
import org.mockito.ArgumentMatchers.eq
import org.mockito.Mockito.doAnswer
import org.mockito.Mockito.mockStatic
import org.mockito.Mockito.verify
import org.mockito.Mockito.mockConstruction
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`
import java.io.File
import java.io.FileNotFoundException
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Executor
import java.util.concurrent.TimeUnit

class OxIncomingSharesTest {
    @get:Rule val folder = TemporaryFolder()

    private class ProviderFixture(val cache: File) {
        val context = mock(Activity::class.java)
        val cancel = mock(CancellationSignal::class.java)
        private val resolver = mock(ContentResolver::class.java)

        init {
            `when`(context.cacheDir).thenReturn(cache)
            `when`(context.contentResolver).thenReturn(resolver)
        }

        fun uri(name: String, mime: String, source: File?): Uri {
            val uri = mock(Uri::class.java)
            `when`(uri.scheme).thenReturn("content")
            `when`(uri.lastPathSegment).thenReturn(name)
            `when`(resolver.getType(uri)).thenReturn(mime)
            if (source == null) {
                `when`(resolver.openAssetFileDescriptor(eq(uri), eq("r"), any())).thenThrow(FileNotFoundException())
            } else {
                `when`(resolver.openInputStream(uri)).thenAnswer { source.inputStream() }
                val descriptor = mock(AssetFileDescriptor::class.java)
                `when`(descriptor.createInputStream()).thenAnswer { source.inputStream() }
                `when`(resolver.openAssetFileDescriptor(eq(uri), eq("r"), any())).thenReturn(descriptor)
            }
            return uri
        }

        fun stage(vararg uris: Uri) = OxIncomingShares.stageFiles(context, uris.toList(), "*/*", cancel)
        fun copies() = File(cache, "picked").listFiles().orEmpty().toList()
    }

    private fun picker(activity: Activity, ready: () -> Unit = {}): OxFilePickerRuntime {
        `when`(activity.applicationContext).thenReturn(activity)
        doAnswer {
            it.getArgument<Runnable>(0).run()
            null
        }.`when`(activity).runOnUiThread(any())
        return mockConstruction(OxWorkspaceAudioRuntime::class.java).use {
            OxFilePickerRuntime(activity, mock(TextureRegistry::class.java), Executor { it.run() }, ready)
        }
    }

    private fun journal() = mockConstruction(AtomicFile::class.java) { file, construction ->
        val path = construction.arguments().first() as File
        `when`(file.openRead()).thenAnswer { path.inputStream() }
        `when`(file.startWrite()).thenAnswer { path.outputStream() }
        doAnswer { invocation ->
            invocation.getArgument<FileOutputStream>(0).close()
            null
        }.`when`(file).finishWrite(any())
    }

    private fun batch(files: List<JSONObject>) = JSONObject().put("id", "batch").put("batch", true)
        .put("files", JSONArray(files))

    private fun savedPicker(activity: Activity, chat: Boolean): Bundle {
        val picker = picker(activity)
        mockConstruction(Intent::class.java).use {
            picker.handle(MethodCall("pickFiles", mapOf("chatAttachment" to chat)), mock(MethodChannel.Result::class.java))
        }
        val state = mock(Bundle::class.java)
        val entries = mutableMapOf<String, String?>()
        doAnswer {
            entries[it.getArgument(0)] = it.getArgument(1)
            null
        }.`when`(state).putString(any(), any())
        `when`(state.getString(any())).thenAnswer { entries[it.getArgument<String>(0)] }
        picker.saveSelection(state)
        return state
    }

    @Test fun rebuiltPickerWaitsForConfirmationAndIgnoresDuplicateDelivery() {
        val provider = ProviderFixture(folder.newFolder("cache"))
        val context = provider.context
        `when`(context.noBackupFilesDir).thenReturn(folder.newFolder("private"))
        val state = savedPicker(context, true)
        val sample = folder.newFile().apply { writeText("待确认的笔记") }
        val uri = provider.uri("笔记.txt", "text/plain", sample)
        val data = mock(Intent::class.java)
        `when`(data.data).thenReturn(uri)
        val code = OxFilePickerRuntime.REQUEST_CODE
        var signals = 0
        fun restore() = picker(context) { signals++ }.apply { restoreSelection(state) }
        journal().use {
            mockConstruction(CancellationSignal::class.java).use {
                val rebuilt = restore()
                assertFalse(rebuilt.onActivityResult(code + 1, Activity.RESULT_OK, data))
                repeat(2) { assertTrue(rebuilt.onActivityResult(code, Activity.RESULT_OK, data)) }
                assertEquals(1, signals)
                val item = OxIncomingShares.next(context)!!
                assertEquals("recoveredAttachment", item["source"])
                assertFalse(item.containsKey("sessionId"))
                val file = (item["files"] as List<*>).single() as Map<*, *>
                val copy = File(file["path"] as String)
                assertEquals(sample.readText(), copy.readText())
                assertEquals("笔记.txt", copy.name)
                assertTrue(OxIncomingShares.finish(context, item["id"] as String, true))
                restore().onActivityResult(code, Activity.RESULT_OK, data)
                assertEquals(null, OxIncomingShares.next(context))
                assertEquals(listOf(copy.parentFile), provider.copies())
            }
        }
    }

    @Test fun unknownPurposeAsksToReselectWhileCancellationStaysSilent() {
        val provider = ProviderFixture(folder.newFolder("cache"))
        val context = provider.context
        val state = savedPicker(context, false)
        val code = OxFilePickerRuntime.REQUEST_CODE
        val data = mock(Intent::class.java)
        mockStatic(Toast::class.java).use { toasts ->
            val cancelled = picker(context).apply { restoreSelection(state) }
            cancelled.onActivityResult(code, Activity.RESULT_CANCELED, null)
            toasts.verifyNoInteractions()
            val toast = mock(Toast::class.java)
            toasts.`when`<Toast> {
                Toast.makeText(context, "应用重新打开后无法恢复这次选择，请重新选择文件。", Toast.LENGTH_LONG)
            }.thenReturn(toast)
            val restored = picker(context).apply { restoreSelection(state) }
            restored.onActivityResult(code, Activity.RESULT_OK, data)
            verify(toast).show()
            org.mockito.Mockito.verifyNoInteractions(data)
            assertTrue(provider.copies().isEmpty())
        }
    }

    @Test fun extensionlessImageHasSameNameBytesAndTypeInBothEntrances() {
        val provider = ProviderFixture(folder.newFolder("cache"))
        val sample = folder.newFile().apply {
            writeBytes(java.util.Base64.getDecoder().decode(
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=",
            ))
        }
        val uri = provider.uri("图样", "application/octet-stream", sample)
        val shared = provider.stage(uri).single()
        assertEquals("image/png", shared.getString("mime"))
        val activity = provider.context
        val picker = picker(activity)
        val selection = mock(Intent::class.java)
        `when`(selection.data).thenReturn(uri)
        fun pick(arguments: Map<String, Boolean>): Any? {
            val future = CompletableFuture<Any?>()
            val result = object : MethodChannel.Result {
                override fun success(result: Any?) { future.complete(result) }
                override fun error(code: String, message: String?, details: Any?) {
                    future.completeExceptionally(IllegalStateException(code))
                }
                override fun notImplemented() { future.completeExceptionally(UnsupportedOperationException()) }
            }
            mockConstruction(Intent::class.java).use { picker.handle(MethodCall("pickFiles", arguments), result) }
            assertTrue(picker.onActivityResult(OxFilePickerRuntime.REQUEST_CODE, Activity.RESULT_OK, selection))
            return (future.get(5, TimeUnit.SECONDS) as List<*>).single()
        }
        val record = pick(mapOf("includeMime" to true)) as Map<*, *>
        assertEquals(shared.getString("mime"), record["mime"])
        val paths = listOf(record["path"] as String, pick(emptyMap()) as String, shared.getString("path"))
        for (path in paths) {
            assertEquals("图样", File(path).name)
            assertTrue(sample.readBytes().contentEquals(File(path).readBytes()))
        }
    }

    @Test fun retainsDeclaredImageTypeForFormatChecksAndLimitsErrorDetails() {
        val provider = ProviderFixture(folder.newFolder("cache"))
        val text = folder.newFile().apply { writeText("notes") }
        val staged = provider.stage(
            provider.uri("图样", "IMAGE/PNG", text),
            provider.uri("笔记", "text/plain; charset=utf-8", text),
        )
        assertEquals(listOf("image/png", "text/plain"), staged.map { it.getString("mime") })
        assertEquals(mapOf("name" to "图样"), OxPickedAttachment.failureDetails("folder/sub\\图样"))
        for (name in listOf(null, "../..", "content://docs/key", "a\nb")) {
            assertEquals(null, OxPickedAttachment.failureDetails(name))
        }
    }

    @Test fun deferredAssistantTextSurvivesOtherSharesAndLeavesOnlyAReceipt() {
        val context = mock(Context::class.java)
        val root = folder.newFolder("private")
        `when`(context.noBackupFilesDir).thenReturn(root)
        journal().use {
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
