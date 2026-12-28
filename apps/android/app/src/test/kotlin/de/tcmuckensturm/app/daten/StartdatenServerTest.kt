package de.tcmuckensturm.app.daten

import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * Startdaten gegen nachgebaute Antworten: welche RPC mit welchen Parametern
 * gefragt wird, was aus den Zeilen wird und was bei Fehlern passiert. Das
 * Lesen der einzelnen Spalten prueft StartdatenTest.
 */
class StartdatenServerTest : ServerTest() {
    private val daten by lazy { Startdaten(client) }

    @Test
    fun meineBuchungenUndOffeneSpiele() = runBlocking {
        server.rpc(
            "meine_buchungen",
            """[{"belegung_id":"b1","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:00:00+00:00","platz_name":"Platz 1"}]""",
        )
        server.rpc(
            "offene_spiele",
            """[{"belegung_id":"o1","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:00:00+00:00","frei":1,"lk_bis":"16.5","fuer":"weiblich"}]""",
        )
        assertEquals("Platz 1", daten.meineBuchungen().single().platzName)
        assertEquals("bis LK 16,5 · Damen", daten.offeneSpiele().single().suchfilter.zusatz)
        assertEquals("{}", server.rpcAnfrage("meine_buchungen").parameter)
        assertEquals(listOf("meine_buchungen", "offene_spiele"), server.gefragt)
    }

    @Test
    fun tagesplanFragtDenTag() = runBlocking {
        server.rpc(
            "tagesplan",
            """[{"belegung_id":"t1","platz_id":"c1","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:00:00+00:00","sorte":"buchung"}]""",
        )
        assertEquals("c1", daten.tagesplan("2026-10-29").single().platzId)
        assertEquals("""{"p_tag":"2026-10-29"}""", server.rpcAnfrage("tagesplan").parameter)
    }

    @Test
    fun regelnArtenPlaetze() = runBlocking {
        server.rpc("buchungsregeln", """[{"oeffnung":"08:00:00","schluss":"21:00:00","raster_minuten":30}]""")
        server.rpc("belegungsarten_aktiv", """[{"schluessel":"einzel","name":"Einzel"},{"schluessel":"doppel","name":"Doppel"}]""")
        server.rpc("plaetze_aktiv", """[{"id":"c1","name":"Platz 1","kurzname":"P1","position":1}]""")
        assertEquals("21:00:00", daten.buchungsregeln()?.schluss)
        assertEquals(listOf("einzel", "doppel"), daten.buchungsarten().map { it.schluessel })
        assertEquals("P1", daten.plaetze().single().kurzname)
        // Home und Plaetze wollen nur die Arten zum Buchen, nicht die der Sperrungen.
        assertEquals("""{"p_sorte":"buchung"}""", server.rpcAnfrage("belegungsarten_aktiv").parameter)

        // Ohne Zeile gibt es keine Regeln.
        server.rpc("buchungsregeln", "[]")
        assertNull(daten.buchungsregeln())
    }

    @Test
    fun getraenkeDienstVeranstaltungen() = runBlocking {
        server.rpc("meine_entnahmen", """[{"id":"g1","getraenk_name":"Wasser","summe_cent":300}]""")
        server.rpc("mein_arbeitsdienst", """[{"jahr":2026,"soll":"10","ist":2}]""")
        server.rpc("veranstaltungen_fuer_mich", """[{"id":"e1","titel":"Sommerfest","beginn":"2026-07-04T16:00:00+00:00","stunden":"2"}]""")
        assertEquals(300, daten.eigeneGetraenke().single().summeCent)
        assertEquals(10.0, daten.arbeitsdienst()!!.soll!!, 0.0)
        assertEquals(2.0, daten.veranstaltungen().single().stunden!!, 0.0)

        server.rpc("mein_arbeitsdienst", "[]")
        assertNull(daten.arbeitsdienst())
    }

    @Test
    fun benachrichtigungen() = runBlocking {
        server.rpc(
            "meine_benachrichtigungen",
            """[{"id":"n1","art":"buchung_storniert","gruppe":"buchung","titel":"Storniert","angelegt_am":"2026-10-29T10:00:00+00:00","gelesen_am":null}]""",
        )
        server.rpc("benachrichtigungen_gelesen", "3")
        server.rpc("meine_ungelesenen", "7")

        assertEquals("Storniert", daten.benachrichtigungen().single().titel)
        daten.benachrichtigungen(limit = 5)
        assertEquals(listOf("""{"p_limit":30}""", """{"p_limit":5}"""), server.rpcs("meine_benachrichtigungen").map { it.parameter })
        assertEquals(3, daten.markiereGelesen())
        // Ohne p_ids: alle.
        assertEquals("{}", server.rpcAnfrage("benachrichtigungen_gelesen").parameter)
        assertEquals(7, daten.ungelesen())
    }

    /** Die Glocke bleibt bei jedem Fehler leer, statt etwas zu melden. */
    @Test
    fun ungelesenZaehltFehlerAlsNull() = runBlocking {
        server.rpc("meine_ungelesenen", Antwort.SITZUNG_ABGELAUFEN)
        assertEquals(0, daten.ungelesen())
        server.rpc("meine_ungelesenen", "\"viele\"")
        assertEquals(0, daten.ungelesen())
        server.ohneNetz = true
        assertEquals(0, daten.ungelesen())
    }

    @Test
    fun meinName() = runBlocking {
        server.rpc("ich", """{"zugang":true,"mitglied":false,"person":{"id":"p1","vorname":"Max","nachname":"Muster"}}""")
        assertEquals(MeinName("Max", "Muster"), daten.meinName())
        // Theke: ich() ohne Person.
        server.rpc("ich", """{"zugang":true,"mitglied":false,"theke":true,"person":null}""")
        assertNull(daten.meinName())
    }

    /** Jeder lesende Aufruf wirft den uebersetzten Satz, nie den Rohtext. */
    @Test
    fun fehlerWerdenUebersetzt() = runBlocking {
        val aufrufe: Map<String, suspend () -> Any?> = mapOf(
            "meine_buchungen" to { daten.meineBuchungen() },
            "offene_spiele" to { daten.offeneSpiele() },
            "tagesplan" to { daten.tagesplan("2026-10-29") },
            "buchungsregeln" to { daten.buchungsregeln() },
            "belegungsarten_aktiv" to { daten.buchungsarten() },
            "plaetze_aktiv" to { daten.plaetze() },
            "meine_entnahmen" to { daten.eigeneGetraenke() },
            "mein_arbeitsdienst" to { daten.arbeitsdienst() },
            "veranstaltungen_fuer_mich" to { daten.veranstaltungen() },
            "meine_benachrichtigungen" to { daten.benachrichtigungen() },
            "benachrichtigungen_gelesen" to { daten.markiereGelesen() },
        )
        for ((rpc, aufruf) in aufrufe) {
            server.rpc(rpc, VERBOTEN)
            assertEquals(rpc, KEIN_RECHT, meldung(aufruf))
            // Meldungen aus den RPCs sind fuer Menschen geschrieben und gehen unveraendert durch.
            server.rpc(rpc, Antwort.dbFehler("Du bist nicht angemeldet."))
            assertEquals(rpc, "Du bist nicht angemeldet.", meldung(aufruf))
            server.rpc(rpc, Antwort.SITZUNG_ABGELAUFEN)
            assertEquals(rpc, ALLGEMEIN, meldung(aufruf))
            // Ein Serverfehler ohne lesbaren Rumpf (Gateway)
            server.rpc(rpc, Antwort(502, "<html>Bad Gateway</html>"))
            assertEquals(rpc, ALLGEMEIN, meldung(aufruf))
            // Eine Antwort in der falschen Form
            server.rpc(rpc, """{"falsch":"geformt"}""")
            assertEquals(rpc, ALLGEMEIN, meldung(aufruf))
        }
        // ich() liest der Kern; ein Fehler des Servers geht trotzdem als Satz durch.
        server.rpc("ich", VERBOTEN)
        assertEquals(KEIN_RECHT, meldung { daten.meinName() })
        server.ohneNetz = true
        for ((rpc, aufruf) in aufrufe) assertEquals(rpc, KEINE_VERBINDUNG, meldung(aufruf))
    }
}
