package de.tcmuckensturm.kern.golden

import de.tcmuckensturm.kern.Akte
import de.tcmuckensturm.kern.Leser
import de.tcmuckensturm.kern.RechtstextFassung
import de.tcmuckensturm.kern.StaffelZeile
import de.tcmuckensturm.kern.Verwaltung
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.jupiter.api.TestFactory

/**
 * Bereich verwaltung (TCM-134): Schluesselstand, Rechtstexte und Staffel
 * gegen jeden Fall der Golden Files. Die Eingaben gehen durch dieselben Leser
 * wie die Antworten der RPCs (Akte.mitgliedschaftLesen, Verwaltung.rechtstexteLesen).
 */
class VerwaltungGoldenTest {
    @TestFactory
    fun schluesselStand() = Golden.pruefen("schluesselStand") { input ->
        val m = Akte.mitgliedschaftLesen(input.getValue("mitgliedschaft") as JsonObject)
        val s = Verwaltung.schluesselStand(m, input.text("heute")!!)
        buildJsonObject {
            put("text", s.text)
            put("hinweis", s.hinweis)
            put("hinweis_art", s.hinweisArt)
            put("kein_neues_pfand", s.keinNeuesPfand)
            put("folge", s.folge)
            put("aktionen", JsonArray(s.aktionen.map { JsonPrimitive(it.wert) }))
        }
    }

    @TestFactory
    fun pfandHinweisText() = Golden.pruefen("pfandHinweisText") { input ->
        val h = input.getValue("hinweis") as JsonObject
        JsonPrimitive(Verwaltung.pfandHinweisText(h.text("art") ?: "", (h["schluessel"] as JsonPrimitive).content == "true"))
    }

    private fun fassung(f: RechtstextFassung?): JsonElement = if (f == null) {
        JsonNull
    } else {
        buildJsonObject {
            put("id", f.id)
            put("code", f.code)
            put("fassung", f.fassung)
            put("titel", f.titel)
            put("gilt_fuer", f.giltFuer)
            put("aktiv", f.aktiv)
        }
    }

    @TestFactory
    fun rechtstextGruppen() = Golden.pruefen("rechtstextGruppen") { input ->
        val gruppen = Verwaltung.rechtstextGruppen(Verwaltung.rechtstexteLesen(input["zeilen"]))
        JsonArray(
            gruppen.map { g ->
                buildJsonObject {
                    put("code", g.code)
                    put("name", g.name)
                    put("gilt_fuer", g.giltFuer)
                    put("aktiv", fassung(g.aktiv))
                    put("fruehere", JsonArray(g.fruehere.map(::fassung)))
                }
            },
        )
    }

    @TestFactory
    fun zustimmungenText() = Golden.pruefen("zustimmungenText") { input ->
        JsonPrimitive(Verwaltung.zustimmungenText(input.zahl("anzahl")))
    }

    /** Die Zeilen der Eingabe, ohne die Filter von staffelLesen: staffelFehler soll auch Falsches sehen. */
    private fun staffel(input: JsonObject): List<StaffelZeile> = Leser.objektListe(input["staffel"]) {
        StaffelZeile(Leser.ganz(it["monat_von"]), Leser.ganz(it["monat_bis"]), Leser.zahl(it["anteil_prozent"]))
    }

    @TestFactory
    fun staffelText() = Golden.pruefen("staffelText") { input ->
        JsonPrimitive(Verwaltung.staffelText(staffel(input)))
    }

    @TestFactory
    fun staffelFehler() = Golden.pruefen("staffelFehler") { input ->
        Verwaltung.staffelFehler(staffel(input))?.let(::JsonPrimitive)
    }
}
