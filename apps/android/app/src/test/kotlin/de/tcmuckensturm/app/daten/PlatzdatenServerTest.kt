package de.tcmuckensturm.app.daten

import de.tcmuckensturm.app.daten.Planmeldung.Art
import de.tcmuckensturm.kern.SuchFuer
import de.tcmuckensturm.kern.Suchfilter
import io.github.jan.supabase.realtime.PostgresAction
import io.github.jan.supabase.serializer.KotlinXSerializer
import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Der Tab Plaetze gegen nachgebaute Antworten: Tagesplan, Buchen, Mitspieler, Sperren. */
class PlatzdatenServerTest : ServerTest() {
    private val daten by lazy { Platzdaten(client) }

    /** 29.10.2026, 10:00 in Berlin (Winterzeit) */
    private val zehnUhr = Instant.parse("2026-10-29T09:00:00Z")
    private val elfUhr = Instant.parse("2026-10-29T10:00:00Z")

    @Test
    fun lesen() = runBlocking {
        server.rpc("plaetze_aktiv", """[{"id":"c1","name":"Platz 1"}]""")
        server.rpc("tagesplan", "[]")
        server.rpc("mein_kontingent", """[{"belegt":2,"erlaubt":3}]""")
        server.rpc("buchungsregeln", """[{"vorlauf_tage":7,"gastgebuehr_cent":500}]""")
        server.rpc("belegungsarten_aktiv") { a ->
            Antwort(200, if (a.parameter.contains("sperrung")) """[{"schluessel":"sperre","name":"Sperrung"}]""" else """[{"schluessel":"einzel","dauer_minuten":60}]""")
        }
        server.rpc("verzeichnis", """[{"id":"m2","vorname":"Erika","nachname":"Muster"},{"id":"m3","vorname":null,"nachname":"Solo"}]""")
        server.rpc("ich", """{"zugang":true,"mitglied":false,"person":{"id":"m1","vorname":"P","nachname":"W"},"rollen":["platzwart"]}""")

        assertEquals("Platz 1", daten.plaetze().single().name)
        assertEquals(emptyList<TagesBelegung>(), daten.tagesplan("2026-10-29"))
        assertEquals(Kontingent(belegt = 2, erlaubt = 3), daten.kontingent())
        assertEquals(500, daten.buchungsregeln()?.gastgebuehrCent)
        assertEquals("einzel", daten.buchungsarten().single().schluessel)
        assertEquals("sperre", daten.blockungsarten().single().schluessel)
        assertEquals(listOf("Erika Muster", "Solo"), daten.verzeichnis().map { it.name })
        assertEquals(true, daten.ich().platzRechte)

        assertEquals(
            listOf("""{"p_sorte":"buchung"}""", """{"p_sorte":"sperrung"}"""),
            server.rpcs("belegungsarten_aktiv").map { it.parameter },
        )
        // Alle Personen: gesucht wird in der App.
        assertEquals("{}", server.rpcAnfrage("verzeichnis").parameter)

        // Die Vorgaben der Spielform, wenn die Datenbank nichts nennt.
        val info = Buchungsart(schluessel = "neu").info
        assertEquals("neu", info.name)
        assertEquals(60, info.durationMinutes)
        assertEquals(2, info.maxPlayers)
    }

    /** Ohne Zeile gilt {0, 0}: unbegrenzt. */
    @Test
    fun kontingentOhneZeile() = runBlocking {
        server.rpc("mein_kontingent", "[]")
        assertEquals(Kontingent.LEER, daten.kontingent())
        server.rpc("mein_kontingent", "[{}]")
        assertEquals(Kontingent.LEER, daten.kontingent())
    }

    @Test
    fun lesefehler() = runBlocking {
        val aufrufe: Map<String, suspend () -> Any?> = mapOf(
            "mein_kontingent" to { daten.kontingent() },
            "belegungsarten_aktiv" to { daten.blockungsarten() },
            "verzeichnis" to { daten.verzeichnis() },
        )
        for ((rpc, aufruf) in aufrufe) {
            server.rpc(rpc, VERBOTEN)
            assertEquals(rpc, KEIN_RECHT, meldung(aufruf))
            server.rpc(rpc, Antwort.SITZUNG_ABGELAUFEN)
            assertEquals(rpc, ALLGEMEIN, meldung(aufruf))
            server.rpc(rpc, "kein json")
            assertEquals(rpc, ALLGEMEIN, meldung(aufruf))
        }
        // ich() liest der Kern ohne Absturz; ein Fehler des Servers bleibt ein Satz.
        server.rpc("ich", VERBOTEN)
        assertEquals(KEIN_RECHT, meldung { daten.ich() })
        server.ohneNetz = true
        for ((rpc, aufruf) in aufrufe) assertEquals(rpc, KEINE_VERBINDUNG, meldung(aufruf))
    }

    @Test
    fun buchen() = runBlocking {
        server.rpc("buchung_anlegen", """"11111111-1111-4111-8111-111111111111"""")
        val r = daten.bucheplatz(
            "c1", zehnUhr, "doppel", mitspieler = listOf("m2"), gaeste = listOf("Gast"),
            sucheMitspieler = true, filter = Suchfilter(von = 100, bis = 165, fuer = SuchFuer.DAMEN),
        )
        assertEquals(PlatzErgebnis(ok = true, meldung = "Platz gebucht."), r)
        // Ohne Suche geht auch kein Filter mit - der Aufruf bleibt wie vor dem Filter.
        daten.bucheplatz("c1", zehnUhr, "einzel", emptyList(), emptyList(), sucheMitspieler = false, filter = Suchfilter(von = 100))
        assertEquals(
            listOf(
                """{"p_art":"doppel","p_beginn":"2026-10-29T09:00:00.000Z","p_fuer":"weiblich","p_gaeste":["Gast"],""" +
                    """"p_lk_bis":16.5,"p_lk_von":10.0,"p_mitspieler":["m2"],"p_platz":"c1","p_sucht":true}""",
                """{"p_art":"einzel","p_beginn":"2026-10-29T09:00:00.000Z","p_gaeste":[],"p_mitspieler":[],"p_platz":"c1",""" +
                    """"p_sucht":false}""",
            ),
            server.rpcs("buchung_anlegen").map { it.parameter },
        )
    }

    @Test
    fun buchenFehler() = runBlocking {
        suspend fun buche() = daten.bucheplatz("c1", zehnUhr, "einzel", emptyList(), emptyList(), false, Suchfilter.OFFEN)

        // Der Ausschluss-Constraint: jemand war schneller.
        server.rpc(
            "buchung_anlegen",
            Antwort.dbFehler("""conflicting key value violates exclusion constraint "belegungen_keine_ueberschneidung"""", code = "23P01", status = 409),
        )
        assertEquals(nein("Dieser Platz ist zu der Zeit bereits belegt.", "Platz gebucht."), buche())
        server.rpc("buchung_anlegen", Antwort.dbFehler("Du hast bereits 2 offene Buchungen."))
        assertEquals(nein("Du hast bereits 2 offene Buchungen.", "Platz gebucht."), buche())
        server.rpc("buchung_anlegen", Antwort.SITZUNG_ABGELAUFEN)
        assertEquals(nein(ALLGEMEIN, "Platz gebucht."), buche())
        server.ohneNetz = true
        assertEquals(offen("Platz gebucht."), buche())
    }

    @Test
    fun mitspielerStornoAbsage() = runBlocking {
        server.sonst = { Antwort.LEER }
        assertEquals(
            PlatzErgebnis(true, "Mitspieler aktualisiert."),
            daten.aendereMitspieler("b1", listOf("m2", "m3"), listOf(" Gast ", "", "  ")),
        )
        assertEquals(PlatzErgebnis(true, "Buchung storniert."), daten.storniereBuchung("b1", " Regen "))
        assertEquals(PlatzErgebnis(true, "Buchung storniert."), daten.storniereBuchung("b2", "  "))
        assertEquals(PlatzErgebnis(true, "Der Termin ist abgesagt."), daten.sageSerienterminAb("b3", null))
        assertEquals(PlatzErgebnis(true, "Die Sperrung ist aufgehoben."), daten.hebeSperreAuf("b4"))
        assertEquals(PlatzErgebnis(true, "Du bist ausgetragen, die Buchung ist storniert."), daten.verlasseBuchung("b5"))
        assertEquals("""{"p_id":"b5"}""", server.rpcAnfrage("buchung_austragen").parameter)

        // Leere Gastnamen fallen weg.
        assertEquals(
            """{"p_gaeste":["Gast"],"p_id":"b1","p_mitspieler":["m2","m3"]}""",
            server.rpcAnfrage("buchung_mitspieler_setzen").parameter,
        )
        // Ohne Grund fehlt p_grund: dann nimmt die Funktion ihren Standardwert.
        assertEquals(
            listOf("""{"p_grund":"Regen","p_id":"b1"}""", """{"p_id":"b2"}"""),
            server.rpcs("buchung_stornieren").map { it.parameter },
        )
        assertEquals("""{"p_id":"b3"}""", server.rpcAnfrage("serientermin_absagen").parameter)
        assertEquals("""{"p_id":"b4"}""", server.rpcAnfrage("sperrung_aufheben").parameter)
    }

    @Test
    fun mitspielen() = runBlocking {
        server.rpc("buchung_mitspielen", Antwort.LEER)
        assertEquals(PlatzErgebnis(true, "Du bist eingetragen. Viel Spaß!"), daten.spieleMit("b1"))
        assertEquals("""{"p_id":"b1"}""", server.rpcAnfrage("buchung_mitspielen").parameter)

        // check_violation ohne eigenen Satz: lieber sagen, worum es geht.
        server.rpc(
            "buchung_mitspielen",
            Antwort.dbFehler("""new row for relation "mitspieler" violates check constraint "x"""", code = "23514"),
        )
        assertEquals(
            nein("Diese Suche richtet sich an andere Spieler (LK oder Damen/Herren).", "Du bist eingetragen. Viel Spaß!"),
            daten.spieleMit("b1"),
        )
        // Mit Satz der RPC bleibt der Satz.
        server.rpc("buchung_mitspielen", Antwort.dbFehler("Das Spiel ist schon voll.", code = "23514"))
        assertEquals(nein("Das Spiel ist schon voll.", "Du bist eingetragen. Viel Spaß!"), daten.spieleMit("b1"))
        server.ohneNetz = true
        assertEquals(offen("Du bist eingetragen. Viel Spaß!"), daten.spieleMit("b1"))
    }

    @Test
    fun mitspielerSuche() = runBlocking {
        server.rpc("buchung_suche_setzen", Antwort.LEER)
        val filter = Suchfilter(bis = 160, fuer = SuchFuer.HERREN)
        assertEquals(
            PlatzErgebnis(true, "Die Buchung steht jetzt bei den offenen Spielen."),
            daten.sucheMitspieler("b1", gesucht = true, filter = filter, nurFilter = false),
        )
        assertEquals(
            PlatzErgebnis(true, "Die Suche ist geändert."),
            daten.sucheMitspieler("b1", gesucht = true, filter = Suchfilter.OFFEN, nurFilter = true),
        )
        assertEquals(
            PlatzErgebnis(true, "Die Buchung ist nicht mehr ausgeschrieben."),
            daten.sucheMitspieler("b1", gesucht = false, filter = filter, nurFilter = false),
        )
        // Offene Grenzen und ein abgeschalteter Filter fehlen: die Datenbank setzt sie auf null.
        assertEquals(
            listOf(
                """{"p_fuer":"maennlich","p_id":"b1","p_lk_bis":16.0,"p_sucht":true}""",
                """{"p_id":"b1","p_sucht":true}""",
                """{"p_id":"b1","p_sucht":false}""",
            ),
            server.rpcs("buchung_suche_setzen").map { it.parameter },
        )
    }

    @Test
    fun sperren() = runBlocking {
        server.rpc("sperrung_anlegen", """[{"angelegt":1,"verdraengt":0}]""")
        assertEquals(PlatzErgebnis(true, "Gesperrt."), daten.sperre("c1", zehnUhr, elfUhr, "sperre", " Platzpflege ", verdraengen = false))
        assertEquals(
            """{"p_art":"sperre","p_bis":"2026-10-29T10:00:00.000Z","p_plaetze":["c1"],"p_titel":"Platzpflege",""" +
                """"p_verdraengen":false,"p_von":"2026-10-29T09:00:00.000Z"}""",
            server.rpcAnfrage("sperrung_anlegen").parameter,
        )
    }

    /** Zweistufig: liegen Buchungen im Weg, nennt die Datenbank ihre Zahl - dann fragt das Blatt nach. */
    @Test
    fun sperrenMitKollisionen() = runBlocking {
        server.rpc(
            "sperrung_anlegen",
            Antwort.dbFehler("3 Buchungen liegen in diesem Zeitraum. Sollen sie abgesagt werden?"),
        )
        assertEquals(
            PlatzErgebnis(false, "3 Buchungen liegen in diesem Zeitraum. Sollen sie abgesagt werden?", kollisionen = 3, erfolg = "Gesperrt."),
            daten.sperre("c1", zehnUhr, elfUhr, "sperre", "Pflege", verdraengen = false),
        )
        server.rpc("sperrung_anlegen", VERBOTEN)
        assertEquals(nein(KEIN_RECHT, "Gesperrt."), daten.sperre("c1", zehnUhr, elfUhr, "sperre", "Pflege", false))
        server.ohneNetz = true
        assertEquals(offen("Gesperrt."), daten.sperre("c1", zehnUhr, elfUhr, "sperre", "Pflege", true))
    }

    @Test
    fun sperreAendern() = runBlocking {
        server.rpc("sperrung_aendern", """[{"angelegt":2,"verdraengt":2}]""")
        assertEquals(
            PlatzErgebnis(true, "Sperrung geändert, 2 Buchungen verdrängt.", zeigen = true),
            daten.aendereSperre("b4", listOf("c1", "c2"), zehnUhr, elfUhr, "sperre", "Pflege", verdraengen = true),
        )
        assertEquals(
            """{"p_art":"sperre","p_bis":"2026-10-29T10:00:00.000Z","p_id":"b4","p_plaetze":["c1","c2"],"p_titel":"Pflege",""" +
                """"p_verdraengen":true,"p_von":"2026-10-29T09:00:00.000Z"}""",
            server.rpcAnfrage("sperrung_aendern").parameter,
        )
        server.rpc("sperrung_aendern", """[{"angelegt":1,"verdraengt":0}]""")
        assertEquals(PlatzErgebnis(true, "Sperrung geändert."), daten.aendereSperre("b4", listOf("c1"), zehnUhr, elfUhr, "sperre", "", false))
        server.rpc("sperrung_aendern", Antwort.dbFehler("1 Buchungen liegen in diesem Zeitraum."))
        assertEquals(1, daten.aendereSperre("b4", listOf("c1"), zehnUhr, elfUhr, "sperre", "", false).kollisionen)
    }

    private fun nein(text: String, erfolg: String) = PlatzErgebnis(false, text, erfolg = erfolg)

    private fun offen(erfolg: String) = PlatzErgebnis(false, KEINE_VERBINDUNG, ohneAntwort = true, erfolg = erfolg)

    /** Status 200 allein bestaetigt nichts: Erfolg ist nur, was die Datenbank wirklich zurueckgibt. */
    @Test
    fun nurDieDatenbankBestaetigt() = runBlocking {
        val offen = Suchfilter.OFFEN
        val aktionen: Map<String, suspend () -> PlatzErgebnis> = mapOf(
            "buchen" to { daten.bucheplatz("c1", zehnUhr, "einzel", emptyList(), emptyList(), false, offen) },
            "mitspieler" to { daten.aendereMitspieler("b1", emptyList(), emptyList()) },
            "stornieren" to { daten.storniereBuchung("b1", null) },
            "austragen" to { daten.verlasseBuchung("b1") },
            "absagen" to { daten.sageSerienterminAb("b1", null) },
            "aufheben" to { daten.hebeSperreAuf("b1") },
            "mitspielen" to { daten.spieleMit("b1") },
            "suche" to { daten.sucheMitspieler("b1", true, offen, false) },
            "sperren" to { daten.sperre("c1", zehnUhr, elfUhr, "sperre", "", false) },
            "sperre aendern" to { daten.aendereSperre("b1", listOf("c1"), zehnUhr, elfUhr, "sperre", "", false) },
        )
        for (fremd in listOf("<html>Bitte anmelden</html>", "[]")) {
            server.sonst = { Antwort(200, fremd) }
            for ((name, aktion) in aktionen) {
                val r = aktion()
                assertTrue("$name bei $fremd: $r", !r.ok && r.ohneAntwort)
            }
        }
        server.sonst = { Antwort(200, "[{}]") }
        for (name in listOf("sperren", "sperre aendern")) assertTrue(name, aktionen.getValue(name)().ohneAntwort)
    }

    /**
     * Gelingt das Abo auf den Kanal nicht (hier: kein WebSocket), kommt einfach
     * nichts - es stuerzt nichts ab, und das Sammeln laesst sich beenden.
     */
    @Test
    fun aenderungenOhneKanal() = runBlocking {
        assertNull(withTimeoutOrNull(500) { daten.aenderungen().first() })
    }

    /** So kommt eine Zeile aus belegungen im Kanal an; nach einem DELETE nur die Kennung. */
    @Test
    fun meldungLesen() {
        fun zeile(text: String) = Json.parseToJsonElement(text) as JsonObject
        fun neu(zeit: String) = Planmeldung.aus(
            PostgresAction.Insert(zeile("""{"id":"b1","zeit":$zeit,"storniert_am":null}"""), emptyList(), kotlin.time.Instant.DISTANT_PAST, KotlinXSerializer()),
        )
        fun geaendert(text: String) =
            Planmeldung.aus(PostgresAction.Update(zeile(text), zeile("""{"id":"b1"}"""), emptyList(), kotlin.time.Instant.DISTANT_PAST, KotlinXSerializer()))

        val zeit = """"[\"2026-10-29 09:00:00+00\",\"2026-10-29 10:00:00+00\")""""
        assertEquals(Planmeldung(Art.NEU, "b1", zehnUhr, elfUhr), neu(zeit))
        assertEquals(Planmeldung(Art.NEU, "b1", zehnUhr, elfUhr), neu(""""[\"2026-10-29 11:00:00.000+02\",\"2026-10-29 15:30:00+05:30\")""""))
        for (unlesbar in listOf("null", "\"empty\"", "\"[,)\"", "7")) assertEquals(Planmeldung(Art.NEU, "b1"), neu(unlesbar))
        assertEquals(Planmeldung(Art.GEAENDERT, "b1", zehnUhr, elfUhr), geaendert("""{"id":"b1","zeit":$zeit,"sorte":"buchung"}"""))
        assertEquals(Planmeldung(Art.GEAENDERT, "b1", sperrung = true), geaendert("""{"id":"b1","sorte":"sperrung"}"""))
        assertEquals(
            Planmeldung(Art.WEG, "b1", zehnUhr, elfUhr), geaendert("""{"id":"b1","zeit":$zeit,"storniert_am":"2026-10-28T10:00:00+00:00"}"""),
        )
        val geloescht = PostgresAction.Delete(zeile("""{"id":"b1"}"""), emptyList(), kotlin.time.Instant.DISTANT_PAST, KotlinXSerializer())
        assertEquals(Planmeldung(Art.WEG, "b1"), Planmeldung.aus(geloescht))
    }

    /** Der Tag geht von Mitternacht bis Mitternacht in Berlin, auch wenn er 25 Stunden hat. */
    @Test
    fun meldungTrifftDenBerlinerTag() {
        fun trifft(tag: String, von: String, bis: String) =
            Planmeldung(Art.NEU, "b1", Instant.parse(von), Instant.parse(bis)).aendert(tag, emptyList())
        assertTrue(trifft("2026-10-25", "2026-10-24T22:00:00Z", "2026-10-24T23:00:00Z"))
        assertFalse(trifft("2026-10-25", "2026-10-24T21:00:00Z", "2026-10-24T22:00:00Z"))
        assertTrue(trifft("2026-10-25", "2026-10-25T22:00:00Z", "2026-10-25T23:00:00Z"))
        assertFalse(trifft("2026-10-25", "2026-10-25T23:00:00Z", "2026-10-26T00:00:00Z"))
        assertTrue("eine Sperrung ueber drei Tage", trifft("2026-10-26", "2026-10-25T08:00:00Z", "2026-10-27T08:00:00Z"))
    }
}
