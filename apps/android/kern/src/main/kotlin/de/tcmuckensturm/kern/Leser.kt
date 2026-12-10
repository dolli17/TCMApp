/*
 * Lesehilfen fuer Antworten in jsonb
 *
 * Wie packages/core/src/geld-leser.ts: Ein Leser wirft nie. Fehlt ein Feld
 * oder hat es den falschen Typ, gilt die Vorgabe: "" fuer Pflichttext, null
 * fuer Felder, die leer sein koennen, 0, false, leere Liste. Unbekannte Werte
 * eines Enums bleiben als Text stehen. Die Leser selbst liegen beim Thema
 * (Ich.kt, Abrechnung.kt, OnboardingStand.kt, ProfilStand.kt).
 */

package de.tcmuckensturm.kern

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull

object Leser {
    private val json = Json { ignoreUnknownKeys = true }

    /** Text in JSON gelesen; was keins ist, ergibt JsonNull. */
    fun parse(text: String?): JsonElement =
        if (text.isNullOrBlank()) JsonNull else runCatching { json.parseToJsonElement(text) }.getOrDefault(JsonNull)

    fun objekt(wert: JsonElement?): JsonObject = wert as? JsonObject ?: JsonObject(emptyMap())

    fun objektOderNull(wert: JsonElement?): JsonObject? = wert as? JsonObject

    private fun primitiv(wert: JsonElement?): JsonPrimitive? = (wert as? JsonPrimitive)?.takeIf { it !is JsonNull }

    fun text(wert: JsonElement?): String = textOderNull(wert) ?: ""

    fun textOderNull(wert: JsonElement?): String? = primitiv(wert)?.takeIf { it.isString }?.content

    fun zahlOderNull(wert: JsonElement?): Double? =
        primitiv(wert)?.takeIf { !it.isString }?.doubleOrNull?.takeIf { it.isFinite() }

    fun zahl(wert: JsonElement?): Double = zahlOderNull(wert) ?: 0.0

    /** Eine ganze Zahl (Cent, Anzahl); Kommazahlen werden abgeschnitten. */
    fun ganz(wert: JsonElement?): Int = zahl(wert).toInt()

    fun ganzOderNull(wert: JsonElement?): Int? = zahlOderNull(wert)?.toInt()

    fun wahr(wert: JsonElement?): Boolean = primitiv(wert)?.takeIf { !it.isString }?.booleanOrNull == true

    fun wahrOderNull(wert: JsonElement?): Boolean? = primitiv(wert)?.takeIf { !it.isString }?.booleanOrNull

    fun textListe(wert: JsonElement?): List<String> =
        (wert as? JsonArray).orEmpty().mapNotNull { textOderNull(it) }

    fun <T> objektListe(wert: JsonElement?, lesen: (JsonObject) -> T): List<T> =
        (wert as? JsonArray).orEmpty().filterIsInstance<JsonObject>().map(lesen)
}
