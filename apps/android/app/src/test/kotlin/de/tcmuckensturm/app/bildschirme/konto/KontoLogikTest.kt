package de.tcmuckensturm.app.bildschirme.konto

import de.tcmuckensturm.app.daten.ArbeitsdienstZeile
import de.tcmuckensturm.app.daten.MerkmalZeile
import de.tcmuckensturm.app.daten.SupabaseVerbindung
import de.tcmuckensturm.app.theme.Erscheinungsbild
import de.tcmuckensturm.app.bildschirme.home.Abschnitt
import de.tcmuckensturm.app.daten.testIch
import de.tcmuckensturm.kern.Abrechnung
import de.tcmuckensturm.kern.BeitragsZahler
import de.tcmuckensturm.kern.IchPerson
import de.tcmuckensturm.kern.MeinBeitrag
import de.tcmuckensturm.kern.Arbeitsdienst
import de.tcmuckensturm.kern.ForderungZeile
import de.tcmuckensturm.kern.Kuendigung
import de.tcmuckensturm.kern.Mandat
import de.tcmuckensturm.kern.MeinMandat
import de.tcmuckensturm.kern.MeineMitgliedschaft
import de.tcmuckensturm.kern.MeinProfil
import de.tcmuckensturm.kern.Profil
import de.tcmuckensturm.kern.ZahltFuer
import java.time.Instant
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Konto: die Ansichtslogik - dieselben Faelle wie KontoTests.swift der
 * iOS-App. Die jsonb-Antworten liest der Kern (Profil, Abrechnung); die
 * Pruefung der Stammdaten und die Kuendigung stehen dort (ProfilTest).
 */
class KontoLogikTest {
    private inline fun <reified T> lies(json: String): T = SupabaseVerbindung.json.decodeFromString(json)

    private fun forderung(id: String, stand: String = "offen", betrag: Int = 0, art: String = "beitrag", einzug: String? = null) =
        ForderungZeile(id, "p1", "Max", art, null, "", betrag, "2026-11-01", stand, null, einzug, null)

    private fun einMandat(ibanEnde: String? = "4321") = MeinMandat(
        mandat = Mandat("m1", "TCM-0042", "2024-03-01", "aktiv", null, "Max Muster", null, ibanEnde),
    )

    @Test
    fun forderungenUndSumme() {
        val f = Abrechnung.meineForderungenLesen(
            Json.parseToJsonElement(
                """
                [{"id":"1","person_id":"p1","person":"Max","art":"beitrag","bezeichnung":"","zeitraum":"2026","betrag_cent":12000,
                  "faellig_ab":"2026-11-02","stand":"angekuendigt","einzugstag":"2026-11-02"},
                 {"id":"2","art":"getraenke","bezeichnung":"Getränke September","zeitraum":"September 2026","betrag_cent":850,"stand":"ruecklaeufer"},
                 {"id":"3","art":"gast","betrag_cent":500,"stand":"bezahlt"},
                 {"id":"4","art":"neu","betrag_cent":100,"stand":"offen"}]
                """,
            ),
        )
        val offen = KontoLogik.offen(f)
        assertEquals(listOf("1", "2", "4"), offen.map { it.id })
        assertEquals(12000 + 850 + 100 + 1250, KontoLogik.summe(offen, getraenkeLaufend = 1250))
        assertEquals("Beitrag 2026", KontoLogik.forderungTitel(f[0]))
        // Steht der Zeitraum schon in der Bezeichnung, nicht doppelt.
        assertEquals("Getränke September", KontoLogik.forderungTitel(f[1].copy(zeitraum = "September")))
        assertEquals("neu", KontoLogik.forderungTitel(f[3]))
        assertEquals(1, KontoLogik.zurueck(offen))
    }

    @Test
    fun statusmarke() {
        assertEquals(Statusmarke("Einzug am 02.11.2026", Statusmarke.Ton.GOLD), KontoLogik.statusmarke("angekuendigt", "2026-11-02"))
        assertEquals(Statusmarke("Einzug am 02.11.2026", Statusmarke.Ton.GOLD), KontoLogik.statusmarke("im_einzug", "2026-11-02"))
        assertEquals("Angekündigt", KontoLogik.statusmarke("angekuendigt", null).text)
        assertEquals(Statusmarke("Rückläufer", Statusmarke.Ton.ROT), KontoLogik.statusmarke("ruecklaeufer", null))
        assertEquals(Statusmarke("Zur Klärung", Statusmarke.Ton.ROT), KontoLogik.statusmarke("zur_klaerung", null))
        assertEquals(Statusmarke("Bezahlt", Statusmarke.Ton.GRAU), KontoLogik.statusmarke("bezahlt", null))
        assertEquals("läuft noch", KontoLogik.statusmarke("laufend", null).text)
        assertEquals("Offen", KontoLogik.statusmarke("offen", null).text)
        // Unbekannte Staende bleiben lesbar.
        assertEquals("neu", KontoLogik.statusmarke("neu", null).text)
        assertNull(KontoLogik.zurueckText(0))
        assertEquals(Abrechnung.ruecklastschriftText(1), KontoLogik.zurueckText(1))
    }

    @Test
    fun getraenkeTitelInBerlinerZeit() {
        // 31.10. 23:30 UTC ist in Berlin schon November.
        assertEquals("Getränke November", KontoLogik.getraenkeTitel(Instant.parse("2026-10-31T23:30:00Z")))
    }

    /** Stunden sind ganze Zahlen (Entscheidung vom 10.12.2026). */
    @Test
    fun arbeitsdienst() {
        val offen = ArbeitsdienstZeile(jahr = 2026, soll = 10.0, ist = 4.0, fehlend = 6.0, betragCent = 6000)
        assertEquals("4 / 10 h", KontoLogik.dienstWert(offen))
        assertEquals(Arbeitsdienst.arbeitsdienstText(offen.stand).satz, KontoLogik.dienstText(offen))
        assertTrue(KontoLogik.dienstText(offen).startsWith("Für 2026 fehlen noch 6 Stunden."))
        assertEquals(0.4, KontoLogik.dienstAnteil(offen), 0.0001)
        assertEquals("4 von 10 Stunden geleistet", KontoLogik.dienstBedienText(offen))
        val fertig = ArbeitsdienstZeile(jahr = 2026, soll = 10.0, ist = 12.0, fehlend = 0.0)
        assertEquals("Du hast deinen Arbeitsdienst für 2026 erfüllt.", KontoLogik.dienstText(fertig))
        assertEquals(1.0, KontoLogik.dienstAnteil(fertig), 0.0)
        val ohne = ArbeitsdienstZeile(jahr = 2026, soll = 0.0, ist = 3.0, fehlend = 0.0)
        assertEquals("3 h", KontoLogik.dienstWert(ohne))
        assertEquals(0.0, KontoLogik.dienstAnteil(ohne), 0.0)
    }

    @Test
    fun arbeitsdienstStundenAlsZahlOderText() {
        // numeric kommt je nach Weg als Zahl oder als Text.
        val d = lies<List<ArbeitsdienstZeile>>("""[{"jahr":2026,"soll":"10","ist":4,"fehlend":null}]""")[0]
        assertEquals(ArbeitsdienstZeile(jahr = 2026, soll = 10.0, ist = 4.0, fehlend = null), d)
        assertEquals("4 / 10 h", KontoLogik.dienstWert(d))
        assertEquals("4 von 10 Stunden geleistet", KontoLogik.dienstBedienText(d))
    }

    @Test
    fun dienstZeile() {
        assertEquals("Stunden 2026", KontoLogik.dienstZeile(ArbeitsdienstZeile(jahr = 2026)))
        assertEquals("Stunden", KontoLogik.dienstZeile(ArbeitsdienstZeile()))
    }

    @Test
    fun mandat() {
        val zeilen = KontoLogik.mandatZeilen(einMandat())
        assertEquals(listOf("Kontoinhaber", "IBAN", "Bank", "Mandatsreferenz", "Erteilt am"), zeilen.map { it.first })
        assertEquals(listOf("Max Muster", "•••• 4321", "–", "TCM-0042", "01.03.2024"), zeilen.map { it.second })
        assertEquals("–", KontoLogik.mandatZeilen(einMandat(ibanEnde = ""))[1].second)
        // Ohne Mandat keine Zeilen.
        assertEquals(emptyList<Pair<String, String>>(), KontoLogik.mandatZeilen(MeinMandat()))
    }

    /** N-c/N-d (Teil 22): die Zeile unter "SEPA-Lastschrift", wie konto/abrechnung im Web. */
    @Test
    fun sepaZeile() {
        val ohne = Abschnitt.Wert<MeinBeitrag?>(null)
        // Eigene Abrechnung: aus mein_mandat.
        assertEquals("Mandat aktiv · IBAN •••• 4321", KontoLogik.sepaText(false, Abschnitt.Wert(einMandat()), ohne))
        assertEquals("Mandat aktiv", KontoLogik.sepaText(false, Abschnitt.Wert(einMandat(ibanEnde = null)), ohne))
        // Z-m (Teil 23): ein widerrufenes oder erloschenes Mandat steht mit seiner Marke da;
        // "Noch kein Mandat …" nur, wenn es nie eines gab.
        val ruht = MeinMandat(mandat = einMandat().mandat!!.copy(stand = "widerrufen"))
        assertEquals("Mandat widerrufen · IBAN •••• 4321", KontoLogik.sepaText(false, Abschnitt.Wert(ruht), ohne))
        val aus = MeinMandat(mandat = einMandat(ibanEnde = null).mandat!!.copy(stand = "erloschen"))
        assertEquals("Mandat erloschen", KontoLogik.sepaText(false, Abschnitt.Wert(aus), ohne))
        assertEquals(KontoLogik.MANDAT_FEHLT, KontoLogik.sepaText(false, Abschnitt.Wert(MeinMandat()), ohne))
        // Nach einem Ladefehler keine Aussage.
        assertNull(KontoLogik.sepaText(false, Abschnitt.Fehler("x"), ohne))

        // Andere Person: aus mein_beitrag.zahler, ohne Bankdaten.
        val eva = BeitragsZahler("e", "Eva", "Elternteil", selbst = false, hatMandat = true)
        fun beitrag(z: BeitragsZahler?) = Abschnitt.Wert<MeinBeitrag?>(MeinBeitrag(zahler = z))
        val egal = Abschnitt.Wert<MeinMandat?>(einMandat())
        assertEquals("Zahlt Eva Elternteil · Mandat aktiv", KontoLogik.sepaText(true, egal, beitrag(eva)))
        assertEquals("Mandat aktiv", KontoLogik.sepaText(true, egal, beitrag(eva.copy(selbst = true))))
        assertEquals(KontoLogik.MANDAT_FEHLT, KontoLogik.sepaText(true, egal, beitrag(eva.copy(hatMandat = false))))
        assertNull(KontoLogik.sepaText(true, egal, beitrag(null)))
        assertNull(KontoLogik.sepaText(true, egal, Abschnitt.Fehler("x")))
        assertEquals("Zahlt Eva · Mandat aktiv", KontoLogik.zahlerText(eva.copy(nachname = "")))
    }

    /** Z-m (Teil 23): die Marke des Mandats wie MANDATSSTAND (forderungen.ts) und konto/bank im Web. */
    @Test
    fun mandatMarke() {
        assertEquals("Mandat aktiv", KontoLogik.mandatMarke("aktiv"))
        assertEquals("Mandat gesperrt", KontoLogik.mandatMarke("gesperrt"))
        assertEquals("Mandat widerrufen", KontoLogik.mandatMarke("widerrufen"))
        assertEquals("Mandat erloschen", KontoLogik.mandatMarke("erloschen"))
        // Unbekannter Stand wie beschriftung() im Kern: der Wert selbst, grau.
        assertEquals("Mandat neu", KontoLogik.mandatMarke("neu"))
        assertTrue(KontoLogik.mandatAktiv("aktiv"))
        assertFalse(KontoLogik.mandatAktiv("gesperrt"))
        // Ein beendetes Mandat zeigt, seit wann (wie "Beendet am" auf konto/bank).
        val beendet = einMandat().let { it.copy(mandat = it.mandat!!.copy(stand = "widerrufen", beendetAm = "2026-11-15")) }
        assertEquals("Beendet am" to "15.11.2026", KontoLogik.mandatZeilen(beendet).last())
    }

    /** Z-n (Teil 23): der Satz zum Einzug nur bei der eigenen Abrechnung mit aktivem Mandat, wie abrechnungFuss in iOS. */
    @Test
    fun abrechnungFuss() {
        val getraenke = "Die Getränke des laufenden Monats kommen mit dem nächsten Einzug."
        val aktiv = Abschnitt.Wert<MeinMandat?>(einMandat())
        assertEquals("Der Einzug läuft über dein SEPA-Mandat. $getraenke", KontoLogik.abrechnungFuss(false, aktiv))
        // Zahlt jemand anderes (gezeigt wird ein Kind), entfaellt der Satz.
        assertEquals(getraenke, KontoLogik.abrechnungFuss(true, aktiv))
        val ruht = MeinMandat(mandat = einMandat().mandat!!.copy(stand = "widerrufen"))
        assertEquals(getraenke, KontoLogik.abrechnungFuss(false, Abschnitt.Wert(ruht)))
        assertEquals(getraenke, KontoLogik.abrechnungFuss(false, Abschnitt.Wert(MeinMandat())))
        assertEquals(getraenke, KontoLogik.abrechnungFuss(false, Abschnitt.Fehler("x")))
    }

    /** N-a (Teil 22): der Schalter nur fuer ein vertretenes, minderjaehriges Kind, nie fuer sich selbst. */
    @Test
    fun zugangPausieren() {
        val ben = IchPerson("ben", "Ben", "M", minderjaehrig = true, art = "vertretung")
        val ich = testIch(id = "anna", weitere = listOf(ben, IchPerson("tom", "Tom", "M", art = "vertretung")))
        assertEquals(ben, KontoLogik.kindFuerZugang(ich, ben))
        assertNull(KontoLogik.kindFuerZugang(ich, ich.personen.first()))
        assertNull(KontoLogik.kindFuerZugang(ich, IchPerson("tom", "Tom", "M", art = "vertretung")))
        assertNull(KontoLogik.kindFuerZugang(ich, IchPerson("lena", "Lena", "M", minderjaehrig = true, art = "zahler")))
        assertNull(KontoLogik.kindFuerZugang(null, ben))
        assertNull(KontoLogik.kindFuerZugang(ich, null))
        // Selbst wenn die eigene Person als vertreten und minderjaehrig daherkaeme: nie.
        assertNull(KontoLogik.kindFuerZugang(ich, IchPerson("anna", "Anna", "M", minderjaehrig = true, art = "vertretung")))

        assertEquals("Zugang für Ben", KontoLogik.zugangTitel("Ben"))
        assertEquals("Zugang pausieren", KontoLogik.ZUGANG_PAUSIEREN)
        assertEquals("Solange der Zugang pausiert ist, kann sich Ben nicht anmelden.", KontoLogik.pausierenBeschreibung("Ben", false))
        assertEquals("Ben kann sich gerade nicht anmelden. Buchungen und Daten bleiben.", KontoLogik.pausierenBeschreibung("Ben", true))
        assertEquals("Der Zugang von Ben ist pausiert.", KontoLogik.pausierenMeldung("Ben", true))
        assertEquals("Ben kann sich wieder anmelden.", KontoLogik.pausierenMeldung("Ben", false))
    }

    @Test
    fun zahltFuer() {
        assertNull(KontoLogik.zahltFuerText(MeinMandat()))
        assertEquals("Gilt auch für Lena", KontoLogik.zahltFuerText(MeinMandat(zahltFuer = listOf(ZahltFuer("k1", "Lena", "M")))))
        assertEquals(
            "Gilt auch für Lena, Tom und Ida",
            KontoLogik.zahltFuerText(
                MeinMandat(zahltFuer = listOf(ZahltFuer("k1", "Lena", "M"), ZahltFuer("k2", "Tom", "M"), ZahltFuer("k3", "Ida", "M"))),
            ),
        )
    }

    @Test
    fun tagDatum() {
        assertEquals("29.10.2026", KontoLogik.tagDatum("2026-10-29"))
        // 23:30 UTC ist in Berlin schon der naechste Tag.
        assertEquals("01.07.2026", KontoLogik.tagDatum("2026-06-30T23:30:00+00:00"))
        assertEquals("kaputt", KontoLogik.tagDatum("kaputt"))
    }

    @Test
    fun merkmaleBuendeln() {
        val z = lies<List<MerkmalZeile>>(
            """
            [{"code":"foto","name":"Fotos","beschreibung":"Ohne Ersatz bleibt der Text.",
              "wertart":"ja_nein","mehrfach":false,"optionen":[],"option_wert":"ja","option_bezeichnung":null,"textwert":null,
              "gesetzt_am":"2026-05-01T10:00:00+00:00","selbst_aenderbar":true,"darf_ich":true,"einwilligung":true},
             {"code":"bereich","name":"Bereiche","beschreibung":"","wertart":"liste","mehrfach":true,
              "optionen":[{"wert":"jugend","bezeichnung":"Jugend"},{"wert":"technik","bezeichnung":"Technik"}],
              "option_wert":"jugend","option_bezeichnung":"Jugend","gesetzt_am":"2026-05-01","selbst_aenderbar":true,"darf_ich":true},
             {"code":"bereich","name":"Bereiche","beschreibung":"","wertart":"liste","mehrfach":true,
              "optionen":[{"wert":"jugend","bezeichnung":"Jugend"},{"wert":"technik","bezeichnung":"Technik"}],
              "option_wert":"technik","option_bezeichnung":"Technik","gesetzt_am":"2026-05-02","selbst_aenderbar":true,"darf_ich":true},
             {"code":"mailbenachrichtigung","name":"Benachrichtigungen","wertart":"liste","mehrfach":false,
              "optionen":[{"wert":"alle","bezeichnung":"Alle"},{"wert":"keine","bezeichnung":"Keine"}],
              "option_wert":null,"selbst_aenderbar":true,"darf_ich":true},
             {"code":"ehrung","name":"Ehrung","wertart":"text","mehrfach":false,"optionen":null,
              "textwert":"25 Jahre","gesetzt_am":"2020-01-01","selbst_aenderbar":true,"darf_ich":false},
             {"code":"intern","name":"Intern","wertart":"text","selbst_aenderbar":false,"darf_ich":false}]
            """,
        )
        val m = KontoLogik.merkmale(z)
        assertEquals(listOf("foto", "bereich", "mailbenachrichtigung", "ehrung"), m.map { it.code })
        assertEquals(Merkmal.Darstellung.JA_NEIN, m[0].darstellung)
        assertTrue(m[0].gesetzt)
        assertEquals("Ohne Ersatz bleibt der Text.", m[0].beschreibung)
        assertEquals(Merkmal.Darstellung.LISTE, m[1].darstellung)
        assertEquals(listOf("jugend", "technik"), m[1].werte.map { it.option })
        assertEquals(emptyList<MerkmalZeile.Option>(), KontoLogik.freieOptionen(m[1]))
        assertEquals(Merkmal.Darstellung.EINZELWAHL, m[2].darstellung)
        assertFalse(m[2].gesetzt)
        assertEquals(listOf("alle", "keine"), KontoLogik.freieOptionen(m[2]).map { it.wert })
        assertEquals(Merkmal.Darstellung.NUR_LESEN, m[3].darstellung)
        assertEquals("25 Jahre · nur der Verein kann das ändern", KontoLogik.nurLesenText(m[3]))
        assertTrue(KontoLogik.zeigeEinwilligungen(z))
        assertFalse(KontoLogik.zeigeEinwilligungen(listOf(z[5])))
        assertFalse(KontoLogik.zeigeEinwilligungen(null))
    }

    @Test
    fun darstellungDerMerkmale() {
        fun merkmal(art: String, multiple: Boolean = false, optionen: Int = 0, darfIch: Boolean = true) = Merkmal(
            code = "x", name = "x", beschreibung = "", art = art, multiple = multiple, darfIch = darfIch,
            optionen = List(optionen) { MerkmalZeile.Option("o$it") }, werte = emptyList(),
        )
        assertEquals(Merkmal.Darstellung.NUR_LESEN, merkmal("ja_nein", darfIch = false).darstellung)
        // Mehr als vier Optionen oder nur eine: als Liste mit Marken
        assertEquals(Merkmal.Darstellung.LISTE, merkmal("liste", optionen = 5).darstellung)
        assertEquals(Merkmal.Darstellung.LISTE, merkmal("liste", optionen = 1).darstellung)
        assertEquals(Merkmal.Darstellung.EINZELWAHL, merkmal("liste", optionen = 4).darstellung)
        assertEquals(Merkmal.Darstellung.EINGABE, merkmal("datum").darstellung)
        assertEquals(Merkmal.Darstellung.EINGABE, merkmal("zahl").darstellung)
        assertEquals("nicht gesetzt · nur der Verein kann das ändern", KontoLogik.nurLesenText(merkmal("text", darfIch = false)))
    }

    @Test
    fun erscheinungsbild() {
        assertEquals(listOf("System", "Hell", "Dunkel"), Erscheinungsbild.entries.map { it.titel })
        assertTrue(Erscheinungsbild.SYSTEM.dunkel(systemDunkel = true))
        assertFalse(Erscheinungsbild.HELL.dunkel(systemDunkel = true))
        assertTrue(Erscheinungsbild.DUNKEL.dunkel(systemDunkel = false))
        // Unbekanntes oder nichts Gespeichertes folgt dem System.
        assertEquals(Erscheinungsbild.SYSTEM, Erscheinungsbild.aus(null))
        assertEquals(Erscheinungsbild.SYSTEM, Erscheinungsbild.aus("bunt"))
    }

    // ---- Tennis ---------------------------------------------------------------

    @Test
    fun tennisUebersicht() {
        assertEquals("Noch keine Angaben", KontoLogik.tennisUebersicht(null))
        assertEquals("LK14,5 · nuLiga 12345678", KontoLogik.tennisUebersicht(MeinProfil(lk = "LK14,5", nuligaId = "12345678")))
        assertEquals("nuLiga 12345678", KontoLogik.tennisUebersicht(MeinProfil(nuligaId = " 12345678 ")))
        assertEquals(Profil.LK_WICHTIG_TEXT, KontoLogik.TENNIS_ERKLAERUNG)
    }

    // ---- Kopf -----------------------------------------------------------------

    @Test
    fun profilTitelUndMarken() {
        assertEquals("Nora Neumitglied", KontoLogik.profilTitel(MeinProfil(vorname = "Nora", nachname = "Neumitglied")))
        assertEquals("Persönlich und Einstellungen", KontoLogik.profilTitel(null))
        assertEquals("Persönlich und Einstellungen", KontoLogik.profilTitel(MeinProfil()))

        val mitglied = MeinProfil(mitglied = true, mitgliedschaft = MeineMitgliedschaft(beginn = "2019-04-01"))
        assertEquals(listOf("Mitglied seit 2019"), KontoLogik.marken(mitglied, heute = "2026-10-29"))
        assertEquals("Mitglied seit 2019", KontoLogik.markenZeile(mitglied))
        // Keine Mitgliedschaft: keine Marke.
        assertEquals(emptyList<String>(), KontoLogik.marken(mitglied.copy(mitglied = false), heute = "2026-10-29"))
        assertNull(KontoLogik.markenZeile(null))

        // Eine eingereichte Kuendigung steht daneben, mit dem Satz des Kerns.
        val gekuendigt = mitglied.copy(mitgliedschaft = MeineMitgliedschaft(beginn = "2019-04-01", gekuendigtAm = "2026-10-01"))
        val stand = Kuendigung.stand(gekuendigt.mitgliedschaft, "2026-10-29")!!
        assertEquals(listOf("Mitglied seit 2019", stand.text), KontoLogik.marken(gekuendigt, heute = "2026-10-29"))
    }

    @Test
    fun abrechnungKurz() {
        val offen = listOf(forderung("f1", betrag = 9000), forderung("f2", betrag = 500))
        assertEquals(3, KontoLogik.posten(offen, getraenkeLaufend = 450))
        assertEquals(2, KontoLogik.posten(offen, getraenkeLaufend = 0))
        assertEquals(0, KontoLogik.posten(emptyList(), getraenkeLaufend = 0))
        assertEquals("Nichts offen" to null, KontoLogik.abrechnungKurz(0))
        assertEquals("Offen" to "1 Posten", KontoLogik.abrechnungKurz(1))
        assertEquals("Offen" to "3 Posten", KontoLogik.abrechnungKurz(3))
    }

    @Test
    fun kopfUndEinzug() {
        assertEquals("NB", KontoLogik.initialen("noah", "Brandt"))
        assertEquals("", KontoLogik.initialen("", ""))
        val offen = listOf(
            forderung("a", stand = "offen"),
            forderung("b", stand = "angekuendigt", einzug = "2026-12-18"),
            forderung("c", stand = "angekuendigt", einzug = "2026-12-20"),
            forderung("d", stand = "bezahlt", einzug = "2026-12-01"),
        )
        assertEquals("18.12.", KontoLogik.naechsterEinzug(offen))
        assertEquals(null, KontoLogik.naechsterEinzug(offen.take(1)))
        assertEquals("•••• •••• •••• 4321", KontoLogik.ibanMaskiert(einMandat()))
        assertEquals("–", KontoLogik.ibanMaskiert(MeinMandat()))
    }
}
