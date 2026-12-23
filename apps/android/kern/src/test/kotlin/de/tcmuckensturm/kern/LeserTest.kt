package de.tcmuckensturm.kern

import java.io.File
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

/**
 * Die Leser der jsonb-Antworten gegen echte Antworten des lokalen Stacks
 * (packages/core/src/beispiele, wie readers.test.ts) und gegen kaputte
 * Eingaben: ein Leser wirft nie.
 */
class LeserTest {
    private val ordner = File(requireNotNull(System.getProperty("tcm.beispiele")) { "tcm.beispiele fehlt (kern/build.gradle.kts)" })

    private fun beispiel(name: String): JsonElement = Leser.parse(File(ordner, "$name.json").readText())

    /** Was ein Leser alles bekommen kann, wenn die Antwort nicht stimmt. */
    private val kaputt: List<JsonElement?> = listOf(
        null, JsonNull, JsonPrimitive(3), JsonPrimitive("text"), JsonArray(listOf(JsonPrimitive(1))),
        buildJsonObject { put("schritte", "kein Array"); put("mandat", "x"); put("posten", true) },
        JsonArray(listOf(buildJsonObject { put("id", 1); put("betrag_cent", "viel"); put("posten", "nichts") })),
    )

    @Test
    fun `ich - Eltern, Theke, gesperrt`() {
        val eltern = IchLogik.ichLesen(beispiel("ich-eltern"))
        assertTrue(eltern.zugang)
        assertEquals("Eva", eltern.person?.vorname)

        val theke = IchLogik.ichLesen(beispiel("ich-theke"))
        assertTrue(theke.theke)
        assertNull(theke.person)

        val gesperrt = IchLogik.ichLesen(beispiel("ich-gesperrt"))
        assertFalse(gesperrt.zugang)
        assertEquals("gesperrt", gesperrt.grund)

        val vorstand = IchLogik.ichLesen(beispiel("ich-vorstand"))
        assertTrue(vorstand.volleRechte)
        assertTrue(vorstand.platzRechte)
        IchLogik.ichLesen(beispiel("ich-platzwart"))
    }

    @Test
    fun `mein_onboarding und mandat_vorschau`() {
        for (name in listOf("mein_onboarding", "mein_onboarding-offen", "mein_onboarding-eltern")) {
            val o = Onboarding.meinOnboardingLesen(beispiel(name))
            assertTrue(o.personId.isNotEmpty(), name)
            assertEquals("passwort", o.schritte.first().schluessel, name)
            assertTrue(o.schritte.all { it.titel != it.schluessel }, name)
        }
        // Notfallkontakt fuer alle freiwillig, das Mandat Pflicht (Nora, Onboarding offen).
        val offen = Onboarding.meinOnboardingLesen(beispiel("mein_onboarding-offen"))
        assertTrue(offen.schritte.none { it.schluessel == "notfallkontakt" && it.pflicht })
        assertTrue(offen.schritte.any { it.schluessel == "mandat" && it.pflicht })
        val v = Onboarding.mandatVorschauLesen(beispiel("mandat_vorschau"))
        assertTrue(v.moeglich)
        assertTrue(v.mandatstext!!.startsWith("SEPA-Lastschriftmandat"))
    }

    @Test
    fun `mein_profil`() {
        val p = Profil.meinProfilLesen(beispiel("mein_profil"))
        assertEquals("Anna", p.vorname)
        assertEquals("Aufschlag", p.nachname)
        assertEquals("weiblich", p.geschlecht)
        assertEquals("77777", p.plz)
        assertTrue(p.mitglied)
        assertEquals("2015-04-01", p.mitgliedschaft?.beginn)
        assertEquals(Kuendigung.StandArt.LAEUFT, Kuendigung.stand(p.mitgliedschaft, "2026-12-10")?.stand)
        Profil.meinProfilLesen(beispiel("mein_profil-ohne"))
    }

    @Test
    fun `Abrechnung - Mandat und Forderungen`() {
        val m = Abrechnung.meinMandatLesen(beispiel("mein_mandat"))
        assertEquals("aktiv", m.mandat?.stand)
        assertEquals("0007", m.mandat?.ibanEnde)
        assertEquals("Eva Elternteil", m.mandat?.inhaber)
        assertNull(Abrechnung.meinMandatLesen(beispiel("mein_mandat-ohne")).mandat)

        val f = Abrechnung.meineForderungenLesen(beispiel("meine_forderungen-bernd"))
        assertTrue(f.isNotEmpty())
        assertEquals(350, f.first().betragCent)
        assertEquals("2027-01-04", f.first().einzugstag)
        val kurz = Abrechnung.abrechnungKurz(false, f, 0) as AbrechnungKurz.Stand
        assertEquals(f.filter { Abrechnung.istOffeneForderung(it.stand) }.size, kurz.posten)
    }

    @Test
    fun `Abrechnung - Kurzstand`() {
        assertEquals(AbrechnungKurz.Fehler, Abrechnung.abrechnungKurz(true, emptyList(), 500))
        assertEquals(AbrechnungKurz.Stand(1, 500, 0), Abrechnung.abrechnungKurz(false, emptyList(), 500))
        assertNull(Abrechnung.ruecklastschriftText(0))
        assertTrue(Abrechnung.ruecklastschriftText(2)!!.startsWith("2 Lastschriften kamen zurück"))
    }

    @Test
    fun `Verwaltung - Akte, Finanzen und Forderung (TCM-134)`() {
        val akte = Akte.personAkteLesen(beispiel("person_akte"))
        assertEquals("Kai Elternteil", akte.person.name)
        assertTrue(akte.mitglied)
        assertEquals(5000, akte.pfandCent)
        val m = akte.mitgliedschaften.single()
        assertEquals("7", m.nummer)
        assertFalse(m.schluessel)
        assertNull(m.partner)
        assertNull(m.pfandStand)
        assertEquals("Kein Schlüssel ausgegeben", Verwaltung.schluesselStand(m, "2026-12-22").text)

        val finanzen = Akte.personFinanzenLesen(beispiel("person_finanzen"))
        assertEquals("TCM-2026-00005", finanzen.mandate.single().referenz)
        assertEquals("aktiv", finanzen.mandate.single().stand)
        assertEquals("0005", finanzen.bankverbindungen.single().ibanEnde)
        assertTrue(finanzen.brauchtMandat)

        val f = Akte.forderungAkteLesen(beispiel("forderung_akte"))
        assertEquals("Umlage Platzpflege", f.zeile.bezeichnung)
        assertEquals(2500, f.zeile.betragCent)
        assertEquals("Bernd Block", f.person)
        assertFalse(f.zahlungZuruecknehmbar)
        assertNull(f.ruecknehmbareZahlungId)
        assertEquals(6, f.verlauf.size)
        assertEquals("angelegt", f.verlauf.first().art)
        assertEquals(false, f.verlauf[1].gilt)
        assertEquals(2500, f.verlauf.first { it.art == "zahlung" }.betragCent)
    }

    @Test
    fun `kaputte Eingaben werfen nie`() {
        for (k in kaputt) {
            Akte.personAkteLesen(k)
            Akte.personFinanzenLesen(k)
            Akte.forderungAkteLesen(k)
            Akte.forderungenLesen(k)
            Verwaltung.rechtstexteLesen(k)
            Verwaltung.staffelLesen(k)
            IchLogik.ichLesen(k)
            Onboarding.meinOnboardingLesen(k)
            Onboarding.mandatVorschauLesen(k)
            Profil.meinProfilLesen(k)
            Abrechnung.meinMandatLesen(k)
            Abrechnung.meineForderungenLesen(k)
        }
        assertEquals(Ich(), IchLogik.ichLesen(JsonPrimitive("x")))
        assertEquals(MeinOnboarding(), Onboarding.meinOnboardingLesen(null))
        assertEquals(emptyList<ForderungZeile>(), Abrechnung.meineForderungenLesen(JsonPrimitive(1)))
        assertEquals("", Akte.personAkteLesen(null).person.id)
        // Monate ausserhalb 1 bis 12 und verdrehte Zeilen fallen weg, der Rest ist nach Monat sortiert.
        val staffel = Verwaltung.staffelLesen(
            Leser.parse("""[{"monat_von":10,"monat_bis":12,"anteil_prozent":25},{"monat_von":0,"monat_bis":3},{"monat_von":9,"monat_bis":7},{"monat_von":7,"monat_bis":9,"anteil_prozent":50}]"""),
        )
        assertEquals(listOf(7, 10), staffel.map { it.monatVon })
    }
}
