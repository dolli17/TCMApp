package de.tcmuckensturm.app.daten

import de.tcmuckensturm.app.bildschirme.verwaltung.PlatzJetzt
import de.tcmuckensturm.app.bildschirme.verwaltung.SerienEingabe
import java.time.Instant
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Der Tab Verwaltung gegen nachgebaute Antworten: Stand laden, sperren, Serien. */
class VerwaltungsdatenServerTest : ServerTest() {
    private val daten by lazy { Verwaltungsdaten(client) }

    /** 29.10.2026, 16:30 in Berlin */
    private val jetzt = Instant.parse("2026-10-29T15:30:00Z")

    private val serie = SerienEingabe(
        courtId = "c1", bookingTypeCode = "training", weekday = 2, startTime = "18.30", endTime = "20:00",
        validFrom = "6.10.2026", validTo = "27.10.2026", title = "Jugendtraining",
    )

    private fun stand() {
        server.rpc(
            "plaetze_uebersicht",
            """
            [{"id":"c1","name":"Platz 1","kurzname":"P1","zusatz":"Sand","position":1,"aktiv":true,"offene_belegungen":4},
             {"id":"c2","name":"Platz 2","aktiv":false},{"id":"c3"}]
            """,
        )
        server.rpc("belegungsarten_aktiv", """[{"schluessel":"sperre","name":"Sperrung","position":1}]""")
        server.rpc(
            "serien_uebersicht",
            """
            [{"id":"s1","platz_name":"Platz 1","art_name":"Training","titel":"Jugendtraining","wochentag":2,
              "beginn":"18:30:00","ende":"20:00:00","gueltig_ab":"2026-10-06","gueltig_bis":"2026-10-27","kuenftige":3}]
            """,
        )
        server.rpc(
            "tagesplan",
            """
            [{"belegung_id":"t1","platz_id":"c1","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:00:00+00:00","sorte":"sperrung"},
             {"belegung_id":"t2","platz_id":"c3","beginn":"2026-10-29T17:00:00+00:00","ende":"2026-10-29T18:00:00+00:00","sorte":"sperrung"}]
            """,
        )
        server.rpc("buchungsregeln", """[{"oeffnung":"07:30:00","schluss":"22:00:00"}]""")
    }

    @Test
    fun laden() = runBlocking {
        stand()
        val s = daten.laden(jetzt)
        assertEquals(listOf("c1", "c2", "c3"), s.plaetze.map { it.id })
        // Ohne die Spalte gilt ein Platz als aktiv.
        assertEquals(listOf("c1", "c3"), s.aktivePlaetze.map { it.id })
        assertEquals(4, s.plaetze[0].offeneBelegungen)
        assertEquals("sperre", s.blockungsarten.single().schluessel)
        assertEquals(3, s.serien.single().kuenftige)
        // Nur was gerade laeuft, zaehlt: c1 ist bis 17 Uhr gesperrt, c3 erst spaeter.
        assertEquals(mapOf("c1" to PlatzJetzt(PlatzJetzt.Art.GESPERRT, "gesperrt bis 17:00", "t1")), s.zustand)
        assertEquals("07:30", s.oeffnung)
        assertEquals("22:00", s.schluss)

        assertEquals("""{"p_tag":"2026-10-29"}""", server.rpcAnfrage("tagesplan").parameter)
        assertEquals("""{"p_sorte":"sperrung"}""", server.rpcAnfrage("belegungsarten_aktiv").parameter)
    }

    /** Die Plaetze tragen die Seite; ohne Tagesplan ist nur ihr Zustand unbekannt (nicht "frei"), ohne Einstellungen gelten 8 bis 21 Uhr. */
    @Test
    fun ladenOhneTagesplanUndEinstellungen() = runBlocking {
        stand()
        server.rpc("tagesplan", VERBOTEN)
        server.rpc("buchungsregeln", "[]")
        val s = daten.laden(jetzt)
        assertEquals(3, s.plaetze.size)
        assertNull(s.zustand)
        assertEquals("08:00", s.oeffnung)
        assertEquals("21:00", s.schluss)
    }

    @Test
    fun ladenFehler() = runBlocking {
        stand()
        server.rpc("plaetze_uebersicht", VERBOTEN)
        assertEquals("Die Plätze konnten nicht geladen werden. ($KEIN_RECHT)", meldung { daten.laden(jetzt) })

        stand()
        server.rpc("serien_uebersicht", Antwort.SITZUNG_ABGELAUFEN)
        assertEquals(ALLGEMEIN, meldung { daten.laden(jetzt) })

        stand()
        server.rpc("belegungsarten_aktiv", "kein json")
        assertEquals(ALLGEMEIN, meldung { daten.laden(jetzt) })

        // Ohne Netz scheitern alle Abfragen zugleich; welche zuerst meldet, ist offen -
        // der Satz nennt die Verbindung, mit oder ohne "Die Plätze konnten nicht geladen werden."
        server.ohneNetz = true
        val ohneNetz = meldung { daten.laden(jetzt) }
        assertTrue(ohneNetz, ohneNetz == KEINE_VERBINDUNG || ohneNetz == "Die Plätze konnten nicht geladen werden. ($KEINE_VERBINDUNG)")
    }

    @Test
    fun ich() = runBlocking {
        server.rpc("ich", """{"zugang":true,"mitglied":false,"person":{"id":"p1","vorname":"Paula","nachname":"P"},"rollen":["platzwart"],"volle_rechte":false}""")
        assertEquals(true, daten.ich()?.platzRechte)
        assertEquals(false, daten.ich()?.volleRechte)
    }

    @Test
    fun sperren() = runBlocking {
        server.rpc("sperrung_anlegen", """[{"angelegt":2,"verdraengt":0}]""")
        assertEquals(
            PlatzErgebnis(true, "2 Plätze gesperrt."),
            daten.sperre(listOf("c1", "c3"), "29.10.2026", "8:00", "10.00", "sperre", " Platzpflege ", verdraengen = false),
        )
        // Uhrzeiten in Berlin, als Zeitpunkte mit Zone.
        assertEquals(
            """{"p_art":"sperre","p_bis":"2026-10-29T09:00:00.000Z","p_plaetze":["c1","c3"],"p_titel":"Platzpflege",""" +
                """"p_verdraengen":false,"p_von":"2026-10-29T07:00:00.000Z"}""",
            server.rpcAnfrage("sperrung_anlegen").parameter,
        )

        server.rpc("sperrung_anlegen", """[{"angelegt":2,"verdraengt":3}]""")
        assertEquals(
            "2 Plätze gesperrt, 3 Buchungen verdrängt. Die Betroffenen wurden benachrichtigt.",
            daten.sperre(listOf("c1", "c3"), "29.10.2026", "08:00", "10:00", "sperre", "", verdraengen = true).meldung,
        )
        // Ohne Zeile in der Antwort stehen Nullen da, es wirft nichts.
        server.rpc("sperrung_anlegen", "[]")
        assertEquals("0 Plätze gesperrt.", daten.sperre(listOf("c1"), "29.10.2026", "08:00", "10:00", "sperre", "", false).meldung)
    }

    @Test
    fun sperrenPrueftUndMeldetKollisionen() = runBlocking {
        assertEquals(
            PlatzErgebnis(false, "Das Datum bitte als TT.MM.JJJJ angeben."),
            daten.sperre(listOf("c1"), "31.02.2026", "08:00", "10:00", "sperre", "", false),
        )
        assertEquals(
            PlatzErgebnis(false, "Uhrzeit als HH:MM angeben."),
            daten.sperre(listOf("c1"), "29.10.2026", "8 Uhr", "10:00", "sperre", "", false),
        )
        assertTrue(server.anfragen.isEmpty())

        server.rpc("sperrung_anlegen", Antwort.dbFehler("2 Buchungen liegen in diesem Zeitraum. Sollen sie abgesagt werden?"))
        assertEquals(
            PlatzErgebnis(false, "2 Buchungen liegen in diesem Zeitraum. Sollen sie abgesagt werden?", kollisionen = 2),
            daten.sperre(listOf("c1"), "29.10.2026", "08:00", "10:00", "sperre", "", false),
        )
        server.ohneNetz = true
        assertEquals(
            PlatzErgebnis(false, KEINE_VERBINDUNG, ohneAntwort = true),
            daten.sperre(listOf("c1"), "29.10.2026", "08:00", "10:00", "sperre", "", false),
        )
    }

    @Test
    fun vorschau() = runBlocking {
        server.rpc(
            "serie_vorschau",
            """
            [{"beginn":"2026-10-06T16:30:00+00:00","ende":"2026-10-06T18:00:00+00:00","belegung_id":null},
             {"beginn":"2026-10-13T16:30:00+00:00","ende":"2026-10-13T18:00:00+00:00","belegung_id":"b9",
              "belegt_von":"Max Muster","sorte":"buchung"}]
            """,
        )
        val termine = daten.vorschau(serie).getOrThrow()
        assertEquals(2, termine.size)
        assertNull(termine[0].belegungId)
        assertEquals("Max Muster", termine[1].belegtVon)
        // Uhrzeiten als HH:MM, Daten als JJJJ-MM-TT; Titel und Art braucht die Vorschau nicht.
        assertEquals(
            """{"p_beginn":"18:30","p_ende":"20:00","p_gueltig_ab":"2026-10-06","p_gueltig_bis":"2026-10-27",""" +
                """"p_platz":"c1","p_wochentag":2}""",
            server.rpcAnfrage("serie_vorschau").parameter,
        )
    }

    @Test
    fun vorschauFehler() = runBlocking {
        fun text(r: Result<List<SerienTermin>>) = (r.exceptionOrNull() as Meldung).text

        assertEquals("Die Endzeit muss nach der Startzeit liegen.", text(daten.vorschau(serie.copy(endTime = "18:00"))))
        assertEquals("Titel fehlt.", text(daten.vorschau(serie.copy(title = "  "))))
        assertTrue(server.anfragen.isEmpty())

        server.rpc("serie_vorschau", VERBOTEN)
        assertEquals(KEIN_RECHT, text(daten.vorschau(serie)))
        server.rpc("serie_vorschau", """[{"ende":"ohne Beginn"}]""")
        assertEquals(ALLGEMEIN, text(daten.vorschau(serie)))
        server.ohneNetz = true
        assertEquals(KEINE_VERBINDUNG, text(daten.vorschau(serie)))
    }

    @Test
    fun serieAnlegen() = runBlocking {
        server.rpc("serie_anlegen", """[{"angelegt":4,"verdraengt":0,"serie_id":"s9"}]""")
        assertEquals(PlatzErgebnis(true, "Serie angelegt: 4 Termine."), daten.legeSerieAn(serie, verdraengen = false))
        assertEquals(
            """{"p_art":"training","p_beginn":"18:30","p_ende":"20:00","p_gueltig_ab":"2026-10-06","p_gueltig_bis":"2026-10-27",""" +
                """"p_platz":"c1","p_titel":"Jugendtraining","p_verdraengen":false,"p_wochentag":2}""",
            server.rpcAnfrage("serie_anlegen").parameter,
        )

        server.rpc("serie_anlegen", """[{"angelegt":4,"verdraengt":2}]""")
        assertEquals(
            "Serie angelegt: 4 Termine, 2 bestehende Buchungen verdrängt und die Betroffenen benachrichtigt.",
            daten.legeSerieAn(serie, verdraengen = true).meldung,
        )

        assertEquals(
            PlatzErgebnis(false, "Das Enddatum darf nicht vor dem Startdatum liegen."),
            daten.legeSerieAn(serie.copy(validTo = "1.10.2026"), false),
        )
        assertEquals(2, server.anfragen.size)

        server.rpc("serie_anlegen", Antwort.dbFehler("Die Serie kollidiert mit 2 Buchungen."))
        assertEquals(PlatzErgebnis(false, "Die Serie kollidiert mit 2 Buchungen."), daten.legeSerieAn(serie, false))
    }

    @Test
    fun serieAendern() = runBlocking {
        server.rpc("serie_aendern", """[{"angelegt":1,"verdraengt":0,"abgesagt":1}]""")
        assertEquals(
            PlatzErgebnis(true, "Serie geändert: 1 künftige Termin steht in der neuen Lage."),
            daten.aendereSerie("s1", "19.00", "20:30", "Training", "30.11.2026", verdraengen = false),
        )
        // Ein leeres Enddatum faellt weg: dann bleibt es, wie es ist.
        daten.aendereSerie("s1", "19:00", "20:30", "Training", " ", verdraengen = true)
        assertEquals(
            listOf(
                """{"p_beginn":"19:00","p_ende":"20:30","p_gueltig_bis":"2026-11-30","p_id":"s1","p_titel":"Training","p_verdraengen":false}""",
                """{"p_beginn":"19:00","p_ende":"20:30","p_id":"s1","p_titel":"Training","p_verdraengen":true}""",
            ),
            server.rpcs("serie_aendern").map { it.parameter },
        )

        assertEquals(PlatzErgebnis(false, "Uhrzeit als HH:MM angeben."), daten.aendereSerie("s1", "abends", "20:30", "T", "", false))
        assertEquals(
            PlatzErgebnis(false, "Das Datum bitte als TT.MM.JJJJ angeben."),
            daten.aendereSerie("s1", "19:00", "20:30", "T", "morgen", false),
        )
        assertEquals(2, server.anfragen.size)

        server.rpc("serie_aendern", Antwort.dbFehler("2 Termine kollidieren mit bestehenden Buchungen."))
        assertEquals(
            PlatzErgebnis(false, "2 Termine kollidieren mit bestehenden Buchungen.", kollisionen = 2),
            daten.aendereSerie("s1", "19:00", "20:30", "T", "", false),
        )
    }

    @Test
    fun serieBeenden() = runBlocking {
        server.rpc("serie_beenden", "3")
        assertEquals(PlatzErgebnis(true, "Serie beendet. 3 künftige Termine wurden abgesagt."), daten.beendeSerie("s1"))
        assertEquals("""{"p_id":"s1"}""", server.rpcAnfrage("serie_beenden").parameter)
        server.rpc("serie_beenden", "0")
        assertEquals("Serie beendet. Es standen keine Termine mehr aus.", daten.beendeSerie("s1").meldung)
        server.rpc("serie_beenden", VERBOTEN)
        assertEquals(PlatzErgebnis(false, KEIN_RECHT), daten.beendeSerie("s1"))
    }
}
