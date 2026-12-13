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
        buildJsonObject { put("schritte", "kein Array"); put("personen", 5); put("mandat", "x"); put("posten", true) },
        JsonArray(listOf(buildJsonObject { put("id", 1); put("betrag_cent", "viel"); put("posten", "nichts") })),
    )

    @Test
    fun `ich - Eltern, Theke, gesperrt`() {
        val eltern = IchLogik.ichLesen(beispiel("ich-eltern"))
        assertTrue(eltern.zugang)
        assertEquals("Eva", eltern.person?.vorname)
        assertEquals(listOf("selbst", "vertretung", "vertretung"), eltern.personen.map { it.art })
        assertTrue(IchLogik.zeigtUmschalter(eltern))

        val theke = IchLogik.ichLesen(beispiel("ich-theke"))
        assertTrue(theke.theke)
        assertNull(theke.person)
        assertFalse(IchLogik.zeigtUmschalter(theke))

        val gesperrt = IchLogik.ichLesen(beispiel("ich-gesperrt"))
        assertFalse(gesperrt.zugang)
        assertEquals("gesperrt", gesperrt.grund)

        val vorstand = IchLogik.ichLesen(beispiel("ich-vorstand"))
        assertTrue(vorstand.volleRechte)
        assertTrue(vorstand.platzRechte)
        IchLogik.ichLesen(beispiel("ich-zahler"))
    }

    @Test
    fun `mein_onboarding und mandat_vorschau`() {
        for (name in listOf("mein_onboarding", "mein_onboarding-offen", "mein_onboarding-eltern", "mein_onboarding-kind")) {
            val o = Onboarding.meinOnboardingLesen(beispiel(name))
            assertTrue(o.personId.isNotEmpty(), name)
            assertEquals("passwort", o.schritte.first().schluessel, name)
            assertTrue(o.schritte.all { it.titel != it.schluessel }, name)
        }
        // Teil 24, Y-d: das Onboarding eines Kindes (Kai, ueber Eva) kennt keinen Schritt mandat.
        val kind = Onboarding.meinOnboardingLesen(beispiel("mein_onboarding-kind"))
        assertEquals("00000000-0000-4000-a000-000000000008", kind.personId)
        assertTrue(kind.minderjaehrig)
        assertEquals(
            listOf("passwort", "stammdaten", "rechtliches", "notfallkontakt", "einwilligungen", "tennis", "einstellungen"),
            kind.schritte.map { it.schluessel },
        )
        assertEquals(listOf("Eva", "Ida", "Kai", "Lina"), kind.personen.map { it.vorname })
        assertEquals(3, Onboarding.meinOnboardingLesen(beispiel("mein_onboarding-eltern")).personen.size)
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
        // Teil 21 (S2): zugang_pausiert_am steht in beiden Beispielen, dort null.
        assertNull(p.zugangPausiertAm)
        assertNull(Profil.meinProfilLesen(beispiel("mein_profil-ohne")).zugangPausiertAm)
    }

    /** N-a (Teil 22): der Stand des Schalters "Zugang pausieren". */
    @Test
    fun `mein_profil - zugang_pausiert_am`() {
        val pausiert = Profil.meinProfilLesen(buildJsonObject { put("vorname", "Kai"); put("zugang_pausiert_am", "2026-12-10T09:00:00+00:00") })
        assertEquals("2026-12-10T09:00:00+00:00", pausiert.zugangPausiertAm)
        // Ein Wert, der kein Text ist, zaehlt als nicht pausiert und wirft nicht.
        assertNull(Profil.meinProfilLesen(buildJsonObject { put("zugang_pausiert_am", 5) }).zugangPausiertAm)
        assertNull(Profil.meinProfilLesen(buildJsonObject { put("zugang_pausiert_am", true) }).zugangPausiertAm)
    }

    /** N-c (Teil 22): mein_beitrag.zahler aus den drei Beispielen (Teil 21, S7). */
    @Test
    fun `mein_beitrag - zahler`() {
        val anna = Abrechnung.meinBeitragLesen(beispiel("mein_beitrag")).zahler
        assertEquals(BeitragsZahler("00000000-0000-4000-a000-000000000004", "Anna", "Aufschlag", selbst = true, hatMandat = true), anna)
        val kai = Abrechnung.meinBeitragLesen(beispiel("mein_beitrag-kind"))
        assertEquals("Kinder und Jugendliche", kai.beitragsart?.name)
        assertEquals(
            BeitragsZahler("00000000-0000-4000-a000-000000000007", "Eva", "Elternteil", selbst = false, hatMandat = true),
            kai.zahler,
        )
        assertEquals(true, Abrechnung.meinBeitragLesen(beispiel("mein_beitrag-ohne")).zahler?.selbst)
        // Ohne Zahler und mit kaputtem Zahler: null bzw. Vorgaben, nie ein Wurf.
        assertNull(Abrechnung.meinBeitragLesen(buildJsonObject { put("person_id", "p") }).zahler)
        assertNull(Abrechnung.meinBeitragLesen(buildJsonObject { put("zahler", "Eva") }).zahler)
        val schief = Abrechnung.meinBeitragLesen(
            buildJsonObject {
                put("zahler", buildJsonObject { put("vorname", 3); put("selbst", "ja"); put("hat_mandat", "true") })
            },
        ).zahler
        assertEquals(BeitragsZahler("", "", "", selbst = false, hatMandat = false), schief)
    }

    @Test
    fun `Abrechnung - Mandat, Beitrag, Forderungen, Lastschriften`() {
        val m = Abrechnung.meinMandatLesen(beispiel("mein_mandat"))
        assertEquals("aktiv", m.mandat?.stand)
        assertEquals("0007", m.mandat?.ibanEnde)
        assertEquals(listOf("Kai", "Lina"), m.zahltFuer.map { it.vorname })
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
        assertEquals("2026-12-23", f.first().einzugstag)
        val kurz = Abrechnung.abrechnungKurz(false, f, 0) as AbrechnungKurz.Stand
        assertEquals(f.filter { Abrechnung.istOffeneForderung(it.stand) }.size, kurz.posten)
        Abrechnung.meineForderungenLesen(beispiel("meine_forderungen"))

        val l = Abrechnung.meineLastschriftenLesen(beispiel("meine_lastschriften"))
        assertEquals(2850, l.first().betragCent)
        assertEquals(2, l.first().posten.size)
        Abrechnung.meineLastschriftenLesen(beispiel("meine_lastschriften-eltern"))
    }

    @Test
    fun `Abrechnung - Kurzstand und Gruppen`() {
        assertEquals(AbrechnungKurz.Fehler, Abrechnung.abrechnungKurz(true, emptyList(), 500))
        assertEquals(AbrechnungKurz.Stand(1, 500, 0), Abrechnung.abrechnungKurz(false, emptyList(), 500))
        assertNull(Abrechnung.ruecklastschriftText(0))
        assertTrue(Abrechnung.ruecklastschriftText(2)!!.startsWith("2 Lastschriften kamen zurück"))
        val f = Abrechnung.meineForderungenLesen(beispiel("meine_forderungen"))
        val gruppen = Abrechnung.forderungenNachPerson(f)
        assertEquals(f.size, gruppen.sumOf { it.forderungen.size })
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
