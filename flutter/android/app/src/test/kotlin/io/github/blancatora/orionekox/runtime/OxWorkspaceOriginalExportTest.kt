package io.github.blancatora.orionekox.runtime

import java.io.File
import java.nio.file.Files
import java.security.MessageDigest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class OxWorkspaceOriginalExportTest {
    @get:Rule val temporary = TemporaryFolder()

    private val contents = ByteArray(128 * 1024 + 3) { (it % 251).toByte() }

    private fun request(original: File) = mapOf(
        "name" to original.name,
        "sourceAgentId" to "reader",
        "relativePath" to "library/${original.name}",
        "byteCount" to original.length(),
        "modifiedAt" to original.lastModified(),
        "sha256" to MessageDigest.getInstance("SHA-256").digest(contents)
            .joinToString("") { "%02x".format(it.toInt() and 0xff) },
    )

    @Test fun copiesVerifiedBytesWithoutChangingTheSource() {
        val files = temporary.newFolder("files")
        val cache = temporary.newFolder("cache")
        val original = File(files, "oxworkspace/reader/library/source.pdf").apply {
            parentFile!!.mkdirs()
            writeBytes(contents)
        }
        val export = requireNotNull(OxWorkspaceOriginalExport.parse(request(original)))
        val snapshot = export.snapshot(files, cache)
        assertNotEquals(snapshot, original)
        assertArrayEquals(contents, snapshot.readBytes())
        assertArrayEquals(contents, original.readBytes())
    }

    @Test fun rejectsAChangedDigestAndDeletesTheTemporaryCopy() {
        val files = temporary.newFolder("files")
        val cache = temporary.newFolder("cache")
        val original = File(files, "oxworkspace/reader/library/source.pdf").apply {
            parentFile!!.mkdirs()
            writeBytes(contents)
        }
        val recorded = request(original) - "modifiedAt"
        original.writeBytes(ByteArray(contents.size))
        val export = requireNotNull(OxWorkspaceOriginalExport.parse(recorded))
        assertThrows(IllegalArgumentException::class.java) { export.snapshot(files, cache) }
        assertEquals(0, cache.listFiles()!!.size)
    }

    @Test fun validatesTheOwnerAndDoesNotFollowLinks() {
        val files = temporary.newFolder("files")
        val cache = temporary.newFolder("cache")
        val other = File(files, "oxworkspace/writer/library/source.pdf").apply {
            parentFile!!.mkdirs()
            writeBytes(contents)
        }
        val recorded = request(other)
        assertNull(OxWorkspaceOriginalExport.parse(recorded + ("relativePath" to "../writer/source.pdf")))
        assertNull(OxWorkspaceOriginalExport.parse(recorded + ("sourceAgentId" to "../writer")))
        val link = File(files, "oxworkspace/reader/library/source.pdf")
        link.parentFile!!.mkdirs()
        Files.createSymbolicLink(link.toPath(), other.toPath())
        val export = requireNotNull(OxWorkspaceOriginalExport.parse(recorded))
        assertThrows(IllegalArgumentException::class.java) { export.snapshot(files, cache) }
        assertEquals(0, cache.listFiles()!!.size)
    }

    @Test fun copiesArchiveBytesFromTheImportDirectory() {
        val files = temporary.newFolder("files")
        val cache = temporary.newFolder("cache")
        val owner = "oxagent-" + "a".repeat(64)
        val digest = MessageDigest.getInstance("SHA-256").digest(contents)
            .joinToString("") { "%02x".format(it.toInt() and 0xff) }
        val original = File(files, "oxworkspace-imports/$owner/$digest").apply {
            parentFile!!.mkdirs()
            writeBytes(contents)
        }
        val archiveRequest = request(original) + mapOf(
            "name" to "source.bin",
            "sourceAgentId" to owner,
            "relativePath" to "library/source.bin",
            "fromArchive" to true,
        )
        val export = requireNotNull(OxWorkspaceOriginalExport.parse(archiveRequest))
        assertArrayEquals(contents, export.snapshot(files, cache).readBytes())
        assertNull(OxWorkspaceOriginalExport.parse(archiveRequest - "sha256"))
        assertNull(OxWorkspaceOriginalExport.parse(archiveRequest + ("sourceAgentId" to "reader")))
    }
}
