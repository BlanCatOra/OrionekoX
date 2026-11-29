package io.github.blancatora.orionekox.runtime

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.xml.sax.SAXException
import java.io.File

class OxLegacyUserDataTest {
    @get:Rule val dir = TemporaryFolder()

    private fun preferences() = File(dir.root, "orioneko_config.xml")

    @Test fun readsOnlyExpectedKeysAndTypes() {
        val file = preferences().apply {
            writeText(
                """<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
                    <map>
                      <string name="ox.provider.id">example</string>
                      <string name="ox.provider.base_url">https://example.invalid/?a=1&amp;b=2</string>
                      <string name="ox.provider.api_key">test-only</string>
                      <string name="ox.provider.model" />
                      <string name="model_label">sample</string>
                      <string name="ox.active_agent_id">agent-example</string>
                      <string name="chat_split_mode">short</string>
                      <string name="nickname"> 测试用户 </string>
                      <string name="avatar_path">oxavatar/avatar.png</string>
                      <string name="reasoning_effort">high</string>
                      <float name="chat_temperature" value="0.35" />
                      <string name="term_secret">must-not-return</string>
                      <string name="ox.provider.api_key.other">must-not-return</string>
                      <map name="nested"><string name="nickname">ignored</string></map>
                    </map>""".trimIndent(),
            )
        }
        assertEquals(
            mapOf(
                "ox.provider.id" to "example",
                "ox.provider.base_url" to "https://example.invalid/?a=1&b=2",
                "ox.provider.api_key" to "test-only",
                "ox.provider.model" to "",
                "model_label" to "sample",
                "ox.active_agent_id" to "agent-example",
                "chat_split_mode" to "short",
                "nickname" to " 测试用户 ",
                "avatar_path" to "oxavatar/avatar.png",
                "reasoning_effort" to "high",
                "chat_temperature" to "0.35",
            ),
            OxLegacyUserData.readPreferences(file),
        )

        file.writeText(
            """<map><int name="ox.provider.id" value="1" />
                    <float name="chat_temperature" value="NaN" />
                    <string name="chat_temperature">0.35</string></map>""",
        )
        assertEquals(emptyMap<String, String>(), OxLegacyUserData.readPreferences(file))
    }

    @Test fun backupTakesPriorityAndBothFilesKeepTheirBytes() {
        val file = preferences().apply { writeText("<map><string name='nickname'>current</string></map>") }
        val backup = File("${file.path}.bak").apply {
            writeText("<map><string name='nickname'>committed</string></map>")
        }
        val beforeFile = file.readBytes()
        val beforeBackup = backup.readBytes()
        repeat(2) {
            assertEquals(mapOf("nickname" to "committed"), OxLegacyUserData.readPreferences(file))
        }
        assertArrayEquals(beforeFile, file.readBytes())
        assertArrayEquals(beforeBackup, backup.readBytes())
    }

    @Test fun malformedBackupFailsWithoutFallingBackToCurrentFile() {
        val file = preferences()
        assertEquals(emptyMap<String, String>(), OxLegacyUserData.readPreferences(file))
        file.writeText("<map><string name='nickname'>current</string></map>")
        val backup = File("${file.path}.bak").apply { writeText("<map><string") }
        assertThrows(SAXException::class.java) { OxLegacyUserData.readPreferences(file) }
        assertEquals("<map><string", backup.readText())
    }

    @Test fun rejectsDocumentTypeBeforeReadingValues() {
        val file = preferences().apply {
            writeText(
                """<!DOCTYPE map [<!ENTITY value 'test'>]>
                    <map><string name="nickname">&value;</string></map>""".trimIndent(),
            )
        }
        assertThrows(SAXException::class.java) { OxLegacyUserData.readPreferences(file) }
    }

    @Test fun workflowPolicyKeepsOnlyPreviouslySupportedTypes() {
        val file = preferences().apply {
            writeText(
                """<map>
                      <boolean name="ox.autowake.enabled" value="true" />
                      <int name="ox.autowake.daily_cap" value="4" />
                      <string name="ox.autowake.sent.example">sample</string>
                      <int name="ox.autowake.unanswered.example" value="1" />
                      <string name="ox.autowake.quiet_start">wrong type</string>
                      <string name="ox.autowake.other">ignored</string>
                      <string name="ox.provider.api_key">test-only</string>
                    </map>""".trimIndent(),
            )
        }
        assertEquals(
            mapOf("enabled" to true, "daily_cap" to 4, "sent.example" to "sample", "unanswered.example" to 1),
            OxLegacyUserData.readWorkflowPolicy(file),
        )
    }
}
