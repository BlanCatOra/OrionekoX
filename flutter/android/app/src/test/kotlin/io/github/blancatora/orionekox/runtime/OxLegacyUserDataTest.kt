package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.content.pm.ApplicationInfo
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.FlutterException
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.nio.ByteBuffer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.mockito.ArgumentCaptor
import org.mockito.Mockito.eq
import org.mockito.Mockito.mock
import org.mockito.Mockito.verify
import org.mockito.Mockito.verifyNoInteractions
import org.mockito.Mockito.`when`
import org.xml.sax.SAXException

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

    @Test fun readsDisplayPreferencesWithTheirStoredTypes() {
        val file = preferences().apply {
            writeText(
                """<map>
                      <float name="body_scale" value="0.85" />
                      <boolean name="material_reduce_motion" value="false" />
                      <string name="wallpaper_id">custom</string>
                      <string name="term_secret">must-not-return</string>
                      <string name="ox.provider.api_key">must-not-return</string>
                      <map name="nested"><float name="body_scale" value="1.3" /></map>
                    </map>""".trimIndent(),
            )
        }
        assertEquals(
            mapOf("body_scale" to "0.85", "material_reduce_motion" to "false", "wallpaper_id" to "custom"),
            OxLegacyUserData.readDisplayPreferences(file),
        )

        file.writeText(
            """<map><float name="body_scale" value="NaN" />
                    <string name="body_scale">0.85</string>
                    <string name="material_reduce_motion">true</string>
                    <int name="wallpaper_id" value="1" /></map>""",
        )
        assertEquals(emptyMap<String, String>(), OxLegacyUserData.readDisplayPreferences(file))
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

    @Test fun readsOnlyCommittedHomeLayoutAndTogetherDate() {
        val layout = File(dir.root, "ox_home_cards.xml").apply {
            writeText("<map><string name='layout'>[]</string></map>")
        }
        val entry = """[{"id":"todo","size":"2x1","hidden":false}]"""
        File("${layout.path}.bak").writeText(
            "<map><string name='layout'>$entry</string><string name='other'>private</string></map>",
        )
        val together = File(dir.root, "ox_together.xml").apply {
            writeText("<map><string name='start_date'>2026-10-21</string></map>")
        }
        assertEquals(
            mapOf("layout" to entry, "start_date" to "2026-10-21"),
            OxLegacyUserData.readHomePreferences(layout, together),
        )
        assertEquals("<map><string name='layout'>[]</string></map>", layout.readText())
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

    @Test fun readsGroupKeysWithCanonicalPositiveIdsAndStoredTypes() {
        val file = File(dir.root, "ox_groups.xml").apply {
            writeText(
                """<map>
                      <string name="chat_7">agent-a,agent-b</string>
                      <string name="name_7"> 示例 &amp; 群组 </string>
                      <string name="log_7">[{"content":"&lt;sample&gt;"}]</string>
                      <boolean name="created_7" value="true" />
                      <string name="chat_9223372036854775807" />
                      <boolean name="created_9223372036854775807" value="false" />
                      <string name="chat_0">ignored</string>
                      <string name="chat_-1">ignored</string>
                      <string name="chat_+7">ignored</string>
                      <string name="chat_07">ignored</string>
                      <string name="chat_７">ignored</string>
                      <string name="chat_9223372036854775808">ignored</string>
                      <string name="name_7_extra">ignored</string>
                      <int name="chat_8" value="1" />
                      <boolean name="name_8" value="false" />
                      <int name="log_8" value="1" />
                      <string name="created_8">false</string>
                      <boolean name="created_9" value="TRUE" />
                      <string name="nickname">ignored</string>
                      <map name="nested"><string name="chat_9">ignored</string></map>
                    </map>""".trimIndent(),
            )
        }
        assertEquals(
            mapOf(
                "chat_7" to "agent-a,agent-b",
                "name_7" to " 示例 & 群组 ",
                "log_7" to """[{"content":"<sample>"}]""",
                "created_7" to true,
                "chat_9223372036854775807" to "",
                "created_9223372036854775807" to false,
            ),
            OxLegacyUserData.readGroupPreferences(file),
        )
    }

    @Test fun groupPreferencesUseCommittedBackupWithoutWritingEitherFile() {
        val file = File(dir.root, "ox_groups.xml").apply { writeText("<map><string") }
        val backup = File("${file.path}.bak").apply {
            writeText("<map><string name='chat_7'>agent-a</string></map>")
        }
        val beforeFile = file.readBytes()
        val beforeBackup = backup.readBytes()

        assertEquals(mapOf("chat_7" to "agent-a"), OxLegacyUserData.readGroupPreferences(file))
        assertArrayEquals(beforeFile, file.readBytes())
        assertArrayEquals(beforeBackup, backup.readBytes())
    }

    @Test fun legacyChannelReadsEachPreferenceSetAndReportsReadFailures() {
        val prefsDir = dir.newFolder("shared_prefs")
        val preferences = File(prefsDir, "orioneko_config.xml").apply {
            writeText(
                """<map><string name="nickname">sample</string>
                        <boolean name="material_reduce_motion" value="true" /></map>""",
            )
        }
        val groupFile = File(prefsDir, "ox_groups.xml")
        val context = mock(Context::class.java)
        val appInfo = mock(ApplicationInfo::class.java).apply { dataDir = dir.root.absolutePath }
        `when`(context.applicationInfo).thenReturn(appInfo)
        val messenger = mock(BinaryMessenger::class.java)
        val queue = mock(BinaryMessenger.TaskQueue::class.java)
        `when`(messenger.makeBackgroundTaskQueue()).thenReturn(queue)
        val vault = mock(OxVaultRuntime::class.java)
        OxLegacyUserData.attach(context, messenger, vault)
        val handler = ArgumentCaptor.forClass(BinaryMessenger.BinaryMessageHandler::class.java)
        verify(messenger).setMessageHandler(eq("orionekox/legacy_user_data"), handler.capture(), eq(queue))
        val codec = StandardMethodCodec.INSTANCE

        fun invoke(method: String): Any? {
            val message = codec.encodeMethodCall(MethodCall(method, null)).apply { flip() }
            var envelope: ByteBuffer? = null
            handler.value.onMessage(message) { envelope = it }
            return codec.decodeEnvelope(checkNotNull(envelope).apply { flip() })
        }

        assertEquals(emptyMap<String, Any>(), invoke("readGroupPreferences"))
        groupFile.writeText("<map><string name='chat_7'>agent-a</string><boolean name='created_7' value='true' /></map>")
        assertEquals(mapOf("chat_7" to "agent-a", "created_7" to true), invoke("readGroupPreferences"))

        groupFile.writeText("<!DOCTYPE map><map />")
        val xmlError = assertThrows(FlutterException::class.java) { invoke("readGroupPreferences") }
        assertEquals("LEGACY_GROUP_PREFERENCES_READ_FAILED", xmlError.code)
        assertNull(xmlError.details)
        assertEquals(mapOf("nickname" to "sample"), invoke("readPreferences"))
        assertEquals(mapOf("material_reduce_motion" to "true"), invoke("readDisplayPreferences"))

        preferences.writeText("<!DOCTYPE map><map />")
        val displayError = assertThrows(FlutterException::class.java) { invoke("readDisplayPreferences") }
        assertEquals("LEGACY_DISPLAY_PREFERENCES_READ_FAILED", displayError.code)
        assertNull(displayError.details)

        assertTrue(groupFile.delete())
        assertTrue(groupFile.mkdir())
        val ioError = assertThrows(FlutterException::class.java) { invoke("readGroupPreferences") }
        assertEquals("LEGACY_GROUP_PREFERENCES_READ_FAILED", ioError.code)
        assertNull(ioError.details)

        assertTrue(groupFile.delete())
        groupFile.writeText("<map><string name='chat_7'>agent-b</string></map>")
        assertEquals(mapOf("chat_7" to "agent-b"), invoke("readGroupPreferences"))
        verifyNoInteractions(vault)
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
