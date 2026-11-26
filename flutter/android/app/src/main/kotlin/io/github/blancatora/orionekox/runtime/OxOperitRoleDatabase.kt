package io.github.blancatora.orionekox.runtime

import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** 读取 Operit2 关系存储 v2 中的角色和绑定标签。 */
internal object OxOperitRoleDatabase {
    private const val MAX_CARDS = 101
    private const val MAX_LINKS = 4096
    private const val INVALID_FORMAT = "无法识别 Operit2 SQLite 角色库结构"
    private const val SIZE_ERROR = "角色卡 JSON 总大小超过 4 MB"

    private val cardFields = listOf(
        "id", "name", "description", "characterSetting", "openingStatement",
        "otherContentChat", "otherContentVoice", "advancedCustomPrompt", "marks",
    )
    private val tagFields = listOf("id", "name", "description", "promptContent", "tagType")

    private data class Card(
        val fields: JSONObject,
        val linkedTags: JSONArray,
        val expectedLinks: Int,
    )

    fun read(file: File, maxJsonBytes: Int): String {
        try {
            val flags = SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS
            return SQLiteDatabase.openDatabase(file.path, null, flags).use { database ->
                readLibrary(database, maxJsonBytes)
            }
        } catch (error: SQLiteException) {
            throw IllegalArgumentException("无法读取 Operit2 SQLite 角色库，请检查文件是否完整", error)
        }
    }

    private fun readLibrary(database: SQLiteDatabase, maxJsonBytes: Int): String {
        val requiredTables = setOf("cards", "cards_attachedTagIds", "tags", "meta")
        val tables = mutableSetOf<String>()
        database.rawQuery(
            "SELECT name, sql FROM sqlite_master WHERE type = 'table' AND name IN (?, ?, ?, ?)",
            requiredTables.toTypedArray(),
        ).use { cursor ->
            while (cursor.moveToNext()) {
                val name = cursor.getString(0)
                if (cursor.getString(1)?.startsWith("CREATE TABLE ", ignoreCase = true) == true) {
                    tables.add(name)
                }
            }
        }
        require(tables == requiredTables) { INVALID_FORMAT }
        fun readInteger(cursor: Cursor, column: Int): Long {
            require(cursor.getType(column) == Cursor.FIELD_TYPE_INTEGER) { INVALID_FORMAT }
            return cursor.getLong(column)
        }
        database.rawQuery("SELECT version, migrationStatus FROM meta WHERE _key = 'state' LIMIT 2", null)
            .use { cursor ->
                require(cursor.count == 1 && cursor.moveToFirst() && readInteger(cursor, 0) == 4L) { INVALID_FORMAT }
                require(cursor.getString(1) != "writing") { "Operit2 角色库正在迁移，请导出迁移完成后的文件" }
            }

        var remaining = maxJsonBytes
        fun readText(cursor: Cursor, column: Int): String {
            require(cursor.getType(column) == Cursor.FIELD_TYPE_STRING) { INVALID_FORMAT }
            val value = cursor.getString(column)
            remaining -= value.toByteArray(Charsets.UTF_8).size
            require(remaining >= 0) { SIZE_ERROR }
            return value
        }

        val cards = linkedMapOf<String, Card>()
        val cardColumns = cardFields.joinToString(", ")
        database.rawQuery(
            "SELECT _key, $cardColumns, isDefault, attachedTagIds__count FROM cards ORDER BY _key LIMIT ${MAX_CARDS + 1}",
            null,
        ).use { cursor ->
            while (cursor.moveToNext()) {
                require(cards.size < MAX_CARDS) { "一次最多导入 100 张角色卡" }
                val id = readText(cursor, 0)
                val fields = JSONObject()
                cardFields.forEachIndexed { index, name -> fields.put(name, readText(cursor, index + 1)) }
                require(id.isNotEmpty() && fields.getString("id") == id && id !in cards) { INVALID_FORMAT }
                val defaultValue = readInteger(cursor, cardFields.size + 1)
                val count = readInteger(cursor, cardFields.size + 2)
                require(defaultValue in 0L..1L && count in 0L..MAX_LINKS.toLong()) { INVALID_FORMAT }
                val linked = JSONArray()
                fields.put("isDefault", defaultValue == 1L).put("attachedTagIds", linked)
                cards[id] = Card(fields, linked, count.toInt())
            }
        }

        database.rawQuery(
            "SELECT _key, _root, _parent, _position, _value FROM cards_attachedTagIds ORDER BY _parent, _position LIMIT ${MAX_LINKS + 1}",
            null,
        ).use { cursor ->
            require(cursor.count <= MAX_LINKS) { "角色关联标签超过导入上限" }
            while (cursor.moveToNext()) {
                val id = readText(cursor, 2)
                val card = cards[id] ?: throw IllegalArgumentException(INVALID_FORMAT)
                val position = readInteger(cursor, 3)
                require(readText(cursor, 1) == id && position == card.linkedTags.length().toLong() &&
                    cursor.getString(0) == "${id.length}:$id:$position") { INVALID_FORMAT }
                card.linkedTags.put(readText(cursor, 4))
            }
        }
        require(cards.values.all { it.linkedTags.length() == it.expectedLinks }) { INVALID_FORMAT }

        val tags = JSONArray()
        val tagColumns = tagFields.joinToString(", ")
        database.rawQuery(
            "SELECT _key, $tagColumns FROM tags WHERE _key IN (SELECT _value FROM cards_attachedTagIds) ORDER BY _key LIMIT ${MAX_LINKS + 1}",
            null,
        ).use { cursor ->
            require(cursor.count <= MAX_LINKS) { "角色关联标签超过导入上限" }
            val seen = mutableSetOf<String>()
            while (cursor.moveToNext()) {
                val id = readText(cursor, 0)
                val fields = JSONObject()
                tagFields.forEachIndexed { index, name -> fields.put(name, readText(cursor, index + 1)) }
                require(id.isNotEmpty() && fields.getString("id") == id && seen.add(id)) { INVALID_FORMAT }
                tags.put(fields)
            }
        }

        val roles = JSONArray()
        cards.values.forEach { roles.put(it.fields) }
        val json = JSONObject().put("characterCards", roles).put("promptTags", tags).toString()
        require(json.toByteArray(Charsets.UTF_8).size <= maxJsonBytes) { SIZE_ERROR }
        return json
    }
}
