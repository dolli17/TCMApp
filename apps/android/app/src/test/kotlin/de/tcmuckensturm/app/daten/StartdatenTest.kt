package de.tcmuckensturm.app.daten

import de.tcmuckensturm.app.bildschirme.home.HomeLogik
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.TimelineKind
import de.tcmuckensturm.kern.Zeit
import kotlinx.serialization.decodeFromString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * Decoding der Home-Modelle mit Beispiel-JSON, wie PostgREST es liefert
 * (Zeitpunkte mit "+00:00", numeric als Zahl oder Text, fehlende und
 * null-Spalten) - wie StartdatenTests.swift. Gelesen wird mit demselben
 * Json wie der Client (SupabaseVerbindung.json).
 */
class StartdatenTest {
    private inline fun <reified T> lies(json: String): T = SupabaseVerbindung.json.decodeFromString(json)

    @Test
    fun meineBuchung() {
        val b: List<MeineBuchung> = lies(
            """
            [{"belegung_id":"b1","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:00:00+00:00",
              "platz_name":"Platz 1","sorte":"buchung","art_schluessel":"einzel","art_name":"Einzel","titel":null,
              "bucher_name":"Max Muster","bin_bucher":true,"spieler":["Max Muster",null,"Erika"]},
             {"belegung_id":"b2","beginn":"2026-10-30T15:00:00+00:00","ende":"2026-10-30T16:00:00+00:00","neu":1}]
            """,
        )
        assertEquals(2, b.size)
        assertEquals("Platz 1", b[0].platzName)
        assertEquals("mit Erika", HomeLogik.mitText(b[0]))
        assertNull(b[1].spieler)
        assertNull(b[1].binBucher)
        assertEquals(16 * 60, Zeit.minutesOf(b[0].beginn))
    }

    @Test
    fun offenesSpielUndBelegung() {
        val o: List<OffenesSpiel> = lies(
            """
            [{"belegung_id":"o1","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:30:00+00:00",
              "platz_name":"Platz 2","art_name":"Doppel","bucher_name":"Erika","frei":2,"bin_dabei":false,"spieler":["Erika"]}]
            """,
        )
        assertEquals("Doppel · Platz 2 · Erika", HomeLogik.offenesSpielZeile(o[0]))
        assertEquals(2, o[0].frei)

        val t: List<TagesBelegung> = lies(
            """
            [{"belegung_id":"t1","platz_id":"c1","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:00:00+00:00",
              "sorte":"sperrung","serie_id":"s1","ist_eigene":false,"sucht_mitspieler":false,"frei":0,
              "spieler":[],"spieler_ids":[],"gaeste":null}]
            """,
        )
        assertEquals(TimelineKind.SERIE, Startseite.occupancyKind(t[0]))
    }

    @Test
    fun regelnArtenPlaetze() {
        val e: List<Buchungsregeln> = lies(
            """
            [{"oeffnung":"08:00:00","schluss":"21:00:00","raster_minuten":30,"vorlauf_tage":7,
              "max_offen":2,"anzeige_minuten":15,"gastgebuehr_cent":500}]
            """,
        )
        assertEquals(480, Zeit.timeToMinutes(e[0].oeffnung ?: ""))
        val a: List<Buchungsart> = lies(
            """
            [{"schluessel":"einzel","name":"Einzel","dauer_minuten":60,"mitspieler_pflicht":false,"min_spieler":2,
              "max_spieler":2,"position":1},{"schluessel":"neu"}]
            """,
        )
        assertEquals(60, a.first().dauerMinuten)
        assertEquals(1, a.first().position)
        assertNull(a[1].dauerMinuten)
        val p: List<AktiverPlatz> = lies("""[{"id":"c1","name":"Platz 1","kurzname":"P1","position":1},{"id":"c2"}]""")
        assertEquals("P1", p.first().kurzname)
        assertEquals(1, p.first().position)
        assertNull(p[1].name)
    }

    @Test
    fun benachrichtigungGetraenkDienst() {
        val n: List<Benachrichtigung> = lies(
            """
            [{"id":"n1","art":"buchung_storniert","gruppe":"buchung","titel":"Storniert","text":"Platz 1",
              "angelegt_am":"2026-10-29T10:00:00.123456+00:00","gelesen_am":null,"veranstaltung_id":null}]
            """,
        )
        assertNull(n[0].gelesenAm)
        assertNotNull(Zeit.datum(n[0].angelegtAm))

        val g: List<EigenesGetraenk> = lies(
            """
            [{"id":"g1","getraenk_name":"Wasser","menge":2,"einzelpreis_cent":150,"summe_cent":300,
              "angelegt_am":"2026-10-28T18:00:00+00:00","storniert_am":null,"stornierbar_bis":"2026-10-28T18:15:00+00:00","quelle":"app"},
             {"id":"g2","summe_cent":250,"storniert_am":"2026-10-28T18:05:00+00:00"}]
            """,
        )
        assertEquals(300, Startseite.sumOpenDrinks(g))

        // numeric kommt als Zahl oder als Text.
        val zahl: List<ArbeitsdienstZeile> =
            lies("""[{"jahr":2026,"soll":10,"ist":"2","fehlend":8,"betrag_cent":12000,"abgerechnet":false}]""")
        assertEquals(2.0, zahl.first().ist!!, 0.0)
        assertEquals(10.0, zahl.first().soll!!, 0.0)
        val leer: List<ArbeitsdienstZeile> = lies("""[{"jahr":2026,"soll":null}]""")
        assertNull(leer.first().soll)
        assertNull(leer.first().ist)
    }

    /** Spalten, die es nicht gibt, und falsche Typen: das Lesen scheitert als Meldung, nicht als Absturz. */
    @Test
    fun kaputteZeilen() {
        val ohnePflicht = runCatching { lies<List<MeineBuchung>>("""[{"beginn":"x","ende":"y"}]""") }
        assertNotNull(ohnePflicht.exceptionOrNull())
        val falscherTyp = runCatching { lies<List<TagesBelegung>>("""[{"belegung_id":"b","platz_id":"c","beginn":"x","ende":"y","frei":"viele"}]""") }
        assertNotNull(falscherTyp.exceptionOrNull())
        // Unbekannte Spalten stoeren nicht.
        assertEquals(1, lies<List<AktiverPlatz>>("""[{"id":"c1","neu":{"a":1}}]""").size)
    }

    @Test
    fun offenesSpielMitFilter() {
        val o: List<OffenesSpiel> = lies(
            """
            [{"belegung_id":"o1","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:00:00+00:00",
              "frei":1,"lk_von":10,"lk_bis":16.0,"fuer":"maennlich"},
             {"belegung_id":"o2","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:00:00+00:00",
              "frei":1,"lk_von":null,"lk_bis":"16.5","fuer":null},
             {"belegung_id":"o3","beginn":"2026-10-29T15:00:00+00:00","ende":"2026-10-29T16:00:00+00:00","frei":1}]
            """,
        )
        assertEquals("LK 10–16 · Herren", HomeLogik.offenesSpielFilter(o[0]))
        assertEquals("bis LK 16,5", HomeLogik.offenesSpielFilter(o[1]))
        // Aeltere Datenbank ohne die Spalten: kein Zusatz
        assertNull(HomeLogik.offenesSpielFilter(o[2]))
    }
}
