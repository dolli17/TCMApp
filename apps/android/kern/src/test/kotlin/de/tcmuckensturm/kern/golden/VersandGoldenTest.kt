package de.tcmuckensturm.kern.golden

import de.tcmuckensturm.kern.Benachrichtigungen
import de.tcmuckensturm.kern.Leser
import de.tcmuckensturm.kern.PushPosten
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import org.junit.jupiter.api.TestFactory

/**
 * Nachrichten und Push (versand.ts) gegen jeden Fall der Golden Files: Symbol,
 * Ziel, Titel mit betroffener Person und die Push-Meldung.
 */
class VersandGoldenTest {
    private fun JsonObject.n(): JsonObject = getValue("n").jsonObject

    @TestFactory
    fun notificationSymbol() = Golden.pruefen("notificationSymbol") { input ->
        val n = input.n()
        JsonPrimitive(Benachrichtigungen.notificationSymbol(n.text("art")!!, n.text("gruppe")).wert)
    }

    @TestFactory
    fun notificationZiel() = Golden.pruefen("notificationZiel") { input ->
        Benachrichtigungen.notificationZiel(input.n().text("veranstaltung_id"))?.let {
            buildJsonObject {
                put("web", it.web)
                put("app", it.app)
            }
        }
    }

    @TestFactory
    fun benachrichtigungTitel() = Golden.pruefen("benachrichtigungTitel") { input ->
        val n = input.n()
        JsonPrimitive(Benachrichtigungen.benachrichtigungTitel(n.text("titel")!!, n.text("betrifft_name"), n.text("betrifft_vorname")))
    }

    @TestFactory
    fun pushMeldung() = Golden.pruefen("pushMeldung") { input ->
        val items = input.getValue("items").jsonArray.map {
            val o = it.jsonObject
            PushPosten(
                art = Leser.text(o["art"]),
                gruppe = Leser.text(o["gruppe"]),
                titel = Leser.text(o["titel"]),
                text = Leser.text(o["text"]),
                betrifftName = Leser.textOderNull(o["betrifft_name"]),
                betrifftVorname = Leser.textOderNull(o["betrifft_vorname"]),
                veranstaltungId = Leser.textOderNull(o["veranstaltung_id"]),
                belegungId = Leser.textOderNull(o["belegung_id"]),
            )
        }
        val m = Benachrichtigungen.pushMeldung(items)
        buildJsonObject {
            put("titel", m.titel)
            put("text", m.text)
            put("ziel", m.ziel)
        }
    }
}
