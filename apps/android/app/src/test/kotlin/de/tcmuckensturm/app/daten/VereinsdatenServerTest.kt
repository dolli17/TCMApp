package de.tcmuckensturm.app.daten

import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.status.SessionStatus
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Getraenke, Arbeitsdienst und Veranstaltungen gegen nachgebaute Antworten. */
class VereinsdatenServerTest : ServerTest() {
    private val daten by lazy {
        // Auch ohne gespeichertes Konto braucht der SDK-Start den Robolectric-Hauptfaden.
        val auth = client.auth
        warteBis("Sitzung geladen") { auth.sessionStatus.value !is SessionStatus.Initializing }
        Vereinsdaten(client)
    }

    private val sommerfest =
        """{"id":"e1","art":"fest","stand":"veroeffentlicht","titel":"Sommerfest","beginn":"2026-07-04T16:00:00+00:00",
            "mit_anmeldung":true,"plaetze":40,"begleitpersonen_erlaubt":true,"gebuehr_cent":500,"stunden":"2",
            "personen":40,"warteliste":2,"mein_stand":"wartend","meine_begleitpersonen":1,
            "meine_gebuehr_cent":1000,"meine_forderung_stand":"offen"}"""

    @Test
    fun getraenke() = runBlocking {
        server.rpc(
            "getraenkekarte",
            """[{"id":"d1","name":"Wasser","kategorie":"getraenk","beschreibung":null,"preis_cent":150,"position":1,"storno_minuten":15},{"id":"d2","storno_minuten":null}]""",
        )
        server.rpc("meine_entnahmen", """[{"id":"g1","getraenk_name":"Wasser","menge":2,"summe_cent":300,"stornierbar_bis":null}]""")
        val karte = daten.getraenkekarte()
        assertEquals(150, karte[0].preisCent)
        assertNull(karte[1].preisCent)
        // storno_minuten (Teil 21, S9): die Zahl fuer den Hinweis; ohne Wert null.
        assertEquals(15, karte[0].stornoMinuten)
        assertNull(karte[1].stornoMinuten)
        assertEquals(2, daten.eigeneGetraenke().single().menge)
    }

    @Test
    fun buchenUndStornieren() = runBlocking {
        server.rpc("entnahme_buchen", "\"$KENNUNG\"")
        server.rpc("entnahme_stornieren", Antwort.LEER)
        // Die ID der neuen Entnahme: "Rückgängig" nimmt genau sie zurueck.
        assertEquals(Schreibergebnis.Ok(KENNUNG), daten.bucheGetraenk("d1", 3))
        assertEquals(Schreibergebnis.Ok(Unit), daten.storniereGetraenk(KENNUNG))
        assertEquals("""{"p_getraenk":"d1","p_menge":3}""", server.rpcAnfrage("entnahme_buchen").parameter)
        assertEquals("""{"p_grund":"Fehlbuchung","p_id":"$KENNUNG"}""", server.rpcAnfrage("entnahme_stornieren").parameter)

        server.rpc("entnahme_stornieren", Antwort.dbFehler("Die Entnahme lässt sich nicht mehr zurücknehmen."))
        assertEquals(Schreibergebnis.Fehler("Die Entnahme lässt sich nicht mehr zurücknehmen."), daten.storniereGetraenk(KENNUNG))
        server.rpc("entnahme_buchen", Antwort.dbFehler("Artikel nicht verfügbar.", code = "P0002", status = 500))
        assertEquals(Schreibergebnis.Fehler("Artikel nicht verfügbar."), daten.bucheGetraenk("d1", 1))
    }

    /** Dann ist offen, ob es ankam: Die App bucht nicht noch einmal und nennt nichts zurueckgenommen. */
    @Test
    fun getraenkeOhneAntwort() = runBlocking {
        val gateway = Antwort(504, """{"message":"The upstream server is timing out"}""")
        for (antwort in listOf(gateway, Antwort(200, ""))) {
            server.rpc("entnahme_buchen", antwort)
            assertTrue("$antwort", (daten.bucheGetraenk("d1", 1) as Schreibergebnis.Fehler).ohneAntwort)
        }
        val seiten = listOf("<html>Anmelden im WLAN</html>", "").map { Antwort(200, it, typ = "text/html; charset=utf-8") }
        for (antwort in seiten + gateway) {
            server.rpc("entnahme_stornieren", antwort)
            assertTrue("$antwort", (daten.storniereGetraenk(KENNUNG) as Schreibergebnis.Fehler).ohneAntwort)
        }
    }

    /** meine_arbeitsstunden mit dem Jahr; Stunden kommen als numeric, also auch als Text. */
    @Test
    fun arbeitsdienstEintraege() = runBlocking {
        server.rpc(
            "meine_arbeitsstunden",
            """[{"id":"w1","stunden":"3","tag":"2026-03-15","beschreibung":"Plätze abziehen","veranstaltung_id":"e2"},
               {"id":"w2","stunden":4,"tag":"2026-04-02","beschreibung":null}]""",
        )
        val liste = daten.arbeitsdienstEintraege(2026)
        assertEquals("""{"p_jahr":2026}""", server.rpcAnfrage("meine_arbeitsstunden").parameter)
        assertEquals(ArbeitsdienstEintrag("w1", 3.0, "2026-03-15", "Plätze abziehen", "e2"), liste[0])
        assertEquals(4.0, liste[1].stunden!!, 0.0)

        server.rpc("meine_arbeitsstunden", VERBOTEN)
        assertEquals(KEIN_RECHT, meldung { daten.arbeitsdienstEintraege(2026) })
        server.rpc("mein_arbeitsdienst", """[{"jahr":2026,"soll":"10","ist":3,"fehlend":7}]""")
        assertEquals(10.0, daten.arbeitsdienst()!!.soll!!, 0.0)
    }

    @Test
    fun veranstaltungMitWartelistenplatz() = runBlocking {
        server.rpc("veranstaltungen_fuer_mich", "[$sommerfest]")
        server.rpc("mein_wartelistenplatz", "2")
        val detail = daten.veranstaltung("e1")!!
        assertEquals("Sommerfest", detail.event.titel)
        assertEquals(2.0, detail.event.stunden!!, 0.0)
        assertEquals(1000, detail.event.meineGebuehrCent)
        assertEquals("offen", detail.event.meineForderungStand)
        assertEquals(2, detail.wartePlatz)
        assertEquals("""{"p_veranstaltung":"e1"}""", server.rpcAnfrage("mein_wartelistenplatz").parameter)

        assertEquals("Sommerfest", daten.veranstaltungen().single().titel)
    }

    /** Der Platz auf der Warteliste ist Beiwerk: ohne ihn steht die Veranstaltung trotzdem. */
    @Test
    fun veranstaltungOhneWartelistenplatz() = runBlocking {
        server.rpc("veranstaltungen_fuer_mich", "[$sommerfest]")
        server.rpc("mein_wartelistenplatz", "null")
        assertNull(daten.veranstaltung("e1")!!.wartePlatz)
        server.rpc("mein_wartelistenplatz", VERBOTEN)
        assertNull(daten.veranstaltung("e1")!!.wartePlatz)
        server.rpc("mein_wartelistenplatz", "\"zweiter\"")
        assertNull(daten.veranstaltung("e1")!!.wartePlatz)
    }

    @Test
    fun veranstaltungNichtGefundenOderFehler() = runBlocking {
        server.rpc("veranstaltungen_fuer_mich", "[]")
        server.rpc("mein_wartelistenplatz", "null")
        assertNull(daten.veranstaltung("e9"))

        server.rpc("veranstaltungen_fuer_mich", VERBOTEN)
        assertEquals(KEIN_RECHT, meldung { daten.veranstaltung("e1") })
        server.rpc("veranstaltungen_fuer_mich", """[{"id":"e1","titel":"ohne Beginn"}]""")
        assertEquals(ALLGEMEIN, meldung { daten.veranstaltung("e1") })
        assertEquals(ALLGEMEIN, meldung { daten.veranstaltungen() })
        server.ohneNetz = true
        assertEquals(KEINE_VERBINDUNG, meldung { daten.veranstaltung("e1") })
        assertEquals(KEINE_VERBINDUNG, meldung { daten.getraenkekarte() })
    }

    @Test
    fun anmeldenAendernAbmelden() = runBlocking {
        server.rpc("veranstaltung_anmelden", """"angemeldet"""")
        server.rpc("anmeldung_aendern", """"angemeldet"""")
        server.rpc("veranstaltung_abmelden", Antwort.LEER)
        assertEquals(Schreibergebnis.Ok("angemeldet"), daten.sende("e1", Anmeldung(neu = true, 2, "Vegetarisch")))
        assertEquals(Schreibergebnis.Ok("angemeldet"), daten.sende("e1", Anmeldung(neu = false, 0, "")))
        assertEquals(Schreibergebnis.Ok(Unit), daten.meldeAb("e1"))
        assertEquals(
            """{"p_begleitpersonen":2,"p_bemerkung":"Vegetarisch","p_veranstaltung":"e1"}""",
            server.rpcAnfrage("veranstaltung_anmelden").parameter,
        )
        // Ohne Bemerkung faellt p_bemerkung weg.
        assertEquals("""{"p_begleitpersonen":0,"p_veranstaltung":"e1"}""", server.rpcAnfrage("anmeldung_aendern").parameter)
        assertEquals("""{"p_veranstaltung":"e1"}""", server.rpcAnfrage("veranstaltung_abmelden").parameter)

        // Nicht genug Plaetze: Die Datenbank setzt auf die Warteliste.
        server.rpc("veranstaltung_anmelden", """"wartend"""")
        assertEquals(Schreibergebnis.Ok("wartend"), daten.sende("e1", Anmeldung(neu = true, 0, "")))

        server.rpc("veranstaltung_anmelden", Antwort.dbFehler("Die Anmeldefrist ist abgelaufen."))
        assertEquals(Schreibergebnis.Fehler("Die Anmeldefrist ist abgelaufen."), daten.sende("e1", Anmeldung(neu = true, 0, "")))
        server.rpc("veranstaltung_abmelden", Antwort.SITZUNG_ABGELAUFEN)
        assertEquals(Schreibergebnis.Fehler(ALLGEMEIN), daten.meldeAb("e1"))
    }

    /** Ohne Netz und bei allem, was nicht von der Datenbank kommt, ist offen, ob es ankam. */
    @Test
    fun anmeldenOhneAntwort() = runBlocking {
        val a = Anmeldung(neu = true, 0, "")
        for (antwort in Antwort.KEINE_KENNUNG + Antwort(200, """"abgemeldet"""") + Antwort(504, "Gateway Timeout", typ = "text/plain")) {
            server.rpc("veranstaltung_anmelden", antwort)
            server.rpc("anmeldung_aendern", antwort)
            assertTrue(antwort.text, (daten.sende("e1", a) as Schreibergebnis.Fehler).ohneAntwort)
            assertTrue(antwort.text, (daten.sende("e1", a.copy(neu = false)) as Schreibergebnis.Fehler).ohneAntwort)
        }
        // Das Abmelden gibt nichts zurueck; eine Seite von davor bestaetigt es nicht.
        server.rpc("veranstaltung_abmelden", Antwort(200, "<html>Anmelden im WLAN</html>", typ = "text/html"))
        assertTrue((daten.meldeAb("e1") as Schreibergebnis.Fehler).ohneAntwort)
        server.ohneNetz = true
        assertEquals(Schreibergebnis.Fehler(KEINE_VERBINDUNG, ohneAntwort = true), daten.sende("e1", a))
        assertEquals(Schreibergebnis.Fehler(KEINE_VERBINDUNG, ohneAntwort = true), daten.meldeAb("e1"))
    }

    @Test
    fun meinName() = runBlocking {
        server.rpc("ich", """{"zugang":true,"mitglied":false,"person":{"id":"p1","vorname":"Max","nachname":"Muster"}}""")
        assertEquals(MeinName("Max", "Muster"), daten.meinName())
    }
}
