package de.tcmuckensturm.app.daten

import de.tcmuckensturm.kern.StaffelZeile
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/** Verwaltung Mitglieder (TCM-134) gegen nachgebaute Antworten: was je RPC gefragt wird. */
class MitgliederdatenServerTest : ServerTest() {
    private val daten by lazy { Mitgliederdaten(client) }

    private val ok = Antwort(200, "null")

    /** PostgREST bekommt ein Objekt; die Reihenfolge der Schluessel zaehlt nicht. */
    private fun j(text: String): JsonElement = Json.parseToJsonElement(text)

    private fun parameter(rpc: String): List<JsonElement> = server.rpcs(rpc).map { j(it.parameter) }

    @Test
    fun hinweiseUndSuche() = runBlocking {
        server.rpc(
            "pfand_hinweise",
            """[{"mitgliedschaft_id":"m1","person_id":"p1","name":"Clara Beispiel","nummer":"1042","art":"zurueckzahlen","betrag_cent":5000,"seit":"2026-12-20","schluessel":true}]""",
        )
        server.rpc("personen_uebersicht", """[{"id":"p1","vorname":"Clara","nachname":"Beispiel","nummer":"1042","stand":"mitglied","email":"x"}]""")
        val h = daten.hinweise().single()
        assertEquals(5000, h.betragCent)
        assertTrue(h.schluessel)
        assertEquals("Clara Beispiel", daten.personen("", auchAusgetretene = true).single().name)
        daten.personen("  Cla ", auchAusgetretene = true)
        daten.personen("Cla", auchAusgetretene = false)
        assertEquals(
            listOf(j("""{"p_filter":"mitglieder"}"""), j("""{"p_filter":"alle","p_suche":"Cla"}"""), j("""{"p_filter":"mitglieder","p_suche":"Cla"}""")),
            parameter("personen_uebersicht"),
        )
    }

    @Test
    fun mitgliedLaedtAkteFinanzenForderungenUndZuordnungen() = runBlocking {
        server.rpc(
            "person_akte",
            """
            {"person":{"id":"p1","vorname":"Clara","nachname":"Beispiel"},"mitglied":true,"pfand_cent":5000,"rollen":[],
             "mitgliedschaften":[{"id":"m1","beginn":"2020-01-01","schluessel":true,"pfand_stand":"bezahlt"},{"id":"m0","beginn":"2010-01-01"}]}
            """,
        )
        server.rpc("person_finanzen", """{"bankverbindungen":[],"mandate":[],"braucht_mandat":false}""")
        server.rpc(
            "forderungen_uebersicht",
            """[{"id":"f1","art":"beitrag","stand":"bezahlt","zeitraum":"2026","betrag_cent":10000,"bezeichnung":"Beitrag 2026","faellig_ab":"2026-03-01"}]""",
        )
        server.rpc(
            "beitragszuordnungen",
            """[{"id":"z1","beitragsart_id":"a1","beitragsart_name":"Erwachsene","gueltig_ab":"2026-01-01","jahr":2026,"preis_cent":12000,"betrag_cent":6000,"anteil_prozent":50}]""",
        )
        val s = daten.mitglied("p1")
        assertEquals("m1", s.akte.mitgliedschaften.first().id)
        assertEquals("bezahlt", s.forderungen.single().stand)
        assertEquals(50, s.zuordnungen.single().anteilProzent)
        assertEquals(listOf(j("""{"p_person_id":"p1"}""")), parameter("person_akte"))
        assertEquals(listOf(j("""{"p_person":"p1"}""")), parameter("person_finanzen"))
        assertEquals(listOf(j("""{"p_filter":{"person_id":"p1","grenze":200}}""")), parameter("forderungen_uebersicht"))
        // Die juengste Mitgliedschaft, mitgliedschaften[0].
        assertEquals(listOf(j("""{"p_mitgliedschaft_id":"m1"}""")), parameter("beitragszuordnungen"))
    }

    @Test
    fun ohneMitgliedschaftKeineZuordnungen() = runBlocking {
        server.rpc("person_akte", """{"person":{"id":"p1","vorname":"O","nachname":"O"},"mitglied":false,"pfand_cent":0,"rollen":[],"mitgliedschaften":[]}""")
        server.rpc("person_finanzen", """{"bankverbindungen":[],"mandate":[],"braucht_mandat":false}""")
        server.rpc("forderungen_uebersicht", "[]")
        assertTrue(daten.mitglied("p1").zuordnungen.isEmpty())
        assertTrue(server.rpcs("beitragszuordnungen").isEmpty())
    }

    @Test
    fun fehlendeBerechtigungIstEineEindeutigeAbsage() {
        server.rpc("pfand_hinweise", VERBOTEN)
        val fehler = assertThrows(Meldung::class.java) { runBlocking { daten.hinweise() } }
        assertEquals(KEIN_RECHT, fehler.text)
        assertEquals("42501", fehler.code)
        assertFalse(fehler.ohneAntwort)
    }

    @Test
    fun forderungBeitragsartenRechtstexte() = runBlocking {
        server.rpc(
            "forderung_akte",
            """{"id":"f1","art":"beitrag","stand":"erlassen","person":"Clara","bezeichnung":"Beitrag","betrag_cent":100,"faellig_ab":"2026-03-01","zahlung_zuruecknehmbar":true,"ruecknehmbare_zahlung_id":"z9","verlauf":[{"art":"angelegt","zeit":"2026-02-01T09:00:00Z"}]}""",
        )
        server.rpc(
            "beitragsarten_uebersicht",
            """[{"id":"a1","name":"Erwachsene","code":"erw","gemeinschaft":"einzeln","aktiv":true,"preis_cent":12000,"staffel":[{"monat_von":7,"monat_bis":12,"anteil_prozent":50}]}]""",
        )
        server.rpc(
            "rechtstexte_uebersicht",
            """[{"id":"r1","code":"satzung","fassung":2,"titel":"Satzung","gilt_fuer":"mitglieder","aktiv":true,"text_md":"x","gueltig_ab":"2026-10-01","zustimmungen":3,"aenderbar":false}]""",
        )
        val f = daten.forderung("f1")
        assertTrue(f.zahlungZuruecknehmbar)
        assertEquals("z9", f.ruecknehmbareZahlungId)
        assertEquals(listOf(j("""{"p_forderung":"f1"}""")), parameter("forderung_akte"))
        assertEquals(listOf(StaffelZeile(7, 12, 50.0)), daten.beitragsarten(2026).single().staffelZeilen)
        assertEquals(listOf(j("""{"p_jahr":2026}""")), parameter("beitragsarten_uebersicht"))
        assertEquals("Satzung", daten.rechtstexte().single().titel)
    }

    /** Ohne Fassung darf die erste entstehen: Dass es keine gibt, sagt nur die Datenbank. */
    @Test
    fun keinRechtstextSagtNurDieDatenbank() = runBlocking {
        server.rpc("rechtstexte_uebersicht", "[]")
        assertEquals(emptyList<Any>(), daten.rechtstexte())
        for (keine in Antwort.KEINE_KENNUNG.filter { it.text != "[]" } + Antwort(200, "[null]")) {
            server.rpc("rechtstexte_uebersicht", keine)
            assertEquals(keine.text, ALLGEMEIN, meldung { daten.rechtstexte() })
        }
    }

    @Test
    fun schluesselOhneForderungNurWennGesetzt() = runBlocking {
        server.rpc("schluessel_setzen", ok)
        server.rpc("pfand_erledigen", ok)
        daten.schluesselSetzen("m1", schluessel = true, ohneForderung = false)
        daten.schluesselSetzen("m1", schluessel = true, ohneForderung = true)
        daten.schluesselSetzen("m1", schluessel = false, ohneForderung = false)
        assertEquals(Schreibergebnis.Ok(Unit), daten.pfandErledigen("m1", "zurueckzahlen"))
        daten.pfandErledigen("m1", null)
        assertEquals(
            listOf(
                j("""{"p_mitgliedschaft_id":"m1","p_schluessel":true}"""),
                j("""{"p_mitgliedschaft_id":"m1","p_schluessel":true,"p_ohne_forderung":true}"""),
                j("""{"p_mitgliedschaft_id":"m1","p_schluessel":false}"""),
            ),
            parameter("schluessel_setzen"),
        )
        assertEquals(
            listOf(j("""{"p_mitgliedschaft_id":"m1","p_art":"zurueckzahlen"}"""), j("""{"p_mitgliedschaft_id":"m1"}""")),
            parameter("pfand_erledigen"),
        )
    }

    @Test
    fun gemeinschaftKorrekturNurAlsAngabe() = runBlocking {
        server.rpc("beitragsgemeinschaft_bilden", Antwort(200, "\"$KENNUNG\""))
        server.rpc("beitragsgemeinschaft_aufloesen", ok)
        assertEquals(Schreibergebnis.Ok(Unit), daten.gemeinschaftBilden("m1", "m2", "a1", korrektur = false))
        assertEquals(Schreibergebnis.Ok(Unit), daten.gemeinschaftBilden("m1", "m2", "a1", korrektur = true))
        daten.gemeinschaftAufloesen("bg-1")
        assertEquals(
            listOf(
                j("""{"p_mitgliedschaft_a":"m1","p_mitgliedschaft_b":"m2","p_beitragsart_id":"a1"}"""),
                j("""{"p_mitgliedschaft_a":"m1","p_mitgliedschaft_b":"m2","p_beitragsart_id":"a1","p_angaben":{"korrektur":true}}"""),
            ),
            parameter("beitragsgemeinschaft_bilden"),
        )
        assertEquals(listOf(j("""{"p_id":"bg-1"}""")), parameter("beitragsgemeinschaft_aufloesen"))
    }

    @Test
    fun mandatUndZahlung() = runBlocking {
        server.rpc("mandat_entsperren", ok)
        server.rpc("zahlung_zuruecknehmen", ok)
        daten.mandatEntsperren("md1")
        daten.zahlungZuruecknehmen("f1", "z1", "  Doppelt gebucht ")
        daten.zahlungZuruecknehmen("f1", null, "Alt")
        assertEquals(listOf(j("""{"p_id":"md1"}""")), parameter("mandat_entsperren"))
        assertEquals(
            listOf(j("""{"p_forderung":"f1","p_grund":"Doppelt gebucht","p_zahlung":"z1"}"""), j("""{"p_forderung":"f1","p_grund":"Alt"}""")),
            parameter("zahlung_zuruecknehmen"),
        )
    }

    @Test
    fun staffelSortiertUndGanzzahlig() = runBlocking {
        server.rpc("beitragsstaffel_setzen", ok)
        daten.staffelSetzen("a1", listOf(StaffelZeile(10, 12, 25.0), StaffelZeile(7, 9, 50.0)))
        daten.staffelSetzen("a1", emptyList())
        assertEquals(
            listOf(
                j("""{"p_beitragsart_id":"a1","p_staffel":[{"monat_von":7,"monat_bis":9,"anteil_prozent":50},{"monat_von":10,"monat_bis":12,"anteil_prozent":25}]}"""),
                j("""{"p_beitragsart_id":"a1","p_staffel":[]}"""),
            ),
            parameter("beitragsstaffel_setzen"),
        )
    }

    @Test
    fun rechtstextAnlegenUndAendern() = runBlocking {
        server.rpc("rechtstext_anlegen", Antwort(200, "\"$KENNUNG\""))
        server.rpc("rechtstext_aendern", ok)
        assertEquals(Schreibergebnis.Ok(Unit), daten.rechtstextAnlegen("satzung", " Satzung ", "## Text", "alle"))
        daten.rechtstextAendern("r1", 3, "Satzung", "Text")
        daten.rechtstextAendern("r1", null, "Satzung", "Text")
        assertEquals(
            listOf(j("""{"p_code":"satzung","p_titel":"Satzung","p_text_md":"## Text","p_gilt_fuer":"alle"}""")),
            parameter("rechtstext_anlegen"),
        )
        assertEquals(
            listOf(
                j("""{"p_id":"r1","p_fassung":3,"p_titel":"Satzung","p_text_md":"Text"}"""),
                j("""{"p_id":"r1","p_titel":"Satzung","p_text_md":"Text"}"""),
            ),
            parameter("rechtstext_aendern"),
        )
    }

    /** Nur die neue Kennung bestaetigt; was sonst mit Status 200 kommt, laesst offen, ob es angelegt ist. */
    @Test
    fun ohneKennungIstNichtsAngelegt() = runBlocking {
        fun offen(e: Schreibergebnis<Unit>) = e is Schreibergebnis.Fehler && e.ohneAntwort
        for (keine in Antwort.KEINE_KENNUNG) {
            server.rpc("beitragsgemeinschaft_bilden", keine)
            server.rpc("rechtstext_anlegen", keine)
            assertTrue(keine.text, offen(daten.gemeinschaftBilden("m1", "m2", "a1", korrektur = false)))
            assertTrue(keine.text, offen(daten.rechtstextAnlegen("satzung", "Satzung", "Text", "alle")))
        }
    }

    @Test
    fun schreibfehlerAlsSatz() = runBlocking {
        server.rpc("mandat_entsperren", VERBOTEN)
        assertEquals(Schreibergebnis.Fehler(KEIN_RECHT), daten.mandatEntsperren("md1"))
    }
}
