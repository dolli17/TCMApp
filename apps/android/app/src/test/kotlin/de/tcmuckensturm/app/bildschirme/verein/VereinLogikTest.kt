package de.tcmuckensturm.app.bildschirme.verein

import de.tcmuckensturm.app.daten.ArbeitsdienstEintrag
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.daten.ArbeitsdienstZeile
import de.tcmuckensturm.app.daten.EigenesGetraenk
import de.tcmuckensturm.app.daten.Getraenk
import de.tcmuckensturm.kern.Arbeitsdienst
import de.tcmuckensturm.kern.Getraenke
import de.tcmuckensturm.kern.MitgliedEvent
import de.tcmuckensturm.kern.Veranstaltungen
import de.tcmuckensturm.kern.Zeit
import kotlinx.serialization.json.Json
import java.time.Instant
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Verein: Decoding der Modelle mit Beispiel-JSON, die Texte der Bildschirme
 * (VereinLogik, wortgleich mit getraenke.tsx und veranstaltung/[id].tsx) und
 * der Korb im VereinZustand mit seiner Erinnerung - wie VereinLogikTests der iOS-App.
 */
class VereinLogikTest {
    private val json = Json { ignoreUnknownKeys = true }

    private val fest = """
        {"id":"fest","art":"fest","titel":"Saisonabschlussfest","beschreibung":null,"ort":"Clubhaus",
         "stand":"veroeffentlicht","beginn":"2026-11-06T18:00:00+00:00","ende":"2026-11-06T22:30:00+00:00",
         "mit_anmeldung":true,"anmeldeschluss":"2026-10-30T22:59:00+00:00","plaetze":80,
         "begleitpersonen_erlaubt":true,"gebuehr_cent":1800,"stunden":null,"personen":62,"warteliste":0,
         "mein_stand":"angemeldet","meine_begleitpersonen":1,"meine_bemerkung":"vegetarisch",
         "meine_gebuehr_cent":3600,"meine_forderung_stand":"offen"}
    """.trimIndent()

    private fun event(vararg aenderung: Pair<String, Any?>): MitgliedEvent {
        val objekt = json.parseToJsonElement(fest).jsonObject.toMutableMap()
        for ((k, v) in aenderung) {
            objekt[k] = when (v) {
                null -> JsonNull
                is String -> JsonPrimitive(v)
                is Number -> JsonPrimitive(v)
                is Boolean -> JsonPrimitive(v)
                else -> v as JsonElement
            }
        }
        return json.decodeFromJsonElement(JsonObject(objekt))
    }

    private val vorher = Zeit.datum("2026-10-20T10:00:00Z")!!
    private val nachSchluss = Zeit.datum("2026-11-02T10:00:00Z")!!
    private val danach = Zeit.datum("2026-11-08T10:00:00Z")!!

    // ---- Decoding ----

    @Test
    fun eventMitEigenerForderung() {
        val e = event()
        assertEquals(3600, e.meineGebuehrCent)
        assertEquals("offen", e.meineForderungStand)
        assertEquals(1, e.meineBegleitpersonen)
    }

    @Test
    fun eventOhneForderungsspalten() {
        // Aeltere Server liefern die Spalten nicht; die App bleibt trotzdem lesbar.
        val e = json.decodeFromString<MitgliedEvent>("""{"id":"x","beginn":"2026-11-06T18:00:00Z","stunden":"2"}""")
        assertNull(e.meineGebuehrCent)
        assertEquals(2.0, e.stunden!!, 0.0)
        assertEquals(3.0, json.decodeFromString<MitgliedEvent>("""{"id":"x","beginn":"x","stunden":3}""").stunden!!, 0.0)
    }

    @Test
    fun getraenkekarte() {
        val karte = json.decodeFromString<List<Getraenk>>(
            """
            [{"id":"a","name":"Bier","kategorie":"getraenk","beschreibung":"0,5 l","preis_cent":250,"position":1},
             {"id":"b","name":"Wasser","kategorie":null,"beschreibung":null,"preis_cent":null,"position":null}]
            """,
        )
        assertEquals(listOf("Bier", "Wasser"), karte.map { it.name })
        assertEquals("2,50 € · 0,5 l", VereinLogik.artikelZeile(karte[0]))
        assertEquals("0,00 €", VereinLogik.artikelZeile(karte[1]))
    }

    // ---- Getraenke ----

    @Test
    fun entnahme() {
        val g = json.decodeFromString<EigenesGetraenk>(
            """
            {"id":"g","getraenk_name":"Bier","menge":2,"einzelpreis_cent":250,"summe_cent":500,
             "angelegt_am":"2026-10-29T17:05:00+00:00","storniert_am":null,"quelle":"theke"}
            """,
        )
        assertEquals("2× Bier", VereinLogik.entnahmeTitel(g))
        assertEquals("Do., 29.10., 18:05 · Theke", VereinLogik.entnahmeZeile(g))
        val zurueck = json.decodeFromString<EigenesGetraenk>(
            """{"id":"h","getraenk_name":"Wasser","menge":1,"angelegt_am":"2026-07-01T08:00:00Z","storniert_am":"2026-07-01T08:01:00Z","quelle":"neu"}""",
        )
        assertEquals("Wasser", VereinLogik.entnahmeTitel(zurueck))
        assertEquals("Mi., 01.07., 10:00 · App · zurückgenommen", VereinLogik.entnahmeZeile(zurueck))
    }

    @Test
    fun quelle() {
        assertEquals("Theke", VereinLogik.quelleText("theke"))
        assertEquals("Verwaltung", VereinLogik.quelleText("verwaltung"))
        assertEquals("App", VereinLogik.quelleText("app"))
        assertEquals("App", VereinLogik.quelleText(null))
    }

    @Test
    fun monatUndLeiste() {
        assertEquals("Oktober · läuft noch", VereinLogik.monatKicker(vorher))
        assertEquals("1 Entnahme · wird mit der Monatsabrechnung eingezogen", VereinLogik.entnahmenText(1))
        assertEquals("0 Entnahmen · wird mit der Monatsabrechnung eingezogen", VereinLogik.entnahmenText(0))
        assertEquals("1 Getränk · 1 Sorte · 2,50 €", VereinLogik.korbZeile(1, 1, 250))
        assertEquals("3 Getränke · 2 Sorten · 6,50 €", VereinLogik.korbZeile(3, 2, 650))
        assertEquals(
            "2 Getränke (5,00 €) sind noch nicht eingetragen. Gebucht wird erst mit „Eintragen“ – die Auswahl bleibt gemerkt.",
            VereinLogik.erinnerung(2, 500),
        )
    }

    @Test
    fun canVoidSelfOhneZeitpunkt() {
        // Ob noch zuruecknehmbar, sagt stornierbar_bis der Datenbank.
        assertFalse(Getraenke.canVoidSelf(null, null, vorher))
        assertFalse(Getraenke.canVoidSelf(null, "kaputt", vorher))
        assertTrue(Getraenke.canVoidSelf(null, "2026-10-20T10:05:00Z", vorher))
        assertFalse(Getraenke.canVoidSelf("2026-10-20T09:59:00Z", "2026-10-20T10:05:00Z", vorher))
    }

    @Test
    fun hervorhebung() {
        assertTrue(Hervorhebung.Neu(setOf("a")).trifft("b"))
        assertFalse(Hervorhebung.Neu(setOf("a")).trifft("a"))
        assertTrue(Hervorhebung.Eine("a").trifft("a"))
        assertFalse(Hervorhebung.Eine("a").trifft("b"))
    }

    // ---- Veranstaltung im Detail ----

    @Test
    fun belegungAnteil() {
        assertEquals(0.775, Veranstaltungen.eventBelegungAnteil(event())!!, 0.0001)
        assertNull(Veranstaltungen.eventBelegungAnteil(event("plaetze" to null)))
        assertEquals(1.0, Veranstaltungen.eventBelegungAnteil(event("personen" to 90))!!, 0.0)
    }

    @Test
    fun dabeiNurOhneAbsage() {
        assertTrue(VereinLogik.dabei(event()))
        assertFalse(VereinLogik.dabei(event("stand" to "abgesagt")))
        assertFalse(VereinLogik.dabei(event("mein_stand" to "abgemeldet")))
        assertTrue(VereinLogik.dabei(event("mein_stand" to "wartend")))
    }

    @Test
    fun gebuehrErstNachSchlussUndBeiTeilnahme() {
        assertEquals("36,00 € · Offen", VereinLogik.meineGebuehr(event()))
        assertEquals("36,00 € · Bezahlt", VereinLogik.meineGebuehr(event("meine_forderung_stand" to "bezahlt")))
        assertEquals("36,00 € · Rückläufer", VereinLogik.meineGebuehr(event("meine_forderung_stand" to "ruecklaeufer")))
        assertEquals("36,00 € · wird nach dem Anmeldeschluss am 30.10. fällig",
            VereinLogik.meineGebuehr(event("meine_forderung_stand" to null)))
        val wartet = event("mein_stand" to "wartend")
        assertNull(VereinLogik.meineGebuehr(wartet))
        assertTrue(VereinLogik.preisHinweis(wartet, vorher)?.contains("nur, wenn du nachrückst") == true)
        assertNull(VereinLogik.preisHinweis(wartet, nachSchluss))
        assertNull(VereinLogik.preisHinweis(event("personen" to 80, "mein_stand" to null), danach))
    }

    @Test
    fun knoepfeUndFragen() {
        val e = event()
        assertEquals("Änderung sichern · 54,00 €", VereinLogik.aenderungKnopf(e, 2))
        assertEquals("Änderung sichern", VereinLogik.aenderungKnopf(event("mein_stand" to "wartend"), 2))
        assertEquals("Wirklich abmelden?", VereinLogik.abmeldenFrage(e, vorher))
        assertEquals(
            "Der Anmeldeschluss ist vorbei – die Gebühr bleibt trotzdem fällig. Wirklich abmelden?",
            VereinLogik.abmeldenFrage(e, nachSchluss),
        )
        assertEquals("Wirklich abmelden?", VereinLogik.abmeldenFrage(event("mein_stand" to "wartend"), nachSchluss))
        assertEquals("je 18,00 €", VereinLogik.begleitHinweis(e))
        assertEquals("Familie, Freunde", VereinLogik.begleitHinweis(event("gebuehr_cent" to null)))
        assertEquals(
            "Auch für Begleitpersonen. Die Gebühr wird nach dem Anmeldeschluss fällig und per Lastschrift eingezogen.",
            VereinLogik.preisHinweis(e, vorher),
        )
        assertTrue(VereinLogik.wartelisteVorab(2).startsWith("Für euch alle ist gerade kein Platz frei"))
        assertTrue(VereinLogik.wartelisteVorab(0).startsWith("Für dich ist gerade kein Platz frei"))
    }

    @Test
    fun nichtsZuTun() {
        assertEquals("Diese Veranstaltung ist abgesagt.", VereinLogik.nichtsZuTun(event("stand" to "abgesagt"), vorher))
        assertEquals("Diese Veranstaltung ist vorbei.", VereinLogik.nichtsZuTun(event(), danach))
        assertEquals(
            "Ohne Anmeldung – komm einfach vorbei.",
            VereinLogik.nichtsZuTun(event("mit_anmeldung" to false), vorher),
        )
        assertEquals("Der Anmeldeschluss ist vorbei.", VereinLogik.nichtsZuTun(event(), nachSchluss))
        assertEquals(
            "Die Veranstaltung läuft schon.",
            VereinLogik.nichtsZuTun(event(), Zeit.datum("2026-11-06T19:00:00Z")!!),
        )
    }

    @Test
    fun marken() {
        assertEquals(listOf("Fest"), VereinLogik.marken(event(), vorher).map { it.text })
        assertEquals(listOf("Fest", "Abgeschlossen"), VereinLogik.marken(event(), danach).map { it.text })
        assertEquals(listOf("Fest", "Abgesagt"), VereinLogik.marken(event("stand" to "abgesagt"), vorher).map { it.text })
    }

    @Test
    fun kartenBeschreibung() {
        val voll = event("personen" to 80)
        assertFalse(Veranstaltungen.eventKartenZeile(voll, vorher).contains("Warteliste"))
        assertTrue(Veranstaltungen.eventKartenZeile(voll, vorher).contains("ausgebucht"))
        assertEquals("Saisonabschlussfest, Fr 19–23:30 Uhr · Clubhaus, Angemeldet · 2", VereinLogik.kartenBeschreibung(event(), vorher))
        val offen = event("mein_stand" to null)
        assertEquals("Saisonabschlussfest, Fr 19–23:30 Uhr · Clubhaus", VereinLogik.kartenBeschreibung(offen, vorher))
        assertEquals(
            "Saisonabschlussfest, Fr 19–23:30 Uhr · Clubhaus, Anmelden",
            VereinLogik.kartenBeschreibung(offen, vorher, aufforderung = true),
        )
    }

    @Test
    fun reiterAusGemerktem() {
        assertEquals(VereinReiter.GETRAENKE, VereinReiter.aus(null))
        assertEquals(VereinReiter.GETRAENKE, VereinReiter.aus("quatsch"))
        assertEquals(VereinReiter.VERANSTALTUNGEN, VereinReiter.aus("veranstaltungen"))
        assertEquals(VereinReiter.ARBEITSDIENST, VereinReiter.aus("arbeitsdienst"))
        assertEquals(listOf("Getränke", "Veranstaltungen", "Arbeitsdienst"), VereinReiter.entries.map { it.label })
    }

    // ---- iOS-Stil (TCM-43) ----

    /** Je Kategorie eine Gruppe in der Reihenfolge der Karte; getraenk/speise als Titel. */
    @Test
    fun kartengruppen() {
        val karte = listOf(
            Getraenk("w", "Wasser", "getraenk", preisCent = 150),
            Getraenk("b", "Brezel", "speise", preisCent = 120),
            Getraenk("c", "Cola", "getraenk", preisCent = 200),
            Getraenk("x", "Sekt", "sonder", preisCent = 900),
            Getraenk("o", "Ohne", null, preisCent = 100),
        )
        val g = VereinLogik.kartengruppen(karte)
        assertEquals(listOf("Getränke", "Essen & Snacks", "sonder", "Weiteres"), g.map { it.titel })
        assertEquals(listOf("w", "c"), g[0].artikel.map { it.id })
        // Nur eine Kategorie (oder keine): eine Gruppe "Getränkekarte"
        val eine = VereinLogik.kartengruppen(karte.filter { it.kategorie == "getraenk" })
        assertEquals(listOf("Getränkekarte"), eine.map { it.titel })
        assertEquals(2, eine.single().artikel.size)
        assertEquals(emptyList<VereinLogik.Kartengruppe>(), VereinLogik.kartengruppen(emptyList()))
    }

    @Test
    fun monatszeile() {
        assertEquals("1 Entnahme", VereinLogik.entnahmenKurz(1))
        assertEquals("0 Entnahmen", VereinLogik.entnahmenKurz(0))
        assertEquals("3 Entnahmen", VereinLogik.entnahmenKurz(3))
    }

    /** Arbeitsdienste stehen im eigenen Reiter, nicht unter "Veranstaltungen". */
    @Test
    fun arbeitsdienstGetrennt() {
        val dienst = event("id" to "d", "art" to "arbeitseinsatz", "stunden" to 4)
        val liste = listOf(event(), dienst, event("id" to "t", "art" to "termin"))
        assertEquals(listOf("fest", "t"), VereinLogik.ohneArbeitsdienst(liste).map { it.id })
        assertEquals(listOf("d"), VereinLogik.einsaetze(liste).map { it.id })
        assertEquals("+4 h", VereinLogik.einsatzStunden(dienst, vorbei = false))
        assertNull("vorbei", VereinLogik.einsatzStunden(dienst, vorbei = true))
        assertNull("kein Arbeitsdienst", VereinLogik.einsatzStunden(event("stunden" to 2), vorbei = false))
        assertNull("ohne Stunden", VereinLogik.einsatzStunden(event("art" to "arbeitseinsatz"), vorbei = false))
    }

    @Test
    fun geplanteStunden() {
        val dienst = event("art" to "arbeitseinsatz", "stunden" to 3)
        val liste = listOf(
            dienst, dienst.copy(meinStand = "wartend"), dienst.copy(stand = "abgesagt"),
            dienst.copy(beginn = "2026-10-19T12:00:00Z"), dienst.copy(beginn = "2026-12-31T23:30:00Z"),
        )
        assertEquals(3.0, VereinLogik.geplanteStunden(liste, 2026, vorher), 0.001)
    }

    /** Ohne Mitgliedschaft steht der eigene Stand nur da, wenn es einen gibt. */
    @Test
    fun standOhneMitgliedschaft() {
        val leer = ArbeitsdienstZeile(jahr = 2026, soll = 0.0, ist = 0.0, fehlend = 0.0)
        val ohne = Abschnitt.Wert(emptyList<ArbeitsdienstEintrag>())
        assertFalse(VereinLogik.hatStand(Abschnitt.Wert(leer), ohne))
        assertFalse(VereinLogik.hatStand(Abschnitt.Wert(null), ohne))
        assertTrue(VereinLogik.hatStand(Abschnitt.Wert(leer.copy(soll = 8.0)), ohne))
        assertTrue(VereinLogik.hatStand(Abschnitt.Wert(leer.copy(abgerechnet = true)), ohne))
        assertTrue(VereinLogik.hatStand(Abschnitt.Wert(leer), Abschnitt.Wert(listOf(ArbeitsdienstEintrag(id = "a", stunden = 3.0)))))
        assertTrue(VereinLogik.hatStand(Abschnitt.Fehler("Keine Verbindung."), ohne))
    }

    @Test
    fun arbeitsdienstTexte() {
        // Berliner Zeit: Silvester 23:30 UTC ist schon das neue Jahr.
        assertEquals(2027, VereinLogik.jahr(Zeit.datum("2026-12-31T23:30:00Z")!!))
        assertEquals(2026, VereinLogik.jahr(vorher))
        assertEquals("Kommende Einsätze · November 2026", VereinLogik.einsatzKopf(0, false, "November 2026"))
        assertEquals("Vergangene Einsätze · März 2026", VereinLogik.einsatzKopf(0, true, "März 2026"))
        assertEquals("Dezember 2026", VereinLogik.einsatzKopf(1, false, "Dezember 2026"))

        // Eintraege erfasst der Vorstand; sie gelten als bestaetigt, die Zeile nennt nur den Tag.
        val eintrag = ArbeitsdienstEintrag("w1", 3.0, "2026-03-15", "Plätze abziehen")
        assertEquals("15.03.", VereinLogik.eintragZeile(eintrag))
        assertEquals("", VereinLogik.eintragZeile(ArbeitsdienstEintrag("w2")))
        assertEquals("Plätze abziehen", VereinLogik.eintragTitel(eintrag))
        assertEquals("Arbeitsdienst", VereinLogik.eintragTitel(eintrag.copy(beschreibung = "")))
        // Stunden sind ganze Zahlen.
        assertEquals("3 h", VereinLogik.eintragStunden(eintrag))
    }

    /** Aus dem Konto: der Reiter Arbeitsdienst; die Getraenke erinnern dabei an den Korb. */
    @Test
    fun zielArbeitsdienst() {
        val speicher = Speicher()
        val z = VereinZustand(speicher)
        z.karte = listOf(Getraenk("bier", "Bier", preisCent = 250))
        z.korb = mapOf("bier" to 1)
        z.oeffne(VereinZiel.Arbeitsdienst)
        assertEquals(VereinReiter.ARBEITSDIENST, z.reiter)
        assertEquals("arbeitsdienst", speicher.wert)
        assertEquals(VereinLogik.erinnerung(1, 250), z.erinnerung)
        assertEquals(VereinReiter.ARBEITSDIENST, VereinZustand(Speicher("arbeitsdienst")).reiter)
    }

    // ---- Korb und Erinnerung ----

    private class Speicher(var wert: String? = null) : Reiterspeicher {
        override fun lesen() = wert

        override fun schreiben(wert: String) {
            this.wert = wert
        }
    }

    @Test
    fun erinnerungNurMitVollemKorb() {
        val speicher = Speicher()
        val z = VereinZustand(speicher)
        assertEquals(VereinReiter.GETRAENKE, z.reiter)
        z.karte = json.decodeFromString(
            """[{"id":"bier","name":"Bier","preis_cent":250},{"id":"wasser","name":"Wasser","preis_cent":150}]""",
        )

        z.wechsle(VereinReiter.VERANSTALTUNGEN)
        assertNull("leerer Korb: keine Rueckfrage", z.erinnerung)

        z.wechsle(VereinReiter.GETRAENKE)
        z.korb = mapOf("bier" to 2, "wasser" to 1, "weg" to 3)
        assertEquals(3 to 650, z.korbSumme)
        z.wechsle(VereinReiter.VERANSTALTUNGEN)
        assertEquals(VereinLogik.erinnerung(3, 650), z.erinnerung)
        assertEquals("der Korb bleibt", 2, z.korb["bier"])
        assertEquals("veranstaltungen", speicher.wert)

        z.erinnerung = null
        z.oeffne(VereinZiel.Veranstaltung("e1"))
        assertNull("schon auf den Veranstaltungen: keine neue Rueckfrage", z.erinnerung)
        z.oeffne(VereinZiel.Getraenke)
        assertEquals(VereinReiter.GETRAENKE, z.reiter)
        assertEquals("getraenke", speicher.wert)
    }

    @Test
    fun gemerkterReiterGiltBeimStart() {
        assertEquals(VereinReiter.VERANSTALTUNGEN, VereinZustand(Speicher("veranstaltungen")).reiter)
    }

    @Test
    fun erinnerungAmTabWechsel() {
        val z = VereinZustand(Speicher())
        z.karte = listOf(Getraenk("bier", "Bier", preisCent = 250))
        z.erinnereAnKorb()
        assertNull(z.erinnerung)
        z.korb = Getraenke.changeBasket(z.korb, "bier", 1)
        z.erinnereAnKorb()
        assertEquals("1 Getränk (2,50 €) ist noch nicht eingetragen. Gebucht wird erst mit „Eintragen“ – die Auswahl bleibt gemerkt.", z.erinnerung)
    }

    // ---- Entwurf (wie VereinLogikTests der iOS-App) ----

    @Test
    fun artikelSymbolNachNameUndKategorie() {
        assertEquals(ArtikelSymbol.GLAS, VereinLogik.artikelSymbol(Getraenk("1", "Pils 0,5", "getraenk")))
        assertEquals(ArtikelSymbol.GLAS, VereinLogik.artikelSymbol(Getraenk("2", "Weinschorle", "getraenk")))
        assertEquals(ArtikelSymbol.FLASCHE, VereinLogik.artikelSymbol(Getraenk("3", "Wasser spritzig", "getraenk")))
        assertEquals(ArtikelSymbol.TASSE, VereinLogik.artikelSymbol(Getraenk("4", "Kaffee", "getraenk")))
        assertEquals(ArtikelSymbol.BESTECK, VereinLogik.artikelSymbol(Getraenk("5", "Bierwurst", "speise")))
        assertEquals(ArtikelSymbol.FLASCHE, VereinLogik.artikelSymbol(Getraenk("6", null, null)))
    }

    @Test
    fun entnahmenJeTagInBerlinerZeit() {
        val jetzt = Instant.parse("2026-11-26T10:00:00Z")
        fun g(id: String, zeit: String?) = EigenesGetraenk(id, "Bier", angelegtAm = zeit, quelle = "app")
        val tage = VereinLogik.nachTag(
            listOf(
                g("a", "2026-11-26T08:00:00Z"),
                g("b", "2026-11-25T23:30:00Z"), // in Berlin schon der 26.
                g("c", "2026-11-25T12:00:00Z"),
                g("d", "2026-11-19T17:05:00Z"),
            ),
            jetzt,
        )
        assertEquals(listOf("Heute", "Gestern", "Do, 19. November"), tage.map { it.first })
        assertEquals(listOf("a", "b"), tage[0].second.map { it.id })
        assertEquals("18:05 · App", VereinLogik.entnahmeUhrzeit(g("d", "2026-11-19T17:05:00Z")))
        assertEquals("App", VereinLogik.entnahmeUhrzeit(g("e", null)))
    }

    @Test
    fun eckdatenUndFuss() {
        val e = event()
        assertEquals(VereinLogik.tagUndUhr(e).first + " · " + VereinLogik.tagUndUhr(e).second,
            Veranstaltungen.eventLangeZeit(e.beginn, e.ende))
        // 22:59 UTC ist nach der Zeitumstellung 23:59 in Berlin, noch der 30.
        assertEquals("30. Oktober", VereinLogik.tagLang("2026-10-30T22:59:00+00:00"))
        assertEquals("Noch 18 Plätze frei", VereinLogik.platzText(e))
        assertEquals("Ausgebucht", VereinLogik.platzText(event("personen" to 80)))
        assertEquals("Noch 1 Platz frei", VereinLogik.platzText(event("personen" to 79)))
        assertEquals("18,00\u00a0€ p. P.", VereinLogik.fussTitel(e))
        assertEquals("+3 h Arbeitsdienst", VereinLogik.fussTitel(event("art" to "arbeitseinsatz", "gebuehr_cent" to null, "stunden" to 3)))
        assertEquals("Kostenlos", VereinLogik.fussTitel(event("gebuehr_cent" to 0)))
        assertEquals(
            "Saisonabschlussfest\n${Veranstaltungen.eventZeitText(e.beginn, e.ende)}\nClubhaus\nTC Muckensturm",
            VereinLogik.teilenText(e),
        )
        assertEquals(2, VereinLogik.teilenText(event("ort" to " ", "titel" to null)).lines().size)
    }

    /** N-b (Teil 22): der Hinweis nennt die Minuten aus getraenkekarte.storno_minuten, wie im Web. */
    @Test
    fun stornoHinweisMitMinuten() {
        assertEquals(
            "Eine Entnahme lässt sich 15 Minuten lang selbst zurücknehmen. Danach hilft der Vorstand weiter.",
            VereinLogik.stornoHinweis(15),
        )
        assertEquals(
            "Eine Entnahme lässt sich 1 Minute lang selbst zurücknehmen. Danach hilft der Vorstand weiter.",
            VereinLogik.stornoHinweis(1),
        )
        // Fehlt der Wert, bleibt der Satz ohne Zahl.
        val ohne = "Eine Entnahme lässt sich kurz nach dem Eintragen selbst zurücknehmen. Danach hilft der Vorstand weiter."
        assertEquals(ohne, VereinLogik.stornoHinweis(null))
        // Teil 24, Y-a: bei 0 laesst sich nichts selbst zuruecknehmen.
        assertEquals("Eine Entnahme nimmt der Vorstand zurück.", VereinLogik.stornoHinweis(0))
        val karte = listOf(Getraenk("a"), Getraenk("b", stornoMinuten = 20))
        assertEquals(20, VereinLogik.stornoMinuten(karte))
        assertEquals(null, VereinLogik.stornoMinuten(listOf(Getraenk("a"))))
    }

    /**
     * N-f (Teil 22): Die Datenbank nimmt nur noch ganze Stunden an (Teil 21, S5).
     * Sie stehen ohne Komma da, auch wenn sie als numeric-Text ("4.0") kommen;
     * Bruchstunden aus Altbestand zeigt der Formatierer wie die Golden Files.
     */
    @Test
    fun ganzeArbeitsstunden() {
        val json = Json { ignoreUnknownKeys = true }
        val eintrag = json.decodeFromString<ArbeitsdienstEintrag>("""{"id":"w","stunden":"4.0"}""")
        assertEquals("4 h", VereinLogik.eintragStunden(eintrag))
        assertEquals("1 h", VereinLogik.eintragStunden(ArbeitsdienstEintrag("w", 1.0)))
        assertEquals("2 Stunden", Arbeitsdienst.stundenAnzahl(2.0))
        assertEquals("1 Stunde", Arbeitsdienst.stundenAnzahl(1.0))
        assertEquals("2,5", Veranstaltungen.stundenText(2.5))
    }
}
