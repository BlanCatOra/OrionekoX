package io.github.blancatora.orionekox.runtime

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipOutputStream

class OxOperitInputMenuTest {
    private val entry = "dist/menu.js"
    private val main = "exports.registerToolPkg = () => {};"
    private val owner = "garden.menu"
    private val manifest = """{"toolpkg_id":"$owner","main":"$entry","env":["root"],"subpackages":[
        {"id":"garden","entry":"tools/garden.js"},{"id":"archive","entry":"tools/archive.js"}]}"""
    private val files = mapOf(
        "manifest.hjson" to manifest,
        entry to main,
        "tools/garden.js" to """'use strict'; /* METADATA {"env":["shared","water"]} */""",
        "tools/archive.js" to """/* METADATA {env: ["shared"]} */""",
    )

    private fun archive(files: Map<String, String>, inspect: (ZipFile) -> Unit) {
        val file = File.createTempFile("menu-package", ".zip")
        try {
            ZipOutputStream(file.outputStream()).use { zip ->
                for ((name, source) in files) {
                    zip.putNextEntry(ZipEntry(name))
                    zip.write(source.toByteArray())
                    zip.closeEntry()
                }
            }
            ZipFile(file).use(inspect)
        } finally {
            file.delete()
        }
    }

    private fun event(action: String, packageId: String = owner, hook: String = "garden"): String {
        val payload = JSONObject().put("action", action).put("chatId", "spring")
        if (action == "toggle") payload.put("toggleId", "water")
        return JSONObject().put("event", OxOperitInputMenu.EVENT).put("eventName", OxOperitInputMenu.EVENT)
            .put("toolPkgId", packageId).put("pluginId", "garden").put("hookId", hook).put("eventPayload", payload).toString()
    }

    @Test fun bindsEntryOwnerAndUnambiguousSettingsToTheOpenedArchive() {
        archive(files) { zip ->
            fun verify(action: Int, args: String, source: String = main, environment: String = "{}") =
                OxOperitMenuPackage.verify(zip, entry, source, action, args, JSONObject(environment))
            verify(OxOperitInputMenu.DISCOVER, "{}")
            verify(OxOperitInputMenu.CREATE, event("create"), environment = """{"root":"1","water":""}""")
            verify(OxOperitInputMenu.TOGGLE, event("toggle"), environment = """{"water":"2"}""")
            assertThrows(IllegalArgumentException::class.java) { verify(OxOperitInputMenu.CREATE, event("create", "other")) }
            assertThrows(IllegalArgumentException::class.java) { verify(OxOperitInputMenu.CREATE, event("create"), "exports.registerToolPkg = () => true;") }
            assertThrows(IllegalArgumentException::class.java) { verify(OxOperitInputMenu.CREATE, event("create", hook = "other")) }
            assertThrows(IllegalArgumentException::class.java) { verify(OxOperitInputMenu.TOGGLE, event("create")) }
            assertThrows(IllegalArgumentException::class.java) { verify(OxOperitInputMenu.DISCOVER, event("toggle")) }
            for (name in listOf("other", "shared")) {
                assertThrows(IllegalArgumentException::class.java) {
                    verify(OxOperitInputMenu.TOGGLE, event("toggle"), environment = JSONObject().put(name, "").toString())
                }
            }
        }
    }

    @Test fun checksOutputLimitsInUtf8AndReturnsOnlyDeclaredStrings() {
        val environment = JSONObject().put("water", "")
        val result = OxOperitInputMenu.result(OxOperitInputMenu.TOGGLE, """{"water":"少量"}""", environment)
        assertEquals("少量", JSONObject(result).getJSONObject("writes").getString("water"))
        for (bad in listOf(JSONObject().put("water", "水".repeat(2731)), JSONObject().put("rain", "2"), JSONObject().put("water", 3))) {
            assertThrows(IllegalArgumentException::class.java) { OxOperitInputMenu.result(OxOperitInputMenu.TOGGLE, bad.toString(), environment) }
        }
        assertThrows(IllegalArgumentException::class.java) {
            OxOperitInputMenu.result(OxOperitInputMenu.CREATE, List(129) { "{}" }.joinToString(",", "[", "]"), environment)
        }
    }

    @Test fun acceptsOnlyTheOriginalThinkingGuidanceBooleanSetting() {
        val upstream = System.getenv("OX_TEST_OPERIT_GUIDANCE_TOOLPKG")?.let(::File)
        assumeTrue(upstream?.isFile == true)
        val owner = "com.operit.thinking_guidance"
        val entry = "dist/main.js"
        val setting = "OPERIT_THINKING_GUIDANCE_ENABLED"
        val hook = "thinking_guidance_menu"
        val args = JSONObject(event("toggle", owner, hook)).put("pluginId", hook).apply {
            getJSONObject("eventPayload").put("toggleId", "thinking_guidance")
        }.toString()
        val original = ZipFile(requireNotNull(upstream)).use { zip ->
            fun read(name: String) = zip.getInputStream(zip.getEntry(name)).bufferedReader(Charsets.UTF_8).use { it.readText() }
            mapOf("manifest.json" to read("manifest.json"), entry to read(entry))
        }
        fun verify(zip: ZipFile, source: String, environment: JSONObject) =
            OxOperitMenuPackage.verify(zip, entry, source, OxOperitInputMenu.TOGGLE, args, environment)

        archive(original) { zip ->
            val source = original.getValue(entry)
            for (state in listOf("true", "false")) verify(zip, source, JSONObject().put(setting, state))
            for (environment in listOf(
                JSONObject().put(setting, true),
                JSONObject().put(setting, "on"),
                JSONObject().put(setting, "true").put("other", "true"),
            )) {
                assertThrows(IllegalArgumentException::class.java) { verify(zip, source, environment) }
            }
        }
        val modified = original + (entry to original.getValue(entry) + "\n")
        archive(modified) { zip ->
            assertThrows(IllegalArgumentException::class.java) {
                verify(zip, modified.getValue(entry), JSONObject().put(setting, "true"))
            }
        }
    }
}
