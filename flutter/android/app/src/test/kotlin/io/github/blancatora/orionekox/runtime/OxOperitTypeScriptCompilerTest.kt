package io.github.blancatora.orionekox.runtime

import android.content.res.AssetManager
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.mockito.Mockito.`when`
import org.mockito.Mockito.mock
import java.io.File

class OxOperitTypeScriptCompilerTest {
    @Test fun acceptsOnlyNormalizedFilesAndBoundedUtf8Source() {
        val atLimit = "🐈".repeat(96 * 1024 / 4)
        assertTrue(OxOperitTypeScriptCompiler.isValidRequest("目录/start.TS", atLimit, false))
        assertFalse(OxOperitTypeScriptCompiler.isValidRequest("start.TS", atLimit + "a", false))
        assertFalse(OxOperitTypeScriptCompiler.isValidRequest("start.ts", "\uD800", false))
        assertTrue(OxOperitTypeScriptCompiler.isValidRequest("empty.js", "", true))
        assertFalse(OxOperitTypeScriptCompiler.isValidRequest("empty.js", "", false))
        assertFalse(OxOperitTypeScriptCompiler.isValidRequest("empty.ts", "", true))
        val stem = "猫".repeat(340)
        assertTrue(OxOperitTypeScriptCompiler.isValidRequest("$stem.ts", "", false))
        assertFalse(OxOperitTypeScriptCompiler.isValidRequest("${stem}xx.ts", "", false))
        for (path in listOf("../start.ts", "/start.ts", "x//start.ts", "x/./start.ts", "x\\start.ts", "C:/start.ts", "types.d.ts")) {
            assertFalse(path, OxOperitTypeScriptCompiler.isValidRequest(path, "", false))
        }
    }

    @Test fun compilesPackagedSourceAsDataAndReportsFileDiagnostics() {
        assumeTrue(System.getProperty("com.dokar.quickjs.library.path") != null)
        val files = File("../../operit_compiler_assets/operit_compiler")
        val assets = mock(AssetManager::class.java)
        for (name in listOf("typescript.min.js", "transpile.js")) {
            `when`(assets.open("operit_compiler/$name")).thenAnswer { files.resolve(name).inputStream() }
        }

        fun compile(fileName: String, source: String, inspectOnly: Boolean = false): JSONObject = runBlocking {
            val request = JSONObject().put("fileName", fileName).put("source", source).put("inspectOnly", inspectOnly)
            JSONObject(OxOperitTypeScriptCompiler.compile(assets, request.toString()))
        }

        val compiled = compile("src/main.TS", "import './value.ts';\nthrow new Error('source text');")
        assertEquals("5.9.3", compiled.getString("version"))
        assertEquals("src/main.TS", compiled.getString("fileName"))
        assertTrue(compiled.getString("output").contains("throw new Error('source text')"))
        assertEquals(0, compiled.getJSONArray("diagnostics").length())
        val dependency = compiled.getJSONArray("imports").getJSONObject(0)
        assertEquals("./value.js", dependency.getString("specifier"))
        assertEquals(1, dependency.getInt("line"))

        val invalid = compile("invalid.ts", "export const n: = 3;")
        assertTrue(invalid.isNull("output"))
        val diagnostic = invalid.getJSONArray("diagnostics").getJSONObject(0)
        assertEquals(1110, diagnostic.getInt("code"))
        assertEquals("invalid.ts", diagnostic.getString("file"))
        assertEquals(1, diagnostic.getInt("line"))
        assertEquals(17, diagnostic.getInt("column"))

        val inspected = compile("main.js", "module.exports = require('./value');", inspectOnly = true)
        assertEquals("module.exports = require('./value');", inspected.getString("output"))
        assertEquals("./value", inspected.getJSONArray("imports").getJSONObject(0).getString("specifier"))
    }
}
