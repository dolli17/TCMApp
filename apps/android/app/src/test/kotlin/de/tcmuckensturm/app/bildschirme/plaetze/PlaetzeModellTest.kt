package de.tcmuckensturm.app.bildschirme.plaetze

import de.tcmuckensturm.app.bildschirme.Knopfstand
import de.tcmuckensturm.app.daten.Kontingent
import de.tcmuckensturm.app.daten.PlatzErgebnis
import de.tcmuckensturm.kern.SuchFuer
import de.tcmuckensturm.kern.Suchfilter
import de.tcmuckensturm.kern.Zeit
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Laden, Blatt und Aktionen des Tabs Plaetze gegen die Attrappe - ohne Netz.
 * Die Zeit steht auf Donnerstag, 29.10.2026, 15:00 Berlin.
 */
class PlaetzeModellTest {
    private val Knopfstand.grund get() = (this as Knopfstand.Gescheitert).fehler

    private fun modell(quelle: PlatzAttrappe, bereich: CoroutineScope) =
        PlaetzeModell(quelle = quelle, uhr = { PlatzAttrappe.JETZT }, live = false, bereich = bereich)

    private fun TestScope.geladen(quelle: PlatzAttrappe = PlatzAttrappe()): PlaetzeModell {
        val m = modell(quelle, backgroundScope)
        backgroundScope.launch { m.laden() }
        runCurrent()
        return m
    }

    @Test
    fun laedtDenTag() = runTest {
        val m = geladen(PlatzAttrappe(platzrechte = true))
        assertEquals(PlatzAttrappe.TAG, m.datum)
        assertEquals(PlatzAttrappe.TAG, m.geladenFuer)
        assertFalse(m.laedt)
        assertEquals(4, m.plaetze.size)
        assertEquals(6, m.belegung.size)
        assertTrue(m.darfPlaetze)
        assertEquals("ich", m.meineId)
        assertEquals(480, m.oeffnung)
        assertEquals(1260, m.schluss)
        assertEquals(8, m.tage.size)
        assertNull(m.ladeFehler)
    }

    @Test
    fun ladefehlerStehtOben() = runTest {
        val m = geladen(PlatzAttrappe(fehler = "Keine Verbindung zum Server."))
        assertEquals("Keine Verbindung zum Server.", m.ladeFehler)
        assertFalse(m.laedt)
        assertNull(m.geladenFuer)
    }

    @Test
    fun tagWechselnSetztAuswahlZurueck() = runTest {
        val m = geladen()
        m.auswahl = Auswahl("p1", 1020, 1140)
        m.waehleTag("2026-10-30")
        assertNull(m.auswahl)
        assertTrue(m.laedt)
        // Derselbe Tag noch einmal aendert nichts.
        m.waehleTag("2026-10-30")
        assertEquals("2026-10-30", m.datum)
    }

    @Test
    fun offeneStundeReagiertAufAktualisierteBelegung() = runTest {
        val quelle = PlatzAttrappe()
        val m = geladen(quelle)
        m.buchenAuf(m.platz("p1")!!, 17 * 60 + 30)
        val f = m.fenster as Fenster.Buchen
        assertEquals(17 * 60, f.stunde)
        assertEquals(listOf(1020, 1050), m.startzeiten(f, m.dauer, m.uhr()))
        quelle.belegung = m.belegung.map { if (it.belegungId == "belegt") it.copy(beginn = PlatzAttrappe.zeit(18 * 60)) else it }
        m.laden()
        assertEquals(listOf(1020), m.startzeiten(f, m.dauer, m.uhr()))
        assertEquals(1050, f.start)
        assertEquals("Platz 1", f.platzName)
    }

    @Test
    fun konkreterWunschWechseltWederPlatzNochZeit() = runTest {
        val m = geladen()
        val zeit = Platzwunsch(m.datum, "p1", 16 * 60)
        m.wunschOeffnen(zeit)
        assertNull(m.fenster)
        assertTrue(m.nurFrei)
        assertTrue(m.meldung?.ok == false)
        m.wunschOeffnen(zeit.copy(minute = 1050))
        val f = m.fenster as Fenster.Buchen
        assertEquals("p1", f.platzId)
        assertEquals(1050, f.start)
    }

    @Test
    fun kontingentAusGibtNurDenHinweis() = runTest {
        val quelle = PlatzAttrappe().apply { kontingent = Kontingent(belegt = 3, erlaubt = 3) }
        val m = geladen(quelle)
        m.buchenAuf(m.platz("p1")!!, 17 * 60)
        assertNull(m.fenster)
        assertEquals(PlaetzeLogik.KONTINGENT_AUS_TEXT, m.meldung?.text)
        assertFalse(m.meldung!!.ok)
    }

    @Test
    fun gebuchtMeldetSofortUndMarkiert() = runTest {
        val quelle = PlatzAttrappe()
        val m = geladen(quelle)
        m.buchenAuf(m.platz("p2")!!, 17 * 60)
        val stand = m.buchen("p2", PlatzAttrappe.TAG, 17 * 60, "einzel", listOf("m1"), emptyList(), sucht = false)
        // Ohne Haken: Die Bestaetigung nennt Platz und Zeit.
        assertEquals(Knopfstand.Erfolg, stand)
        assertEquals("Platz gebucht.", m.meldung?.text)
        assertEquals(Buchungsinfo("Platz 2 ist gebucht", "Donnerstag, 29.10. · 17:00 – 18:00"), m.meldung?.buchung)
        assertEquals(Markierung.Stelle("p2", Zeit.berlinTime(PlatzAttrappe.TAG, 17 * 60)), m.markiert)
        // Berliner Zeit, nicht die des Geraets: 17:00 im Winter ist 16:00 UTC.
        assertEquals("create_booking:p2@2026-10-29T16:00:00.000Z", quelle.geschrieben.last())
        val vorher = quelle.tagesplanAufrufe
        runCurrent()
        assertEquals("der Plan laedt gleich neu", vorher + 1, quelle.tagesplanAufrufe)
    }

    @Test
    fun buchenGibtDenFilterNurBeiSucheWeiter() = runTest {
        val quelle = PlatzAttrappe()
        val m = geladen(quelle)
        val filter = Suchfilter(100, 160, SuchFuer.DAMEN)
        m.buchen("p2", PlatzAttrappe.TAG, 17 * 60, "doppel", emptyList(), emptyList(), sucht = true, filter = filter)
        assertEquals(filter, quelle.letzterFilter)
    }

    @Test
    fun filterAendernMeldetDieGeaenderteSuche() = runTest {
        val quelle = PlatzAttrappe()
        val m = geladen(quelle)
        m.oeffne(PlatzAttrappe.EIGENE)
        val stand = m.sucheSpeichern("eigen", Suchfilter(bis = 160), nurFilter = true) as Knopfstand.Geschafft
        assertEquals("set_partner_wanted:eigen", quelle.geschrieben.last())
        assertEquals(Suchfilter(bis = 160), quelle.letzterFilter)
        assertEquals("Die Suche ist geändert.", stand.text)
        assertNull("gemeldet wird erst mit dem Wechsel", m.meldung)
    }

    @Test
    fun passtManNichtZurSucheBleibtDerSatzImBlatt() = runTest {
        val quelle = PlatzAttrappe().apply { beitretenFehler = PlaetzeLogik.SUCHE_PASST_NICHT_TEXT }
        val m = geladen(quelle)
        m.oeffne(PlatzAttrappe.SUCHT)
        val grund = m.beitreten("sucht").grund
        assertTrue(m.fenster is Fenster.Bestehend)
        assertEquals(PlaetzeLogik.SUCHE_PASST_NICHT_TEXT, grund.text)
        assertFalse(grund.erneut)
    }

    @Test
    fun fehlerBleibtImBlatt() = runTest {
        val m = geladen()
        m.oeffne(PlatzAttrappe.EIGENE)
        val grund = m.stornieren("eigen", "").grund
        assertTrue(m.fenster is Fenster.Bestehend)
        assertEquals("Die Spielzeit hat schon begonnen.", grund.text)
        assertFalse(grund.erneut)
        assertNull(m.meldung)
    }

    @Test
    fun sperreAusVerwaltungOeffnetGenauDieSperre() = runTest {
        val m = geladen(PlatzAttrappe(platzrechte = true))
        m.wunschOeffnen(Platzwunsch(m.datum, sperreId = PlatzAttrappe.SPERRE.belegungId))
        assertEquals(PlatzAttrappe.SPERRE, (m.fenster as Fenster.Bestehend).belegung)
    }

    @Test
    fun sperrungNurMitPlatzrechtenOeffnen() = runTest {
        val ohne = geladen(PlatzAttrappe(platzrechte = false))
        ohne.oeffne(PlatzAttrappe.SPERRE)
        assertNull(ohne.fenster)
        val mit = geladen(PlatzAttrappe(platzrechte = true))
        mit.oeffne(PlatzAttrappe.SPERRE)
        assertEquals("Platz 3", mit.fenster?.platzName)
    }

    @Test
    fun sperrenFragtErstNach() = runTest {
        val quelle = PlatzAttrappe(platzrechte = true).apply {
            sperrAntwort = PlatzErgebnis(ok = false, meldung = "2 Buchungen liegen in diesem Zeitraum.", kollisionen = 2)
        }
        val m = geladen(quelle)
        m.buchenAuf(m.platz("p1")!!, 17 * 60)
        var kollisionen: Int? = -1
        val frage = m.sperren("p1", PlatzAttrappe.TAG, 1020, 1080, "platzpflege", "", verdraengen = false) { kollisionen = it }
        assertEquals(2, kollisionen)
        assertEquals(Knopfstand.Umbenannt, frage)

        val stand = m.sperren("p1", PlatzAttrappe.TAG, 1020, 1080, "platzpflege", "", verdraengen = true) { kollisionen = it }
        assertEquals("der Name des Knopfs bleibt bis zum Wechsel", 2, kollisionen)
        assertEquals("Gesperrt.", (stand as Knopfstand.Geschafft).text)
        assertNull(m.meldung)
    }

    // ---- Fehlende Antwort ------------------------------------------------------------

    private val ohneAntwort = PlatzErgebnis(false, "Keine Verbindung.", ohneAntwort = true, erfolg = "Hat geklappt.")

    private suspend fun PlaetzeModell.bucheP2(mitspieler: String = "m1", art: String = "einzel") =
        buchen("p2", PlatzAttrappe.TAG, 17 * 60, art, listOf(mitspieler), emptyList(), sucht = false)

    private val gebucht = PlatzAttrappe.EIGENE.copy(
        belegungId = "neu", platzId = "p2", beginn = PlatzAttrappe.zeit(17 * 60), ende = PlatzAttrappe.zeit(18 * 60), spielerIds = listOf("m1"),
    )

    /** Der Plan ist der Beweis: Steht die Buchung dort, hat sie geklappt. */
    @Test
    fun buchenOhneAntwortSiehtImPlanNach() = runTest {
        val quelle = PlatzAttrappe().apply { buchAntwort = ohneAntwort }
        val m = geladen(quelle)
        m.auswahl = Auswahl("p2", 17 * 60, 19 * 60)
        m.buchenAuf(m.platz("p2")!!, 17 * 60)
        val offen = m.bucheP2().grund
        assertEquals(
            "Keine Antwort erhalten. Der Platz ist vielleicht schon gebucht. Schließe das Blatt, lade neu und sieh zuerst nach.", offen.text,
        )
        assertFalse("ein zweiter Tipp bucht vielleicht doppelt", offen.erneut)
        assertTrue(offen.ohneAntwort)
        assertNull(m.meldung)
        assertNull("nach dem Schliessen heisst es nicht, der Platz sei weg", m.auswahl)

        quelle.belegung += gebucht
        assertEquals(Knopfstand.Erfolg, m.bucheP2())
        assertEquals("Platz 2 ist gebucht", m.meldung?.buchung?.titel)
    }

    /** Der erste Versuch hat doch gebucht: Beim zweiten sagt die Datenbank nein, aber dort steht die eigene Buchung. */
    @Test
    fun zweiterVersuchTrifftDieEigeneBuchung() = runTest {
        val quelle = PlatzAttrappe().apply { buchAntwort = ohneAntwort }
        val m = geladen(quelle)
        for ((mitspieler, art) in listOf("m1" to "einzel", "m2" to "einzel", "m1" to "doppel")) assertTrue(m.bucheP2(mitspieler, art).grund.ohneAntwort)
        quelle.buchAntwort = PlatzErgebnis(false, "Der Platz ist belegt.")
        assertEquals("Der Platz ist belegt.", m.bucheP2().grund.text)
        quelle.belegung += gebucht.copy(istEigene = false)
        assertEquals("gebucht von jemand anderem", "Der Platz ist belegt.", m.bucheP2().grund.text)
        quelle.belegung = quelle.belegung.dropLast(1) + gebucht.copy(ende = PlatzAttrappe.zeit(18 * 60 + 30))
        assertEquals("dort steht eine laengere", "Der Platz ist belegt.", m.bucheP2().grund.text)
        quelle.belegung = quelle.belegung.dropLast(1) + gebucht
        assertEquals("dort steht noch ein anderer Mitspieler", "Der Platz ist belegt.", m.bucheP2("m2").grund.text)
        assertEquals("dort steht noch die andere Spielform", "Der Platz ist belegt.", m.bucheP2(art = "doppel").grund.text)
        assertNull(m.meldung)
        assertEquals(Knopfstand.Erfolg, m.bucheP2())
    }

    /** Ohne ungeklaerten Versuch davor gilt das Nein, auch wenn im Plan inzwischen genau so etwas steht. */
    @Test
    fun ohneUngeklaertenVersuchGiltDasNein() = runTest {
        val quelle = PlatzAttrappe(platzrechte = true).apply {
            buchAntwort = PlatzErgebnis(false, "Der Platz ist belegt.")
            beitretenFehler = "Du spielst schon mit."
            sperrAntwort = PlatzErgebnis(false, "1 Buchungen liegen in diesem Zeitraum.", kollisionen = 1, erfolg = "Gesperrt.")
        }
        val m = geladen(quelle)
        m.buchenAuf(m.platz("p2")!!, 17 * 60)
        quelle.belegung += gebucht
        quelle.belegung += sperrungP2
        quelle.belegung = quelle.belegung.map { if (it.belegungId == "sucht") it.copy(binDabei = true) else it }
        assertEquals("Der Platz ist belegt.", m.bucheP2().grund.text)
        assertEquals("Du spielst schon mit.", m.beitreten("sucht").grund.text)
        var frage: Int? = null
        assertEquals(Knopfstand.Umbenannt, m.sperreP2("nach Regen") { frage = it })
        assertEquals(1, frage)
        assertNull(m.meldung)
    }

    /**
     * Wer ein neues Blatt oeffnet, sieht den Eintrag schon im Plan: Damit ist der Versuch geklaert. Nach dem Aufheben
     * und Stornieren stammt derselbe Eintrag von jemand anderem oder aus dem Web, und das Nein gilt.
     */
    @Test
    fun wasDerPlanBeimOeffnenZeigtIstGeklaert() = runTest {
        val quelle = PlatzAttrappe(platzrechte = true).apply {
            buchAntwort = ohneAntwort
            sperrAntwort = ohneAntwort
        }
        val m = geladen(quelle)
        quelle.fehler = "Kein Netz."
        assertTrue(m.bucheP2().grund.ohneAntwort)
        assertTrue(m.sperreP2("nach Regen").grund.ohneAntwort)
        quelle.fehler = null
        quelle.buchAntwort = PlatzErgebnis(false, "Der Platz ist belegt.")
        quelle.sperrAntwort = PlatzErgebnis(false, "1 Buchungen liegen in diesem Zeitraum.", kollisionen = 1, erfolg = "Gesperrt.")
        val vorher = quelle.belegung
        // Die eigene Buchung oeffnet man eher aus "Deine Termine".
        val karte = PlaetzeModell(quelle, uhr = m.uhr, live = false, unbeantwortet = m.unbeantwortet)
        for ((modell, eigener) in listOf(karte to gebucht, m to sperrungP2)) {
            quelle.belegung = vorher + eigener
            modell.laden()
            modell.oeffne(eigener)
            modell.schliesseFenster()
        }
        quelle.belegung = vorher + gebucht.copy(belegungId = "aus dem Web")
        assertEquals("Der Platz ist belegt.", m.bucheP2().grund.text)
        quelle.belegung = vorher + sperrungP2.copy(belegungId = "von jemand anderem")
        assertEquals(Knopfstand.Umbenannt, m.sperreP2("nach Regen"))
        assertNull(m.meldung)
    }

    /** Zwei Listen blieben ohne Antwort. Steht die erste schon im Plan, kann die zweite noch ankommen. */
    @Test
    fun nachZweiOffenenListenGehtDieErsteNochEinmalHinaus() = runTest {
        val quelle = PlatzAttrappe(platzrechte = true).apply { speicherAntwort = ohneAntwort }
        val m = geladen(quelle)
        m.oeffne(PlatzAttrappe.SUCHT)
        assertTrue(m.speichern("sucht", listOf("m1"), emptyList()).grund.erneut)
        assertTrue(m.speichern("sucht", listOf("m2"), emptyList()).grund.erneut)
        quelle.belegung = quelle.belegung.map { if (it.belegungId == "sucht") it.copy(spielerIds = listOf("m1")) else it }
        quelle.speicherAntwort = null
        assertTrue(m.speichern("sucht", listOf("m1"), emptyList()) is Knopfstand.Geschafft)
        assertEquals(listOf("update_booking_players:sucht"), quelle.geschrieben)
    }

    /** Aus dem alten Raster neu geoeffnet, zeigt das Blatt noch die Besetzung von vorher. Eva floege wieder hinaus. */
    @Test
    fun auchNachDemSchliessenZaehltDerNeuePlan() = runTest {
        val quelle = PlatzAttrappe(platzrechte = true).apply { speicherAntwort = ohneAntwort }
        val m = geladen(quelle)
        m.oeffne(PlatzAttrappe.SUCHT)
        assertTrue(m.speichern("sucht", emptyList(), emptyList()).grund.erneut)
        quelle.speicherAntwort = PlatzErgebnis(false, "Die Spielzeit hat schon begonnen.", erfolg = "Mitspieler aktualisiert.")
        assertEquals("im Plan steht noch Anna", "Die Spielzeit hat schon begonnen.", m.speichern("sucht", emptyList(), emptyList()).grund.text)

        m.schliesseFenster()
        m.oeffne(PlatzAttrappe.SUCHT)
        quelle.belegung = quelle.belegung.map { if (it.belegungId == "sucht") it.copy(spielerIds = listOf("m4", "m1")) else it }
        quelle.speicherAntwort = null
        assertTrue(m.speichern("sucht", emptyList(), emptyList()).grund.ohneAntwort)
        assertEquals(emptyList<String>(), quelle.geschrieben)
    }

    /** Jede Buchung hat ihren eigenen offenen Versuch, und hat es geklappt, haelt er nichts mehr auf. */
    @Test
    fun einOffenerVersuchGiltJeBuchungUndNurBisErGeklaertIst() = runTest {
        val quelle = PlatzAttrappe(platzrechte = true).apply { speicherAntwort = ohneAntwort }
        val m = geladen(quelle)
        fun spielen(vararg ids: String) {
            quelle.belegung = quelle.belegung.map { if (it.belegungId == "sucht") it.copy(spielerIds = ids.toList()) else it }
        }
        m.oeffne(PlatzAttrappe.SUCHT)
        assertTrue(m.speichern("sucht", emptyList(), emptyList()).grund.erneut)
        m.oeffne(PlatzAttrappe.BELEGT)
        assertTrue(m.speichern("belegt", listOf("m2"), emptyList()).grund.erneut)

        m.oeffne(PlatzAttrappe.SUCHT)
        quelle.speicherAntwort = null
        spielen("m4", "m1")
        assertTrue("Eva floege wieder hinaus", m.speichern("sucht", emptyList(), emptyList()) is Knopfstand.Gescheitert)
        spielen("m4")
        assertTrue(m.speichern("sucht", emptyList(), emptyList()) is Knopfstand.Geschafft)

        quelle.fehler = "Kein Netz."
        assertTrue("geklaert", m.speichern("sucht", listOf("m2"), emptyList()) is Knopfstand.Geschafft)
        assertEquals(2, quelle.geschrieben.size)
    }

    /** Der Plan zeigt den Umzug, aber nicht, mit welchem Grund. Ein anderer Grund ist deshalb ein anderer Versuch. */
    @Test
    fun mitAnderemGrundGiltBeimUmsetzenDasNein() = runTest {
        val quelle = PlatzAttrappe(platzrechte = true).apply { umsetzAntwort = ohneAntwort }
        val m = geladen(quelle)
        suspend fun nachP2(grund: String) = m.umsetzen("eigen", "p2", PlatzAttrappe.TAG, 17 * 60, grund)
        assertTrue(nachP2("Pfütze").grund.ohneAntwort)
        quelle.belegung = quelle.belegung.map {
            if (it.belegungId != "eigen") it else it.copy(platzId = "p2", beginn = PlatzAttrappe.zeit(17 * 60), ende = PlatzAttrappe.zeit(18 * 60))
        }
        quelle.umsetzAntwort = PlatzErgebnis(false, "Die Buchung liegt schon dort.", erfolg = "Die Buchung ist umgesetzt.")
        assertEquals("Die Buchung liegt schon dort.", nachP2("Netz gerissen").grund.text)
        assertTrue(nachP2("Pfütze") is Knopfstand.Geschafft)
    }

    /** Was vor dem Versuch schon im Plan stand, ist nicht von ihm. Auch die andere Endzeit gehoert zu etwas anderem. */
    @Test
    fun nurWasNeuImPlanStehtBestaetigt() = runTest {
        val quelle = PlatzAttrappe(platzrechte = true).apply {
            buchAntwort = ohneAntwort
            sperrAntwort = ohneAntwort
            belegung += gebucht
            belegung += sperrungP2
        }
        val m = geladen(quelle)
        assertTrue(m.bucheP2().grund.ohneAntwort)
        assertTrue(m.sperreP2("nach Regen").grund.ohneAntwort)
        quelle.belegung = quelle.belegung - gebucht + gebucht.copy(belegungId = "kurz", ende = PlatzAttrappe.zeit(17 * 60 + 30))
        assertTrue("nur bis 17:30", m.bucheP2().grund.ohneAntwort)
        assertNull(m.meldung)
    }

    /** Im Plan zu fehlen beweist nichts: Vielleicht liegt die Buchung inzwischen an einem anderen Tag. */
    @Test
    fun stornierenOhneAntwortBleibtOffen() = runTest {
        val quelle = PlatzAttrappe().apply { stornoAntwort = ohneAntwort }
        val m = geladen(quelle)
        m.oeffne(PlatzAttrappe.EIGENE)
        val offen = m.stornieren("eigen", "").grund
        assertEquals(
            "Keine Antwort erhalten. Die Buchung ist vielleicht schon storniert. Schließe das Blatt, lade neu und sieh zuerst nach.", offen.text,
        )
        assertFalse(offen.erneut)
        quelle.belegung -= PlatzAttrappe.EIGENE
        assertTrue(m.stornieren("eigen", "").grund.ohneAntwort)
        runCurrent()
        assertTrue("der Plan zeigt, was jetzt gilt", m.belegung.none { it.belegungId == "eigen" })
    }

    /** Der erste Versuch hat geklappt, nur die Antwort fehlte. Beim zweiten sagt die Datenbank nein, aber man ist dabei. */
    @Test
    fun zweitesMitspielenTrifftDieEigeneZusage() = runTest {
        val quelle = PlatzAttrappe().apply { beitretenAntwort = ohneAntwort }
        val m = geladen(quelle)
        m.oeffne(PlatzAttrappe.SUCHT)
        assertTrue(m.beitreten("sucht").grund.ohneAntwort)
        quelle.beitretenAntwort = null
        quelle.beitretenFehler = "Für diese Buchung werden keine Mitspieler gesucht."
        quelle.belegung = quelle.belegung.map { if (it.belegungId == "sucht") it.copy(binDabei = true) else it }
        assertEquals("Hat geklappt.", (m.beitreten("sucht") as Knopfstand.Geschafft).text)
    }

    private val sperrungP2 = PlatzAttrappe.SPERRE.copy(
        belegungId = "sperre2", platzId = "p2", beginn = PlatzAttrappe.zeit(17 * 60), ende = PlatzAttrappe.zeit(18 * 60),
    )

    private suspend fun PlaetzeModell.sperreP2(grund: String, verdraengen: Boolean = false, kollision: (Int) -> Unit = {}) =
        sperren("p2", PlatzAttrappe.TAG, 17 * 60, 18 * 60, "platzpflege", grund, verdraengen, kollision)

    /** Sonst fragte der zweite Versuch, ob er die eigene Sperrung verdraengen darf. */
    @Test
    fun zweitesSperrenTrifftDieEigeneSperrung() = runTest {
        val quelle = PlatzAttrappe(platzrechte = true).apply { verdraengAntwort = ohneAntwort }
        val m = geladen(quelle)
        m.buchenAuf(m.platz("p2")!!, 17 * 60)
        for (grund in listOf("nach Regen", "Regen")) assertTrue(m.sperreP2(grund, verdraengen = true).grund.ohneAntwort)
        quelle.belegung += sperrungP2
        quelle.sperrAntwort = PlatzErgebnis(false, "1 Buchungen liegen in diesem Zeitraum.", kollisionen = 1, erfolg = "Hat geklappt.")
        assertEquals("dort steht noch der andere Grund", Knopfstand.Umbenannt, m.sperreP2("Regen"))
        assertEquals("Hat geklappt.", (m.sperreP2(" nach Regen ") as Knopfstand.Geschafft).text)
    }

    /** Zweimal gespeichert gilt derselbe Stand. */
    @Test
    fun mitspielerOhneAntwortDarfManWiederholen() = runTest {
        val m = geladen(PlatzAttrappe().apply { speicherAntwort = ohneAntwort })
        m.oeffne(PlatzAttrappe.EIGENE)
        val grund = m.speichern("eigen", listOf("m2"), emptyList()).grund
        assertEquals("Keine Verbindung.", grund.text)
        assertTrue(grund.erneut)
    }

    /** Die Antwort des ersten Ladens kommt nach der des zweiten: Sie zeigt nicht wieder den alten Plan. */
    @Test
    fun alteAntwortUeberschreibtNichtDenNeuenPlan() = runTest {
        val quelle = PlatzAttrappe()
        val m = geladen(quelle)
        val langsam = CompletableDeferred<Unit>()
        quelle.planWartet = langsam
        backgroundScope.launch { m.laden(still = true) }
        runCurrent()
        quelle.planWartet = null
        quelle.belegung -= PlatzAttrappe.EIGENE
        m.laden(still = true)
        langsam.complete(Unit)
        runCurrent()
        assertTrue(m.belegung.none { it.belegungId == "eigen" })
    }

    @Test
    fun realtimeLaedtHoechstensEinmalJeSekunde() = runTest {
        val quelle = PlatzAttrappe()
        val m = geladen(quelle)
        val vorher = quelle.tagesplanAufrufe
        backgroundScope.launch { m.beobachte(PlatzAttrappe.TAG) }
        runCurrent()
        // Eine Serienanlage: viele Ereignisse in kurzer Zeit.
        repeat(20) { quelle.aenderungen.tryEmit(Unit) }
        runCurrent()
        // Sofort einmal ...
        assertEquals(vorher + 1, quelle.tagesplanAufrufe)
        // ... und nach der Wartezeit einmal fuer alle uebrigen.
        advanceTimeBy(1_500)
        runCurrent()
        assertEquals(vorher + 2, quelle.tagesplanAufrufe)
    }

    /** Aus "Deine Termine": laedt den Tag des Spiels und oeffnet dort die Karte. */
    @Test
    fun oeffneBuchungAnEinemAnderenTag() = runTest {
        val q = PlatzAttrappe()
        val m = modell(q, backgroundScope)
        m.waehleTag(PlaetzeLogik.verschiebe(PlatzAttrappe.TAG, 2))
        m.oeffneBuchung("eigen", PlatzAttrappe.EIGENE.beginn)
        runCurrent()
        assertEquals(PlatzAttrappe.TAG, m.datum)
        assertEquals("eigen", (m.fenster as Fenster.Bestehend).belegung.belegungId)
        assertNull(m.meldung)
    }

    /** Zwei Termine kurz nacheinander angetippt: Die spaete Antwort des ersten tauscht nicht das Blatt aus, in dem schon etwas laeuft. */
    @Test
    fun nurDerLetzteTippOeffnetSeineBuchung() = runTest {
        val q = PlatzAttrappe()
        val m = modell(q, backgroundScope)
        val langsam = CompletableDeferred<Unit>()
        q.planWartet = langsam
        m.oeffneBuchung("eigen", PlatzAttrappe.EIGENE.beginn)
        runCurrent()
        q.planWartet = null
        m.oeffneBuchung("sucht", PlatzAttrappe.SUCHT.beginn)
        runCurrent()
        langsam.complete(Unit)
        runCurrent()
        assertEquals("sucht", (m.fenster as Fenster.Bestehend).belegung.belegungId)
    }

    /** Laedt der Tag nicht, steht hier noch der alte Plan: Das Spiel ist vielleicht laengst verlegt. */
    @Test
    fun oeffneBuchungNurAusDemNeuenPlan() = runTest {
        for (beginn in listOf("2026-10-30T09:00:00Z", PlatzAttrappe.EIGENE.beginn)) {
            val q = PlatzAttrappe()
            val m = modell(q, backgroundScope)
            m.oeffneBuchung("eigen", PlatzAttrappe.EIGENE.beginn)
            runCurrent()
            m.schliesseFenster()
            q.fehler = "Keine Verbindung zum Server."
            m.oeffneBuchung("eigen", beginn)
            runCurrent()
            assertNull(m.fenster)
            assertEquals("Keine Verbindung zum Server.", m.meldung?.text)
        }
    }

    @Test
    fun oeffneBuchungOhneTreffer() = runTest {
        val m = modell(PlatzAttrappe(), backgroundScope)
        m.oeffneBuchung("weg", PlatzAttrappe.EIGENE.beginn)
        runCurrent()
        assertNull(m.fenster)
        assertEquals("Das Spiel konnte nicht geöffnet werden.", m.meldung?.text)

        val kaputt = modell(PlatzAttrappe(fehler = "Keine Verbindung zum Server."), backgroundScope)
        kaputt.oeffneBuchung("eigen", PlatzAttrappe.EIGENE.beginn)
        runCurrent()
        assertEquals("Keine Verbindung zum Server.", kaputt.meldung?.text)
    }
}
