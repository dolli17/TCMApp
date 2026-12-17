package de.tcmuckensturm.app.bildschirme.plaetze

import androidx.compose.ui.unit.dp
import de.tcmuckensturm.app.daten.Kontingent
import de.tcmuckensturm.app.daten.Mitglied
import de.tcmuckensturm.app.daten.SupabaseVerbindung
import de.tcmuckensturm.app.daten.TagesBelegung
import de.tcmuckensturm.app.daten.testIch
import de.tcmuckensturm.kern.BookingTypeInfo
import de.tcmuckensturm.kern.Geld
import de.tcmuckensturm.kern.Platzplan
import de.tcmuckensturm.kern.PostgresFehler
import de.tcmuckensturm.kern.Startseite
import de.tcmuckensturm.kern.SuchFuer
import de.tcmuckensturm.kern.Suchfilter
import de.tcmuckensturm.kern.TimelineKind
import de.tcmuckensturm.kern.Zeit
import java.time.Duration
import java.time.Instant
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Texte und Entscheidungen des Tabs Plaetze (PlaetzeLogik, Verwalten) - wie PlaetzeLogikTests der iOS-App. */
class PlaetzeLogikTest {
    /** Eine Belegung aus day_schedule; `felder` ueberschreibt die Vorgaben. */
    private fun belegung(vararg felder: Pair<String, Any?>): TagesBelegung {
        val json = buildJsonObject {
            put("belegung_id", JsonPrimitive("b1"))
            put("platz_id", JsonPrimitive("c1"))
            put("beginn", JsonPrimitive("2026-10-29T16:00:00Z"))
            put("ende", JsonPrimitive("2026-10-29T17:00:00Z"))
            put("sorte", JsonPrimitive("buchung"))
        }.toMutableMap()
        for ((k, v) in felder) {
            json[k] = when (v) {
                null -> kotlinx.serialization.json.JsonNull
                is String -> JsonPrimitive(v)
                is Boolean -> JsonPrimitive(v)
                is Int -> JsonPrimitive(v)
                is Double -> JsonPrimitive(v)
                else -> error("Unbekannter Typ $v")
            }
        }
        return SupabaseVerbindung.json.decodeFromJsonElement(TagesBelegung.serializer(), JsonObject(json))
    }

    /** Donnerstag, 29.10.2026, 15:00 Berlin (Winterzeit) */
    private val jetzt = Zeit.datum("2026-10-29T14:00:00Z")!!

    // ---- Tage -------------------------------------------------------------------

    @Test
    fun tage() {
        assertEquals(listOf("2026-10-29", "2026-10-30", "2026-10-31", "2026-11-01"), PlaetzeLogik.tage("2026-10-29", 3))
        assertEquals(listOf("2026-12-31", "2027-01-01"), PlaetzeLogik.tage("2026-12-31", 1))
        // Ueber die Zeitumstellung hinweg bleibt es ein Kalendertag.
        assertEquals("2026-10-25", PlaetzeLogik.verschiebe("2026-10-24", 1))
        assertEquals("2026-03-28", PlaetzeLogik.verschiebe("2026-03-29", -1))
    }

    @Test
    fun tageszeile() {
        assertEquals("Heute, 29.10.", PlaetzeLogik.tageszeile("2026-10-29", "2026-10-29"))
        assertEquals("Morgen, 30.10.", PlaetzeLogik.tageszeile("2026-10-30", "2026-10-29"))
        assertEquals("Sa., 31.10.", PlaetzeLogik.tageszeile("2026-10-31", "2026-10-29"))
        assertEquals("Donnerstag, 05. November", PlaetzeLogik.lesbar("2026-11-05"))
        assertEquals("Montag, 28.09.", PlaetzeLogik.tagText("2026-09-28"))
        assertEquals("MO", PlaetzeLogik.kachel("2026-09-28").wochentag)
        assertEquals(28, PlaetzeLogik.kachel("2026-09-28").tag)
        assertEquals("HEUTE", PlaetzeLogik.kachel("2026-09-28", heute = "2026-09-28").wochentag)
    }

    @Test
    fun kopfzeile() {
        assertEquals("8 Plätze · 08 bis 21 Uhr", PlaetzeLogik.kopfzeile(8, 8 * 60, 21 * 60))
        assertEquals("1 Platz · 07:30 bis 22 Uhr", PlaetzeLogik.kopfzeile(1, 7 * 60 + 30, 22 * 60))
        assertNull(PlaetzeLogik.kopfzeile(0, 8 * 60, 21 * 60))
    }

    /** Spalten mindestens 34 breit; passen nicht alle, wischt man (ios-stil.md, Abschnitt 6). */
    @Test
    fun rasterSpalten() {
        // 412 breit, Rand 2 x 16: 380 fuer das Raster; Zeitspalte 38 + 1: 341 / 8 = 42
        assertEquals(42.dp, RasterMass.spalte(380.dp, 8))
        assertTrue(RasterMass.passt(380.dp, 8))
        // 320 breit: 288 - 39 = 249 / 8 = 31 -> 34, und es passt nicht mehr
        assertEquals(34.dp, RasterMass.spalte(288.dp, 8))
        assertFalse(RasterMass.passt(288.dp, 8))
        assertFalse(RasterMass.passt(0.dp, 4))
        assertEquals(64.dp, RasterMass.px(60))
    }

    // ---- Kontingent und Plan ------------------------------------------------------

    @Test
    fun kontingent() {
        assertNull(PlaetzeLogik.kontingentText(Kontingent(belegt = 3, erlaubt = 0)))
        assertFalse(PlaetzeLogik.kontingentAus(Kontingent(belegt = 3, erlaubt = 0)))
        assertTrue(PlaetzeLogik.kontingentAus(Kontingent(belegt = 2, erlaubt = 2)))
        assertEquals(
            "Kontingent: 1 von 2 offenen Buchungen. Buchungen, bei denen du als Mitspieler eingetragen bist, zählen mit.",
            PlaetzeLogik.kontingentText(Kontingent(belegt = 1, erlaubt = 2)),
        )
    }

    @Test
    fun kontingentEinesKindesNenntSeinenNamen() {
        assertEquals(
            "Kontingent von Kai: 2 von 2 offenen Buchungen. Buchungen, bei denen Kai als Mitspieler eingetragen ist, zählen mit.",
            PlaetzeLogik.kontingentText(Kontingent(belegt = 2, erlaubt = 2), von = "Kai"),
        )
        assertEquals("Das Kontingent von Kai ist ausgeschöpft.", PlaetzeLogik.kontingentAusText("Kai"))
        assertEquals("Dein Kontingent ist ausgeschöpft.", PlaetzeLogik.kontingentAusText())
    }

    @Test
    fun oeffnebar() {
        val sperre = belegung("sorte" to "sperrung")
        assertFalse(PlaetzeLogik.oeffnebar(sperre, darfPlaetze = false))
        assertTrue(PlaetzeLogik.oeffnebar(sperre, darfPlaetze = true))
        assertTrue(PlaetzeLogik.oeffnebar(belegung(), darfPlaetze = false))
        // Ein Training ist eine Serie, keine Sperrung: ansehen darf jeder.
        assertTrue(PlaetzeLogik.oeffnebar(belegung("sorte" to "sperrung", "serie_id" to "s"), darfPlaetze = false))
    }

    @Test
    fun eingetragenIstEigen() {
        // Mitspieler gesucht, man hat sich eingetragen: im Plan "Du", nicht fremd.
        val voll = belegung("sucht_mitspieler" to true, "frei" to 0, "bin_dabei" to true, "ist_eigene" to false)
        assertEquals(TimelineKind.EIGEN, Startseite.occupancyKind(voll))
        assertEquals("Du", Platzplan.occupancyLabel(voll).title)
        val offen = belegung("sucht_mitspieler" to true, "frei" to 1, "bin_dabei" to true, "ist_eigene" to false)
        assertEquals(TimelineKind.EIGEN, Startseite.occupancyKind(offen))
        assertEquals(TimelineKind.BELEGT, Startseite.occupancyKind(belegung("bin_dabei" to false)))
    }

    @Test
    fun vorbeiBis() {
        // 08:00 bis 21:00, jetzt 14:10
        fun bis(tag: String, jetztMin: Int = 850) = PlaetzeLogik.vorbeiBis(tag, "2026-10-29", jetztMin, 480, 1260)
        assertEquals(1260, bis("2026-10-28"))
        assertEquals(850, bis("2026-10-29"))
        assertEquals(480, bis("2026-10-30"))
        // Vor der Oeffnung nichts, nach Schluss alles
        assertEquals(480, bis("2026-10-29", 400))
        assertEquals(1260, bis("2026-10-29", 1300))
    }

    @Test
    fun startzeitenUndStunde() {
        // 17:30-18:30 belegt: um 16 Uhr gehen beide Haelften, um 17 Uhr keine, um 18 Uhr nur 18:30.
        val b = belegung("beginn" to "2026-10-29T16:30:00Z", "ende" to "2026-10-29T17:30:00Z")
        fun zeiten(stunde: Int) = PlaetzeLogik.startzeiten("2026-10-29", "c1", stunde, 60, 30, 60, 1260, listOf(b), 7, jetzt)
        assertEquals(listOf(960, 990), zeiten(960))
        assertEquals(emptyList<Int>(), zeiten(1020))
        assertEquals(listOf(1110), zeiten(1080))
        assertEquals(1020, PlaetzeLogik.stunde(1050, oeffnung = 480, anzeige = 60))
        assertEquals(1020, PlaetzeLogik.stunde(1020, oeffnung = 480, anzeige = 60))
    }

    @Test
    fun platzNummer() {
        assertEquals("3", PlaetzeLogik.platzNummer("Platz 3", "P3"))
        assertEquals("CC", PlaetzeLogik.platzNummer("Center Court", "CC"))
    }

    @Test
    fun drossel() {
        val t0 = Instant.ofEpochSecond(1000)
        assertEquals(Duration.ZERO, PlaetzeLogik.drosselWartezeit(t0, null))
        assertEquals(Duration.ofMillis(700), PlaetzeLogik.drosselWartezeit(t0.plusMillis(300), t0))
        assertEquals(Duration.ZERO, PlaetzeLogik.drosselWartezeit(t0.plusMillis(1500), t0))
    }

    @Test
    fun freiText() {
        assertEquals("voll", PlaetzeLogik.freiText(0))
        assertEquals("2 frei", PlaetzeLogik.freiText(2))
        assertEquals("1 Platz frei", PlaetzeLogik.freiLabel(1))
        assertEquals("3 Plätze frei", PlaetzeLogik.freiLabel(3))
    }

    // ---- Buchungsblatt --------------------------------------------------------------

    private val einzel = BookingTypeInfo("einzel", "Einzel", 60, minPlayers = 2, maxPlayers = 2, requiresPartner = true)
    private val doppel = BookingTypeInfo("doppel", "Doppel", 90, minPlayers = 3, maxPlayers = 4, requiresPartner = true)

    @Test
    fun buchenHinweis() {
        val einschalten = "Noch 1 Mitspieler wählen – oder „Mitspieler gesucht“ einschalten."
        assertEquals(einschalten, PlaetzeLogik.buchenHinweis(einzel, 0, 0, sucht = false))
        assertNull(PlaetzeLogik.buchenHinweis(einzel, 0, 0, sucht = true))
        assertNull(PlaetzeLogik.buchenHinweis(einzel, 1, 0, sucht = false))
        assertEquals(einschalten, PlaetzeLogik.buchenHinweis(doppel, 1, 0, sucht = false))
        assertNull(PlaetzeLogik.buchenHinweis(doppel, 1, 1, sucht = false))
        assertNull(PlaetzeLogik.buchenHinweis(null, 0, 0, sucht = false))
    }

    @Test
    fun kuerze() {
        val k = PlaetzeLogik.kuerze(listOf("a", "b"), listOf("Gast"), maxPlayers = 2)
        assertEquals(listOf("a"), k.mitglieder)
        assertEquals(emptyList<String>(), k.gaeste)
        assertEquals(2, PlaetzeLogik.kuerze(listOf("a"), listOf("Gast", "Gast", "Gast"), maxPlayers = 4).gaeste.size)
    }

    @Test
    fun treffer() {
        val verzeichnis = listOf(
            Mitglied("1", "Eva", "Muster"),
            Mitglied("2", "Max", "Mustermann"),
            Mitglied("3", "Jonas", "Berg"),
        )
        assertEquals(listOf("1", "2"), PlaetzeLogik.treffer("must", verzeichnis, emptyList()).map { it.id })
        assertEquals(listOf("1"), PlaetzeLogik.treffer("Muster Eva", verzeichnis, emptyList()).map { it.id })
        assertEquals(listOf("2"), PlaetzeLogik.treffer("must", verzeichnis, listOf("1")).map { it.id })
        assertEquals(emptyList<Mitglied>(), PlaetzeLogik.treffer("  ", verzeichnis, emptyList()))
        // Hoechstens sechs Treffer
        val viele = (1..10).map { Mitglied("$it", "Anna", "Nummer $it") }
        assertEquals(PlaetzeLogik.TREFFER_MAX, PlaetzeLogik.treffer("anna", viele, emptyList()).size)
    }

    @Test
    fun gast() {
        assertEquals("Gast", PlaetzeLogik.gastText(0))
        assertEquals("Gast · 5,00 €", PlaetzeLogik.gastText(500))
        assertEquals(
            "Für jeden Gast werden 5,00 € berechnet und mit der nächsten Lastschrift eingezogen.",
            PlaetzeLogik.gastHinweis(500),
        )
    }

    @Test
    fun sperrTexte() {
        assertEquals(3, PlaetzeLogik.kollisionen("3 Buchungen liegen in diesem Zeitraum. Bestätige das Verdrängen."))
        assertNull(PlaetzeLogik.kollisionen("Dafür fehlt dir die Berechtigung."))
        assertEquals("1 Buchung verdrängen", PlaetzeLogik.verdraengenText(1))
        assertEquals("2 Buchungen verdrängen", PlaetzeLogik.verdraengenText(2))
        assertEquals("Sperrung geändert.", PlaetzeLogik.sperreGeaendert(0))
        assertEquals("Sperrung geändert, 1 Buchung verdrängt.", PlaetzeLogik.sperreGeaendert(1))
        assertEquals("1 Buchung liegt im Weg. Sie wird abgesagt, die Mitglieder bekommen Bescheid.", PlaetzeLogik.imWegText(1))
    }

    // ---- Verwalten ----------------------------------------------------------------------

    @Test
    fun eigeneBuchungVorBeginn() {
        val b = belegung("ist_eigene" to true, "art_name" to "Einzel", "sucht_mitspieler" to true, "frei" to 1)
        val v = Verwalten(b, darfPlaetze = false, jetzt = jetzt)
        assertTrue(v.darfVerwalten)
        assertFalse(v.kannMitspielen)
        assertFalse(v.kannUmsetzen)
        assertFalse(v.grundNoetig)
        assertEquals("Einzel · gebucht von dir", v.untertitel)
        assertEquals("Buchung stornieren", v.stornoText(bestaetigen = false))
        assertEquals("Wirklich stornieren", v.stornoText(bestaetigen = true))
        assertEquals("Hier wird noch ein Mitspieler gesucht.", Verwalten.suchtText(b))
    }

    @Test
    fun fremdeBuchungMitspielen() {
        val b = belegung("bucher_name" to "Eva Muster", "art_name" to "Doppel", "sucht_mitspieler" to true, "frei" to 2)
        val v = Verwalten(b, darfPlaetze = false, jetzt = jetzt)
        assertFalse(v.darfVerwalten)
        assertTrue(v.kannMitspielen)
        assertEquals("Doppel · gebucht von Eva Muster", v.untertitel)
        assertEquals("Hier werden noch 2 Mitspieler gesucht.", Verwalten.suchtText(b))
        // Schon eingetragen: nicht noch einmal mitspielen.
        val dabei = belegung("sucht_mitspieler" to true, "frei" to 1, "bin_dabei" to true)
        assertFalse(Verwalten(dabei, darfPlaetze = false, jetzt = jetzt).kannMitspielen)
    }

    /** TCM-120: tagesplan verbirgt Bucher und Spieler - "Gebucht" statt eines Namens, keine Aktionen. */
    @Test
    fun fremdeBuchungOhneNamen() {
        val b = belegung(
            "bucher_id" to null, "bucher_name" to null, "art_name" to "Einzel", "ist_eigene" to false,
            "bin_dabei" to false, "sucht_mitspieler" to false, "frei" to 0,
        )
        assertTrue(Platzplan.namenVerborgen(b))
        val v = Verwalten(b, darfPlaetze = false, jetzt = jetzt)
        assertTrue(v.namenVerborgen)
        assertFalse(v.darfVerwalten)
        assertFalse(v.kannMitspielen)
        assertFalse(v.kannUmsetzen)
        assertEquals("Einzel · gebucht", v.untertitel)
        assertNull(Verwalten.suchtText(b))

        val l = Platzplan.occupancyLabel(b)
        assertEquals(TimelineKind.BELEGT, l.art)
        assertEquals("Gebucht", l.title)
        assertEquals("Einzel", l.detail)
        assertEquals("17:00 bis 18:00 Uhr, gebucht, Einzel", l.spoken)

        // Mit Namen bleibt alles wie bisher.
        val mit = belegung("bucher_id" to "m2", "bucher_name" to "Eva Muster", "art_name" to "Einzel")
        assertFalse(Verwalten(mit, darfPlaetze = false, jetzt = jetzt).namenVerborgen)
        assertEquals("Eva Muster", Platzplan.occupancyLabel(mit).title)
        // Sperrungen haben nie einen Bucher und gelten nicht als verborgen.
        assertFalse(Platzplan.namenVerborgen(belegung("sorte" to "sperrung", "art_name" to "Platzpflege")))
    }

    /** Ohne Namen schliesst die Sicht des Kreises nichts: weder eigen noch dabei, kein Kind. */
    @Test
    fun kreisPlanOhneNamen() {
        val ich = testIch(weitere = listOf(PlatzAttrappe.KAI))
        val (plan, fuer) = PlaetzeModell.kreisPlan(ich, listOf(PlatzAttrappe.OHNE_NAMEN))
        assertEquals(false, plan.single().istEigene)
        assertEquals(false, plan.single().binDabei)
        assertTrue(fuer.isEmpty())
    }

    @Test
    fun platzrechte() {
        val fremd = belegung("bucher_name" to "Eva Muster", "art_name" to "Einzel")
        val v = Verwalten(fremd, darfPlaetze = true, jetzt = jetzt)
        assertTrue(v.darfVerwalten)
        assertTrue(v.kannUmsetzen)
        assertTrue(v.grundNoetig)

        val s = Verwalten(belegung("sorte" to "sperrung", "art_name" to "Platzpflege", "titel" to "Regen"), true, jetzt)
        assertTrue(s.nurStorno)
        assertTrue(s.kannSperreAendern)
        assertFalse(s.kannUmsetzen)
        assertFalse(s.grundNoetig)
        assertFalse(s.grundFeld)
        assertEquals("Gesperrt · Platzpflege", s.untertitel)
        assertEquals("Sperrung aufheben", s.stornoText(bestaetigen = false))
        assertEquals("Wirklich aufheben", s.stornoText(bestaetigen = true))

        val training = belegung("sorte" to "sperrung", "serie_id" to "s1", "titel" to "Training", "art_name" to "Training")
        val t = Verwalten(training, darfPlaetze = true, jetzt = jetzt)
        assertTrue(t.serientermin)
        assertFalse(t.kannSperreAendern)
        assertTrue(t.grundFeld)
        assertEquals("Training · Serientermin", t.untertitel)
        assertEquals("Fällt diese Woche aus", t.stornoText(bestaetigen = false))
        assertEquals("Termin wirklich absagen", t.stornoText(bestaetigen = true))
    }

    @Test
    fun nachBeginn() {
        // Laeuft seit 14:30 Berlin: der Bucher darf nichts mehr, Platzrechte schon.
        val b = belegung("ist_eigene" to true, "beginn" to "2026-10-29T13:30:00Z", "ende" to "2026-10-29T14:30:00Z")
        assertFalse(Verwalten(b, darfPlaetze = false, jetzt = jetzt).darfVerwalten)
        assertTrue(Verwalten(b, darfPlaetze = false, jetzt = jetzt).laeuftSchon)
        assertTrue(Verwalten(b, darfPlaetze = true, jetzt = jetzt).darfVerwalten)
        assertTrue(Verwalten(b, darfPlaetze = true, jetzt = jetzt).kannUmsetzen)
    }

    @Test
    fun sperrZeit() {
        val z = Platzplan.sperrZeit(belegung("beginn" to "2026-10-29T21:00:00Z", "ende" to "2026-10-30T01:00:00Z"))
        assertEquals(22 * 60, z.von)
        assertEquals(24 * 60, z.bis)
    }

    // ---- Lesen ----------------------------------------------------------------------------

    @Test
    fun kontingentUndMitglied() {
        val json = SupabaseVerbindung.json
        assertEquals(Kontingent(1, 2), json.decodeFromString<List<Kontingent>>("""[{"belegt":1,"erlaubt":2}]""").first())
        assertEquals(Kontingent.LEER, json.decodeFromString<Kontingent>("""{"belegt":null,"erlaubt":null}"""))
        val m = json.decodeFromString<List<Mitglied>>("""[{"id":"x","vorname":"Eva","nachname":"Muster"}]""")
        assertEquals("Eva Muster", m.first().name)
    }

    @Test
    fun tagesBelegungMitLueckenUndNeuenSpalten() {
        val b = SupabaseVerbindung.json.decodeFromString<TagesBelegung>(
            """{"belegung_id":"b","platz_id":"c","beginn":"2026-10-29T16:00:00+00:00","ende":"2026-10-29T17:00:00+00:00",
               "spieler":["Eva",null],"gaeste":null,"neu":"egal"}""",
        )
        assertEquals(listOf("Eva", null), b.spieler)
        assertNull(b.gaeste)
        assertNull(b.istEigene)
    }

    // ---- Mitspielersuche mit Filter ----------------------------------------------

    @Test
    fun suchfilterAusTagesplan() {
        val b = belegung("sucht_mitspieler" to true, "frei" to 1, "suche_lk_von" to 10, "suche_lk_bis" to 16.5, "suche_fuer" to "maennlich")
        assertEquals(Suchfilter(100, 165, SuchFuer.HERREN), b.suchfilter)
        assertEquals("Nur für LK 10–16,5 · Herren.", PlaetzeLogik.nurFuerText(b.suchfilter))
        // numeric kann auch als Text kommen
        assertEquals(123, belegung("suche_lk_von" to "12.3").suchfilter.von)
        // Aeltere Datenbank ohne die Spalten: keine Einschraenkung
        assertEquals(Suchfilter.OFFEN, belegung().suchfilter)
        assertNull(PlaetzeLogik.nurFuerText(belegung().suchfilter))
    }

    @Test
    fun beitretenFehlerVerstaendlich() {
        // Den Satz der Datenbank unveraendert
        val satz = "Diese Suche richtet sich an andere Spieler (LK oder Damen/Herren)."
        assertEquals(satz, PlaetzeLogik.beitretenFehler(PostgresFehler(code = "23514", message = satz)))
        val anders = "Diese Suche ist nur für Damen."
        assertEquals(anders, PlaetzeLogik.beitretenFehler(PostgresFehler(code = "23514", message = anders)))
        // check_violation ohne lesbaren Satz: nicht "Die Eingabe verletzt eine Regel."
        assertEquals(
            PlaetzeLogik.SUCHE_PASST_NICHT_TEXT,
            PlaetzeLogik.beitretenFehler(PostgresFehler(code = "23514", message = "new row violates check constraint")),
        )
        // Andere Fehler wie gehabt
        assertEquals(
            "Dafür fehlt dir die Berechtigung.",
            PlaetzeLogik.beitretenFehler(PostgresFehler(code = "42501", message = "permission denied")),
        )
    }

    @Test
    fun ausschreibText() {
        assertEquals("Die Buchung steht jetzt bei den offenen Spielen.", PlaetzeLogik.ausschreibText(true, false))
        assertEquals("Die Suche ist geändert.", PlaetzeLogik.ausschreibText(true, true))
        assertEquals("Die Buchung ist nicht mehr ausgeschrieben.", PlaetzeLogik.ausschreibText(false, false))
    }

    @Test
    fun texteDesEntwurfs() {
        // 2026-11-19 ist ein Donnerstag.
        assertEquals("Donnerstag", PlaetzeLogik.wochentagLang("2026-11-19"))
        assertEquals("", PlaetzeLogik.wochentagLang("kaputt"))
        assertEquals("Donnerstag, 5. November", PlaetzeLogik.tagLang("2026-11-05"))
        assertEquals("Platz 5 · Donnerstag, 19. November", PlaetzeLogik.blattUnterzeile("Platz 5", "2026-11-19"))
        assertEquals("Donnerstag, 19. November", PlaetzeLogik.blattUnterzeile(" ", "2026-11-19"))
        assertEquals("Gast mitbringen · ${Geld.formatCents(1000)}", PlaetzeLogik.gastMitbringen(1000))
        assertEquals("Gast mitbringen", PlaetzeLogik.gastMitbringen(0))
        assertEquals("Platz 5 buchen · 2 gesucht", PlaetzeLogik.buchenKnopf("Platz 5", sucht = true, frei = 2))
        assertEquals("Platz 5 buchen", PlaetzeLogik.buchenKnopf("Platz 5", sucht = true, frei = 0))
        assertEquals("Platz 5 buchen", PlaetzeLogik.buchenKnopf("Platz 5", sucht = false, frei = 2))
    }

    @Test
    fun gesuchtKapseln() {
        assertEquals(listOf("Alle"), PlaetzeLogik.gesuchtKapseln(Suchfilter.OFFEN))
        assertEquals(listOf("Herren", "LK 10–15"), PlaetzeLogik.gesuchtKapseln(Suchfilter(von = 100, bis = 150, fuer = SuchFuer.HERREN)))
        assertEquals(listOf("bis LK 16"), PlaetzeLogik.gesuchtKapseln(Suchfilter(bis = 160)))
    }

    // ---- Buchen fuer (ohne Umschalter, Entscheidung 13.12.2026) ----

    @Test
    fun buchenKnopfNenntDasKind() {
        assertEquals("Platz 2 buchen", PlaetzeLogik.buchenKnopf("Platz 2", sucht = false, frei = 1))
        assertEquals("Platz 2 für Kai buchen", PlaetzeLogik.buchenKnopf("Platz 2", sucht = false, frei = 1, fuer = "Kai"))
        assertEquals("Platz 2 für Kai buchen · 1 gesucht", PlaetzeLogik.buchenKnopf("Platz 2", sucht = true, frei = 1, fuer = "Kai"))
    }

    @Test
    fun kontingentVonText() {
        assertEquals("Dein Kontingent ist ausgeschöpft.", PlaetzeLogik.kontingentVonText("Ich"))
        assertEquals("Das Kontingent von Kai ist ausgeschöpft.", PlaetzeLogik.kontingentVonText("Kai"))
    }

    @Test
    fun untertitelNenntDasKindStattDir() {
        val b = TagesBelegung(
            belegungId = "k", platzId = "p1", beginn = "2026-10-29T15:00:00Z", ende = "2026-10-29T16:00:00Z",
            sorte = "buchung", artName = "Einzel", bucherName = "Kai Beispiel", istEigene = true,
        )
        val jetzt = Instant.parse("2026-10-29T10:00:00Z")
        assertEquals("Einzel · gebucht von dir", Verwalten(b, false, jetzt).untertitel)
        assertEquals("Einzel · gebucht von Kai", Verwalten(b, false, jetzt, fuerName = "Kai").untertitel)
    }
}
