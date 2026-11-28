package io.github.blancatora.orionekox.runtime.speech

import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit.SECONDS
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class OxLocalSpeechModelsTest {
    @get:Rule val folder = TemporaryFolder()

    private val modelBytes = ByteArray(64 * 1024 + 3) { it.toByte() }
    private val tokensBytes = "a 0\nb 1\n".toByteArray()
    private val model = artifact("model.int8.onnx", modelBytes)
    private val tokens = artifact("tokens.txt", tokensBytes)
    private val contents = mapOf(model.name to modelBytes, tokens.name to tokensBytes)

    @Test fun publishesBothFilesAndRemovesThemAcrossInstances() {
        val root = folder.newFolder()
        val store = store(root)
        assertNull(store.installedFiles())

        store.install(::open)
        val first = checkNotNull(store(root).installedFiles())
        assertArrayEquals(modelBytes, first.first.readBytes())
        assertArrayEquals(tokensBytes, first.second.readBytes())

        store.install(::open)
        val replacement = checkNotNull(store(root).installedFiles())
        assertNotEquals(first, replacement)
        assertFalse(first.first.exists())
        assertArrayEquals(modelBytes, replacement.first.readBytes())
        assertArrayEquals(tokensBytes, replacement.second.readBytes())

        store(root).remove()
        assertNull(store.installedFiles())
        assertTrue(root.list().orEmpty().isEmpty())
    }

    @Test fun preservesInstalledFilesWhenDigestOrSizeDiffers() {
        val root = folder.newFolder()
        val store = store(root)
        store.install(::open)
        val before = checkNotNull(store.installedFiles())
        val badModel = modelBytes.copyOf().apply { this[0] = 1 }

        val modelError = assertThrows(IOException::class.java) {
            store.install { name -> if (name == model.name) badModel.inputStream() else open(name) }
        }
        assertTrue(modelError.message.orEmpty().contains(model.name))
        val tokensError = assertThrows(IOException::class.java) {
            store.install { name -> if (name == tokens.name) (tokensBytes + 0.toByte()).inputStream() else open(name) }
        }
        assertTrue(tokensError.message.orEmpty().contains(tokens.name))
        assertEquals(before, store.installedFiles())
        assertArrayEquals(modelBytes, before.first.readBytes())
        assertArrayEquals(tokensBytes, before.second.readBytes())
        assertEquals(setOf("active", before.first.parentFile!!.name), root.list().orEmpty().toSet())
    }

    @Test fun interruptsCopyWithoutPublishingOrLeavingPartialFiles() {
        val root = folder.newFolder()
        val store = store(root)
        store.install(::open)
        val before = checkNotNull(store.installedFiles())
        val interruptedModel = object : ByteArrayInputStream(modelBytes) {
            override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
                Thread.currentThread().interrupt()
                return super.read(buffer, offset, length)
            }
        }

        try {
            val error = assertThrows(IOException::class.java) {
                store.install { name -> if (name == model.name) interruptedModel else open(name) }
            }
            assertTrue(error.message.orEmpty().contains("取消"))
        } finally {
            Thread.interrupted()
        }
        assertEquals(before, store.installedFiles())
        assertEquals(setOf("active", before.first.parentFile!!.name), root.list().orEmpty().toSet())
    }

    @Test fun coldLookupDiscardsUnpublishedFilesAndKeepsActivePair() {
        val root = folder.newFolder()
        val store = store(root)
        store.install(::open)
        val before = checkNotNull(store.installedFiles())
        val staging = File(root, "b").apply { mkdir() }
        File(staging, model.name).writeBytes(byteArrayOf(1))
        val pending = File(root, "active.new").apply { writeBytes(byteArrayOf(1)) }

        assertEquals(before, store(root).installedFiles())
        assertFalse(staging.exists())
        assertFalse(pending.exists())

        store.remove()
        val firstStaging = File(root, "a").apply { mkdir() }
        File(firstStaging, tokens.name).writeBytes(tokensBytes)
        assertNull(store(root).installedFiles())
        assertFalse(firstStaging.exists())
    }

    @Test fun lookupDuringCopyReturnsPublishedPair() {
        val root = folder.newFolder()
        val store = store(root)
        store.install(::open)
        val before = checkNotNull(store.installedFiles())
        val modelOpened = CountDownLatch(1)
        val continueCopy = CountDownLatch(1)
        val workers = Executors.newFixedThreadPool(2)
        try {
            val install = workers.submit {
                store.install { name ->
                    if (name == model.name) {
                        modelOpened.countDown()
                        check(continueCopy.await(10, SECONDS))
                    }
                    open(name)
                }
            }
            assertTrue(modelOpened.await(5, SECONDS))
            val lookup = workers.submit<Pair<File, File>?> { store(root).installedFiles() }
            assertEquals(before, lookup.get(5, SECONDS))
            continueCopy.countDown()
            install.get(5, SECONDS)
            assertNotEquals(before, store.installedFiles())
        } finally {
            continueCopy.countDown()
            workers.shutdownNow()
        }
    }

    private fun store(root: File) = OxLocalSpeechModels.Store(root, model, tokens)

    private fun open(name: String) = contents.getValue(name).inputStream()

    private fun artifact(name: String, bytes: ByteArray): OxLocalSpeechModels.Artifact {
        val hash = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        return OxLocalSpeechModels.Artifact(name, bytes.size.toLong(), hash)
    }
}
