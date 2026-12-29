package com.psmultitools.core.io

import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Reads JSON as consoles and servers send it: comments, commas at the end and numbers such as 0x80990015 without quotes are fine. */
object JsonText {
    @OptIn(ExperimentalSerializationApi::class)
    private val tolerant = Json {
        isLenient = true
        ignoreUnknownKeys = true
        allowTrailingComma = true
        allowComments = true
    }

    /** Fails with a [SerializationException] for damaged JSON. */
    fun parse(text: String): JsonElement = tolerant.parseToJsonElement(text.trim('\uFEFF', '\u0000', ' ', '\r', '\n', '\t'))

    /** The object of a text, or null when the text is no JSON object. */
    fun objectOf(text: String): JsonObject? = try {
        parse(text) as? JsonObject
    } catch (_: SerializationException) {
        null
    }

    /** Text with quotes and escapes for a JSON value. */
    fun quote(text: String): String = JsonPrimitive(text).toString()
}

/** The text of a value, null for a missing value, null, objects and lists. */
fun JsonElement?.asText(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content

/** A whole number, written as number or text, decimal or with 0x in front. */
fun JsonElement?.asLong(): Long? {
    val text = asText()?.trim() ?: return null
    return if (text.startsWith("0x", ignoreCase = true)) text.substring(2).toULongOrNull(16)?.toLong() else text.toLongOrNull() ?: text.toDoubleOrNull()?.toLong()
}

fun JsonObject.text(key: String): String = this[key].asText().orEmpty()

fun JsonObject.long(key: String): Long? = this[key].asLong()

fun JsonObject.obj(key: String): JsonObject? = this[key] as? JsonObject

fun JsonObject.list(key: String): JsonArray = this[key] as? JsonArray ?: JsonArray(emptyList())
