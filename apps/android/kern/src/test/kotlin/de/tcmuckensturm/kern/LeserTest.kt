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
        for (name in listOf("mein_onboarding", "mein_onboarding-offen", "mein_onboarding-eltern", "mein_onboarding-kind")) {
            val o = Onboarding.meinOnboardingLesen(beispiel(name))
            assertTrue(o.personId.isNotEmpty(), name)
            assertEquals("passwort", o.schritte.first().schluessel, name)
            assertTrue(o.schritte.all { it.titel != it.schluessel }, name)
        }
        // TCM-129: Jede Person zahlt selbst; auch das Onboarding eines Kindes (Kai) hat den Schritt mandat.
        val kind = Onboarding.meinOnboardingLesen(beispiel("mein_onboarding-kind"))
        assertEquals("00000000-0000-4000-a000-000000000008", kind.personId)
        assertTrue(kind.minderjaehrig)
        assertEquals(
            listOf("passwort", "stammdaten", "rechtliches", "notfallkontakt", "mandat", "einwilligungen", "tennis", "einstellungen"),
            kind.schritte.map { it.schluessel },
        )
        // Fuer ein Kind schlaegt die Datenbank keinen Kontoinhaber vor.
        assertNull(kind.mandatVorschau?.inhaber)
        assertNull(Onboarding.mandatVorschauLesen(beispiel("mandat_vorschau-kind")).inhaber)
        val v = Onboarding.mandatVorschauLesen(beispiel("mandat_vorschau"))
        assertTrue(v.moeglich)
        assertEquals("Clara Cross", v.inhaber)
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

    /** Jede Person zahlt selbst (TCM-129): auch der Beitrag eines Kindes ist sein eigener. */
    @Test
    fun `mein_beitrag - Kind`() {
        val kai = Abrechnung.meinBeitragLesen(beispiel("mein_beitrag-kind"))
        assertEquals("00000000-0000-4000-a000-000000000008", kai.personId)
        assertEquals("Kinder und Jugendliche", kai.beitragsart?.name)
        assertEquals(9000, kai.beitragsart?.betragCent)
    }

    @Test
    fun `Abrechnung - Mandat, Beitrag, Forderungen, Lastschriften`() {
        val m = Abrechnung.meinMandatLesen(beispiel("mein_mandat"))
        assertEquals("aktiv", m.mandat?.stand)
        assertEquals("0007", m.mandat?.ibanEnde)
        assertEquals("Eva Elternteil", m.mandat?.inhaber)
        assertTrue(m.brauchtMandat)
        assertNull(Abrechnung.meinMandatLesen(beispiel("mein_mandat-ohne")).mandat)

        val b = Abrechnung.meinBeitragLesen(beispiel("mein_beitrag"))
        assertEquals("Erwachsener Paare", b.beitragsart?.name)
        assertEquals(15000, b.beitragsart?.betragCent)
        assertEquals(100.0, b.beitragsart?.anteilProzent)
        assertEquals("Clara Cross", b.partner)
        Abrechnung.meinBeitragLesen(beispiel("mein_beitrag-ohne"))

        val f = Abrechnung.meineForderungenLesen(beispiel("meine_forderungen-bernd"))
        assertTrue(f.isNotEmpty())
        assertEquals(350, f.first().betragCent)
        assertEquals("2027-01-04", f.first().einzugstag)
        val kurz = Abrechnung.abrechnungKurz(false, f, 0) as AbrechnungKurz.Stand
        assertEquals(f.filter { Abrechnung.istOffeneForderung(it.stand) }.size, kurz.posten)
        Abrechnung.meineForderungenLesen(beispiel("meine_forderungen"))

        val l = Abrechnung.meineLastschriftenLesen(beispiel("meine_lastschriften"))
        assertEquals(2850, l.first().betragCent)
        assertEquals(2, l.first().posten.size)
        val kind = Abrechnung.meineLastschriftenLesen(beispiel("meine_lastschriften-kind"))
        assertEquals(listOf(LastschriftPosten("Trainingsgruppe Herbst", 6000)), kind.first().posten)
    }

    @Test
    fun `Abrechnung - Kurzstand`() {
        assertEquals(AbrechnungKurz.Fehler, Abrechnung.abrechnungKurz(true, emptyList(), 500))
        assertEquals(AbrechnungKurz.Stand(1, 500, 0), Abrechnung.abrechnungKurz(false, emptyList(), 500))
        assertNull(Abrechnung.ruecklastschriftText(0))
        assertTrue(Abrechnung.ruecklastschriftText(2)!!.startsWith("2 Lastschriften kamen zurück"))
    }

    @Test
    fun `kaputte Eingaben werfen nie`() {
        for (k in kaputt) {
            IchLogik.ichLesen(k)
            Onboarding.meinOnboardingLesen(k)
            Onboarding.mandatVorschauLesen(k)
            Profil.meinProfilLesen(k)
            Abrechnung.meinMandatLesen(k)
            Abrechnung.meinBeitragLesen(k)
            Abrechnung.meineForderungenLesen(k)
            Abrechnung.meineLastschriftenLesen(k)
        }
        assertEquals(Ich(), IchLogik.ichLesen(JsonPrimitive("x")))
        assertEquals(MeinOnboarding(), Onboarding.meinOnboardingLesen(null))
        assertEquals(emptyList<ForderungZeile>(), Abrechnung.meineForderungenLesen(JsonPrimitive(1)))
    }
}
