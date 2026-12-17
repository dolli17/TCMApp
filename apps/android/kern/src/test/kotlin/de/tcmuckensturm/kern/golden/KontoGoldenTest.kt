package de.tcmuckensturm.kern.golden

import de.tcmuckensturm.kern.Abrechnung
import de.tcmuckensturm.kern.Arbeitsdienst
import de.tcmuckensturm.kern.ArbeitsdienstStand
import de.tcmuckensturm.kern.Forderungen
import de.tcmuckensturm.kern.IchLogik
import de.tcmuckensturm.kern.Leser
import de.tcmuckensturm.kern.Mandatregeln
import de.tcmuckensturm.kern.Merkmaltexte
import de.tcmuckensturm.kern.Onboarding
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.TestFactory

/**
 * Forderungsarten, Merkmaltexte, Umschalter, Onboarding-Schritte und
 * Arbeitsdienst des Kontos gegen jeden Fall der Golden Files.
 * formatCents und sumOpenDrinks, die das Konto auch nimmt, prueft StartseiteGoldenTest.
 */
class KontoGoldenTest {
    @TestFactory
    fun chargeKindLabel() = Golden.pruefen("CHARGE_KIND_LABEL") { input ->
        Forderungen.chargeKindLabel(input.text("kind")!!)?.let(::JsonPrimitive)
    }

    @Test
    fun `Forderungsarten in der Reihenfolge von CHARGE_KINDS`() {
        val kinds = Golden.faelle("CHARGE_KIND_LABEL").map { it.input.text("kind") }
        assertEquals(kinds, Forderungen.arten.map { it.first })
    }

    /**
     * Teil 24, Y-b: die Zeile "SEPA-Lastschrift" der eigenen Abrechnung. Haelt
     * zugleich die Tabelle der Mandatsstaende (Abrechnung.mandatsstand) fest.
     * Gelesen wie die Antwort von mein_mandat, mit den Spalten, die die Zeile nicht braucht.
     */
    @TestFactory
    fun mandatZeile() = Golden.pruefen("mandatZeile") { input ->
        val m = input["mandat"] as? JsonObject
        val antwort = buildJsonObject {
            put(
                "mandat",
                if (m == null) JsonNull else JsonObject(m + mapOf("id" to JsonPrimitive("m1"), "referenz" to JsonPrimitive("R-1"), "erteilt_am" to JsonPrimitive("2024-03-01"))),
            )
        }
        JsonPrimitive(Abrechnung.mandatZeile(Abrechnung.meinMandatLesen(antwort).mandat))
    }

    /** Das Mandat im Konto (TCM-123): rote Karte, Knopf und Hinweise, gelesen wie die Antworten der RPCs. */
    @TestFactory
    fun mandatHinweis() = Golden.pruefen("mandatHinweis") { input ->
        val ich = input.getValue("ich") as JsonObject
        val m = input["mandat"] as? JsonObject
        val mandat = m?.let {
            val stand = it.text("stand")
            Abrechnung.meinMandatLesen(
                buildJsonObject {
                    put("braucht_mandat", it.getValue("braucht_mandat"))
                    put("mandat", if (stand == null) JsonNull else buildJsonObject { put("stand", stand) })
                },
            )
        }
        val hinweis = Mandatregeln.mandatHinweis(
            ichId = ich.text("id")!!,
            minderjaehrig = Leser.wahr(ich["minderjaehrig"]),
            andere = Leser.wahr(input["andere"]),
            mandat = mandat,
            zahler = zahler(input),
            staende = Leser.objektListe(input["forderungen"]) { Leser.text(it["stand"]) },
            getraenkeLaufendCents = Leser.ganz(input["getraenkeLaufendCents"]),
        )
        hinweis?.let { buildJsonObject { put("text", it.text); put("knopf", it.knopf) } }
    }

    private fun zahler(input: JsonObject) =
        Abrechnung.meinBeitragLesen(buildJsonObject { put("zahler", input["zahler"] ?: JsonNull) }).zahler

    @TestFactory
    fun mandatAktion() = Golden.pruefen("mandatAktion") { input ->
        val vorschau = (input["vorschau"] as? JsonObject)?.let(Onboarding::mandatVorschauLesen)
        val a = Mandatregeln.mandatAktion(input.text("stand"), vorschau)
        buildJsonObject { put("knopf", a.knopf); put("text", a.text) }
    }

    @TestFactory
    fun laufendeEinzuegeText() = Golden.pruefen("laufendeEinzuegeText") { input ->
        Mandatregeln.laufendeEinzuegeText(Abrechnung.meinMandatLesen(input["mein_mandat"]), Leser.wahr(input["vorWechsel"]))
            ?.let(::JsonPrimitive)
    }

    @TestFactory
    fun zahlerWechselText() = Golden.pruefen("zahlerWechselText") { input ->
        Mandatregeln.zahlerWechselText(zahler(input))?.let(::JsonPrimitive)
    }

    @TestFactory
    fun merkmalBeschreibung() = Golden.pruefen("merkmalBeschreibung") { input ->
        val sicht = requireNotNull(Merkmaltexte.Sicht.aus(input.text("sicht")!!))
        JsonPrimitive(Merkmaltexte.merkmalBeschreibung(input.text("code")!!, input.text("beschreibung"), sicht))
    }

    private fun kopf(k: Map<String, String>) = JsonObject(k.mapValues { JsonPrimitive(it.value) })

    @TestFactory
    fun umschalter() = Golden.pruefen("umschalter") { input ->
        val ich = IchLogik.ichLesen(input["ich"])
        val id = input.text("personId")
        val handelbar = IchLogik.handelbarePersonen(ich)
        buildJsonObject {
            put("handelbarePersonen", JsonArray(handelbar.map { JsonPrimitive(it.id) }))
            put("gewaehltePerson", IchLogik.gewaehltePerson(ich, id)?.id?.let(::JsonPrimitive) ?: JsonNull)
            put("handelnKopf", kopf(IchLogik.handelnKopf(ich, id)))
            put("umschalterText", JsonArray(handelbar.map { JsonPrimitive(IchLogik.umschalterText(ich, it)) }))
            put("abrechnungsPersonen", JsonArray(IchLogik.abrechnungsPersonen(ich).map { JsonPrimitive(it.id) }))
            put("abrechnungKopf", kopf(IchLogik.abrechnungKopf(ich, id)))
        }
    }

    /** Buchen fuer, ohne Umschalter: packages/core/golden/buchenFuer.json. */
    @TestFactory
    fun buchenFuer() = Golden.pruefen("buchenFuer") { input ->
        val ich = IchLogik.ichLesen(input["ich"])
        val id = input.text("personId")
        val bucher = input.text("bucherId")
        val spieler = (input["spielerIds"] as? JsonArray)?.map { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content }
        val buchbar = IchLogik.buchbarePersonen(ich)
        val bezug = IchLogik.kreisBezug(ich, bucher, spieler)
        val sicht = IchLogik.kreisSicht(ich, bucher, spieler)
        buildJsonObject {
            put("buchbarePersonen", JsonArray(buchbar.map { JsonPrimitive(it.id) }))
            put("vorbelegtePerson", IchLogik.vorbelegtePerson(ich)?.id?.let(::JsonPrimitive) ?: JsonNull)
            put("kopfFuer", IchLogik.kopfFuer(ich, id)?.let(::kopf) ?: JsonNull)
            put("fuerText", JsonArray(buchbar.map { JsonPrimitive(IchLogik.fuerText(ich, it)) }))
            put(
                "kreisBezug",
                bezug?.let {
                    buildJsonObject {
                        put("personId", it.personId)
                        put("vorname", it.vorname)
                        put("rolle", it.rolle)
                    }
                } ?: JsonNull,
            )
            put(
                "kreisSicht",
                buildJsonObject {
                    put("istEigene", sicht.istEigene)
                    put("binDabei", sicht.binDabei)
                    put(
                        "fuer",
                        sicht.fuer?.let {
                            buildJsonObject {
                                put("personId", it.personId)
                                put("vorname", it.vorname)
                            }
                        } ?: JsonNull,
                    )
                },
            )
        }
    }

    @TestFactory
    fun onboardingSchritte() = Golden.pruefen("onboardingSchritte") { input ->
        val o = Onboarding.meinOnboardingLesen(input["onboarding"])
        JsonArray(
            o.schritte.map {
                buildJsonObject {
                    put("schluessel", it.schluessel)
                    put("pflicht", it.pflicht)
                    put("erledigt", it.erledigt)
                    put("titel", it.titel)
                }
            },
        )
    }

    @TestFactory
    fun arbeitsdienstText() = Golden.pruefen("arbeitsdienstText") { input ->
        val z = input.getValue("zeile") as JsonObject
        val t = Arbeitsdienst.arbeitsdienstText(
            ArbeitsdienstStand(
                jahr = Leser.ganz(z["jahr"]),
                soll = Leser.zahl(z["soll"]),
                ist = Leser.zahl(z["ist"]),
                fehlend = Leser.zahl(z["fehlend"]),
                betragCent = Leser.ganz(z["betrag_cent"]),
                abgerechnet = Leser.wahr(z["abgerechnet"]),
            ),
        )
        buildJsonObject {
            put("fall", t.fall.wert)
            put("kurz", t.kurz)
            put("satz", t.satz)
        }
    }
}
