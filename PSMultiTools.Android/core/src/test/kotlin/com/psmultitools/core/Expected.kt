package com.psmultitools.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.zip.GZIPInputStream

/** Values and files that the C# code of the desktop program has created. */
internal object Expected {
    fun bytes(name: String): ByteArray = javaClass.getResourceAsStream("/$name")!!.use { it.readBytes() }

    /** Long texts are packed, so the tests stay small. */
    fun text(name: String): String =
        (javaClass.getResourceAsStream("/$name") ?: GZIPInputStream(javaClass.getResourceAsStream("/$name.gz")!!)).use { String(it.readBytes(), Charsets.UTF_8) }

    fun read(name: String): JsonElement = Json.parseToJsonElement(text(name))
}

internal val JsonElement.items: JsonArray get() = jsonArray

internal val JsonElement.string: String get() = jsonPrimitive.content

internal val JsonElement.int: Int get() = jsonPrimitive.content.toInt()

internal val JsonElement.strings: List<String> get() = jsonArray.map { it.jsonPrimitive.content }

internal fun JsonElement.at(name: String): JsonElement = (this as JsonObject).getValue(name)

internal fun JsonElement.textAt(name: String): String? = jsonObject[name]?.takeIf { it !is JsonNull }?.jsonPrimitive?.content
