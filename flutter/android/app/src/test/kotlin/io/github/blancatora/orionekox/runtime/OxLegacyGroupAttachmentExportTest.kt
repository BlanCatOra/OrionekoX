package io.github.blancatora.orionekox.runtime

import android.app.Activity
import android.content.Intent
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.File
import java.io.OutputStream
import java.io.RandomAccessFile
import java.nio.file.Files
import java.security.DigestInputStream
import java.security.MessageDigest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.mockito.Mockito.mock
import org.mockito.Mockito.mockConstruction
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`

class OxLegacyGroupAttachmentExportTest {
    @get:Rule val temporary = TemporaryFolder()

    private val contents = "群组附件示例".toByteArray()
    private val relativePath = "oxgroups/7/attachments/source.pdf"

    private fun digest(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(bytes).toHex()

    private fun ByteArray.toHex(): String = joinToString("") { "%02x".format(it.toInt() and 0xff) }

    private fun request() = mapOf(
        "groupId" to "7",
        "fileName" to "source.pdf",
        "name" to "群组资料.pdf",
        "bytes" to contents.size,
        "sha256" to digest(contents),
        "mime" to "application/pdf",
    )

    @Test fun validatesTheGroupIdNamesSizeAndDigest() {
        val args = request()
        assertNotNull(OxLegacyGroupAttachmentExport.parse(args))
        assertNotNull(OxLegacyGroupAttachmentExport.parse(args + ("groupId" to Long.MAX_VALUE.toString())))
        for (invalid in listOf(
            "groupId" to 7,
            "groupId" to "0",
            "groupId" to "-7",
            "groupId" to "+7",
            "groupId" to "07",
            "groupId" to "9223372036854775808",
            "fileName" to "../../8/attachments/source.pdf",
            "fileName" to "relative\\source.pdf",
            "fileName" to "/source.pdf",
            "fileName" to ".",
            "name" to " .. ",
            "name" to "document\n.pdf",
            "bytes" to 0,
            "bytes" to 1.0,
            "bytes" to 64L * 1024 * 1024 + 1,
            "sha256" to "A".repeat(64),
            "sha256" to "0".repeat(63),
        )) {
            assertNull(OxLegacyGroupAttachmentExport.parse(args + invalid))
        }
        assertNull(OxLegacyGroupAttachmentExport.parse(args - "sha256"))
    }

    @Test fun capturesAFileAtTheLegacyDocumentLimitWithoutChangingIt() {
        val files = temporary.newFolder("files")
        val cache = temporary.newFolder("cache")
        val size = 64L * 1024 * 1024
        val original = File(files, relativePath).apply { parentFile!!.mkdirs() }
        RandomAccessFile(original, "rw").use { file ->
            file.setLength(size)
            file.seek(size - contents.size)
            file.write(contents)
        }
        fun hash(file: File): String {
            val md = MessageDigest.getInstance("SHA-256")
            DigestInputStream(file.inputStream(), md).use { input ->
                input.copyTo(OutputStream.nullOutputStream())
            }
            return md.digest().toHex()
        }
        val expected = hash(original)
        val export = requireNotNull(
            OxLegacyGroupAttachmentExport.parse(request() + ("bytes" to size) + ("sha256" to expected)),
        )
        val snapshot = export.snapshot(files, cache) { it.inputStream() }
        assertNotEquals(original, snapshot)
        assertEquals(size, snapshot.length())
        assertEquals(expected, hash(snapshot))
        assertEquals(expected, hash(original))
    }

    @Test fun rejectsSourceChangesAndRemovesIncompleteSnapshots() {
        val files = temporary.newFolder("files")
        val cache = temporary.newFolder("cache")
        val original = File(files, relativePath).apply {
            parentFile!!.mkdirs()
            writeBytes(contents)
        }
        val export = requireNotNull(OxLegacyGroupAttachmentExport.parse(request()))
        for (different in listOf(ByteArray(contents.size), ByteArray(contents.size + 1), ByteArray(contents.size - 1))) {
            assertThrows(IllegalArgumentException::class.java) {
                export.snapshot(files, cache) { different.inputStream() }
            }
            assertEquals(emptyList<String>(), cache.list()!!.toList())
        }
        assertArrayEquals(contents, original.readBytes())
    }

    @Test fun rejectsLinksInEveryGroupPathComponent() {
        val cache = temporary.newFolder("cache")
        val export = requireNotNull(OxLegacyGroupAttachmentExport.parse(request()))
        val outside = temporary.newFolder("outside")
        val sourcePath = "files/$relativePath"
        val paths = listOf("files", "files/oxgroups", "files/oxgroups/7", "files/oxgroups/7/attachments", sourcePath)
        for ((index, path) in paths.withIndex()) {
            val data = temporary.newFolder("data-$index")
            val link = File(data, path).apply { parentFile!!.mkdirs() }
            val target = File(outside, "copy-$index")
            val targetFile = if (path == sourcePath) target else File(target, sourcePath.removePrefix("$path/"))
            targetFile.apply {
                parentFile!!.mkdirs()
                writeBytes(contents)
            }
            Files.createSymbolicLink(link.toPath(), target.toPath())
            assertThrows(IllegalArgumentException::class.java) {
                export.snapshot(File(data, "files"), cache) { error("链接源不得打开") }
            }
        }
        assertEquals(emptyList<String>(), cache.list()!!.toList())
    }

    @Test fun rejectsANonRegularFileBeforeOpeningIt() {
        val files = temporary.newFolder("files")
        val cache = temporary.newFolder("cache")
        assertTrue(File(files, relativePath).mkdirs())
        val export = requireNotNull(OxLegacyGroupAttachmentExport.parse(request()))
        assertThrows(IllegalArgumentException::class.java) {
            export.snapshot(files, cache) { error("非普通文件不得打开") }
        }
        assertEquals(emptyList<String>(), cache.list()!!.toList())
    }

    @Test fun pickerUsesCreateDocumentAndCancellationLeavesNoSnapshot() {
        val cache = temporary.newFolder("cache")
        val activity = mock(Activity::class.java)
        `when`(activity.applicationContext).thenReturn(activity)
        `when`(activity.cacheDir).thenReturn(cache)
        val picker = OxFilePickerRuntime(activity, mock(TextureRegistry::class.java))
        val result = mock(MethodChannel.Result::class.java)
        mockConstruction(Intent::class.java) { _, context ->
            assertEquals(listOf(Intent.ACTION_CREATE_DOCUMENT), context.arguments())
        }.use { intents ->
            picker.handle(MethodCall("exportLegacyGroupAttachment", request()), result)
            val intent = intents.constructed().single()
            verify(intent).addCategory(Intent.CATEGORY_OPENABLE)
            verify(intent).setType("application/pdf")
            verify(intent).putExtra(Intent.EXTRA_TITLE, "群组资料.pdf")
            verify(activity).startActivityForResult(intent, OxFilePickerRuntime.REQUEST_CODE)
            assertTrue(picker.onActivityResult(OxFilePickerRuntime.REQUEST_CODE, Activity.RESULT_CANCELED, null))
            verify(result).success(null)
        }
        assertEquals(emptyList<String>(), cache.list()!!.toList())
    }
}
